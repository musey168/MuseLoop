import Foundation

/// agent 目录设置：CAO 扫描 agent profile（`.md` 文件）的那些目录。
///
/// 对应 CAO 的 `GET/POST /settings/agent-dirs`：
/// - `providerDirs`：每个 provider 的目录（kiro_cli / claude_code / codex / cao_installed）。
/// - `extraDirs`：用户自己加的额外目录。
/// - `disabledDirs`：暂时停用（扫描时跳过）但没有删掉的目录。
public struct CAOAgentDirsSettings: Equatable, Sendable {
    /// provider 名 → 目录绝对路径。
    public let providerDirs: [String: String]
    /// 额外目录。
    public let extraDirs: [String]
    /// 停用的目录。
    public let disabledDirs: [String]

    public init(providerDirs: [String: String], extraDirs: [String], disabledDirs: [String]) {
        self.providerDirs = providerDirs
        self.extraDirs = extraDirs
        self.disabledDirs = disabledDirs
    }

    /// 从服务端的一段 JSON 解析。字段缺失时按空处理，不猜。
    public init(json: [String: Any]) {
        var dirs: [String: String] = [:]
        for (key, value) in (json["agent_dirs"] as? [String: Any] ?? [:]) {
            if let path = value as? String {
                dirs[key] = path
            }
        }
        self.providerDirs = dirs
        self.extraDirs = (json["extra_dirs"] as? [String] ?? []).filter { !$0.isEmpty }
        self.disabledDirs = (json["disabled_dirs"] as? [String] ?? []).filter { !$0.isEmpty }
    }

    /// provider 名按字典序排好的列表，界面按这个顺序显示。
    public var sortedProviders: [String] {
        self.providerDirs.keys.sorted()
    }

    /// 某个 provider 的目录。
    public func directory(for provider: String) -> String {
        self.providerDirs[provider] ?? ""
    }

    /// 这个目录是不是已经被停用。
    public func isDisabled(_ directory: String) -> Bool {
        self.disabledDirs.contains(directory)
    }
}

/// 技能目录设置：CAO 加载 skill 的那些目录。
///
/// 对应 `GET/POST /settings/skill-dirs`：`skillsDir` 是服务端固定的那一个全局目录（只读），
/// `extraDirs` 是用户自己加的额外目录（可改）。
public struct CAOSkillDirsSettings: Equatable, Sendable {
    /// 全局技能目录（服务端固定，只读）。
    public let skillsDir: String
    /// 额外技能目录。
    public let extraDirs: [String]

    public init(skillsDir: String, extraDirs: [String]) {
        self.skillsDir = skillsDir
        self.extraDirs = extraDirs
    }

    /// 从服务端的一段 JSON 解析。
    public init(json: [String: Any]) {
        self.skillsDir = json["skills_dir"] as? String ?? ""
        self.extraDirs = (json["extra_dirs"] as? [String] ?? []).filter { !$0.isEmpty }
    }
}

/// 记忆子系统的开关状态。
///
/// 对应 `GET /settings/memory`。CAO 2.5.5 没有给记忆目录的 HTTP 写接口，
/// 所以记忆目录与这两个开关都走 settings.json（见 `CAOSettingsFile`）。
public struct CAOMemorySettings: Equatable, Sendable {
    /// 记忆子系统总开关。
    public let enabled: Bool
    /// workflow 自学习开关。
    public let learningEnabled: Bool
    /// 服务端能不能读 settings.json（读不了时界面要提示，而不是显示默认值冒充真实配置）。
    public let settingsReadable: Bool

    public init(enabled: Bool, learningEnabled: Bool, settingsReadable: Bool) {
        self.enabled = enabled
        self.learningEnabled = learningEnabled
        self.settingsReadable = settingsReadable
    }

