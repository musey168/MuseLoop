import Foundation

/// 一条校验结论（finding）。
///
/// 对应 CAO 后端的 Finding（museloop-ref/src/cli_agent_orchestrator/agent_plugins/models.py）。
/// 严重级别 fatal/skipped/warning/info 原样保留，中文名只用于界面显示。
public struct CAOPluginFinding: Equatable, Sendable, Identifiable {
    /// 严重级别原文。
    public let severity: String
    /// 稳定的机器可读代码，例如 manifest.unknown_field。
    public let code: String
    /// 依据的规范条款，例如 §5.2。
    public let specRef: String
    /// 人能读的说明。
    public let message: String
    /// 涉及的路径（插件根的相对路径），没有就空。
    public let path: String?

    public var id: String { code + "|" + message }

    public init(
        severity: String,
        code: String,
        specRef: String,
        message: String,
        path: String? = nil
    ) {
        self.severity = severity
        self.code = code
        self.specRef = specRef
        self.message = message
        self.path = path
    }

    /// 从一条 finding 的 JSON 解析。缺 message 时这一条不算。
    public init?(json: [String: Any]) {
        let message = json["message"] as? String ?? ""
        guard !message.isEmpty else { return nil }
        self.init(
            severity: json["severity"] as? String ?? "info",
            code: json["code"] as? String ?? "",
            specRef: json["spec_ref"] as? String ?? "",
            message: message,
            path: json["path"] as? String
        )
    }

    /// 严重级别的中文标签。认不出的原值按原文显示，不猜。
    public var severityDisplayName: String {
        switch severity.lowercased() {
        case "fatal": return "致命"
        case "skipped": return "已跳过"
        case "warning": return "警告"
        case "info": return "提示"
        default: return severity
        }
    }

    /// 致命级：插件整体不可用。
    public var isFatal: Bool {
        severity.lowercased() == "fatal"
    }
}

/// 插件的来源。
///
/// 对应 CAO 后端的 PluginSource：kind 是 path（本机目录）或 git（仓库地址）。
public struct CAOPluginSource: Equatable, Sendable {
    /// 来源类型：path 或 git。
    public let kind: String
    /// 目录路径或仓库地址。
    public let location: String
    /// git 的分支或标签。
    public let ref: String?
    /// 仓库里放插件根的子目录。
    public let subdir: String?

    public init(kind: String, location: String, ref: String? = nil, subdir: String? = nil) {
        self.kind = kind
        self.location = location
        self.ref = ref
        self.subdir = subdir
    }

    /// 从 JSON 解析。
    public init?(json: [String: Any]) {
        let location = json["location"] as? String ?? ""
        guard !location.isEmpty else { return nil }
        self.init(
            kind: json["kind"] as? String ?? "path",
            location: location,
            ref: json["ref"] as? String,
            subdir: json["subdir"] as? String
        )
    }

    /// 来源类型的中文标签。
    public var kindDisplayName: String {
        kind.lowercased() == "git" ? "仓库" : "目录"
    }
}

/// 一个还在跑的 terminal，它用的技能里有这个插件提供的。
///
/// 对应 CAO 后端的 AffectedSession。删插件前界面要把它显示出来给用户确认。
public struct CAOPluginAffectedSession: Equatable, Sendable, Identifiable {
    /// terminal 标识。
    public let terminalID: String
    /// CAO session 名。
    public let sessionName: String
    /// terminal 用的 profile 名。
    public let profileName: String
    /// 涉及的技能名。
    public let skillNames: [String]

    public var id: String { terminalID }

    public init(
        terminalID: String,
        sessionName: String,
        profileName: String,
        skillNames: [String]
    ) {
        self.terminalID = terminalID
        self.sessionName = sessionName
        self.profileName = profileName
        self.skillNames = skillNames
    }

