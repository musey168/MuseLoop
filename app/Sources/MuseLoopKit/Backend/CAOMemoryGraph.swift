import Foundation

/// 记忆关系图的数据模型。
///
/// 图的节点就是记忆本身（一条 memory 一个节点），边是记忆之间的关系
/// （relates_to / contradiction / supersedes）。
///
/// 数据来源与口径（写在这里免得以后走偏）：
/// - 节点：GET /memory，与票 #25 的记忆列表**同一个接口、同一个过滤条件**，
///   所以图上的节点与列表里的条目天然一致（不是两套数据凑出来的）。
/// - 边：GET /memory/relationships，取 active 的关系行；只有两端节点都在
///   节点集合里的边才保留（图上不出现指向列表外记忆的边）。
///
/// 刻意**不用** GET /graph/memory：那个接口在服务端要跑 wiki-lint 检测器，
/// 实测冷启动 60 秒、高负载可到 148 秒（见 CAO 的 graph/cache.py 注释），
/// 而它的节点集合来自 wiki 索引，与 /memory 的列表并不总是同一批。
/// 这里用「列表 + 关系」自己拼图：节点与列表严格一致，且秒开。
public struct CAOMemoryGraphNode: Equatable, Sendable, Identifiable {
    /// 节点标识：与列表里的 key 一致（键在 (scope, scope_id) 内唯一）。
    public let id: String
    /// 显示标签。
    public let label: String
    /// 所属作用域。
    public let scope: String
    /// 作用域内的归属。global 没有。
    public let scopeID: String?
    /// 记忆类型（user / feedback / project / reference）。
    public let memoryType: String

    public init(id: String, label: String, scope: String, scopeID: String?, memoryType: String) {
        self.id = id
        self.label = label
        self.scope = scope
        self.scopeID = scopeID
        self.memoryType = memoryType
    }
}

/// 图上的一条边：两个记忆之间的关系。
public struct CAOMemoryGraphEdge: Equatable, Sendable {
    /// 起点节点 id。
    public let source: String
    /// 终点节点 id。
    public let target: String
    /// 关系类型：relates_to / contradiction / supersedes。
    public let type: String
    /// 关系来源（compiler / wiki_lint 等）。
    public let origin: String
    /// 关系是否过期（服务端算出来的 stale 标记）。
    public let isStale: Bool

    public init(source: String, target: String, type: String, origin: String, isStale: Bool) {
        self.source = source
        self.target = target
        self.type = type
        self.origin = origin
        self.isStale = isStale
    }

    /// 是不是矛盾边（界面上要单独配色）。
    public var isContradiction: Bool { type == "contradiction" }
}

/// 一张记忆关系图：节点、边，以及拼图时的统计。
public struct CAOMemoryGraph: Equatable, Sendable {
    /// 节点（与记忆列表一一对应）。
    public let nodes: [CAOMemoryGraphNode]
    /// 边。
    public let edges: [CAOMemoryGraphEdge]
    /// 拼图过程中被丢掉的关系数（两端不都在节点集合里）。
    public let droppedEdgeCount: Int
    /// 被服务的接口拒掉的关系查询（某个作用域查不到关系时记一笔）。
    public let scopeErrors: [String]

    public init(
        nodes: [CAOMemoryGraphNode],
        edges: [CAOMemoryGraphEdge],
        droppedEdgeCount: Int = 0,
        scopeErrors: [String] = []
    ) {
        self.nodes = nodes
        self.edges = edges
        self.droppedEdgeCount = droppedEdgeCount
        self.scopeErrors = scopeErrors
    }

    /// 空图。
    public static let empty = CAOMemoryGraph(nodes: [], edges: [])

    /// 节点的度数（连着几条边）。界面上用它决定节点大小。
    public func degree(of nodeID: String) -> Int {
        edges.reduce(0) { count, edge in
            count + (edge.source == nodeID ? 1 : 0) + (edge.target == nodeID ? 1 : 0)
        }
    }
}

