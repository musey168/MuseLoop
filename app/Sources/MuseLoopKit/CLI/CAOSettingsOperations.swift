import Foundation

/// CAO 托管的一个环境变量（`cao env`）。
public struct CAOEnvironmentVariable: Sendable, Equatable, Identifiable {
    /// 变量名。
    public let key: String
    /// 变量值。
    public let value: String

    public var id: String { self.key }

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// CAO 统一配置里的一项（`cao config list`）。
public struct CAOConfigEntry: Sendable, Equatable, Identifiable {
    /// 点号路径，例如 `logging.level`。
    public let key: String
    /// 解析后的值（原文）。
    public let value: String

    public var id: String { self.key }

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// 系统页在读写 CAO 设置时可能出的错。
///
/// 校验失败与命令失败是两类错误：校验失败是「这个输入不该发出去」，
/// 命令失败是「发出去了但 CAO 拒绝了」，后者带退出码与 stderr 原文。
public enum CAOSettingsError: Error, CustomStringConvertible, Sendable {
    /// 环境变量名不合法。
    case invalidEnvironmentKey(String)
    /// 环境变量值不合法（不能带换行：CAO 的 .env 是一行一个变量）。
    case invalidEnvironmentValue(String)
    /// 配置键不合法。
    case invalidConfigKey(String)
    /// 配置键受保护，系统页不允许写。
    case protectedConfigKey(String)
    /// 决策点不合法。
    case invalidDecisionPoint(String)
    /// 决策状态不合法。
    case invalidDecisionState(String)
    /// `cao decisions status` 的输出认不出来。
    case decisionStatusUnreadable(String)

    public var description: String {
        switch self {
        case .invalidEnvironmentKey(let key):
            return "环境变量名不合法：" + key + "（只允许字母、数字与下划线，且不能以数字开头）"
        case .invalidEnvironmentValue(let reason):
            return "环境变量值不合法：" + reason
        case .invalidConfigKey(let key):
            return "配置键不合法：" + key + "（只允许点号分隔的字母、数字与下划线）"
        case .protectedConfigKey(let key):
            return "配置键受保护，系统页不写它：" + key
        case .invalidDecisionPoint(let point):
            return "决策点不合法：" + point
        case .invalidDecisionState(let state):
            return "决策状态不合法：" + state + "（只允许 off、shadow、on）"
        case .decisionStatusUnreadable(let reason):
            return "认不出本地决策状态：" + reason
        }
    }
}

/// 系统页读写 CAO 环境变量与统一配置的操作层。
///
/// 约定：
/// - 只有一条出口：真的起 `cao` 子进程。不做 mock，也不自己改 settings.json。
/// - 命令失败时抛 `CAOCLIError`（带退出码与 stderr 原文），解析不吞错。
/// - 写之前先校验输入，校验不过就不发命令。
/// - 关键配置受保护，不给系统页写它们的入口。
public struct CAOSettingsOperations: Sendable {
    /// 子进程运行器。
    public var runner: CAOCLIRunner

    public init(runner: CAOCLIRunner = CAOCLIRunner()) {
        self.runner = runner
    }

    // MARK: - 环境变量

    /// 列出 CAO 托管的环境变量。
    public func listEnvironmentVariables() throws -> [CAOEnvironmentVariable] {
        let result = try self.runner.runChecked(
            Self.command(id: "env.list", title: "环境变量", arguments: ["env", "list"])
        )
        return Self.parseEnvironmentList(result.stdout)
    }