    /// 从 JSON 解析。缺 terminal_id 时这一条不算。
    public init?(json: [String: Any]) {
        let terminalID = json["terminal_id"] as? String ?? ""
        guard !terminalID.isEmpty else { return nil }
        self.init(
            terminalID: terminalID,
            sessionName: json["session_name"] as? String ?? "",
            profileName: json["profile_name"] as? String ?? "",
            skillNames: json["skill_names"] as? [String] ?? []
        )
    }
}

/// 一个已装插件（GET /plugins 的一行）。
///
/// 对应 CAO 后端的 PluginRecord 加上 affected_sessions。
public struct CAOInstalledPlugin: Equatable, Sendable, Identifiable {
    /// 插件名。
    public let name: String
    /// 版本号，没有就空。
    public let version: String?
    /// 来源。
    public let source: CAOPluginSource
    /// git 源解析出的 commit SHA。
    public let resolvedRef: String?
    /// 安装时间（ISO-8601 原文）。
    public let installedAt: String
    /// 清单声明的 schema 标识。
    public let schemaID: String
    /// 插件提供的技能名。
    public let skillNames: [String]
    /// 实际投影出去的技能名（被同名的挤掉的不算）。
    public let projectedSkillNames: [String]
    /// 校验结论。
    public let findings: [CAOPluginFinding]
    /// 还在跑、且用到这个插件技能的 terminal。
    public let affectedSessions: [CAOPluginAffectedSession]

    public var id: String { name }

    public init(
        name: String,
        version: String? = nil,
        source: CAOPluginSource,
        resolvedRef: String? = nil,
        installedAt: String = "",
        schemaID: String = "",
        skillNames: [String] = [],
        projectedSkillNames: [String] = [],
        findings: [CAOPluginFinding] = [],
        affectedSessions: [CAOPluginAffectedSession] = []
    ) {
        self.name = name
        self.version = version
        self.source = source
        self.resolvedRef = resolvedRef
        self.installedAt = installedAt
        self.schemaID = schemaID
        self.skillNames = skillNames
        self.projectedSkillNames = projectedSkillNames
        self.findings = findings
        self.affectedSessions = affectedSessions
    }

    /// 从 GET /plugins 的一行解析。缺 name 时这一行不算。
    public init?(json: [String: Any]) {
        let name = json["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }
        guard let source = CAOPluginSource(json: json["source"] as? [String: Any] ?? [:]) else {
            return nil
        }
        self.init(
            name: name,
            version: json["version"] as? String,
            source: source,
            resolvedRef: json["resolved_ref"] as? String,
            installedAt: json["installed_at"] as? String ?? "",
            schemaID: json["schema_id"] as? String ?? "",
            skillNames: json["skill_names"] as? [String] ?? [],
            projectedSkillNames: json["projected_skill_names"] as? [String] ?? [],
            findings: (json["findings"] as? [[String: Any]] ?? []).compactMap { CAOPluginFinding(json: $0) },
            affectedSessions: (json["affected_sessions"] as? [[String: Any]] ?? [])
                .compactMap { CAOPluginAffectedSession(json: $0) }
        )
    }

    /// 声明了但没投影出去的技能（被同名挤掉了）。
    public var unprojectedSkillNames: [String] {
        skillNames.filter { !projectedSkillNames.contains($0) }
    }

    /// 是不是至少有一条致命级结论。
    public var hasFatalFinding: Bool {
        findings.contains { $0.isFatal }
    }
}

/// 一次校验的结果（POST /plugins/validate 的响应）。
///
/// 对应 CAO 后端的 PluginValidationReport。
public struct CAOPluginValidationReport: Equatable, Sendable {
    /// 被校验的目录。
    public let root: String
    /// 是否可加载（CAO 侧算出来的，等于没有致命级结论）。
    public let loadable: Bool
    /// 是不是 CAO 自己坏了导致校验失败（不是插件的问题）。
    public let blockedByCAO: Bool
    /// 插件名。
    public let name: String?
    /// 版本号。
    public let version: String?
    /// 说明。
    public let description: String?
    /// 清单声明的 schema 标识。
    public let schemaID: String?
    /// 发现并校验通过的技能名。
    public let skillNames: [String]
    /// 有没有 mcp.json。
    public let mcpPresent: Bool
    /// 校验结论。
    public let findings: [CAOPluginFinding]

