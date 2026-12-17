import Foundation
import MuseLoopKit

/// 票 #36 的检查：插件列表、校验、删除，以及失败时给出原因。
///
/// 一律跑真实的 cao-server：真起一个隔离的 cao-server（独立的 CAO_HOME_DIR
/// 与独立端口），真装一个测试插件、真校验、真删掉。
/// 夹具名字带进程号，用完就删，不给别人的 CAO 留垃圾，也不动别人已装的插件。
/// 用户正在跑的那个 cao-server 不碰：不重启、不改它的配置。
enum PluginChecks {
    /// 夹具插件名（带进程号，避免撞别人的插件）。
    static func fixtureName() -> String {
        "museloop-t36-fixture-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    static func run(_ runner: CheckRunner) {
        guard let binary = locateServerBinary() else {
            let reason = "本机找不到 cao-server 可执行文件"
            runner.skip("列表显示已装插件", reason)
            runner.skip("校验可用", reason)
            runner.skip("删除可用", reason)
            runner.skip("失败时给出原因", reason)
            runner.skip("插件开关关着时给出原因", reason)
            return
        }

        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-t36-plugins-" + String(ProcessInfo.processInfo.processIdentifier))
        let fixture = workspace.appendingPathComponent("fixture-plugin")
        var enabledServer: IsolatedServer?
        var disabledServer: IsolatedServer?

        defer {
            // 收尾：两个隔离服务都停掉，临时目录删掉。
            enabledServer?.stop()
            disabledServer?.stop()
            try? FileManager.default.removeItem(at: workspace)
        }

        do {
            try createFixture(at: fixture)
        } catch {
            let reason = "建夹具失败：" + describe(error)
            runner.skip("列表显示已装插件", reason)
            runner.skip("校验可用", reason)
            runner.skip("删除可用", reason)
            runner.skip("失败时给出原因", reason)
            runner.skip("插件开关关着时给出原因", reason)
            return
        }

        // 开着插件开关的隔离 cao-server：主流程用它。
        do {
            enabledServer = try IsolatedServer(
                binary: binary,
                workspace: workspace.appendingPathComponent("home-enabled"),
                pluginsEnabled: true
            )
        } catch {
            let reason = "起隔离 cao-server 失败：" + describe(error)
            runner.skip("列表显示已装插件", reason)
            runner.skip("校验可用", reason)
            runner.skip("删除可用", reason)
            runner.skip("失败时给出原因", reason)
            runner.skip("插件开关关着时给出原因", reason)
            return
        }

        let server = enabledServer!
        let client = CAOClient(baseURL: server.baseURL, timeout: 60)
        let pluginClient = CAOPluginClient(client: client)
        var installed = false

        defer {
            // 夹具插件真删掉（装的路径只有隔离 CAO_HOME_DIR）。
            if installed {
                _ = try? pluginClient.uninstall(name: fixtureName())
            }
        }

        // 验收标准 1：列表显示已装插件。
        runner.check("列表显示已装插件") {
            try installFixture(client: client, source: fixture.path)
            installed = true
            let listing = try pluginClient.fetchPlugins()
            try require(
                listing.plugins.contains { $0.name == fixtureName() },
                "列表里没有刚装的测试插件"
            )
            let row = listing.plugins.first { $0.name == fixtureName() }
            try require(row != nil, "列表里找不到测试插件那一行")
            try requireEqual(row?.version ?? "", "0.0.1", "测试插件的版本号")
            try require(
                row?.projectedSkillNames.contains("demo-skill") ?? false,
                "测试插件的技能没在列表里出现"
            )
            try require(
                !listing.untrustedContentWarning.isEmpty,
                "响应里没有 CAO 给的不可信内容警告"
            )
            print("      · 读到 " + String(listing.plugins.count) + " 个插件，含测试插件 " + fixtureName())
        }

        // 验收标准 2：校验可用。
        runner.check("校验可用") {
            let report = try pluginClient.validate(source: fixture.path)
            try require(report.loadable, "测试插件校验结果不是可加载：" + report.summaryText)
            try requireEqual(report.name ?? "", fixtureName(), "校验报告里的插件名")
            try require(
                report.skillNames.contains("demo-skill"),
                "校验报告里没有 demo-skill"
            )
            print("      · 校验结论：" + report.summaryText + "，技能 " + report.skillNames.joined(separator: ", "))
        }

        // 验收标准 3：删除可用。
        runner.check("删除可用") {
            let outcome = try pluginClient.uninstall(name: fixtureName())
            installed = false
            try require(outcome.removed, "删除结果里 removed 不是 true")
            let listing = try pluginClient.fetchPlugins()
            try require(
                !listing.plugins.contains { $0.name == fixtureName() },
                "测试插件删掉后还在列表里"
            )
            print("      · 测试插件已删除，列表里没有它了")
        }

        // 验收标准 4：失败时给出原因。
        runner.check("失败时给出原因") {
            let missing = fixtureName() + "-not-exist"
            do {
                _ = try pluginClient.uninstall(name: missing)
                throw CheckFailure("删一个不存在的插件却成功了")
            } catch let error as CAOError {
                try requireEqual(error.statusCode ?? 0, 404, "删不存在的插件的状态码")
                try require(!error.detail.isEmpty, "错误没有给出原因")
                try require(
                    error.detail.contains(missing),
                    "错误原因里没有插件名：" + error.detail
                )
                // 界面状态必须是明确的失败态。
                let message = describe(error)
                let state = CAOPluginListState.resolve(
                    listing: nil,
                    errorMessage: message,
                    isLoading: false
                )
                try requireEqual(state, .failed(message), "失败时的界面状态")
                print("      · 失败原因：" + error.detail)
            }
        }

        // 验收标准 4 的另一半：插件开关关着时，列表也要给出原因。
        runner.check("插件开关关着时给出原因") {
            do {
                disabledServer = try IsolatedServer(
                    binary: binary,
                    workspace: workspace.appendingPathComponent("home-disabled"),
                    pluginsEnabled: false
                )
            } catch {
                throw CheckFailure("起关掉插件开关的隔离 cao-server 失败：" + describe(error))
            }
            let closedClient = CAOClient(baseURL: disabledServer!.baseURL, timeout: 30)
            do {
                _ = try CAOPluginClient(client: closedClient).fetchPlugins()
                throw CheckFailure("插件开关关着却读到了列表")
            } catch let error as CAOError {
                try requireEqual(error.statusCode ?? 0, 404, "插件开关关着时的状态码")
                try require(!error.detail.isEmpty, "插件开关关着时没有给出原因")
                try require(
                    error.detail.contains("plugin"),
                    "失败原因里没有提插件：" + error.detail
                )
                print("      · 失败原因：" + error.detail)
            }
        }
    }