    /// 读一个环境变量的值。
    public func environmentVariable(key: String) throws -> String {
        try Self.validateEnvironmentKey(key)
        let result = try self.runner.runChecked(
            Self.command(id: "env.get", title: "读取环境变量", arguments: ["env", "get", key])
        )
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 写一个环境变量。
    @discardableResult
    public func setEnvironmentVariable(key: String, value: String) throws -> CAOCLIResult {
        try Self.validateEnvironmentKey(key)
        try Self.validateEnvironmentValue(value)
        return try self.runner.runChecked(
            Self.command(
                id: "env.set",
                title: "写入环境变量",
                subtitle: "cao env set " + key,
                arguments: ["env", "set", key, value],
                isReadOnly: false
            )
        )
    }

    /// 删一个环境变量。
    @discardableResult
    public func unsetEnvironmentVariable(key: String) throws -> CAOCLIResult {
        try Self.validateEnvironmentKey(key)
        return try self.runner.runChecked(
            Self.command(
                id: "env.unset",
                title: "删除环境变量",
                subtitle: "cao env unset " + key,
                arguments: ["env", "unset", key],
                isReadOnly: false
            )
        )
    }

    // MARK: - 配置

    /// 列出所有已知配置键与解析后的值。
    public func listConfiguration() throws -> [CAOConfigEntry] {
        let result = try self.runner.runChecked(
            Self.command(id: "config.list", title: "配置项", arguments: ["config", "list"])
        )
        return Self.parseConfigurationList(result.stdout)
    }

    /// 读一个配置键的值。
    ///
    /// `cao config get` 输出的是 JSON 字面量（例如 `"INFO"`）。
    /// 字符串去掉外层引号后返回，界面与写回都用这个干净的值；
    /// 不是 JSON 字符串时按原文返回。
    public func configurationValue(key: String) throws -> String {
        try Self.validateConfigKey(key)
        let result = try self.runner.runChecked(
            Self.command(id: "config.get", title: "读取配置项", arguments: ["config", "get", key])
        )
        return Self.decodeConfigurationValue(result.stdout)
    }

    /// 写一个配置键。
    @discardableResult
    public func setConfiguration(key: String, value: String) throws -> CAOCLIResult {
        try Self.validateConfigKey(key)
        if Self.isProtectedConfigKey(key) {
            throw CAOSettingsError.protectedConfigKey(key)
        }
        return try self.runner.runChecked(
            Self.command(
                id: "config.set",
                title: "写入配置项",
                subtitle: "cao config set " + key,
                arguments: ["config", "set", key, value],
                isReadOnly: false
            )
        )
    }

    // MARK: - 校验

    /// 环境变量名只允许字母、数字与下划线，且不能以数字开头。
    public static func validateEnvironmentKey(_ key: String) throws {
        guard self.isValidEnvironmentKey(key) else {
            throw CAOSettingsError.invalidEnvironmentKey(key)
        }
    }

    /// 这个名字是不是合法的环境变量名（只允许字母、数字与下划线，且不能以数字开头）。
    ///
    /// 校验与解析共用这一条口径：能写进去的名字，才能被读回来。
    public static func isValidEnvironmentKey(_ key: String) -> Bool {
        let pattern = "^[A-Za-z_][A-Za-z0-9_]*$"
        return key.range(of: pattern, options: .regularExpression) != nil
    }

    /// 环境变量值不能带换行：CAO 的 .env 是一行一个变量，带换行会写坏文件。
    public static func validateEnvironmentValue(_ value: String) throws {
        if value.contains("\n") || value.contains("\r") {
            throw CAOSettingsError.invalidEnvironmentValue("值里有换行")
        }
    }

    /// 配置键是点号分隔的路径。
    public static func validateConfigKey(_ key: String) throws {
        let pattern = "^[A-Za-z0-9_]+(\\.[A-Za-z0-9_]+)*$"
        guard key.range(of: pattern, options: .regularExpression) != nil else {
            throw CAOSettingsError.invalidConfigKey(key)
        }
    }

    /// 受保护的关键配置：终端后端、agents 目录、memory 设置、skills 目录。
    /// 系统页不给它们写入口，避免手滑改坏本机的编排环境。
    public static let protectedConfigKeys: [String] = [
        "terminal.backend",
        "terminal.herdr_session",
        "terminal.herdr_app_session",
        "agents.dirs",
        "agents.disabled_dirs",
        "agents.extra_dirs",
        "agents.roles",
        "skills.extra_dirs"
    ]

    /// 受保护的前缀。
    public static let protectedConfigKeyPrefixes: [String] = [
        "agents.dirs.",
        "agents.roles.",
        "memory."
    ]

    /// 这个配置键受不受保护。
    public static func isProtectedConfigKey(_ key: String) -> Bool {
        if self.protectedConfigKeys.contains(key) { return true }
        return self.protectedConfigKeyPrefixes.contains { key.hasPrefix($0) }
    }

    // MARK: - 解析

    /// 解析 `cao env list` 的输出：一行一个 `KEY=VALUE`。
    ///
    /// 票 #51 第 3 条：以前只要行里有 `=` 就算一条，
    /// 于是「warning: x=1」这种提示行会凭空多出一条假的环境变量。
    /// 现在只认真正的 `KEY=VALUE`：
    /// - 键必须符合环境变量名的形状（字母、数字、下划线，且不能以数字开头）；
    /// - 提示行与诊断行（warning/error/note 之类）直接排除；
    /// - 认不出来就跳过该行，不编条目。
    public static func parseEnvironmentList(_ stdout: String) -> [CAOEnvironmentVariable] {
        var items: [CAOEnvironmentVariable] = []
        for line in stdout.split(separator: "\n", omittingEmptySubsequences: true) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { continue }
            // 「No env vars set in ...」「warning: x=1」这类提示不是条目。
            if Self.isDiagnosticLine(text) { continue }
            guard let separator = text.firstIndex(of: "=") else { continue }
            // 键不修剪：真实输出就是 `KEY=VALUE`（CAO 的 `cao env list` 逐行这么写）。
            // 键两边带空格说明这一行不是真的 `KEY=VALUE`，不认。
            let key = String(text[text.startIndex..<separator])
            var value = String(text[text.index(after: separator)...])
            // Windows 风格换行留下的回车不是值的一部分。
            if value.hasSuffix("\r") { value.removeLast() }
            guard Self.isValidEnvironmentKey(key) else { continue }
            items.append(CAOEnvironmentVariable(key: key, value: value))
        }
        return items
    }