    public init(
        root: String,
        loadable: Bool,
        blockedByCAO: Bool = false,
        name: String? = nil,
        version: String? = nil,
        description: String? = nil,
        schemaID: String? = nil,
        skillNames: [String] = [],
        mcpPresent: Bool = false,
        findings: [CAOPluginFinding] = []
    ) {
        self.root = root
        self.loadable = loadable
        self.blockedByCAO = blockedByCAO
        self.name = name
        self.version = version
        self.description = description
        self.schemaID = schemaID
        self.skillNames = skillNames
        self.mcpPresent = mcpPresent
        self.findings = findings
    }

    /// 从校验响应解析。缺 root 时这一份不算。
    public init?(json: [String: Any]) {
        guard let root = json["root"] as? String, !root.isEmpty else { return nil }
        self.init(
            root: root,
            loadable: json["loadable"] as? Bool ?? false,
            blockedByCAO: json["blocked_by_cao"] as? Bool ?? false,
            name: json["name"] as? String,
            version: json["version"] as? String,
            description: json["description"] as? String,
            schemaID: json["schema_id"] as? String,
            skillNames: (json["skills"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String },
            mcpPresent: json["mcp_present"] as? Bool ?? false,
            findings: (json["findings"] as? [[String: Any]] ?? []).compactMap { CAOPluginFinding(json: $0) }
        )
    }

    /// 一句话结论：能装 / 不能装 / 是 CAO 自己的问题。
    public var summaryText: String {
        if blockedByCAO {
            return "校验失败：问题出在 CAO 自己，不是这个插件"
        }
        return loadable ? "可加载" : "不可加载"
    }
}

/// 一次删除的结果（DELETE /plugins/{name} 的响应）。
public struct CAOPluginUninstallOutcome: Equatable, Sendable {
    /// 插件名。
    public let name: String
    /// 是不是真删掉了。
    public let removed: Bool
    /// 是不是连它的数据目录一起删了。
    public let purgedData: Bool
    /// 删除时还在引用它的 terminal。
    public let affectedSessions: [CAOPluginAffectedSession]

    public init(
        name: String,
        removed: Bool,
        purgedData: Bool = false,
        affectedSessions: [CAOPluginAffectedSession] = []
    ) {
        self.name = name
        self.removed = removed
        self.purgedData = purgedData
        self.affectedSessions = affectedSessions
    }

    /// 从删除响应解析。缺 name 时这一份不算。
    public init?(json: [String: Any]) {
        let name = json["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }
        self.init(
            name: name,
            removed: json["removed"] as? Bool ?? false,
            purgedData: json["purged_data"] as? Bool ?? false,
            affectedSessions: (json["affected_sessions"] as? [[String: Any]] ?? [])
                .compactMap { CAOPluginAffectedSession(json: $0) }
        )
    }
}

/// 已装插件列表的一次读取结果。
public struct CAOPluginListing: Equatable, Sendable {
    /// 已装插件。
    public let plugins: [CAOInstalledPlugin]
    /// CAO 随每个响应带回来的不可信内容警告原文。
    public let untrustedContentWarning: String

    public init(plugins: [CAOInstalledPlugin], untrustedContentWarning: String = "") {
        self.plugins = plugins
        self.untrustedContentWarning = untrustedContentWarning
    }
}

/// 插件列表界面要呈现的状态。空态、错误态都是明确的一态。
public enum CAOPluginListState: Equatable, Sendable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 一个插件都没装。
    case empty
    /// 读失败，带上人话错误说明。
    case failed(String)
    /// 读到了。
    case loaded(CAOPluginListing)