    /// 从服务端的一段 JSON 解析。
    public init(json: [String: Any]) {
        self.enabled = json["enabled"] as? Bool ?? false
        self.learningEnabled = json["learning_enabled"] as? Bool ?? false
        self.settingsReadable = json["settings_readable"] as? Bool ?? true
    }
}

/// 记忆目录设置。
///
/// CAO 的记忆数据写在 CAO 主目录下的 `memory/` 里（主目录由 `CAO_HOME_DIR` 决定，
/// 运行时改不了）；可改的「记忆目录」是**记忆库目录**（vault root）：
/// CAO 从这个目录里读记忆内容，配置写在 settings.json 的 `memory.vault` 段。
public struct CAOMemoryDirectorySettings: Equatable, Sendable {
    /// 记忆库目录（vault root）。空字符串表示没配记忆库。
    public var vaultRoot: String
    /// 记忆库是不是开着。
    public var vaultEnabled: Bool
    /// 记忆库里的受管文件夹名（vault 内部用，不在界面上改）。
    public var managedFolder: String
    /// CAO 主目录下的记忆数据目录（只读展示：由 CAO 主目录派生，运行时改不了）。
    public var memoryRoot: String

    public init(vaultRoot: String, vaultEnabled: Bool, managedFolder: String, memoryRoot: String) {
        self.vaultRoot = vaultRoot
        self.vaultEnabled = vaultEnabled
        self.managedFolder = managedFolder
        self.memoryRoot = memoryRoot
    }
}

/// 目录设置的一处校验结果。
public struct CAODirectoryValidation: Equatable, Sendable {
    /// 这一处配置能不能用。
    public let isValid: Bool
    /// 不能用的时候给用户看的话。
    public let message: String

    public init(isValid: Bool, message: String) {
        self.isValid = isValid
        self.message = message
    }

    /// 合法的结果（没有提示）。
    public static let valid = CAODirectoryValidation(isValid: true, message: "")
}

/// 设置页用的目录读写客户端。
///
/// 分工：
/// - agent 目录与技能目录走 cao-server 的 HTTP 接口（`CAOClient` 是唯一 HTTP 出口）。
/// - 记忆目录与记忆开关走 settings.json（CAO 2.5.5 没有给它们写接口），
///   写入时用与 CAO 一样的文件锁，避免和 cao-server 抢同一个文件。
public struct CAOSettingsClient {
    /// cao-server 客户端。
    public let client: CAOClient
    /// settings.json 的读写器。
    public let settingsFile: CAOSettingsFile

    public init(
        client: CAOClient = CAOClient.fromEnvironment(),
        settingsFile: CAOSettingsFile = CAOSettingsFile()
    ) {
        self.client = client
        self.settingsFile = settingsFile
    }

    // MARK: - agent 目录

    /// 读 agent 目录设置。
    public func fetchAgentDirs() throws -> CAOAgentDirsSettings {
        let result = try client.get("/settings/agent-dirs")
        guard let json = result.jsonObject else {
            throw CAODirectorySettingsError.invalidResponse("GET /settings/agent-dirs", result.text)
        }
        return CAOAgentDirsSettings(json: json)
    }

    /// 写 agent 目录设置。三个字段都按 CAO 的语义发：只有非空的部分才会被写进去。
    ///
    /// - Parameters:
    ///   - providerDirs: provider → 目录。空表示不改。
    ///   - extraDirs: 额外目录。nil 表示不改。
    ///   - disabledDirs: 停用的目录。nil 表示不改。
    public func updateAgentDirs(
        providerDirs: [String: String] = [:],
        extraDirs: [String]? = nil,
        disabledDirs: [String]? = nil
    ) throws -> CAOAgentDirsSettings {
        var body: [String: Any] = [:]
        if !providerDirs.isEmpty {
            body["agent_dirs"] = providerDirs
        }
        if let extraDirs {
            body["extra_dirs"] = extraDirs
        }
        if let disabledDirs {
            body["disabled_dirs"] = disabledDirs
        }
        let result = try client.post("/settings/agent-dirs", json: body)
        guard let json = result.jsonObject else {
            throw CAODirectorySettingsError.invalidResponse("POST /settings/agent-dirs", result.text)
        }
        return CAOAgentDirsSettings(json: json)
    }

