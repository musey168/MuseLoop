import Foundation

/// 一条 memory 的摘要（GET /memory 的一行）。
///
/// 对应 CAO 后端的 MemorySummary：不含 file_path（那是服务端本机绝对路径，
/// 对界面没有意义），只留界面要显示的字段。
public struct CAOMemorySummary: Equatable, Sendable, Identifiable {
    /// memory 的键（同一 scope + scope_id 下唯一）。
    public let key: String
    /// 作用域：global / project / session / agent / federated。
    public let scope: String
    /// 作用域内的具体归属。global 没有，其余有。
    public let scopeID: String?
    /// 类型：user / feedback / project / reference。
    public let memoryType: String
    /// 标签（CAO 给的是逗号分隔的一串）。
    public let tags: [String]
    /// 创建时间（ISO-8601 原文）。
    public let createdAt: String
    /// 更新时间（ISO-8601 原文）。
    public let updatedAt: String
    /// 来源形态（native 等）。
    public let sourceKind: String
    /// 来源路径（vault 记忆才有，native 一般没有）。
    public let sourcePath: String?
    /// 内容是否被截断（长记忆会截）。
    public let contentTruncated: Bool

    /// 行标识：key 只在 (scope, scope_id) 内唯一，所以标识要带上作用域。
    public var id: String {
        scope + "|" + (scopeID ?? "") + "|" + key
    }

    public init(
        key: String,
        scope: String,
        scopeID: String? = nil,
        memoryType: String = "",
        tags: [String] = [],
        createdAt: String = "",
        updatedAt: String = "",
        sourceKind: String = "native",
        sourcePath: String? = nil,
        contentTruncated: Bool = false
    ) {
        self.key = key
        self.scope = scope
        self.scopeID = scopeID
        self.memoryType = memoryType
        self.tags = tags
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sourceKind = sourceKind
        self.sourcePath = sourcePath
        self.contentTruncated = contentTruncated
    }

    /// 从 GET /memory 的一行解析。缺 key 时这一行不算。
    public init?(json: [String: Any]) {
        let key = json["key"] as? String ?? ""
        guard !key.isEmpty else { return nil }
        self.init(
            key: key,
            scope: json["scope"] as? String ?? "global",
            scopeID: json["scope_id"] as? String,
            memoryType: json["memory_type"] as? String ?? "",
            tags: CAOMemorySummary.parseTags(json["tags"] as? String ?? ""),
            createdAt: json["created_at"] as? String ?? "",
            updatedAt: json["updated_at"] as? String ?? "",
            sourceKind: json["source_kind"] as? String ?? "native",
            sourcePath: json["source_path"] as? String,
            contentTruncated: json["content_truncated"] as? Bool ?? false
        )
    }

    /// CAO 的 tags 是一串逗号分隔的词。
    static func parseTags(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// 作用域的中文标签。认不出的原值按原文显示，不猜。
    public var scopeDisplayName: String {
        switch scope.lowercased() {
        case "global": return "全局"
        case "project": return "项目"
        case "session": return "CAO session"
        case "agent": return "agent"
        case "federated": return "联邦"
        default: return scope
        }
    }

    /// 类型的中文标签。认不出的原值按原文显示，不猜。
    public var typeDisplayName: String {
        switch memoryType.lowercased() {
        case "user": return "用户"
        case "feedback": return "反馈"
        case "project": return "项目"
        case "reference": return "参考"
        default: return memoryType
        }
    }
}

/// 一条 memory 的详情（GET /memory/{key}）：摘要加正文。
public struct CAOMemoryDetail: Equatable, Sendable {
    /// 摘要字段。
    public let summary: CAOMemorySummary
    /// 正文（最新一段 wiki 内容）。
    public let content: String

    public init(summary: CAOMemorySummary, content: String) {
        self.summary = summary
        self.content = content
    }
}

/// 导出结果：一个 memory 作用域打包成的归档。
public struct CAOMemoryExport: Equatable, Sendable {
    /// 归档字节（gzip 压缩的 tar）。
    public let data: Data
    /// 建议的文件名（与服务端给的下载名一致）。
    public let filename: String
    /// 导出的作用域。
    public let scope: String

    public init(data: Data, filename: String, scope: String) {
        self.data = data
        self.filename = filename
        self.scope = scope
    }
}

/// 删除一条记忆的结果（DELETE /memory/{key} 的返回）。
///
/// `action` 是服务端自己的说法：`deleted` 表示真的删了，
/// `absent` 表示这条记忆本来就不在（服务端会回 404，这里留个字段原样透出）。
public struct CAOMemoryDeleteResult: Equatable, Sendable {
    /// 被删的键。
    public let key: String
    /// 删除时的作用域。
    public let scope: String
    /// 服务端给的动作（deleted / absent）。
    public let action: String
    /// 服务端删掉的文件路径（native 记忆才有）。
    public let path: String?
    /// 记忆的来源形态。
    public let sourceKind: String

