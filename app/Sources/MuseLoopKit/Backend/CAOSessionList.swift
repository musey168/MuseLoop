import Foundation

/// CAO terminal 的原生状态。
///
/// 取值与 CAO 后端的 TerminalStatus 一致（unknown / idle / processing /
/// completed / waiting_user_answer / error），另外兼容复刻基准里的 stopped。
/// 状态由 herdr-core 的原生状态映射而来，App 不解析屏幕内容去猜。
public enum CAOTerminalStatus: String, CaseIterable, Sendable {
    case unknown
    case idle
    case processing
    case completed
    case waitingUserAnswer = "waiting_user_answer"
    case error
    case stopped

    /// 从 CAO 返回的原始字符串解析。认不出的值一律当未知，不猜。
    public init(raw: String?) {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty,
              let value = CAOTerminalStatus(rawValue: raw) else {
            self = .unknown
            return
        }
        self = value
    }

    /// 界面上的中文标签。
    public var displayName: String {
        switch self {
        case .idle: return "空闲"
        case .processing: return "在干活"
        case .completed: return "已完成"
        case .waitingUserAnswer: return "等回答"
        case .error: return "出错"
        case .stopped: return "已停止"
        case .unknown: return "未知"
        }
    }

    /// 这个状态是不是「这个 terminal 还在干活」。
    public var isActive: Bool {
        self == .processing || self == .waitingUserAnswer
    }
}

/// 一个 CAO session 的摘要（GET /sessions 的一行）。
public struct CAOSessionSummary: Equatable, Sendable, Identifiable {
    /// session 标识。
    public let id: String
    /// session 名（也是路由里用的名字）。
    public let name: String
    /// session 状态，例如 active。
    public let status: String
    /// 发起这个 session 的 profile。
    public let agentProfile: String?
    /// 工作目录。
    public let workingDirectory: String?

    public init(
        id: String,
        name: String,
        status: String,
        agentProfile: String? = nil,
        workingDirectory: String? = nil
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.agentProfile = agentProfile
        self.workingDirectory = workingDirectory
    }

    /// 从 GET /sessions 的一行解析。缺 name 时用 id 兜底。
    public init?(json: [String: Any]) {
        let name = json["name"] as? String ?? ""
        let id = json["id"] as? String ?? name
        guard !name.isEmpty || !id.isEmpty else { return nil }
        self.init(
            id: id,
            name: name.isEmpty ? id : name,
            status: json["status"] as? String ?? "unknown",
            agentProfile: json["agent_profile"] as? String,
            workingDirectory: json["working_directory"] as? String
        )
    }
}

/// 一个 terminal 的摘要（GET /sessions/{name} 里的一行）。
public struct CAOTerminalSummary: Equatable, Sendable, Identifiable {
    /// CAO 的 terminal 标识（8 位十六进制）。
    public let id: String
    /// 所属 CAO session 名。
    public let sessionName: String
    /// CAO 的窗口名（hc 后端下 tmux_window 存的就是它）。
    public let windowName: String?
    /// provider（命令行适配层）名。
    public let provider: String
    /// profile 名。
    public let agentProfile: String
    /// 人给的说明。
    public let description: String?
    /// 用的模型。
    public let model: String?
    /// 工作目录。
    public let workingDirectory: String?
    /// 最后活跃时间（ISO-8601 原文）。
    public let lastActive: String?
    /// 待处理收件箱消息数。
    public let pendingInboxCount: Int
    /// 原生状态：直接来自 CAO（它源自 herdr-core 的原生状态）。
    public let status: CAOTerminalStatus

    public init(
        id: String,
        sessionName: String,
        windowName: String? = nil,
        provider: String,
        agentProfile: String,
        description: String? = nil,
        model: String? = nil,
        workingDirectory: String? = nil,
        lastActive: String? = nil,
        pendingInboxCount: Int = 0,
        status: CAOTerminalStatus = .unknown
    ) {
        self.id = id
        self.sessionName = sessionName
        self.windowName = windowName
        self.provider = provider
        self.agentProfile = agentProfile
        self.description = description
        self.model = model
        self.workingDirectory = workingDirectory
        self.lastActive = lastActive
        self.pendingInboxCount = pendingInboxCount
        self.status = status
    }

    /// 从 session 详情里的一行解析。
    public init?(json: [String: Any], fallbackSessionName: String) {
        guard let id = json["id"] as? String, !id.isEmpty else { return nil }
        let sessionName = json["tmux_session"] as? String ?? fallbackSessionName
        self.init(
            id: id,
            sessionName: sessionName,
            windowName: json["tmux_window"] as? String,
            provider: json["provider"] as? String ?? "",
            agentProfile: json["agent_profile"] as? String ?? "default",
            description: json["description"] as? String,
            model: json["model"] as? String,
            workingDirectory: json["working_directory"] as? String,
            lastActive: json["last_active"] as? String,
            pendingInboxCount: json["pending_inbox_count"] as? Int ?? 0,
            status: CAOTerminalStatus(raw: json["status"] as? String)
        )
    }
}