    // MARK: - 技能目录

    /// 读技能目录设置。
    public func fetchSkillDirs() throws -> CAOSkillDirsSettings {
        let result = try client.get("/settings/skill-dirs")
        guard let json = result.jsonObject else {
            throw CAODirectorySettingsError.invalidResponse("GET /settings/skill-dirs", result.text)
        }
        return CAOSkillDirsSettings(json: json)
    }

    /// 写技能目录设置（只改额外目录；全局技能目录由服务端固定）。
    public func updateSkillDirs(extraDirs: [String]) throws -> CAOSkillDirsSettings {
        let result = try client.post("/settings/skill-dirs", json: ["extra_dirs": extraDirs])
        guard let json = result.jsonObject else {
            throw CAODirectorySettingsError.invalidResponse("POST /settings/skill-dirs", result.text)
        }
        return CAOSkillDirsSettings(json: json)
    }

    // MARK: - 记忆

    /// 读记忆开关。
    public func fetchMemory() throws -> CAOMemorySettings {
        let result = try client.get("/settings/memory")
        guard let json = result.jsonObject else {
            throw CAODirectorySettingsError.invalidResponse("GET /settings/memory", result.text)
        }
        return CAOMemorySettings(json: json)
    }

    /// 读记忆目录设置（从 settings.json 读，CAO 没有给记忆目录的读接口）。
    public func fetchMemoryDirectory() throws -> CAOMemoryDirectorySettings {
        let contents = try settingsFile.read()
        return CAOSettingsFile.memoryDirectory(from: contents, settingsPath: settingsFile.path)
    }

    /// 写记忆开关。写完回读一次，用服务端自己的视角确认真的生效了。
    public func updateMemory(enabled: Bool, learningEnabled: Bool) throws -> CAOMemorySettings {
        try settingsFile.update { root in
            var memory = root["memory"] as? [String: Any] ?? [:]
            memory["enabled"] = enabled
            memory["learning_enabled"] = learningEnabled
            root["memory"] = memory
        }
        return try fetchMemory()
    }

    /// 写记忆库目录。写完回读一次确认真的生效了。
    public func updateMemoryDirectory(vaultRoot: String, vaultEnabled: Bool) throws -> CAOMemoryDirectorySettings {
        let trimmed = vaultRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        try settingsFile.update { root in
            var memory = root["memory"] as? [String: Any] ?? [:]
            var vault = memory["vault"] as? [String: Any] ?? [:]
            vault["enabled"] = vaultEnabled
            if trimmed.isEmpty {
                // 空目录 = 不要记忆库：把 vaults 清空，避免留一个指向旧路径的半截配置。
                vault["vaults"] = [[String: Any]]()
            } else {
                // CAO 的记忆库配置有硬规则：managed_folder 必须落在唯一一个可写映射里，
                // 少一条映射 CAO 会把整份配置判为非法并悄悄禁用记忆库。
                // 这里写的是 CAO 认得的那份最小配置：一个全局可写映射。
                var spec = (vault["vaults"] as? [[String: Any]])?.first ?? [:]
                spec["id"] = spec["id"] as? String ?? "default"
                spec["root"] = trimmed
                spec["managed_folder"] = spec["managed_folder"] as? String ?? "memory"
                var mappings = spec["mappings"] as? [[String: Any]] ?? []
                if mappings.isEmpty {
                    mappings = [[
                        "folder": spec["managed_folder"] as? String ?? "memory",
                        "scope": "global",
                        "index": true,
                        "writable": true
                    ]]
                }
                spec["mappings"] = mappings
                vault["vaults"] = [spec]
            }
            memory["vault"] = vault
            root["memory"] = memory
        }
        return try fetchMemoryDirectory()
    }

