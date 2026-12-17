import Foundation

/// CAO fleet 的概况（GET /fleet/status 的一行）。
///
/// 字段与 CAO 2.5.5 的 /fleet/status 路由一一对应
/// （参考：src/cli_agent_orchestrator/api/main.py:12369 的 fleet_status_endpoint）：
/// - broker：worker broker 的地址（一个 port-forward 就能看到整个 fleet）。
/// - live：还在干活的 worker 数（服务端按 workload_present 数）。
/// - cleanup_pending：等着清理的 worker 数。
/// - states：租约状态的分布（state -> 个数）。
public struct CAOFleetStatus: Equatable, Sendable {
    /// worker broker 的地址。
    public let broker: String
    /// 还在干活的 worker 数。
    public let live: Int
    /// 等着清理的 worker 数。
    public let cleanupPending: Int
    /// 租约状态的分布。
    public let states: [String: Int]

    public init(broker: String, live: Int, cleanupPending: Int, states: [String: Int]) {
        self.broker = broker
        self.live = live
        self.cleanupPending = cleanupPending
        self.states = states
    }

    /// 从 GET /fleet/status 的正文解析。
    ///
    /// 形状不对（不是 JSON 对象、缺 live）时返回 nil：调用方负责给出明确错误，
    /// 不猜字段、不拿空值当 0。
    public init?(json: [String: Any]) {
        guard let live = json["live"] as? Int else { return nil }
        var states: [String: Int] = [:]
        if let raw = json["states"] as? [String: Any] {
            for (key, value) in raw {
                if let count = value as? Int {
                    states[key] = count
                } else if let count = value as? NSNumber {
                    states[key] = count.intValue
                }
            }
        }
        self.init(
            broker: json["broker"] as? String ?? "",
            live: live,
            cleanupPending: json["cleanup_pending"] as? Int ?? 0,
            states: states
        )
    }
}

/// fleet 里的一个 worker（GET /fleet/workers 的一行）。
///
/// 服务端只放行白名单里的字段（main.py 的 _FLEET_WORKER_FIELDS）：
/// worker_id、state、reason、agent_profile、provider、age_seconds、
/// workload_present、cleanup_pending、lease_tracked。缺的值是 null，App 显示成「未知」。
public struct CAOFleetWorker: Equatable, Sendable, Identifiable {
    /// worker 标识。
    public let workerID: String
    /// 租约状态（leased / running / settled / untracked 等）。
    public let state: String
    /// 状态的原因说明。
    public let reason: String?
    /// worker 用的 profile。
    public let agentProfile: String?
    /// worker 用的 provider。
    public let provider: String?
    /// 租约已经存在多久（秒）。
    public let ageSeconds: Int?
    /// 集群里还有没有这个 worker 的负载。
    public let workloadPresent: Bool
    /// 要不要清理。
    public let cleanupPending: Bool
    /// broker 的账本里有没有这条租约。
    public let leaseTracked: Bool

    public var id: String { workerID }

    public init(
        workerID: String,
        state: String,
        reason: String? = nil,
        agentProfile: String? = nil,
        provider: String? = nil,
        ageSeconds: Int? = nil,
        workloadPresent: Bool = false,
        cleanupPending: Bool = false,
        leaseTracked: Bool = false
    ) {
        self.workerID = workerID
        self.state = state
        self.reason = reason
        self.agentProfile = agentProfile
        self.provider = provider
        self.ageSeconds = ageSeconds
        self.workloadPresent = workloadPresent
        self.cleanupPending = cleanupPending
        self.leaseTracked = leaseTracked
    }

    /// 从 GET /fleet/workers 的一行解析。缺 worker_id 时返回 nil。
    public init?(json: [String: Any]) {
        guard let workerID = json["worker_id"] as? String, !workerID.isEmpty else { return nil }
        self.init(
            workerID: workerID,
            state: json["state"] as? String ?? "unknown",
            reason: json["reason"] as? String,
            agentProfile: json["agent_profile"] as? String,
            provider: json["provider"] as? String,
            ageSeconds: json["age_seconds"] as? Int,
            workloadPresent: json["workload_present"] as? Bool ?? false,
            cleanupPending: json["cleanup_pending"] as? Bool ?? false,
            leaseTracked: json["lease_tracked"] as? Bool ?? false
        )
    }

    /// 界面上显示的租约年龄（例如 42 秒）。没有就是空串。
    public var ageText: String {
        guard let ageSeconds else { return "" }
        return String(ageSeconds) + " 秒"
    }
}

/// 一次 fleet 快照：概况 + worker 列表。
public struct CAOFleetSnapshot: Equatable, Sendable {
    /// fleet 概况。
    public let status: CAOFleetStatus
    /// worker 列表。
    public let workers: [CAOFleetWorker]
    /// 这次读的是不是「连已结算的租约一起算」。
    public let includeSettled: Bool

    public init(status: CAOFleetStatus, workers: [CAOFleetWorker], includeSettled: Bool = false) {
        self.status = status
        self.workers = workers
        self.includeSettled = includeSettled
    }

    /// 一个 worker 都没有。
    ///
    /// 注意：fleet 真的存在、只是没有活着的 worker，这也是一种状态，
    /// 界面要明说「没有 worker」，不能当成错误，也不能当成空白。
    public var isWorkerListEmpty: Bool {
        workers.isEmpty
    }
}

