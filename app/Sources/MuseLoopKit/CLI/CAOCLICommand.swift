import Foundation

/// 一条 `cao` 命令行命令的描述。
///
/// 系统页（App 里承载 CAO 命令行独有能力的那一页）靠它来列出可跑的命令：
/// 命令本身在服务端没有对应 HTTP 路由，只能起 `cao` 子进程跑，
/// 所以命令的入参必须是白名单式的固定组合，不接受界面上随手拼的字符串。
public struct CAOCLICommand: Identifiable, Equatable, Sendable {
    /// 稳定标识，界面用它选中命令。
    public let id: String
    /// 界面上的标题（中文）。
    public let title: String
    /// 一句说明：这个命令能干什么。
    public let subtitle: String
    /// 传给 `cao` 的参数（不含可执行文件名本身）。
    public let arguments: [String]
    /// 是不是只读命令。只读命令不改变本机状态，系统页默认只跑这一类。
    public let isReadOnly: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        arguments: [String],
        isReadOnly: Bool = true
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.arguments = arguments
        self.isReadOnly = isReadOnly
    }

    /// 给人看的完整命令，例如 `cao env list`。
    public var displayCommand: String {
        (["cao"] + self.arguments).joined(separator: " ")
    }
}

/// 系统页的命令清单。
///
/// 全部是只读命令：`cao info`、`cao env list`、`cao config path`、
/// `cao config list`、`cao decisions status`。
/// 这些能力在 cao-server 里没有 HTTP 路由，只能跑子进程。
public enum CAOCLICommandCatalog {
    /// 系统页默认列出的命令。
    public static let systemPageCommands: [CAOCLICommand] = [
        CAOCLICommand(
            id: "info",
            title: "当前编排信息",
            subtitle: "cao info：数据库路径、当前 CAO session 与活跃 terminal 数",
            arguments: ["info"]
        ),
        CAOCLICommand(
            id: "env.list",
            title: "环境变量",
            subtitle: "cao env list：CAO 托管的环境变量",
            arguments: ["env", "list"]
        ),
        CAOCLICommand(
            id: "config.path",
            title: "配置文件路径",
            subtitle: "cao config path：统一配置文件 settings.json 的绝对路径",
            arguments: ["config", "path"]
        ),
        CAOCLICommand(
            id: "config.list",
            title: "配置项",
            subtitle: "cao config list：所有已知配置键与解析后的值",
            arguments: ["config", "list"]
        ),
        CAOCLICommand(
            id: "decisions.status",
            title: "本地决策状态",
            subtitle: "cao decisions status：各决策点的本地生效状态",
            arguments: ["decisions", "status"]
        )
    ]
}