/// 读关系、拼图。
///
/// 所有 HTTP 都走 CAOTransport 这一个出口（经由 CAOClient）。
public struct CAOMemoryGraphClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient
    /// 记忆列表客户端（节点来源，与票 #25 共用）。
    public let memoryClient: CAOMemoryListClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
        self.memoryClient = CAOMemoryListClient(client: client)
    }

    // MARK: - 关系

    /// GET /memory/relationships：某个作用域里的记忆关系（默认只回 active 的）。
    ///
    /// - Parameters:
    ///   - scope: 作用域（global / project / session / agent）。
    ///   - scopeID: 作用域内的归属。global 不带。
    ///   - limit: 最多取多少条（服务端上限 100）。
    public func listRelationships(
        scope: String,
        scopeID: String? = nil,
        limit: Int = 100
    ) throws -> [CAOMemoryRelationship] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "limit", value: String(min(max(limit, 1), 100)))
        ]
        if let scopeID, !scopeID.isEmpty {
            items.append(URLQueryItem(name: "scope_id", value: scopeID))
        }
        let url = try queryURL(path: "/memory/relationships", items: items, what: "memory 关系")
        let result = try client.request(method: "GET", url: url)
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO memory 关系 GET " + url.absoluteString,
                usage: "GET /memory/relationships 返回一个 JSON 数组，每行是一条关系",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOMemoryRelationship(json: $0) }
    }

    // MARK: - 拼图

    /// 用给定的记忆条目拼一张图：节点是这些条目，边是它们之间的关系。
    ///
    /// - Parameters:
    ///   - entries: 节点来源（与记忆列表同一批）。
    ///   - relationshipLimit: 每个作用域最多取多少条关系。
    public func buildGraph(
        entries: [CAOMemorySummary],
        relationshipLimit: Int = 100
    ) throws -> CAOMemoryGraph {
        let nodes = entries.map { entry in
            CAOMemoryGraphNode(
                id: entry.key,
                label: entry.key,
                scope: entry.scope,
                scopeID: entry.scopeID,
                memoryType: entry.memoryType
            )
        }
        let nodeIDs = Set(nodes.map { $0.id })

        // 按 (scope, scope_id) 分组去查关系：服务端的关系接口按作用域分，
        // 一次查不到跨作用域的关系（本来也不该有跨作用域的边）。
        var groups: [(scope: String, scopeID: String?)] = []
        var seenGroups = Set<String>()
        for entry in entries {
            let marker = entry.scope + "|" + (entry.scopeID ?? "")
            if seenGroups.contains(marker) { continue }
            seenGroups.insert(marker)
            groups.append((entry.scope, entry.scopeID))
        }

        var edges: [CAOMemoryGraphEdge] = []
        var dropped = 0
        var scopeErrors: [String] = []
        var seenEdges = Set<String>()
        for group in groups {
            let relationships: [CAOMemoryRelationship]
            do {
                relationships = try listRelationships(
                    scope: group.scope,
                    scopeID: group.scopeID,
                    limit: relationshipLimit
                )
            } catch {
                // 一个作用域查不到关系不该让整张图挂掉：记下原因，继续画别的。
                scopeErrors.append(
                    group.scope + (group.scopeID.map { "/" + $0 } ?? "")
                        + "：" + Self.describe(error)
                )
                continue
            }
            for relationship in relationships {
                // 自环不算关系边。
                if relationship.sourceKey == relationship.targetKey {
                    dropped += 1
                    continue
                }
                // 只保留两端都在节点集合里的边（图上不出现指向列表外记忆的边）。
                guard nodeIDs.contains(relationship.sourceKey),
                      nodeIDs.contains(relationship.targetKey) else {
                    dropped += 1
                    continue
                }
                let marker = relationship.sourceKey + "\u{1}" + relationship.targetKey
                    + "\u{1}" + relationship.type
                if seenEdges.contains(marker) { continue }
                seenEdges.insert(marker)
                edges.append(
                    CAOMemoryGraphEdge(
                        source: relationship.sourceKey,
                        target: relationship.targetKey,
                        type: relationship.type,
                        origin: relationship.origin,
                        isStale: relationship.isStale
                    )
                )
            }
        }
        return CAOMemoryGraph(
            nodes: nodes,
            edges: edges,
            droppedEdgeCount: dropped,
            scopeErrors: scopeErrors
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

    /// 把错误翻成人话。
    public static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

// 里面只有不可变的值类型，可以跨线程用。
extension CAOMemoryGraphClient: Sendable {}

/// 一条记忆关系（GET /memory/relationships 的一行）。
///
/// 服务端这一行是「无正文」的：只有两端键、类型、来源、状态与时间戳，
/// 不含任何记忆内容。
public struct CAOMemoryRelationship: Equatable, Sendable {
    /// 关系 id。
    public let id: String
    /// 作用域。
    public let scope: String
    /// 作用域内的归属。global 没有。
    public let scopeID: String?
    /// 起点记忆键。
    public let sourceKey: String
    /// 终点记忆键。
    public let targetKey: String
    /// 关系类型。
    public let type: String
    /// 关系来源。
    public let origin: String
    /// 关系状态（active / rejected / deleted 等）。
    public let status: String
    /// 是否过期（服务端算出来的）。
    public let isStale: Bool

    public init(
        id: String,
        scope: String,
        scopeID: String?,
        sourceKey: String,
        targetKey: String,
        type: String,
        origin: String,
        status: String,
        isStale: Bool
    ) {
        self.id = id
        self.scope = scope
        self.scopeID = scopeID
        self.sourceKey = sourceKey
        self.targetKey = targetKey
        self.type = type
        self.origin = origin
        self.status = status
        self.isStale = isStale
    }

    /// 从一行 JSON 解析。缺两端键的行不算（没法连边）。
    public init?(json: [String: Any]) {
        let source = json["source_key"] as? String ?? ""
        let target = json["target_key"] as? String ?? ""
        guard !source.isEmpty, !target.isEmpty else { return nil }
        self.init(
            id: json["id"] as? String ?? "",
            scope: json["scope"] as? String ?? "",
            scopeID: json["scope_id"] as? String,
            sourceKey: source,
            targetKey: target,
            type: json["type"] as? String ?? "",
            origin: json["origin"] as? String ?? "",
            status: json["status"] as? String ?? "",
            isStale: json["stale"] as? Bool ?? false
        )
    }
}
