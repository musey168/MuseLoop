import Foundation

/// 关系图导出的结果（POST /graph/{provider}/export 的返回）。
///
/// 服务端把图画成 Obsidian vault：每个节点一个 Markdown 笔记，
/// 出边写成 `[[目标]]` 链接。落盘在服务端本机的
/// `CAO_GRAPH_EXPORT_ROOT`（默认 `~/.aws/cli-agent-orchestrator/graph-exports`）下面。
public struct CAOMemoryGraphExportResult: Equatable, Sendable {
    /// 服务端用的 sink（这里是 obsidian）。
    public let sink: String
    /// vault 目录名（相对导出根目录）。
    public let dest: String
    /// 写出去的笔记文件（服务端本机的绝对路径）。
    public let writtenFiles: [String]

    public init(sink: String, dest: String, writtenFiles: [String]) {
        self.sink = sink
        self.dest = dest
        self.writtenFiles = writtenFiles
    }
}

/// 把记忆关系图导出成 Obsidian vault。
///
/// 口径与 CAO Web UI 2.5.5 的 MemoryGraphView 一致：
/// - 走同一个服务端路由 `POST /graph/memory/export`，
///   body 是 `{sink: "obsidian", dest: "<相对目录名>", options: {}}`；
/// - `dest` 是**相对**目录名，服务端把它关在导出根目录里
///   （绝对路径会被拒），所以这里也只收一个目录名。
///
/// 所有 HTTP 都走 CAOTransport 这一个出口（经由 CAOClient）。
public struct CAOMemoryGraphExportClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 把某个作用域的关系图导出成 Obsidian vault。
    ///
    /// - Parameters:
    ///   - scope: 作用域（global 或 project）。私有作用域服务端不导出。
    ///   - scopeID: 作用域内的归属（project 必填）。
    ///   - dest: vault 目录名（相对导出根目录，不能是绝对路径）。
    public func exportObsidian(
        scope: String,
        scopeID: String? = nil,
        dest: String
    ) throws -> CAOMemoryGraphExportResult {
        let bareScope = scope.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !bareScope.isEmpty else {
            throw OperationError(
                location: "CAO 关系图导出 POST /graph/memory/export",
                usage: "导出关系图要给出作用域（global 或 project）",
                nextStep: "先在记忆面板里选一个作用域，再点导出到 Obsidian",
                cause: "没有选作用域"
            )
        }
        let vaultName = try Self.validatedDest(dest)
        var items: [URLQueryItem] = [URLQueryItem(name: "scope", value: bareScope)]
        if let scopeID, !scopeID.isEmpty {
            items.append(URLQueryItem(name: "scope_id", value: scopeID))
        }
        var components = URLComponents(
            url: client.url(for: "/graph/memory/export"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = items
        guard let url = components?.url else {
            throw OperationError(
                location: "CAO 关系图导出 POST /graph/memory/export",
                usage: "查询参数拼不出合法地址",
                nextStep: "改完作用域再点一次导出",
                cause: "查询参数编不出合法地址"
            )
        }
        let body: [String: Any] = [
            "sink": "obsidian",
            "dest": vaultName,
            "options": [String: Any]()
        ]
        let result = try client.request(method: "POST", url: url, json: body)
        guard let row = result.jsonObject else {
            throw OperationError(
                location: "CAO 关系图导出 POST " + url.absoluteString,
                usage: "导出成功时服务端返回 JSON（written_files / sink / dest）",
                nextStep: "确认 cao-server 正常，再点一次导出",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return CAOMemoryGraphExportResult(
            sink: row["sink"] as? String ?? "obsidian",
            dest: row["dest"] as? String ?? vaultName,
            writtenFiles: row["written_files"] as? [String] ?? []
        )
    }

    /// 校验 vault 目录名。
    ///
    /// 服务端把 `dest` 关在导出根目录里，客户端这层先自己挡一道：
    /// 只收一个目录名（不含路径分隔符、不含 `..`），
    /// 免得把一个绝对路径发出去再被服务端拒（报错信息对用户没有帮助）。
    static func validatedDest(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OperationError(
                location: "CAO 关系图导出 POST /graph/memory/export",
                usage: "vault 目录名不能是空的",
                nextStep: "给 vault 起个名字（比如 museloop-global-vault）再导出",
                cause: "vault 目录名是空的"
            )
        }
        guard !trimmed.hasPrefix("/"),
              !trimmed.contains(".."),
              !trimmed.contains("/") else {
            throw OperationError(
                location: "CAO 关系图导出 POST /graph/memory/export",
                usage: "vault 目录名是相对的一层目录名，不能带路径分隔符",
                nextStep: "改成类似 museloop-global-vault 这样的名字",
                cause: "vault 目录名不合法：" + trimmed
            )
        }
        return trimmed
    }

    /// 把错误翻成人话。
    public static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

/// 导出作用域的判定（纯逻辑，界面与检查共用一份）。
///
/// 导出到 Obsidian 是服务端按**一个**作用域投影的，
/// 所以作用域必须跟加载这张图时用的一致：
/// - 指定了作用域过滤：就用它；
/// - 没指定而图里混了多个作用域：说不准，返回 nil（不猜）。
public enum CAOMemoryExportScope {
    /// 从这一批条目里定出「这张图属于哪个作用域」。
    ///
    /// - Parameters:
    ///   - entries: 这批条目（图的节点来源）。
    ///   - filterScope: 加载时用的作用域过滤（空 = 没过滤）。
    /// - Returns: 作用域与归属；说不准时返回 nil。
    public static func resolve(
        entries: [CAOMemorySummary],
        filterScope: String
    ) -> (scope: String, scopeID: String?)? {
        let wanted = filterScope.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let scoped = wanted.isEmpty
            ? entries
            : entries.filter { $0.scope.lowercased() == wanted }
        guard let first = scoped.first else { return nil }
        if wanted.isEmpty {
            // 没指定作用域时，图里混了几个作用域就不能猜。
            let scopes = Set(scoped.map { $0.scope.lowercased() })
            guard scopes.count == 1 else { return nil }
        }
        return (first.scope, first.scopeID)
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOMemoryGraphExportClient: Sendable {}