    // MARK: - 夹具

    /// 建一个最小可加载的插件包：一个 plugin.json 加一个技能。
    private static func createFixture(at directory: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let skillDirectory = directory.appendingPathComponent("skills/demo-skill")
        try fileManager.createDirectory(at: skillDirectory, withIntermediateDirectories: true)

        let manifest: [String: Any] = [
            "$schema": "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json",
            "name": fixtureName(),
            "version": "0.0.1",
            "description": "MuseLoop 票 36 的测试插件夹具"
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
        try manifestData.write(to: directory.appendingPathComponent("plugin.json"))

        let skill = """
        ---
        name: demo-skill
        description: MuseLoop 票 36 的测试技能
        ---

        # demo-skill

        票 #36 的检查夹具。
        """
        try skill.write(
            to: skillDirectory.appendingPathComponent("SKILL.md"),
            atomically: true,
            encoding: .utf8
        )
    }

    /// 把夹具装到隔离 cao-server 上（列表与删除都要有一个已装插件在场）。
    ///
    /// 走 CAO 自己的 POST /plugins：这是本票 App 界面之外的接口，
    /// 用来准备夹具，不是被检查的功能。
    private static func installFixture(client: CAOClient, source: String) throws {
        let result = try client.post("/plugins", json: ["source": source])
        guard let object = result.jsonObject else {
            throw CheckFailure("装测试插件的响应不是 JSON 对象：" + String(result.text.prefix(200)))
        }
        guard object["installed"] as? Bool == true else {
            throw CheckFailure("装测试插件没有成功：" + String(result.text.prefix(300)))
        }
    }

    // MARK: - 找可执行文件

    /// 找 cao-server：先看几个常见位置，再看 PATH。
    static func locateServerBinary() -> URL? {
        var candidates: [String] = [
            "/Users/csb/.local/bin/cao-server",
            "/usr/local/bin/cao-server",
            "/opt/homebrew/bin/cao-server"
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates += path.split(separator: ":").map { $0 + "/cao-server" }
        }
        for candidate in candidates {
            let url = URL(fileURLWithPath: candidate)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

/// 一个隔离的 cao-server：独立 CAO_HOME_DIR、独立端口、可选地开着插件开关。
///
/// 用户的 cao-server 不会被碰：不重启、不改配置、不改它的 CAO_HOME_DIR。
final class IsolatedServer {
    /// 服务的地址。
    let baseURL: URL
    private let process: Process

    init(binary: URL, workspace: URL, pluginsEnabled: Bool) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: workspace, withIntermediateDirectories: true)
        let port = try Self.freePort()
        baseURL = URL(string: "http://127.0.0.1:" + String(port))!

        let process = Process()
        process.executableURL = binary
        var environment = ProcessInfo.processInfo.environment
        environment["CAO_HOME_DIR"] = workspace.path
        environment["CAO_API_PORT"] = String(port)
        environment["CAO_API_HOST"] = "127.0.0.1"
        if pluginsEnabled {
            environment["CAO_AGENT_PLUGINS_ENABLED"] = "1"
        } else {
            environment.removeValue(forKey: "CAO_AGENT_PLUGINS_ENABLED")
        }
        process.environment = environment
        // 日志落盘：管道写满会把服务卡死。
        let logURL = workspace.appendingPathComponent("server.log")
        fileManager.createFile(atPath: logURL.path, contents: Data())
        if let handle = try? FileHandle(forWritingTo: logURL) {
            process.standardOutput = handle
            process.standardError = handle
        }
        try process.run()
        self.process = process

        guard try Self.waitForHealth(baseURL: baseURL, timeout: 60) else {
            process.terminate()
            throw CheckFailure("隔离 cao-server 60 秒内没健康：" + logURL.path)
        }
    }

    /// 停掉服务。
    func stop() {
        if process.isRunning {
            process.terminate()
            // 给它一点时间自己退；不退就强杀。
            let deadline = Date().addingTimeInterval(5)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    /// 找一个当前没人占的端口。
    static func freePort() throws -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            throw CheckFailure("拿不到临时端口")
        }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            throw CheckFailure("临时端口绑定失败")
        }
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(descriptor, $0, &length)
            }
        }
        guard named == 0 else {
            throw CheckFailure("读不到临时端口")
        }
        return Int(UInt16(bigEndian: actual.sin_port))
    }

    /// 轮询 /health，等服务真的起来。
    static func waitForHealth(baseURL: URL, timeout: TimeInterval) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let response = try? CAOTransport.send(
                URLRequest(url: baseURL.appendingPathComponent("health")),
                timeout: 3,
                usage: "隔离 cao-server 的 /health",
                nextStep: "确认 cao-server 起得来"
            ), response.isSuccess {
                return true
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }
}
