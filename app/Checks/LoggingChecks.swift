import Foundation
import Darwin
import MuseLoopKit

/// 票 #5 的检查：日志规范与请求 ID。
///
/// 检查一律跑真实行为：真的写文件、真的 grep、真的起一个 cao-server 再把它停掉。
enum LoggingChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("一次会话操作产生的日志能按请求 ID grep 出完整链路") {
            try checkRequestChain()
        }
        runner.check("错误日志写清错在哪、正确用法、下一步") {
            try checkErrorLog()
        }
        runner.check("日志文件落在约定位置，且目录可用环境变量覆盖") {
            try checkLogLocation()
        }
        if let reason = daemonDrillUnavailableReason() {
            runner.skip("故障演练：人为停掉 daemon，日志能定位到原因", reason)
        } else {
            runner.check("故障演练：人为停掉 daemon，日志能定位到原因") {
                try checkDaemonDownDrill()
            }
        }
    }

    /// 验收标准 1：一次会话操作的日志能按请求 ID grep 出完整链路。
    private static func checkRequestChain() throws {
        let directory = try makeTemporaryDirectory(prefix: "museloop-log-chain")
        defer { try? FileManager.default.removeItem(at: directory) }
        let logFile = directory.appendingPathComponent("museloop.log")
        let logger = Logger(sink: FileLogSink(url: logFile))

        // 模拟一次会话操作：建 session、调 CAO 接口、回报结果。
        let context = logger.beginRequest(
            "session.create",
            "新建 CAO session",
            fields: ["subject": "session:museloop-demo"]
        )
        context.log(.info, "session.create.accepted", "已受理新建请求")
        context.log(.info, "cao.request", "已调用 POST /sessions")
        context.log(.info, "session.create.done", "CAO session 已建立")

        // 真的用 grep 按请求 ID 捞。
        let grep = try Shell.run("/usr/bin/grep", arguments: ["-c", context.id.rawValue, logFile.path], workingDirectory: directory)
        try requireEqual(grep.exitCode, 0, "grep 退出码")
        try requireEqual(grep.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "4", "grep 捞到的行数")
        print("      · grep -c " + context.id.rawValue + " " + logFile.path + " => " + grep.stdout.trimmingCharacters(in: .whitespacesAndNewlines))

        let lines = try logLines(at: logFile)
        let chain = lines.filter { $0.contains(context.id.rawValue) }
        try requireEqual(chain.count, 4, "按请求 ID 过滤出的日志行数")
        for event in ["session.create", "session.create.accepted", "cao.request", "session.create.done"] {
            try require(chain.contains(where: { $0.contains(event) }), "链路里缺少事件 " + event)
        }
        // 日志里的斜杠不转义，正文可以直接 grep。
        try require(chain.contains(where: { $0.contains("POST /sessions") }), "日志正文里的斜杠不该被转义")
        // 每条链路日志都要能看出影响谁。
        for line in chain {
            let object = try Shell.jsonObject(line)
            try require((object["subject"] as? String) != nil, "链路日志缺 subject 字段：" + line)
            try require((object["source"] as? String) != nil, "链路日志缺 source 字段（从哪查）：" + line)
        }
        for line in chain {
            print("      · " + line)
        }
    }

    /// 验收标准 2：错误日志写清错在哪、正确用法、下一步。
    private static func checkErrorLog() throws {
        let directory = try makeTemporaryDirectory(prefix: "museloop-log-error")
        defer { try? FileManager.default.removeItem(at: directory) }
        let logFile = directory.appendingPathComponent("museloop.log")
        let logger = Logger(sink: FileLogSink(url: logFile))

        let error = OperationError(
            location: "CAO daemon 探活 GET http://127.0.0.1:9889/health",
            usage: "cao-server 必须常驻在 127.0.0.1:9889，App 只读探活结果",
            nextStep: "启动 cao-server 后重试本操作",
            cause: "连接被拒绝：目标端口没有进程在听"
        )
        let context = logger.beginRequest("daemon.probe", "探活 daemon", fields: ["subject": "cao-daemon"])
        context.failure(error)

        let lines = try logLines(at: logFile)
        try requireEqual(lines.count, 2, "日志行数")
        let errorLine = lines.last ?? ""
        let object = try Shell.jsonObject(errorLine)
        try requireEqual(object["level"] as? String, "error", "错误日志级别")
        try requireEqual(object["event"] as? String, "operation.failed", "错误日志事件名")
        try requireEqual(object["request_id"] as? String, context.id.rawValue, "错误日志请求 ID")
        try requireEqual(object["location"] as? String, error.location, "错在哪")
        try requireEqual(object["usage"] as? String, error.usage, "正确用法")
        try requireEqual(object["next_step"] as? String, error.nextStep, "下一步")
        try requireEqual(object["cause"] as? String, error.cause, "底层原因")
        try require(((object["msg"] as? String) ?? "").contains(error.location), "错误日志正文要指出错在哪")
    }

    /// 验收标准 3：故障演练：人为停掉 daemon，日志能定位到原因。
    private static func checkDaemonDownDrill() throws {
        let directory = try makeTemporaryDirectory(prefix: "museloop-daemon-drill")
        defer { try? FileManager.default.removeItem(at: directory) }
        let home = directory.appendingPathComponent("home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let logFile = directory.appendingPathComponent("museloop.log")
        let logger = Logger(sink: FileLogSink(url: logFile))

        let port = try findFreePort()
        let server = try startCaoServer(port: port, home: home, workingDirectory: directory)
        // 演练结束必须把这个 daemon 收干净，不给本机留常驻进程。
        defer { stopCaoServer(port: port) }
        let baseURL = URL(string: "http://127.0.0.1:" + String(port))!

        // 1. daemon 在跑时探活正常。
        try require(try waitForHealth(baseURL: baseURL, timeout: 30), "cao-server 没能在 30 秒内就绪")
        let context = logger.beginRequest("daemon.drill", "故障演练：人为停掉 daemon", fields: ["subject": "cao-daemon"])
        let healthy = DaemonHealthProbe.probeAndLog(baseURL: baseURL, logger: logger, requestID: context.id)
        try require(healthy != nil, "daemon 在跑时探活应该成功")

        // 2. 人为把它停掉。
        server.terminate()
        server.waitUntilExit()
        stopCaoServer(port: port)
        try require(!isPortListening(port), "cao-server 停了之后端口还在监听")
        context.log(.info, "daemon.drill.stopped", "已人为停掉 cao-server", fields: ["port": String(port)])

        // 3. 停掉之后探活失败，日志要能定位到原因。
        let failed = DaemonHealthProbe.probeAndLog(baseURL: baseURL, logger: logger, requestID: context.id)
        try require(failed == nil, "daemon 停掉后探活应该失败")

        // 4. 整条链路能按请求 ID grep 出来，最后一条是定位到原因的错误日志。
        let lines = try logLines(at: logFile)
        let chain = lines.filter { $0.contains(context.id.rawValue) }
        try requireEqual(chain.count, 4, "按请求 ID 过滤出的日志行数")
        let errorLine = chain.last ?? ""
        let object = try Shell.jsonObject(errorLine)
        try requireEqual(object["level"] as? String, "error", "失败日志级别")
        try requireEqual(object["event"] as? String, "daemon.probe", "失败日志事件名")
        let location = object["location"] as? String ?? ""
        let cause = object["cause"] as? String ?? ""
        let usage = object["usage"] as? String ?? ""
        let nextStep = object["next_step"] as? String ?? ""
        try require(location.contains("/health"), "失败日志要写清错在哪个接口：" + location)
        try require(cause.contains("连接被拒绝") || cause.contains("端口"), "失败日志要写清底层原因：" + cause)
        try require(usage.contains("cao-server"), "失败日志要写清正确用法：" + usage)
        try require(nextStep.contains("cao-server"), "失败日志要写清下一步：" + nextStep)
        for line in chain {
            print("      · " + line)
        }
    }

    /// 日志文件位置是约定好的，不是随手写的。
    private static func checkLogLocation() throws {
        let expected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MuseLoop/museloop.log")
        try requireEqual(LogStore.logFileURL.path, expected.path, "默认日志文件路径")

        let directory = try makeTemporaryDirectory(prefix: "museloop-log-dir")
        defer { try? FileManager.default.removeItem(at: directory) }
        setenv(LogStore.logDirectoryEnvironmentKey, directory.path, 1)
        defer { unsetenv(LogStore.logDirectoryEnvironmentKey) }
        try requireEqual(LogStore.directory.path, directory.path, "环境变量覆盖后的日志目录")

        let logger = Logger(sink: LogStore.defaultSink())
        logger.log(.info, "log.location", "验证日志落盘位置", fields: ["subject": "museloop-app"])
        let written = directory.appendingPathComponent(LogStore.fileName)
        try require(FileManager.default.fileExists(atPath: written.path), "日志文件没落在 " + written.path)
    }

    /// 故障演练的前置条件：需要真的能起一个 cao-server。
    static func daemonDrillUnavailableReason() -> String? {
        let binary = caoServerPath
        guard FileManager.default.isExecutableFile(atPath: binary) else {
            return "找不到可执行的 cao-server（" + binary + "），跑不了真实故障演练"
        }
        return nil
    }

    static var caoServerPath: String {
        let candidates = [
            "/Users/csb/.local/bin/cao-server",
            "/usr/local/bin/cao-server",
            "/opt/homebrew/bin/cao-server"
        ]
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return "/Users/csb/.local/bin/cao-server"
    }

    // MARK: - 辅助

    /// 临时目录，完事删掉。
    private static func makeTemporaryDirectory(prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(prefix + "-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 读日志文件的所有非空行。
    private static func logLines(at url: URL) throws -> [String] {
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    /// 找一个当前没人用的端口。
    private static func findFreePort() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw CheckFailure("建 socket 失败") }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { throw CheckFailure("绑定随机端口失败") }
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        guard named == 0 else { throw CheckFailure("读随机端口失败") }
        return Int(UInt16(bigEndian: actual.sin_port))
    }

    /// 端口上有没有进程在听。
    private static func isPortListening(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    /// 起一个真的 cao-server：独立 HOME，避免撞上正在跑的实例。
    private static func startCaoServer(port: Int, home: URL, workingDirectory: URL) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: caoServerPath)
        process.arguments = ["--port", String(port)]
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        process.environment = environment
        process.currentDirectoryURL = workingDirectory
        let logURL = workingDirectory.appendingPathComponent("cao-server.out")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            process.standardOutput = handle
            process.standardError = handle
        }
        try process.run()
        return process
    }

    /// 把演练起的 cao-server 彻底停掉。
    ///
    /// cao-server 是个 shim 脚本，真正的 python 进程是它的子进程，
    /// 只 terminate 父进程会留下孤儿，所以按端口再扫一遍。
    private static func stopCaoServer(port: Int) {
        _ = try? Shell.run(
            "/usr/bin/pkill",
            arguments: ["-f", "cao-server --port " + String(port)],
            workingDirectory: URL(fileURLWithPath: "/")
        )
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline && isPortListening(port) {
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    /// 等 daemon 起来。
    private static func waitForHealth(baseURL: URL, timeout: TimeInterval) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let health = try? DaemonHealthProbe.probe(baseURL: baseURL, timeout: 2), health.isHealthy {
                return true
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }
}