    /// 从「列表 + 错误 + 是否在加载」推出界面状态。
    public static func resolve(
        listing: CAOPluginListing?,
        errorMessage: String?,
        isLoading: Bool
    ) -> CAOPluginListState {
        if let errorMessage, !errorMessage.isEmpty {
            return .failed(errorMessage)
        }
        guard let listing else {
            return isLoading ? .loading : .idle
        }
        if listing.plugins.isEmpty {
            return .empty
        }
        return .loaded(listing)
    }
}

/// 插件管理：列表、校验、删除。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
/// CAO 的插件接口默认关闭（CAO_AGENT_PLUGINS_ENABLED 没打开时一律 404），
/// 关着的状态会带着服务端原文出现在错误里。
public struct CAOPluginClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    // MARK: - 列表

    /// GET /plugins：已装插件列表。
    public func fetchPlugins() throws -> CAOPluginListing {
        let result = try client.get("/plugins")
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO 插件列表 GET " + client.url(for: "/plugins").absoluteString,
                usage: "GET /plugins 返回 {plugins: [...], untrusted_content_warning}",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let rows = object["plugins"] as? [[String: Any]] ?? []
        return CAOPluginListing(
            plugins: rows.compactMap { CAOInstalledPlugin(json: $0) },
            untrustedContentWarning: object["untrusted_content_warning"] as? String ?? ""
        )
    }

    // MARK: - 校验

    /// POST /plugins/validate：校验一个插件来源，不装。
    ///
    /// source 可以是本机目录，也可以是 git 仓库地址；ref 与 subdir 可选。
    /// kind 不传：由 CAO 按来源长相自己判断（path 还是 git）。
    public func validate(
        source: String,
        ref: String? = nil,
        subdir: String? = nil
    ) throws -> CAOPluginValidationReport {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OperationError(
                location: "校验插件 POST /plugins/validate",
                usage: "POST /plugins/validate 需要一个来源：本机目录或 git 仓库地址",
                nextStep: "在来源框里填插件目录或仓库地址，再点校验",
                cause: "来源是空的"
            )
        }
        var body: [String: Any] = ["source": trimmed]
        if let ref, !ref.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["ref"] = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let subdir, !subdir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["subdir"] = subdir.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let result = try client.post("/plugins/validate", json: body)
        guard let object = result.jsonObject,
              let report = CAOPluginValidationReport(json: object) else {
            throw OperationError(
                location: "校验插件 POST " + client.url(for: "/plugins/validate").absoluteString,
                usage: "POST /plugins/validate 返回一份校验报告（root、loadable、findings）",
                nextStep: "确认 cao-server 正常，再点校验重试",
                cause: "响应正文里没有校验报告：" + String(result.text.prefix(200))
            )
        }
        return report
    }

    // MARK: - 删除

    /// DELETE /plugins/{name}：删掉一个已装插件。
    ///
    /// purgeData 为真时连插件的数据目录一起删（默认不删）。
    public func uninstall(name: String, purgeData: Bool = false) throws -> CAOPluginUninstallOutcome {
        let bare = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bare.isEmpty else {
            throw OperationError(
                location: "删除插件 DELETE /plugins/{name}",
                usage: "DELETE /plugins/{name} 需要一个插件名",
                nextStep: "在插件列表里点某个插件的「删除…」再试",
                cause: "没有选中插件"
            )
        }
        var components = URLComponents(
            url: client.url(for: "/plugins/" + bare),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "purge_data", value: purgeData ? "true" : "false")]
        guard let url = components?.url else {
            throw OperationError(
                location: "删除插件 DELETE /plugins/" + bare,
                usage: "插件名里不能带会破坏地址的字符",
                nextStep: "换一个插件再试",
                cause: "插件名拼不出合法地址：" + bare
            )
        }
        let result = try client.request(method: "DELETE", url: url)
        guard let object = result.jsonObject,
              let outcome = CAOPluginUninstallOutcome(json: object) else {
            throw OperationError(
                location: "删除插件 DELETE " + url.absoluteString,
                usage: "DELETE /plugins/{name} 返回 {name, removed, purged_data}",
                nextStep: "确认 cao-server 正常，再点删除重试",
                cause: "响应正文里没有删除结果：" + String(result.text.prefix(200))
            )
        }
        return outcome
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOPluginClient: Sendable {}
