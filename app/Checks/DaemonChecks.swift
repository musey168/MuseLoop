import Foundation
import MuseLoopKit

/// 票 #3：daemon 拉起与探活的检查。
///
/// 全部跑真实行为：真的 cao-server、真的 hc、真的 launchd，不做 mock。
/// 日志走票 #5 的 Logging 模块（JSON Lines + 请求 ID），不另起一套日志格式。
enum DaemonChecks {
    static func run(_ runner: CheckRunner) {
        requestIDIsUniqueAndGreppable(runner)
        defaultSpecsPointAtRealBinaries(runner)
        realHerdrCoreIsHealthy(runner)
        realCaoServerCanBeStoppedAndRelaunched(runner)
        launchAgentKeepsDaemonAliveAfterCrash(runner)
        appSelfCheckReportsHealthyDaemons(runner)
    }

    // MARK: - 请求 ID 与日志

    /// 每次请求一个唯一 ID，日志行里带这个 ID，能直接 grep（走票 #5 的 Logger）。
    private static func requestIDIsUniqueAndGreppable(_ runner: CheckRunner) {
        runner.check("请求 ID 唯一且带在日志行里") {
            let logURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("museloop-daemon-log-" + UUID().uuidString + ".log")
            defer { try? FileManager.default.removeItem(at: logURL) }
            let logger = Logger(sink: FileLogSink(url: logURL))

            let first = logger.beginRequest("daemon.probe", "探活 daemon", fields: ["subject": "museloop-daemons"])
            let second = logger.beginRequest("daemon.probe", "探活 daemon", fields: ["subject": "museloop-daemons"])
            try require(first.id != second.id, "两次生成的请求 ID 相同：" + first.id.rawValue)
            try require(
                first.id.rawValue.range(of: "^req_[0-9a-f]{16}$", options: .regularExpression) != nil,
                "请求 ID 格式不对：" + first.id.rawValue
            )

            first.log(.info, "daemon.probe", "探活 cao-server：healthy", fields: ["subject": "cao-daemon"])

            // 真用 grep 按请求 ID 捞。
            let grep = try Shell.run("/usr/bin/grep", arguments: ["-c", first.id.rawValue, logURL.path], workingDirectory: URL(fileURLWithPath: "/tmp"))
            try requireEqual(grep.exitCode, 0, "grep 退出码")
            try requireEqual(
                grep.stdout.trimmingCharacters(in: .whitespacesAndNewlines),
                "2",
                "按请求 ID grep 出来的行数"
            )

            let lines = try String(contentsOf: logURL, encoding: .utf8)
                .split(separator: "\n")
                .map(String.init)
                .filter { !$0.isEmpty }
            let entry = try Shell.jsonObject(lines.last ?? "")
            try requireEqual(entry["request_id"] as? String ?? "", first.id.rawValue, "日志里的请求 ID")
            try requireEqual(entry["event"] as? String ?? "", "daemon.probe", "日志事件名")
            try requireEqual(entry["subject"] as? String ?? "", "cao-daemon", "日志 subject")
        }
    }

    // MARK: - 默认描述指向真实可执行文件

    /// 默认的两个 daemon 描述指向本机真实安装的可执行文件。
    private static func defaultSpecsPointAtRealBinaries(_ runner: CheckRunner) {
        runner.check("默认 daemon 描述指向真实可执行文件") {
            let specs = MuseLoopDaemons.defaultSpecs()
            try requireEqual(specs.count, 2, "daemon 数量")
            for spec in specs {
                try require(
                    FileManager.default.isExecutableFile(atPath: spec.executablePath),
                    "\(spec.id) 的可执行文件不存在：\(spec.executablePath)"
                )
                try require(
                    spec.launchAgentLabel.hasPrefix("com.musey.museloop."),
                    "\(spec.id) 的 LaunchAgent label 不对：\(spec.launchAgentLabel)"
                )
            }
            let ids = specs.map(\.id)
            try require(ids.contains(.caoServer), "缺少 cao-server")
            try require(ids.contains(.herdrCore), "缺少 herdr-core")
        }
    }

    // MARK: - 真实 herdr-core 探活

    /// 对本机真实跑的 hc 探活（只读，不动生产 daemon）。
    private static func realHerdrCoreIsHealthy(_ runner: CheckRunner) {
        runner.check("真实 herdr-core 探活为健康") {
            let specs = MuseLoopDaemons.defaultSpecs()
            guard let spec = specs.first(where: { $0.id == .herdrCore }) else {
                throw CheckFailure("没有 herdr-core 的描述")
            }
            let supervisor = DaemonSupervisor(specs: [], logger: Logger(sink: CapturingLogSink()))
            let probe = supervisor.probe(spec)
            try require(probe.healthy, "hc 探活不健康：" + probe.detail)
        }
    }

    // MARK: - 真实 cao-server：停掉后能重新拉起