    public init(
        key: String,
        scope: String,
        action: String,
        path: String? = nil,
        sourceKind: String = "native"
    ) {
        self.key = key
        self.scope = scope
        self.action = action
        self.path = path
        self.sourceKind = sourceKind
    }

    /// 服务端是不是真的删掉了。
    public var didDelete: Bool { action == "deleted" }
}

/// 列表界面要呈现的状态。空态、错误态都是明确的一态。
public enum CAOMemoryListState: Equatable, Sendable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 一条都没有（按当前过滤条件）。
    case empty
    /// 读失败，带上人话错误说明。
    case failed(String)
    /// 读到了。
    case loaded

    /// 从「有没有内容 + 错误 + 是否在加载」推出界面状态。
    public static func resolve(
        entryCount: Int,
        errorMessage: String?,
        isLoading: Bool
    ) -> CAOMemoryListState {
        if let errorMessage, !errorMessage.isEmpty {
            return .failed(errorMessage)
        }
        if isLoading {
            return .loading
        }
        return entryCount == 0 ? .empty : .loaded
    }
}

/// 读 memory 列表、搜索与导出。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
/// 关系图属于票 #26，本文件不碰 /memory/relationships。
public struct CAOMemoryListClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    // MARK: - 列表

    /// GET /memory：按作用域、类型、归属过滤后的 memory 列表。
    ///
    /// - Parameters:
    ///   - scope: 作用域（global / project / session / agent）。nil 表示全部。
    ///   - memoryType: 类型（user / feedback / project / reference）。nil 表示全部。
    ///   - scopeID: 作用域内的具体归属（例如某个项目）。nil 表示不限。
    ///   - limit: 最多取多少条（服务端上限 100）。
    public func listMemories(
        scope: String? = nil,
        memoryType: String? = nil,
        scopeID: String? = nil,
        limit: Int = 100
    ) throws -> [CAOMemorySummary] {
        var items: [URLQueryItem] = [URLQueryItem(name: "limit", value: String(min(max(limit, 1), 100)))]
        if let scope, !scope.isEmpty {
            items.append(URLQueryItem(name: "scope", value: scope))
        }
        if let memoryType, !memoryType.isEmpty {
            items.append(URLQueryItem(name: "type", value: memoryType))
        }
        if let scopeID, !scopeID.isEmpty {
            items.append(URLQueryItem(name: "scope_id", value: scopeID))
        }
        let url = try queryURL(path: "/memory", items: items, what: "memory 列表")
        let result = try client.request(method: "GET", url: url)
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO memory 列表 GET " + url.absoluteString,
                usage: "GET /memory 返回一个 JSON 数组，每行是一条 memory 摘要",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOMemorySummary(json: $0) }
    }

    // MARK: - 搜索

    /// 按关键词过滤已读到的 memory：键名包含关键词就算命中（不区分大小写）。
    ///
    /// 口径与 CAO Web UI 2.5.5 的 MemoryPanel 一致（那边也是在前端按 key 过滤）：
    /// 服务端的召回接口只覆盖已建索引的记忆，本机的项目记忆多数没进索引，
    /// 用它搜会漏掉真正的记忆，所以这里按列表过滤，保证结果与 CAO 的数据一致。
    public func filter(
        _ entries: [CAOMemorySummary],
        query: String
    ) -> [CAOMemorySummary] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !keyword.isEmpty else { return entries }
        return entries.filter { $0.key.lowercased().contains(keyword) }
    }

    // MARK: - 读取详情

    /// GET /memory/{key}：一条 memory 的正文。
    public func memoryDetail(key: String, scope: String? = nil, scopeID: String? = nil) throws -> CAOMemoryDetail {
        let bare = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bare.isEmpty else {
            throw OperationError(
                location: "CAO memory 详情 GET /memory/{key}",
                usage: "GET /memory/{key} 需要一个 memory 键",
                nextStep: "在列表里点一条 memory 再试",
                cause: "没有选 memory"
            )
        }
        var items: [URLQueryItem] = []
        if let scope, !scope.isEmpty {
            items.append(URLQueryItem(name: "scope", value: scope))
        }
        if let scopeID, !scopeID.isEmpty {
            items.append(URLQueryItem(name: "scope_id", value: scopeID))
        }
        let encoded = bare.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? bare
        let url = try queryURL(path: "/memory/" + encoded, items: items, what: "memory 详情")
        let result = try client.request(method: "GET", url: url)
        guard let row = result.jsonObject, let summary = CAOMemorySummary(json: row) else {
            throw OperationError(
                location: "CAO memory 详情 GET " + url.absoluteString,
                usage: "GET /memory/{key} 返回一条 memory 详情（含 content）",
                nextStep: "确认这条 memory 还在（可能刚被删了），点刷新重试",
                cause: "响应正文不是一条 memory 详情：" + String(result.text.prefix(200))
            )
        }
        return CAOMemoryDetail(summary: summary, content: row["content"] as? String ?? "")
    }

    // MARK: - 导出

    /// GET /memory/export：把一个作用域的 memory 打包导出（gzip 压缩的 tar）。
    ///
    /// 服务端的硬约束（写在这里免得踩）：
    /// - scope 必填；session / agent 是私有作用域，HTTP 不给导出（服务端回 400）。
    /// - scope = project 时 scope_id 必填。
    public func export(
        scope: String,
        scopeID: String? = nil,
        format: String = "okf",
        includeHistory: Bool = false,
        redact: Bool = false
    ) throws -> CAOMemoryExport {
        let bare = scope.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !bare.isEmpty else {
            throw OperationError(
                location: "CAO memory 导出 GET /memory/export",
                usage: "GET /memory/export 需要一个作用域（global 或 project）",
                nextStep: "在导出面板里先选作用域，再点导出",
                cause: "没有选作用域"
            )
        }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "scope", value: bare),
            URLQueryItem(name: "format", value: format),
            URLQueryItem(name: "include_history", value: includeHistory ? "true" : "false"),
            URLQueryItem(name: "redact", value: redact ? "true" : "false")
        ]
        if let scopeID, !scopeID.isEmpty {
            items.append(URLQueryItem(name: "scope_id", value: scopeID))
        }
        let url = try queryURL(path: "/memory/export", items: items, what: "memory 导出")
        let result = try client.request(method: "GET", url: url)
        guard !result.data.isEmpty else {
            throw OperationError(
                location: "CAO memory 导出 GET " + url.absoluteString,
                usage: "GET /memory/export 返回一个归档文件（gzip 压缩的 tar）",
                nextStep: "确认 cao-server 正常，再点导出重试",
                cause: "服务端返回了空文件"
            )
        }
        // 文件名跟服务端给的下载名一致（cao-memory-<scope>.tar.gz）。
        return CAOMemoryExport(
            data: result.data,
            filename: "cao-memory-" + bare + ".tar.gz",
            scope: bare
        )
    }

    // MARK: - 删除

    /// DELETE /memory/{key}：删掉一条记忆（不可恢复）。
    ///
    /// 服务端的硬约束（与 GET /memory/{key} 一致）：
    /// - scope 必填，默认是 project；
    /// - scope 不是 global 时必须带 scope_id，否则服务端回 400。
    ///
    /// 删除是不可逆的：界面上必须先做二次确认，确认框里写清删的是哪一条。
    public func deleteMemory(
        key: String,
        scope: String,
        scopeID: String? = nil
    ) throws -> CAOMemoryDeleteResult {
        let bareKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bareKey.isEmpty else {
            throw OperationError(
                location: "CAO memory 删除 DELETE /memory/{key}",
                usage: "删除记忆要给出记忆的键",
                nextStep: "在列表里点要删的那一条，再点删除",
                cause: "没有选记忆"
            )
        }
        let bareScope = scope.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !bareScope.isEmpty else {
            throw OperationError(
                location: "CAO memory 删除 DELETE /memory/{key}",
                usage: "删除记忆要给出作用域（global 或 project）",
                nextStep: "在列表里点要删的那一条，再点删除",
                cause: "没有选作用域"
            )
        }
        var items: [URLQueryItem] = [URLQueryItem(name: "scope", value: bareScope)]
        if let scopeID, !scopeID.isEmpty {
            items.append(URLQueryItem(name: "scope_id", value: scopeID))
        }
        let encoded = bareKey.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? bareKey
        let url = try queryURL(path: "/memory/" + encoded, items: items, what: "memory 删除")
        let result = try client.request(method: "DELETE", url: url)
        guard let row = result.jsonObject else {
            throw OperationError(
                location: "CAO memory 删除 DELETE " + url.absoluteString,
                usage: "DELETE /memory/{key} 返回一个 JSON 对象（success / action / path）",
                nextStep: "刷新列表看看这条记忆是不是已经没了，再重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return CAOMemoryDeleteResult(
            key: bareKey,
            scope: bareScope,
            action: row["action"] as? String ?? "",
            path: row["path"] as? String,
            sourceKind: row["source_kind"] as? String ?? "native"
        )
    }

    // MARK: - 内部实现

    /// 拼一个带查询参数的地址。
    private func queryURL(path: String, items: [URLQueryItem], what: String) throws -> URL {
        var components = URLComponents(
            url: client.url(for: path),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = items
        guard let url = components?.url else {
            throw OperationError(
                location: "CAO " + what + " GET " + path,
                usage: "查询参数拼不出合法地址",
                nextStep: "改完参数再点一次",
                cause: "查询参数编不出合法地址"
            )
        }
        return url
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOMemoryListClient: Sendable {}
