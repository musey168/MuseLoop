import Foundation
import MuseLoopKit

/// 票 #43 的检查：herdr-core 客户端基础（握手、只读方法、错误码映射）。
/// 一律跑真实 hc，不做 mock。
enum HCClientChecks {
    static func run(_ runner: CheckRunner) {
        // 真实 hc 在不在场：不在场就把依赖它的用例显式跳过，不做假兜底。
        if HCTransport.locateBinary() == nil {
            let reason = "PATH 上找不到 hc，也找不到 herdr-core"
            runner.skip("握手能调通并通过协议代次与方法集校验", reason)
            runner.skip("只读方法 server.status 与 terminal.list 能调通", reason)
            runner.skip("能读一个真实 terminal 的状态与屏幕", reason)
            runner.skip("错误码能映射成可读信息", reason)
            runner.skip("参数不对时能映射成可读信息", reason)
            runner.skip("客户端调用写日志，错误日志带四件套", reason)
        } else {
            let client = HCClient.fromEnvironment()

            runner.check("握手能调通并通过协议代次与方法集校验") {
                try checkHello(client)
            }
            runner.check("只读方法 server.status 与 terminal.list 能调通") {
                try checkReadOnlyMethods(client)
            }
            runner.check("能读一个真实 terminal 的状态与屏幕") {
                try checkTerminalRead(client)
            }
            runner.check("错误码能映射成可读信息") {
                try checkErrorKind(client)
            }
            runner.check("参数不对时能映射成可读信息") {
                try checkInvalidParams(client)
            }
            runner.check("客户端调用写日志，错误日志带四件套") {
                try checkLogging(client)
            }
        }

        // 这一条不依赖真实 hc：起不来子进程时的错误要说清怎么用、下一步做什么。
        runner.check("hc 起不来时给出可读错误与下一步") {
            try checkMissingBinary()
        }
        runner.check("子进程环境剔除了调用方 core 的变量") {
            try checkEnvironment()
        }
        // 这一条不依赖真实 hc：not_found 的下一步按方法类别给，拿不到方法名时不瞎猜。
        runner.check("not_found 的下一步按方法类别给") {
            try checkNotFoundNextStep()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：能握手并调通只读方法。
    private static func checkHello(_ client: HCClient) throws {
        let hello = try client.hello()
        try requireEqual(hello.generation, HCClient.supportedGeneration, "协议代次")
        try require(!hello.coreID.isEmpty, "握手结果里没有 core id")
        try require(!hello.version.isEmpty, "握手结果里没有 herdr-core 版本")
        for method in HCClient.requiredMethods {
            try require(hello.methods.contains(method), "herdr-core 没有方法 " + method)
        }
        print("      · 握手成功：herdr-core " + hello.version + "，core " + hello.coreName
            + "（" + hello.coreID + "），方法 " + String(hello.methods.count) + " 个")
    }

    /// 验收标准 1：只读方法调得通。
    private static func checkReadOnlyMethods(_ client: HCClient) throws {
        let status = try client.serverStatus()
        try require(!status.coreID.isEmpty, "server.status 里没有 core id")
        try require(!status.version.isEmpty, "server.status 里没有版本号")
        try require(status.live >= 0, "server.status 里的 live 计数不对")
        let terminals = try client.terminalList()
        print("      · server.status：core " + status.coreID + "，活着的 terminal " + String(status.live)
            + " 个；terminal.list 拿到 " + String(terminals.count) + " 个")
    }

    /// 读一个真实 terminal：状态与屏幕内容。
    private static func checkTerminalRead(_ client: HCClient) throws {
        let terminals = try client.terminalList()
        guard let first = terminals.first else {
            throw CheckFailure("当前 hc session 里没有 terminal 可读")
        }
        let terminal = try client.terminalGet(first.address)
        try requireEqual(terminal.address, first.address, "terminal.get 的地址")
        try require(!terminal.state.isEmpty, "terminal.get 没有给出状态")
        let read = try client.terminalRead(first.address)
        try require(!read.text.isEmpty, "terminal.read 没读到内容")
        print("      · 读了 " + first.address + "（" + terminal.state + "），屏幕 "
            + String(read.text.count) + " 字，来源 " + read.how)
    }

    /// 验收标准 2：错误码能映射成可读信息。
    private static func checkErrorKind(_ client: HCClient) throws {
        do {
            _ = try client.terminalGet("t999999")
            throw CheckFailure("不存在的 terminal 却读成功了")
        } catch let error as HCRPCError {
            try requireEqual(error.kind, "not_found", "错误分类")
            try require(!error.readable.isEmpty, "错误没有可读说明")
            try require(!error.nextStep.isEmpty, "错误没有下一步")
            try require(error.readable.contains("不存在"), "错误说明要人话：" + error.readable)
            try require(
                error.nextStep.contains("hc ls --all"),
                "terminal 类的下一步要让人去核对 terminal：" + error.nextStep
            )
            print("      · 错误映射：" + error.description)
        }
    }

    /// not_found 的下一步：terminal 类、file 类、拿不到方法名时各给各的。
    private static func checkNotFoundNextStep() throws {
        let terminalError = HCRPCError(kind: "not_found", message: "没有这个 terminal", method: "terminal.get")
        try require(
            terminalError.nextStep.contains("hc ls --all"),
            "terminal 类的下一步要核对 terminal：" + terminalError.nextStep
        )

        let fileError = HCRPCError(kind: "not_found", message: "没有这个文件", method: "file.read")
        try require(fileError.nextStep.contains("文件"), "file 类的下一步要核对文件路径：" + fileError.nextStep)
        try require(
            !fileError.nextStep.contains("hc ls --all"),
            "file 类的下一步不该让人去核对 terminal：" + fileError.nextStep
        )

        // 拿不到方法名时只能给中性提示，不能猜成 terminal。
        let unknownError = HCRPCError(kind: "not_found", message: "没有这个东西")
        try require(!unknownError.nextStep.isEmpty, "拿不到方法名时也要给下一步")
        try require(
            !unknownError.nextStep.contains("hc ls --all"),
            "拿不到方法名时不该猜成 terminal：" + unknownError.nextStep
        )
        print("      · not_found 下一步：" + terminalError.nextStep + " / " + fileError.nextStep
            + " / " + unknownError.nextStep)
    }

    /// 参数不对时的错误也能映射。
    private static func checkInvalidParams(_ client: HCClient) throws {
        do {
            _ = try client.call("terminal.read")
            throw CheckFailure("缺参数的调用却成功了")
        } catch let error as HCRPCError {
            try requireEqual(error.kind, "invalid_params", "错误分类")
            try require(!error.nextStep.isEmpty, "错误没有下一步")
            print("      · 参数错误映射：" + error.description)
        }
    }

    /// 调用写日志：成功与失败都带请求 ID，失败日志带四件套。
    private static func checkLogging(_ client: HCClient) throws {
        let sink = CapturingLogSink()
        let logger = Logger(sink: sink)
        let loggingClient = HCClient(
            session: client.session,
            timeout: client.timeout,
            logger: logger
        )
        _ = try? loggingClient.serverStatus()
        _ = try? loggingClient.terminalGet("t999999")

        let lines = sink.lines
        try require(!lines.isEmpty, "客户端调用没有写日志")
        try require(
            lines.contains(where: { $0.contains("\"request_id\":\"req_") }),
            "日志里没有请求 ID：" + lines.joined(separator: "\n")
        )
        try require(
            lines.contains(where: { $0.contains("\"subject\":\"herdr-core\"") }),
            "日志里没有 subject：" + lines.joined(separator: "\n")
        )
        let failureLine = lines.first(where: { $0.contains("\"level\":\"error\"") }) ?? ""
        try require(!failureLine.isEmpty, "失败没有写 error 日志：" + lines.joined(separator: "\n"))
        for key in ["location", "usage", "next_step", "cause"] {
            try require(
                failureLine.contains("\"" + key + "\":"),
                "错误日志缺 " + key + "：" + failureLine
            )
        }
        for line in lines {
            print("      · " + line)
        }
    }

    /// hc 不在场时的错误要说清错在哪、怎么用、下一步。
    private static func checkMissingBinary() throws {
        let client = HCClient(binaryPath: "/nonexistent-path/hc")
        do {
            _ = try client.serverStatus()
            throw CheckFailure("不存在的 hc 竟然调用成功了")
        } catch let error as OperationError {
            try require(!error.location.isEmpty, "错误要写清错在哪")
            try require(!error.usage.isEmpty, "错误要写清正确用法")
            try require(!error.nextStep.isEmpty, "错误要写清下一步")
            try require(!error.cause.isEmpty, "错误要写清底层原因")
            try require(error.nextStep.contains("hc"), "下一步要说清怎么恢复：" + error.nextStep)
            print("      · hc 不在场时报错：" + error.description)
        }
    }

    /// 环境变量处理：剔除会把 hc 指向调用方 core 的变量，写上 HC_SESSION。
    private static func checkEnvironment() throws {
        let base: [String: String] = [
            "PATH": "/usr/bin",
            "HC_TERMINAL_ID": "t17",
            "HC_TERMINAL_SOCKET": "/tmp/x.sock",
            "HC_SCOPE": "core",
            "HC_SOCKET": "/tmp/core.sock"
        ]
        let env = HCTransport.makeEnvironment(session: "cao", base: base)
        for key in HCTransport.callerCoreEnvironmentKeys {
            try require(env[key] == nil, "环境里还留着 " + key)
        }
        try requireEqual(env["HC_SESSION"] ?? "", "cao", "HC_SESSION")
        try requireEqual(env["PATH"] ?? "", "/usr/bin", "PATH 不能丢")
        print("      · 子进程环境：" + env.keys.sorted().joined(separator: ","))
    }
}