/// fleet 页要呈现的状态。错误是明确的一态，不靠「什么都不画」表达。
public enum CAOFleetState: Equatable, Sendable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 读失败，带上人话错误说明（服务端自己的话 + 下一步）。
    case failed(String)
    /// 读到了。
    case loaded(CAOFleetSnapshot)

    /// 从「快照 + 错误 + 是否在加载」推出界面状态。
    ///
    /// 规则：
    /// - 有错误就是错误态（错误优先，能说清哪里坏了）；
    /// - 正在读且还没有快照是加载态；
    /// - 其余是内容态。
    public static func resolve(
        snapshot: CAOFleetSnapshot?,
        errorMessage: String?,
        isLoading: Bool
    ) -> CAOFleetState {
        if let errorMessage, !errorMessage.isEmpty {
            return .failed(errorMessage)
        }
        guard let snapshot else {
            return isLoading ? .loading : .idle
        }
        return .loaded(snapshot)
    }
}

/// 读 CAO 的 fleet 概况与 worker 列表。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
/// fleet 的两个路由都是只读的：GET /fleet/status 与 GET /fleet/workers。
public struct CAOFleetClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一次完整快照：先 GET /fleet/status，再 GET /fleet/workers。
    ///
    /// 两个路由都走同一个 broker，要么都通要么都不通，所以任一失败就整份按失败处理，
    /// 错误里带着服务端自己的说明。
    public func fetchSnapshot(includeSettled: Bool = false) throws -> CAOFleetSnapshot {
        let status = try fetchStatus()
        let workers = try fetchWorkers(includeSettled: includeSettled)
        return CAOFleetSnapshot(status: status, workers: workers, includeSettled: includeSettled)
    }

    /// GET /fleet/status：fleet 概况。
    public func fetchStatus() throws -> CAOFleetStatus {
        let result = try client.get("/fleet/status")
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO fleet 概况 GET " + client.url(for: "/fleet/status").absoluteString,
                usage: "GET /fleet/status 返回一个 JSON 对象，里面有 broker、live、cleanup_pending、states",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        guard let status = CAOFleetStatus(json: object) else {
            throw OperationError(
                location: "CAO fleet 概况 GET " + client.url(for: "/fleet/status").absoluteString,
                usage: "GET /fleet/status 返回一个 JSON 对象，里面有 broker、live、cleanup_pending、states",
                nextStep: "确认 cao-server 版本支持 fleet 路由（GET /fleet/status 存在），再点刷新重试",
                cause: "响应 JSON 里没有 live 字段：" + String(result.text.prefix(200))
            )
        }
        return status
    }

    /// GET /fleet/workers：worker 列表。
    ///
    /// - Parameter includeSettled: true 时带 all=true，连已经结算的租约一起列出来
    ///   （对应 CAO 命令行的 cao worker list --all）。
    public func fetchWorkers(includeSettled: Bool = false) throws -> [CAOFleetWorker] {
        // 查询参数要自己拼：CAOClient.url(for:) 走的是路径拼接，
        // 问号会被编码成 %3F，参数就丢了。
        let path = "/fleet/workers"
        var components = URLComponents(url: client.url(for: path), resolvingAgainstBaseURL: false)
        if includeSettled {
            components?.queryItems = [URLQueryItem(name: "all", value: "true")]
        }
        guard let url = components?.url else {
            throw OperationError(
                location: "CAO fleet worker 列表 GET " + client.url(for: path).absoluteString,
                usage: "GET /fleet/workers 返回一个 JSON 对象，里面有 broker 与 workers 数组",
                nextStep: "确认 cao-server 版本支持 fleet 路由，再点刷新重试",
                cause: "拼不出请求地址"
            )
        }
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO fleet worker 列表 GET " + client.url(for: path).absoluteString,
                usage: "GET /fleet/workers 返回一个 JSON 对象，里面有 broker 与 workers 数组",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let rows = object["workers"] as? [[String: Any]] ?? []
        return rows.compactMap { CAOFleetWorker(json: $0) }
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOFleetClient: Sendable {}

/// fleet 的错误翻成人话。界面与检查用的是同一套规则。
public enum CAOFleetMessage {
    /// 把错误变成一句能直接给人看的话。
    ///
    /// fleet 接口不可用时（最常见是没部署 fleet，cao-server 回 503），
    /// 话里必须带上服务端自己的说明与下一步，不能只显示空白。
    public static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError {
            let code = caoError.statusCode.map { String($0) } ?? "无状态码"
            let detail = caoError.detail.isEmpty ? "服务端没有给出错误说明" : caoError.detail
            return "读不到 fleet（HTTP " + code + "）：" + detail
                + "。下一步：确认 cao-server 配了 CAO_ELASTIC_BROKER_URL 与 CAO_ELASTIC_BROKER_TOKEN；"
                + "本机没部署 fleet 时，这个页面会一直显示这条说明。"
        }
        if let operationError = error as? OperationError {
            return "读不到 fleet：" + operationError.description
        }
        return "读不到 fleet：" + String(describing: error)
    }
}