    /// 提示行与诊断行：不是环境变量条目。
    private static let diagnosticPrefixes: [String] = [
        "warning:", "warn:", "error:", "err:", "note:", "info:", "debug:", "trace:", "fatal:", "hint:"
    ]

    /// 这一行是不是提示/诊断输出（而不是 `KEY=VALUE`）。
    public static func isDiagnosticLine(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return true }
        let lowercased = text.lowercased()
        if self.diagnosticPrefixes.contains(where: { lowercased.hasPrefix($0) }) { return true }
        // 注释与带前缀的日志行（[2026-01-01 ...]、# 注释）。
        if text.hasPrefix("#") || text.hasPrefix("[") { return true }
        return false
    }

    /// 解析 `cao config list` 的输出：一行一个 `key = value`。
    public static func parseConfigurationList(_ stdout: String) -> [CAOConfigEntry] {
        var items: [CAOConfigEntry] = []
        for line in stdout.split(separator: "\n", omittingEmptySubsequences: true) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { continue }
            guard let separator = text.range(of: " = ") else { continue }
            let key = String(text[text.startIndex..<separator.lowerBound])
            let raw = String(text[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            // 列表里的值是 JSON 字面量（字符串带引号），界面与写回都用去引号后的值。
            items.append(CAOConfigEntry(key: key, value: Self.decodeConfigurationValue(raw)))
        }
        return items
    }

    /// 解析 `cao config get` 的输出：JSON 字符串去掉外层引号，其余按原文。
    public static func decodeConfigurationValue(_ stdout: String) -> String {
        let text = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        // fragmentsAllowed: cao config get 的输出是顶层 JSON 字符串，不是数组或对象。
        if let data = text.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
           let string = object as? String {
            return string
        }
        return text
    }

    // MARK: - 命令描述

    /// 造一条命令描述。写命令的 `isReadOnly` 是 false。
    private static func command(
        id: String,
        title: String,
        subtitle: String? = nil,
        arguments: [String],
        isReadOnly: Bool = true
    ) -> CAOCLICommand {
        CAOCLICommand(
            id: id,
            title: title,
            subtitle: subtitle ?? (["cao"] + arguments).joined(separator: " "),
            arguments: arguments,
            isReadOnly: isReadOnly
        )
    }
}