    /// 起一个真实的 cao-server 测试实例（独立 CAO_HOME_DIR 与端口，不碰生产数据）：
    /// 杀掉 → 探活不健康且有明确提示 → 由 App 通过 LaunchAgent 重新拉起 → 恢复健康。
    /// 整条链路的日志必须能按请求 ID 在真实日志文件里 grep 出来。
    private static func realCaoServerCanBeStoppedAndRelaunched(_ runner: CheckRunner) {
        runner.check("真实 cao-server 停掉后能重新拉起") {
            let workDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("museloop-daemon-checks-" + UUID().uuidString)
            let caoHome = workDir.appendingPathComponent("cao-home")
            let agentsDir = caoHome.appendingPathComponent("agent-store")
            try FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: workDir) }

            guard let caoPath = DaemonBinaryLocator.locate("cao-server") else {
                throw CheckFailure("本机找不到 cao-server")
            }
            let port = 19891
            let label = "com.musey.museloop.checks.cao-server"
            let spec = DaemonSpec(
                id: .caoServer,
                executablePath: caoPath,
                arguments: ["--port", "\(port)", "--agents-dir", agentsDir.path],
                environment: ["CAO_HOME_DIR": caoHome.path],
                probe: .httpHealth(baseURL: URL(string: "http://127.0.0.1:\(port)")!),
                launchAgentLabel: label,
                startTimeout: 90
            )

            let manager = LaunchAgentManager(
                agentsDirectory: workDir.appendingPathComponent("LaunchAgents"),
                logsDirectory: workDir.appendingPathComponent("Logs")
            )
            // 用真实日志（票 #5 的 Logger.shared），这样能验证线上日志文件里确实有这条链路。
            let supervisor = DaemonSupervisor(specs: [spec], launchAgents: manager, logger: .shared)
            defer { manager.unload(label: label) }

            // 1. 手动起一个不受 launchd 托管的真实实例
            let manual = Process()
            manual.executableURL = URL(fileURLWithPath: caoPath)
            manual.arguments = spec.arguments
            var environment = ProcessInfo.processInfo.environment
            environment["CAO_HOME_DIR"] = caoHome.path
            manual.environment = environment
            let manualLog = workDir.appendingPathComponent("manual-cao.log")
            FileManager.default.createFile(atPath: manualLog.path, contents: nil)
            manual.standardOutput = try FileHandle(forWritingTo: manualLog)
            manual.standardError = manual.standardOutput
            try manual.run()
            defer { if manual.isRunning { manual.terminate() } }

            try require(
                waitUntilHealthy(supervisor: supervisor, spec: spec, timeout: 90),
                "手动起的 cao-server 测试实例没在 90s 内健康"
            )

            // 2. 手动停掉 → 探活必须不健康
            kill(manual.processIdentifier)
            try require(waitUntilUnhealthy(supervisor: supervisor, spec: spec, timeout: 30), "停掉后仍探活为健康")

            // 3. App 要给出明确提示
            let states = supervisor.refresh()
            let message = DaemonAlert.message(for: states)
            try require(message != nil, "停掉后没有给出提示文案")
            try require(
                message?.contains(DaemonID.caoServer.displayName) == true,
                "提示文案里没有 daemon 名字：" + (message ?? "")
            )

            // 4. 重新拉起：走 LaunchAgent（launchd 常驻），拉到健康为止
            let relaunched = supervisor.ensureRunning()
            let state = relaunched.first { $0.id == .caoServer }
            try require(state?.status == .healthy, "重新拉起没成功：" + (state?.detail ?? "没有状态"))
            try require(manager.isLoaded(label: label), "重新拉起后 LaunchAgent 没有加载：" + label)

