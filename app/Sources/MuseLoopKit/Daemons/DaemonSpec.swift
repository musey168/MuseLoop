import Foundation

/// App 管理的两个常驻后台进程。只有这两个，其余进程不归 App 管。
public enum DaemonID: String, CaseIterable, Sendable {
    /// CAO 编排服务。
    case caoServer = "cao-server"
    /// herdr-core 终端保活服务（命令行入口是 `hc`）。
    case herdrCore = "herdr-core"

    /// 界面上显示的名字。
    public var displayName: String {
        switch self {
        case .caoServer: return "cao-server"
        case .herdrCore: return "herdr-core"
        }
    }
}

/// 探活结果。
public enum DaemonHealth: String, Sendable {
    /// 活着并且响应正常。
    case healthy
    /// 没活着，或者活着但不响应。
    case unhealthy
    /// 还没探过。
    case unknown
}

/// 一次探活/拉起请求的观测结果。
public struct DaemonState: Equatable, Sendable {
    public let id: DaemonID
    public let displayName: String
    public let health: DaemonHealth
    /// 人话描述：为什么不健康、健康时看了什么。
    public let detail: String
    /// 这次观测对应的请求 ID，日志里用同一个 ID 串起来。
    public let requestID: String
    /// 是否由 LaunchAgent 托管（由本 App 拉起过）。
    public let managedByLaunchAgent: Bool
    public let checkedAt: Date

    public init(
        id: DaemonID,
        displayName: String,
        health: DaemonHealth,
        detail: String,
        requestID: String,
        managedByLaunchAgent: Bool,
        checkedAt: Date
    ) {
        self.id = id
        self.displayName = displayName
        self.health = health
        self.detail = detail
        self.requestID = requestID
        self.managedByLaunchAgent = managedByLaunchAgent
        self.checkedAt = checkedAt
    }
}

/// 探活方式。
public enum DaemonProbe: Sendable {
    /// HTTP GET 一个地址，2xx 且响应里含 `"status":"ok"` 才算健康。
    case httpHealth(url: URL)
    /// 跑一条命令，退出码 0 才算健康。
    case command(path: String, arguments: [String])
}

/// 一个 daemon 的启动描述：跑什么、怎么算活着、由谁托管。
public struct DaemonSpec: Sendable {
    public let id: DaemonID
    /// 实际可执行文件的绝对路径。
    public let executablePath: String
    public let arguments: [String]
    public let environment: [String: String]
    public let probe: DaemonProbe
    /// LaunchAgent 的 label，用作常驻托管的标识。
    public let launchAgentLabel: String
    /// 拉起后等待健康的超时时间。
    public let startTimeout: TimeInterval
    /// 进程工作目录。
    public let workingDirectory: String?

    public init(
        id: DaemonID,
        executablePath: String,
        arguments: [String] = [],
        environment: [String: String] = [:],
        probe: DaemonProbe,
        launchAgentLabel: String,
        startTimeout: TimeInterval = 30,
        workingDirectory: String? = nil
    ) {
        self.id = id
        self.executablePath = executablePath
        self.arguments = arguments
        self.environment = environment
        self.probe = probe
        self.launchAgentLabel = launchAgentLabel
        self.startTimeout = startTimeout
        self.workingDirectory = workingDirectory
    }
}

/// 找可执行文件：先看 App 自带的，再看 PATH，最后看常见的安装位置。
public enum DaemonBinaryLocator {
    /// 在给定目录里找名字匹配的可执行文件。
    public static func locate(
        _ name: String,
        searchPaths: [String] = defaultSearchPaths(),
        bundledDirectory: URL? = nil
    ) -> String? {
        var candidates: [String] = []
        if let bundledDirectory {
            candidates.append(bundledDirectory.appendingPathComponent(name).path)
        }
        candidates.append(contentsOf: searchPaths.map { $0 + "/" + name })
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    /// 默认查找路径：PATH + 常见的用户级安装目录。
    public static func defaultSearchPaths() -> [String] {
        var paths = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        paths.append(home + "/.local/bin")
        paths.append("/opt/homebrew/bin")
        paths.append("/usr/local/bin")
        return paths
    }
}
