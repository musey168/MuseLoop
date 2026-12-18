import Foundation

/// MuseLoop 默认要管的两个 daemon。
public enum MuseLoopDaemons {
    /// CAO 编排服务的默认端口。
    public static let caoServerPort = 9889

    /// App 自带的可执行文件目录（打包脚本会把 cao-server 与 hc 放进去）。
    public static func bundledBinDirectory(bundle: Bundle = .main) -> URL? {
        bundle.resourceURL?.appendingPathComponent("bin")
    }

    /// CAO 编排服务端口。可以用 MUSELOOP_CAO_PORT 覆盖（验收与排障用，
    /// 避免动到生产端口上的实例）。
    public static func configuredPort(fallback: Int = caoServerPort) -> Int {
        guard let raw = ProcessInfo.processInfo.environment["MUSELOOP_CAO_PORT"],
              let port = Int(raw), port > 0 else {
            return fallback
        }
        return port
    }

    /// 从当前进程继承给 daemon 的环境变量。目前只有 CAO_HOME_DIR：
    /// 它决定 CAO 的数据目录，测试实例用独立的目录，不碰生产数据。
    static func inheritedEnvironment() -> [String: String] {
        var environment: [String: String] = [:]
        if let home = ProcessInfo.processInfo.environment["CAO_HOME_DIR"], !home.isEmpty {
            environment["CAO_HOME_DIR"] = home
        }
        return environment
    }

    /// 默认的两个 daemon 描述。
    ///
    /// - Parameters:
    ///   - bundledDirectory: App 自带二进制目录，找不到就回落到 PATH 与常见安装位置。
    ///   - caoServerPort: CAO 编排服务端口。
    ///   - caoServerPath / herdrCorePath: 显式指定可执行文件路径（测试与排障用）。
    public static func defaultSpecs(
        bundledDirectory: URL? = bundledBinDirectory(),
        caoServerPort: Int = configuredPort(),
        caoServerPath: String? = nil,
        herdrCorePath: String? = nil,
        launchAgentLabelPrefix: String = "com.musey.museloop"
    ) -> [DaemonSpec] {
        // cao-server：App 自带的优先（别人机器上可能根本没装），本机安装兜底。
        let caoPath = caoServerPath
            ?? ProcessInfo.processInfo.environment["MUSELOOP_CAO_SERVER_PATH"]
            ?? DaemonBinaryLocator.locate("cao-server", bundledDirectory: bundledDirectory)
            ?? DaemonBinaryLocator.locate("cao-server")
            ?? ""
        // hc 反过来用安装位置的：herdr-core 启动时要用到它旁边的 App 包资源，
        // 光把可执行文件拷进 App 里起不来，所以装好的那一份优先，自带那份只作兜底。
        let hcPath = herdrCorePath
            ?? ProcessInfo.processInfo.environment["MUSELOOP_HC_PATH"]
            ?? DaemonBinaryLocator.locate("hc", bundledDirectory: bundledDirectory)
            ?? DaemonBinaryLocator.locate("hc")
            ?? DaemonBinaryLocator.locate("herdr-core", bundledDirectory: bundledDirectory)
            ?? DaemonBinaryLocator.locate("herdr-core")
            ?? ""

        var specs: [DaemonSpec] = []
        specs.append(
            DaemonSpec(
                id: .caoServer,
                executablePath: caoPath,
                arguments: ["--port", "\(caoServerPort)"],
                environment: inheritedEnvironment(),
                probe: .httpHealth(baseURL: URL(string: "http://127.0.0.1:\(caoServerPort)")!),
                launchAgentLabel: "\(launchAgentLabelPrefix).cao-server",
                startTimeout: 45
            )
        )
        specs.append(
            DaemonSpec(
                id: .herdrCore,
                executablePath: hcPath,
                arguments: ["server", "start"],
                probe: .command(path: hcPath, arguments: ["server", "status", "--json"]),
                launchAgentLabel: "\(launchAgentLabelPrefix).herdr-core",
                startTimeout: 30
            )
        )
        return specs
    }
}

/// 把 daemon 状态翻译成界面上的提示文案。
public enum DaemonAlert {
    /// 有 daemon 不健康时给一句提示；全健康返回 nil。
    public static func message(for states: [DaemonState]) -> String? {
        let broken = states.filter { $0.status != .healthy }
        guard !broken.isEmpty else { return nil }
        let names = broken.map(\.displayName).joined(separator: "、")
        return "\(names) 已停止，正在尝试重新拉起"
    }
}