            // 5. 这一轮操作的日志必须能在真实日志文件里按请求 ID grep 出来
            guard let requestID = state?.requestID.rawValue else {
                throw CheckFailure("状态里没有请求 ID")
            }
            let grep = try Shell.run(
                "/usr/bin/grep",
                arguments: ["-c", requestID, LogStore.logFileURL.path],
                workingDirectory: URL(fileURLWithPath: "/tmp")
            )
            try requireEqual(grep.exitCode, 0, "grep 退出码")
            let count = Int(grep.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            try require(count >= 1, "真实日志文件里按请求 ID grep 不到这次操作的日志：" + requestID)
            print("      · grep -c " + requestID + " " + LogStore.logFileURL.path + " => " + String(count))
        }
    }

    // MARK: - LaunchAgent 常驻

    /// 进程被杀后 launchd 自己把它拉起来（App 窗口关掉也照样常驻）。
    private static func launchAgentKeepsDaemonAliveAfterCrash(_ runner: CheckRunner) {
        runner.check("进程被杀后 LaunchAgent 自动拉起") {
            let workDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("museloop-keepalive-checks-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: workDir) }

            let marker = "museloop-keepalive-marker-" + UUID().uuidString.prefix(8)
            let label = "com.musey.museloop.checks.keepalive"
            let spec = DaemonSpec(
                id: .herdrCore,
                executablePath: "/bin/sh",
                arguments: ["-c", "while true; do sleep 5; done #" + marker],
                probe: .command(path: "/usr/bin/pgrep", arguments: ["-f", marker]),
                launchAgentLabel: label,
                startTimeout: 30
            )

            let manager = LaunchAgentManager(
                agentsDirectory: workDir.appendingPathComponent("LaunchAgents"),
                logsDirectory: workDir.appendingPathComponent("Logs")
            )
            let supervisor = DaemonSupervisor(specs: [spec], launchAgents: manager, logger: Logger(sink: CapturingLogSink()))
            defer { manager.unload(label: label) }

            let started = supervisor.ensureRunning()
            try require(started.first?.status == .healthy, "常驻进程没起来：" + (started.first?.detail ?? "没有状态"))
            guard let firstPID = manager.runningPID(label: label) else {
                throw CheckFailure("拿不到 LaunchAgent 进程 PID")
            }

            // 模拟崩溃：直接杀进程，launchd 应该自己再拉一个
            kill(firstPID)
            var secondPID: Int32?
            let deadline = Date().addingTimeInterval(60)
            while Date() < deadline {
                Thread.sleep(forTimeInterval: 1)
                let probe = supervisor.probe(spec)
                let pid = manager.runningPID(label: label)
                if probe.healthy, let pid, pid != firstPID {
                    secondPID = pid
                    break
                }
            }
            try require(secondPID != nil, "进程被杀后 launchd 没有把它拉起来（原 PID \(firstPID)）")
        }
    }

    // MARK: - App 真跑

    /// 用真跑的 App 二进制（--daemon-check）确认两个 daemon 都被认成健康。
    ///
    /// App 二进制自己找：先看环境变量 MUSELOOP_APP_BINARY，再问 SwiftPM 要构建产物目录
    /// （swift build --show-bin-path）。两处都找不到就显式 SKIP——跑不了真实依赖的用例
    /// 不算失败（铁律 A1）。
    private static func appSelfCheckReportsHealthyDaemons(_ runner: CheckRunner) {
        let name = "App 真跑 --daemon-check 报两个 daemon 健康"
        guard let located = locateAppBinary() else {
            runner.skip(
                name,
                "找不到 App 可执行文件：先在仓库根跑 swift build --package-path app "
                    + "--scratch-path .build --product MuseLoop（或设 MUSELOOP_APP_BINARY）"
            )
            return
        }
        runner.check(name) {
            print("      · 用 " + located.path + "（来源：" + located.source + "）")
            let result = try Shell.run(located.path, arguments: ["--daemon-check"], workingDirectory: URL(fileURLWithPath: "/tmp"))
            try require(result.exitCode == 0, "--daemon-check 退出码 \(result.exitCode)：" + result.stderr)
            let payload = try Shell.jsonObject(result.stdout)
            guard let daemons = payload["daemons"] as? [[String: Any]] else {
                throw CheckFailure("--daemon-check 的输出里没有 daemons")
            }
            try requireEqual(daemons.count, 2, "daemon 数量")
            for daemon in daemons {
                try requireEqual(daemon["health"] as? String ?? "", "healthy", "\(daemon["id"] ?? "?") 的健康状态")
                let requestID = daemon["requestId"] as? String ?? ""
                try require(
                    requestID.range(of: "^req_[0-9a-f]{16}$", options: .regularExpression) != nil,
                    "\(daemon["id"] ?? "?") 的请求 ID 不合规：" + requestID
                )
            }
        }
    }

    // MARK: - 小工具

    /// 找 App 可执行文件。找不到返回 nil，由调用方显式跳过。
    ///
    /// 顺序：环境变量 MUSELOOP_APP_BINARY → swift build --show-bin-path 下的 MuseLoop。
    private static func locateAppBinary() -> (path: String, source: String)? {
        if let path = ProcessInfo.processInfo.environment["MUSELOOP_APP_BINARY"], !path.isEmpty {
            if FileManager.default.isExecutableFile(atPath: path) {
                return (path, "环境变量 MUSELOOP_APP_BINARY")
            }
            // 环境变量指的地方没有产物：不算失败，继续找构建目录。
        }
        let root = RepositoryLayout.root
        let result = try? Shell.run(
            "/usr/bin/env",
            arguments: [
                "swift", "build",
                "--package-path", root.appendingPathComponent("app").path,
                "--scratch-path", root.appendingPathComponent(".build").path,
                "--show-bin-path"
            ],
            workingDirectory: root
        )
        guard let result, result.exitCode == 0 else { return nil }
        let lines = result.stdout
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let binPath = lines.last else { return nil }
        let binary = binPath + "/MuseLoop"
        guard FileManager.default.isExecutableFile(atPath: binary) else { return nil }
        return (binary, "swift build --show-bin-path")
    }

    /// 轮询直到健康。
    private static func waitUntilHealthy(supervisor: DaemonSupervisor, spec: DaemonSpec, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if supervisor.probe(spec).healthy { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// 轮询直到不健康。
    private static func waitUntilUnhealthy(supervisor: DaemonSupervisor, spec: DaemonSpec, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !supervisor.probe(spec).healthy { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    /// 杀进程（SIGKILL），模拟崩溃。
    private static func kill(_ pid: Int32) {
        guard pid > 0 else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/kill")
        process.arguments = ["-9", "\(pid)"]
        try? process.run()
        process.waitUntilExit()
    }
}
