import Foundation

/// 建一个 CAO session 的请求参数。
///
/// 对应 POST /sessions 的查询参数：agent_profile 必填，其余可选。
public struct CAOSessionCreateRequest: Equatable, Sendable {
    /// profile 名（必填）：决定 terminal 的角色、模型与工具。
    public var agentProfile: String
    /// provider 名（命令行适配层）。空表示由 CAO 自己挑。
    public var provider: String
    /// 模型覆盖。空表示用 profile 或 provider 的默认模型。
    public var model: String?
    /// session 名。空表示由 CAO 生成。
    public var sessionName: String?
    /// 工作目录。
    public var workingDirectory: String?

    public init(
        agentProfile: String,
        provider: String = "",
        model: String? = nil,
        sessionName: String? = nil,
        workingDirectory: String? = nil
    ) {
        self.agentProfile = agentProfile
        self.provider = provider
        self.model = model
        self.sessionName = sessionName
        self.workingDirectory = workingDirectory
    }

    /// 查询参数（空值不带）。与 POST /sessions 的契约一一对应。
    public var queryItems: [URLQueryItem] {
        var items = [URLQueryItem(name: "agent_profile", value: agentProfile)]
        if !provider.isEmpty {
            items.append(URLQueryItem(name: "provider", value: provider))
        }
        if let model, !model.isEmpty {
            items.append(URLQueryItem(name: "model", value: model))
        }
        if let sessionName, !sessionName.isEmpty {
            items.append(URLQueryItem(name: "session_name", value: sessionName))
        }
        if let workingDirectory, !workingDirectory.isEmpty {
            items.append(URLQueryItem(name: "working_directory", value: workingDirectory))
        }
        return items
    }
}

/// 建成的 CAO session（POST /sessions 返回的 Terminal 里我们关心的部分）。
public struct CAOCreatedSession: Equatable, Sendable {
    /// 建出来的那个 terminal 的 id（8 位十六进制）。
    public let terminalID: String
    /// 它所在的 CAO session 名。
    public let sessionName: String
    /// 用的 profile。
    public let agentProfile: String
    /// 用的 provider。
    public let provider: String
    /// 用的模型（CAO 回报的原文）。
    public let model: String?
    /// CAO 说 provider 有没有认这个模型（true/false/没报就是没报）。
    public let modelHonored: Bool?

    public init(
        terminalID: String,
        sessionName: String,
        agentProfile: String,
        provider: String,
        model: String? = nil,
        modelHonored: Bool? = nil
    ) {
        self.terminalID = terminalID
        self.sessionName = sessionName
        self.agentProfile = agentProfile
        self.provider = provider
        self.model = model
        self.modelHonored = modelHonored
    }
}

/// 建 CAO session。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
/// 超时不是写死的：按服务端 provider_init_timeout 推预算（照抄 CAO Web UI 的算法），
/// 否则 provider 初始化慢一点就会被误判成失败。
public struct CAOSessionCreator {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读不到 provider_init_timeout 时的兜底预算（秒）。
    ///
    /// 90 秒是 CAO Web UI 在读不到 /health 时的同一兜底值。
    public static let fallbackBudgetSeconds: TimeInterval = 90

    /// 建一个 session。成功返回建出来的 terminal。
    ///
    /// - 失败时：服务端返回非 2xx 抛 CAOError（带状态码与可读 detail）；
    ///   连不上或超时抛 OperationError（四件套齐全）。
    public func create(_ request: CAOSessionCreateRequest) throws -> CAOCreatedSession {
        let profile = request.agentProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !profile.isEmpty else {
            throw OperationError(
                location: "新建 CAO session POST /sessions",
                usage: "POST /sessions 必须带 agent_profile（选一个 profile）",
                nextStep: "在新建界面里选一个 profile 再试",
                cause: "没有选 profile"
            )
        }

        let budget = createBudgetSeconds()
        var components = URLComponents(
            url: client.url(for: "/sessions"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = request.queryItems
        guard let url = components?.url else {
            throw OperationError(
                location: "新建 CAO session POST /sessions",
                usage: "POST /sessions 的查询参数拼成 URL",
                nextStep: "检查 profile、provider、session 名的字符，改完再试",
                cause: "查询参数拼不出合法地址"
            )
        }

        // 建 session 要等服务端把 provider 初始化完，预算按 provider_init_timeout 推。
        let result = try client.withTimeout(budget).request(method: "POST", url: url)
        guard let object = result.jsonObject,
              let terminalID = object["id"] as? String,
              !terminalID.isEmpty else {
            throw OperationError(
                location: "新建 CAO session POST " + url.absoluteString,
                usage: "POST /sessions 返回一个 Terminal 对象，里面有 id 与 session_name",
                nextStep: "确认 cao-server 版本支持 POST /sessions，再试一次",
                cause: "响应正文里没有 terminal id：" + String(result.text.prefix(200))
            )
        }
        let sessionName = object["session_name"] as? String ?? ""
        let model = object["model"] as? String
        return CAOCreatedSession(
            terminalID: terminalID,
            sessionName: sessionName,
            agentProfile: object["agent_profile"] as? String ?? profile,
            provider: object["provider"] as? String ?? request.provider,
            model: (model?.isEmpty ?? true) ? nil : model,
            modelHonored: object["model_honored"] as? Bool
        )
    }

    /// 建 session 的超时预算（秒）。
    ///
    /// 算法照抄 CAO Web UI 的 initAllowance：取服务端 provider_init_timeout 推出的
    /// 几种初始化形状里最长的那个，再加上 60 秒投递确认余量。
    /// 读不到 /health 就用 90 秒兜底。
    public func createBudgetSeconds() -> TimeInterval {
        let timeout: Int
        do {
            timeout = try client.withTimeout(5).health().providerInitTimeout
        } catch {
            return Self.fallbackBudgetSeconds
        }
        return Self.budgetSeconds(providerInitTimeout: timeout)
    }

    /// 给定服务端 provider_init_timeout（秒）时的创建预算（秒）。
    public static func budgetSeconds(providerInitTimeout t: Int) -> TimeInterval {
        let seconds = Double(t)
        let bound = max(
            4 * seconds,
            10 + 2 * max(180, seconds),
            seconds + 2 * max(120, seconds)
        )
        return bound.rounded(.down) + 60
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOSessionCreator: Sendable {}