/// 一次「session 与 terminal 列表」的完整快照。
public struct CAOSessionListSnapshot: Equatable, Sendable {
    /// 所有 CAO session。
    public let sessions: [CAOSessionSummary]
    /// 所有 terminal（跨 session 汇总，顺序按 session 再按 CAO 返回顺序）。
    public let terminals: [CAOTerminalSummary]

    public init(sessions: [CAOSessionSummary], terminals: [CAOTerminalSummary]) {
        self.sessions = sessions
        self.terminals = terminals
    }

    /// 一个 session 名下的 terminal。
    public func terminals(inSession name: String) -> [CAOTerminalSummary] {
        terminals.filter { $0.sessionName == name }
    }

    /// 是不是没有任何 session（空态）。
    public var isEmpty: Bool {
        sessions.isEmpty
    }
}

/// 列表界面要呈现的状态。空态、错误态都是明确的一态，不靠「什么都不画」表达。
public enum CAOSessionListState: Equatable, Sendable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 一个 CAO session 都没有。
    case empty
    /// 读失败，带上人话错误说明。
    case failed(String)
    /// 读到了。
    case loaded(CAOSessionListSnapshot)

    /// 从「快照 + 错误 + 是否在加载」推出界面状态。
    ///
    /// 规则：
    /// - 有错误就是错误态（错误优先，能说清哪里坏了）；
    /// - 正在读且还没有快照是加载态；
    /// - 读到的快照里没有 session 是空态；
    /// - 其余是内容态。
    public static func resolve(
        snapshot: CAOSessionListSnapshot?,
        errorMessage: String?,
        isLoading: Bool
    ) -> CAOSessionListState {
        if let errorMessage, !errorMessage.isEmpty {
            return .failed(errorMessage)
        }
        guard let snapshot else {
            return isLoading ? .loading : .idle
        }
        if snapshot.isEmpty {
            return .empty
        }
        return .loaded(snapshot)
    }
}

/// 读 CAO 的 session 与 terminal 列表。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
/// 状态不解析屏幕内容，只用 CAO 返回的 status 字段（它源自 herdr-core 的原生状态）。
public struct CAOSessionListClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一次完整快照：先 GET /sessions，再对每个 session 读 GET /sessions/{name}。
    ///
    /// - 每个 session 的 terminal 列表与原生状态来自 GET /sessions/{name}，
    ///   因为 GET /sessions/{name}/terminals 不带 status 字段（status 是空）。
    /// - 某个 session 在读的过程中没了（404）就跳过它，不让整份列表失败。
    /// - 其他 session 读失败时保留已经读到的部分，并把错误带出去。
    public func fetchSnapshot() throws -> CAOSessionListSnapshot {
        let sessions = try fetchSessions()
        var terminals: [CAOTerminalSummary] = []
        var failures: [String] = []
        for session in sessions {
            do {
                terminals.append(contentsOf: try fetchTerminals(inSession: session.name))
            } catch let error as CAOError where error.statusCode == 404 {
                // session 在读的过程中被删了：跳过，不算失败。
                continue
            } catch {
                failures.append(session.name + "：" + describe(error))
            }
        }
        if terminals.isEmpty, !failures.isEmpty, !sessions.isEmpty {
            // 一个 terminal 都没读到，而且有明确的失败原因：整份列表按失败处理。
            throw CAOError(
                statusCode: nil,
                detail: failures.joined(separator: "\n"),
                operationError: OperationError(
                    location: "读取 CAO session 列表 " + client.baseURL.absoluteString,
                    usage: "GET /sessions 列出所有 session，GET /sessions/{name} 给出该 session 的 terminal 与原生状态",
                    nextStep: "先看 cao-server 是否正常（curl -s " + client.baseURL.absoluteString + "/health），恢复后点刷新重试",
                    cause: failures.joined(separator: "；")
                )
            )
        }
        return CAOSessionListSnapshot(sessions: sessions, terminals: terminals)
    }

    /// GET /sessions：所有 CAO session。
    public func fetchSessions() throws -> [CAOSessionSummary] {
        let result = try client.get("/sessions")
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO 会话列表 GET " + client.url(for: "/sessions").absoluteString,
                usage: "GET /sessions 返回一个 JSON 数组",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOSessionSummary(json: $0) }
    }

    /// GET /sessions/{name}：该 session 的 terminal 与原生状态。
    public func fetchTerminals(inSession name: String) throws -> [CAOTerminalSummary] {
        let result = try client.get("/sessions/" + name)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO session 详情 GET " + client.url(for: "/sessions/" + name).absoluteString,
                usage: "GET /sessions/{name} 返回 {session, terminals} 对象",
                nextStep: "确认 session 名 " + name + " 还在（GET /sessions），恢复后点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let rows = object["terminals"] as? [[String: Any]] ?? []
        return rows.compactMap { CAOTerminalSummary(json: $0, fallbackSessionName: name) }
    }

    /// 把错误翻成人话。
    private func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOSessionListClient: Sendable {}