    // MARK: - 校验

    /// 校验记忆库目录能不能用。
    ///
    /// CAO 2.5.5 的硬规则（服务端也会查，这里先拦一道，好给用户一句人话）：
    /// - 目录必须存在；
    /// - 不能是用户主目录；
    /// - 不能和 CAO 主目录、CAO 的记忆数据目录重叠（CAO 会直接拒绝这种配置）。
    public static func validateMemoryRoot(
        _ path: String,
        caoHome: String,
        memoryRoot: String
    ) -> CAODirectoryValidation {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .valid }
        let basic = validateDirectory(trimmed, label: "记忆库目录")
        guard basic.isValid else { return basic }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let home = NSHomeDirectory()
        if expanded == home {
            return CAODirectoryValidation(isValid: false, message: "记忆库目录不能是用户主目录：" + expanded)
        }
        for (label, protected) in [("CAO 主目录", caoHome), ("CAO 的记忆数据目录", memoryRoot)] {
            if protected.isEmpty { continue }
            if Self.overlaps(expanded, protected) {
                return CAODirectoryValidation(
                    isValid: false,
                    message: "记忆库目录不能和" + label + "重叠：" + expanded
                )
            }
        }
        return .valid
    }

    /// 两个路径是不是互相包含（相等也算）。
    static func overlaps(_ left: String, _ right: String) -> Bool {
        let a = URL(fileURLWithPath: left).standardizedFileURL.path
        let b = URL(fileURLWithPath: right).standardizedFileURL.path
        if a == b { return true }
        let prefixA = a.hasSuffix("/") ? a : a + "/"
        let prefixB = b.hasSuffix("/") ? b : b + "/"
        return prefixB.hasPrefix(prefixA) || prefixA.hasPrefix(prefixB)
    }

    /// 校验一个目录路径能不能用。
    ///
    /// 规则（客户端先拦一道，服务端还有自己的规则）：
    /// - 不能为空；
    /// - 必须是绝对路径（`~` 展开后也算）；
    /// - 目录必须已经存在。
    public static func validateDirectory(_ path: String, label: String) -> CAODirectoryValidation {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return CAODirectoryValidation(isValid: false, message: label + "不能为空")
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        if !expanded.hasPrefix("/") {
            return CAODirectoryValidation(isValid: false, message: label + "必须是绝对路径：" + trimmed)
        }
        var isDirectory: ObjCBool = false
        if !FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory) {
            return CAODirectoryValidation(isValid: false, message: label + "不存在：" + expanded)
        }
        if !isDirectory.boolValue {
            return CAODirectoryValidation(isValid: false, message: label + "不是目录：" + expanded)
        }
        return .valid
    }
}

/// 设置页自己的错误：把服务端的话原样带出来，不换说法。
public struct CAODirectorySettingsError: Error, CustomStringConvertible {
    /// 出错的位置（哪个接口、哪个文件）。
    public let location: String
    /// 人能读的错误说明。
    public let message: String

    public init(location: String, message: String) {
        self.location = location
        self.message = message
    }

    /// 响应不是预期的 JSON。
    public static func invalidResponse(_ location: String, _ body: String) -> CAODirectorySettingsError {
        CAODirectorySettingsError(
            location: location,
            message: "响应不是 JSON 对象：" + String(body.prefix(200))
        )
    }

    /// 把任意错误翻成一句话（服务端错误保留原文）。
    public static func describe(_ error: Error) -> String {
        if let settingsError = error as? CAODirectorySettingsError { return settingsError.message }
        if let caoError = error as? CAOError { return caoError.detail.isEmpty ? caoError.description : caoError.detail }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    public var description: String {
        self.location + "：" + self.message
    }
}

extension CAOSettingsClient: @unchecked Sendable {}
