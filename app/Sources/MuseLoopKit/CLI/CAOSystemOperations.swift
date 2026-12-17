import Foundation

/// CAO 编排信息（`cao info` 解析出来的）。
public struct CAOInfo: Sendable, Equatable {
    /// 数据库文件路径。
    public let databasePath: String?
    /// 当前 CAO session 名。
    public let sessionID: String?
    /// 活跃 terminal 数。
    public let activeTerminals: Int?
    /// CAO 版本号（`cao --version`）。
    public let version: String?
    /// `cao info` 的原始输出，一字不改。
    public let raw: String

    public init(
        databasePath: String? = nil,
        sessionID: String? = nil,
        activeTerminals: Int? = nil,
        version: String? = nil,
        raw: String
    ) {
        self.databasePath = databasePath
        self.sessionID = sessionID
        self.activeTerminals = activeTerminals
        self.version = version
        self.raw = raw
    }
}

/// 关停的范围。
public enum CAOShutdownScope: Sendable, Equatable {
    /// 全部 CAO session（`cao shutdown --all`）。
    case all
    /// 指定的 CAO session（`cao shutdown --session <name>`）。
    case session(String)
}

/// 系统页里「信息、关停、初始化、更新」四件事的操作层。
///
/// 约定：
/// - 这些能力在 cao-server 里没有 HTTP 路由，只能起 `cao` 子进程。
/// - 关停、初始化、更新是危险操作：没有确认就不发命令，抛
///   `CAOOperationError.confirmationRequired`，由界面先弹确认。
/// - 命令跑了但失败时抛 `CAOCLIError`，退出码与 stderr 原文都在里面。
public struct CAOSystemOperations: Sendable {
    /// 子进程运行器。
    public var runner: CAOCLIRunner

    public init(runner: CAOCLIRunner = CAOCLIRunner()) {
        self.runner = runner
    }

    // MARK: - 信息

    /// 读当前编排信息（只读）。
    public func info() throws -> CAOInfo {
        let result = try self.runner.runChecked(
            CAOCLICommand(
                id: "info",
                title: "当前编排信息",
                subtitle: "cao info",
                arguments: ["info"]
            )
        )
        let version = try? self.version()
        return Self.parseInfo(result.stdout, version: version)
    }

    /// 读 CAO 版本（只读）。
    public func version() throws -> String? {
        let result = try self.runner.runChecked(
            CAOCLICommand(
                id: "version",
                title: "CAO 版本",
                subtitle: "cao --version",
                arguments: ["--version"]
            )
        )
        let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // 输出形如 "cao, version 2.5.5"，只留版本号。
        if let separator = text.range(of: "version ") {
            return String(text[separator.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    // MARK: - 关停

    /// 关停计划。危险操作，界面上要先给用户看这段警告。
    public func shutdownPlan(scope: CAOShutdownScope) -> CAOOperationPlan {
        let command: CAOCLICommand
        let warning: String
        switch scope {
        case .all:
            command = CAOCLICommand(
                id: "shutdown.all",
                title: "关停全部 CAO session",
                subtitle: "cao shutdown --all",
                arguments: ["shutdown", "--all"],
                isReadOnly: false
            )
            warning = "关停全部 CAO session：本机所有 terminal 里的 agent 进程会被终止，没交回的回执会丢。"
        case .session(let name):
            command = CAOCLICommand(
                id: "shutdown.session",
                title: "关停 CAO session",
                subtitle: "cao shutdown --session " + name,
                arguments: ["shutdown", "--session", name],
                isReadOnly: false
            )
            warning = "关停 CAO session「" + name + "」：该 session 的 terminal 与 agent 进程会被终止。"
        }
        return CAOOperationPlan(command: command, risk: .destructive, warning: warning)
    }

    /// 关停 CAO session。危险操作：`confirmed` 为假时根本不发命令。
    @discardableResult
    public func shutdown(scope: CAOShutdownScope, confirmed: Bool) throws -> CAOCLIResult {
        let plan = self.shutdownPlan(scope: scope)
        try Self.requireConfirmation(plan, confirmed: confirmed)
        return try self.runner.runChecked(plan.command)
    }

    // MARK: - 初始化

    /// 初始化计划。
    public func initializePlan() -> CAOOperationPlan {
        CAOOperationPlan(
            command: CAOCLICommand(
                id: "init",
                title: "初始化 CAO 数据库",
                subtitle: "cao init",
                arguments: ["init"],
                isReadOnly: false
            ),
            risk: .destructive,
            warning: "初始化会重建 CAO 数据库结构并写入内置 skills，正在跑的编排会受影响。"
        )
    }

    /// 初始化 CAO 数据库。危险操作：`confirmed` 为假时根本不发命令。
    @discardableResult
    public func initializeDatabase(confirmed: Bool) throws -> CAOCLIResult {
        let plan = self.initializePlan()
        try Self.requireConfirmation(plan, confirmed: confirmed)
        return try self.runner.runChecked(plan.command)
    }

    // MARK: - 更新

    /// 更新计划。
    public func updatePlan() -> CAOOperationPlan {
        CAOOperationPlan(
            command: CAOCLICommand(
                id: "update",
                title: "更新 CAO",
                subtitle: "cao update",
                arguments: ["update"],
                isReadOnly: false
            ),
            risk: .destructive,
            warning: "更新会改动本机的 CAO 安装（uv tool），正在跑的编排可能被打断。"
        )
    }

    /// 更新 CAO。危险操作：`confirmed` 为假时根本不发命令。
    @discardableResult
    public func update(confirmed: Bool) throws -> CAOCLIResult {
        let plan = self.updatePlan()
        try Self.requireConfirmation(plan, confirmed: confirmed)
        return try self.runner.runChecked(plan.command)
    }

    // MARK: - 内部实现

    /// 危险操作没有确认就不发命令。
    public static func requireConfirmation(_ plan: CAOOperationPlan, confirmed: Bool) throws {
        guard plan.requiresConfirmation else { return }
        guard confirmed else {
            throw CAOOperationError.confirmationRequired(
                "「" + plan.displayCommand + "」是危险操作，需要先确认："
                    + (plan.warning ?? "会改变本机状态")
            )
        }
    }

    /// 解析 `cao info` 的输出。
    ///
    /// 输出是一行一个「键: 值」，认不出的键不编条目：原样留在 raw 里。
    public static func parseInfo(_ stdout: String, version: String?) -> CAOInfo {
        var databasePath: String?
        var sessionID: String?
        var activeTerminals: Int?
        for entry in CAOCLIOutputParser.parse(stdout).entries {
            switch entry.key.lowercased() {
            case "database path":
                databasePath = entry.value
            case "session id":
                sessionID = entry.value
            case "active terminals":
                activeTerminals = Int(entry.value)
            default:
                continue
            }
        }
        return CAOInfo(
            databasePath: databasePath,
            sessionID: sessionID,
            activeTerminals: activeTerminals,
            version: version,
            raw: stdout
        )
    }
}
