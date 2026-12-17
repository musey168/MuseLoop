import Foundation
import MuseLoopKit

/// 票 #9 的检查：CAO 客户端基础（健康检查、错误处理、本机回环访问）。
/// 一律跑真实 cao-server，不做 mock。
enum CAOClientChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过，不做假兜底。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        if let serverDown {
            runner.skip("健康检查能调通并解析出结果", serverDown)
            runner.skip("接口报错时能解析出可读的错误信息", serverDown)
        } else {
            runner.check("健康检查能调通并解析出结果") {
                try checkHealth(client)
            }
            runner.check("接口报错时能解析出可读的错误信息") {
                try checkErrorBody(client)
            }
        }

        runner.check("cao-server 不可达时给出可读错误与下一步") {
            try checkUnreachable()
        }
        runner.check("客户端只允许访问本机回环地址") {
            try checkLoopbackOnly()
        }
        runner.check("客户端调用写日志，错误日志带四件套") {
            try checkLogging()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：能调通健康检查并解析结果。
    private static func checkHealth(_ client: CAOClient) throws {
        let health = try client.health()
        try requireEqual(health.status, "ok", "健康状态")
        try require(!health.version.isEmpty, "健康检查里没有版本号")
        try require(!health.terminalBackend.isEmpty, "健康检查里没有终端后端")
        try requireEqual(health.components["cao"] ?? "", "ok", "components.cao")
        print("      · cao-server 版本 " + health.version + "，终端后端 " + health.terminalBackend + "，provider 初始化超时 " + String(health.providerInitTimeout) + " 秒")
    }

    /// 验收标准 2：服务不可达时给出可读错误与下一步。
    private static func checkUnreachable() throws {
        // 真找一个没人听的端口：连过去必然被拒绝，这是真实行为，不是 mock。
        let port = try NetProbe.findFreePort()
        try require(!NetProbe.isPortListening(port), "挑的端口 " + String(port) + " 上居然有进程在听")
        let baseURL = URL(string: "http://127.0.0.1:" + String(port))!
        let client = CAOClient(baseURL: baseURL, timeout: 3)

        do {
            _ = try client.health()
            throw CheckFailure("连不上的端口却探活成功了")
        } catch let error as OperationError {
            try require(!error.location.isEmpty, "错误要写清错在哪")
            try require(!error.usage.isEmpty, "错误要写清正确用法")
            try require(!error.nextStep.isEmpty, "错误要写清下一步")
            try require(!error.cause.isEmpty, "错误要写清底层原因")
            try require(error.location.contains("/health"), "错误要指出是哪个接口：" + error.location)
            try require(error.cause.contains("连接被拒绝"), "错误原因要说明连不上：" + error.cause)
            try require(error.nextStep.contains("cao-server"), "下一步要说清怎么恢复：" + error.nextStep)
            print("      · 不可达时报错：" + error.description)
        }
    }

    /// 错误处理：真实 404 的错误体要能解析出可读信息。
    private static func checkErrorBody(_ client: CAOClient) throws {
        do {
            _ = try client.get("/museloop-no-such-route-" + String(ProcessInfo.processInfo.processIdentifier))
            throw CheckFailure("不存在的路径却请求成功了")
        } catch let error as CAOError {
            try requireEqual(error.statusCode ?? 0, 404, "错误状态码")
            try require(!error.detail.isEmpty, "错误体里要能读出 detail：" + error.description)
            try require(!error.operationError.nextStep.isEmpty, "错误要带下一步")
            print("      · 404 错误解析：" + error.description)
        }
    }

    /// 本机回环访问：不是回环的地址直接拒绝，不发请求。
    private static func checkLoopbackOnly() throws {
        let client = CAOClient(baseURL: URL(string: "http://example.com:9889")!, timeout: 3)
        do {
            _ = try client.health()
            throw CheckFailure("非回环地址竟然被放行了")
        } catch let error as OperationError {
            try require(error.usage.contains("回环"), "用法要说清只走本机回环：" + error.usage)
            try require(error.nextStep.contains("127.0.0.1"), "下一步要给出可用地址：" + error.nextStep)
            print("      · 非回环地址被拒绝：" + error.description)
        }
    }

    /// 日志接入：客户端调用写日志，出错时日志带四件套。
    private static func checkLogging() throws {
        let sink = CapturingLogSink()
        let logger = Logger(sink: sink)
        let port = try NetProbe.findFreePort()
        let client = CAOClient(
            baseURL: URL(string: "http://127.0.0.1:" + String(port))!,
            timeout: 3,
            logger: logger
        )
        _ = try? client.health()

        try require(!sink.lines.isEmpty, "客户端调用没有写日志")
        let lines = sink.lines
        try require(
            lines.contains(where: { $0.contains("\"request_id\":\"req_") }),
            "日志里没有请求 ID：" + lines.joined(separator: "\n")
        )
        try require(
            lines.contains(where: { $0.contains("\"subject\":") }),
            "日志里没有 subject：" + lines.joined(separator: "\n")
        )
        try require(
            lines.contains(where: { $0.contains("\"source\":") }),
            "日志里没有 source：" + lines.joined(separator: "\n")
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
}
