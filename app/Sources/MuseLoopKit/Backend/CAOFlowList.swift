import Foundation

/// flow 名的合法形状（与服务端同一套规则）。
///
/// CAO 的 flow_service.add_flow 用 `^[A-Za-z0-9_-]{1,64}$` 校验名字：
/// **只认 ASCII** 的字母、数字、下划线与短横线，最长 64 个。
/// 客户端与服务端用同一个判断，免得客户端放行、服务端才拒
/// （服务端先写定义文件再登记，拒绝时那个文件会留在磁盘上）。
public enum CAOFlowName {
    /// 名字里允许的字符集：A-Z a-z 0-9 _ -
    public static let allowedCharacters: CharacterSet = {
        var set = CharacterSet()
        set.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        return set
    }()

    /// 名字最长多少个字符。
    public static let maxLength = 64

    /// 名字合不合法。
    ///
    /// 长度按 Swift 的 count 数（名字只含 ASCII，一个字符就是一个码点，
    /// 与服务端按码点计的结果一致）。
    public static func isValid(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= maxLength else { return false }
        return name.unicodeScalars.allSatisfy { allowedCharacters.contains($0) }
    }
}

/// 一个 flow（按时间表自动触发的 agent 流程），对应 CAO 后端的 Flow 模型。
///
/// 一个 flow 有这些事实：叫什么、按什么时间表跑、用哪个 profile 与 provider、
/// 现在是不是开着、上次什么时候跑的、下次什么时候跑。
public struct CAOFlow: Equatable, Sendable, Identifiable {
    /// flow 名（路由里用的裸名）。
    public let name: String
    /// 定义文件在本机的路径。
    public let filePath: String
    /// 时间表（cron 表达式，五段）。
    public let schedule: String
    /// 跑的时候用哪个 profile。
    public let agentProfile: String
    /// 跑的时候用哪个 provider。
    public let provider: String
    /// 可选的 Kiro 引擎（v2/v3）。没有就是 nil。
    public let engine: String?
    /// 可选的判定脚本路径。空就是无条件执行。
    public let script: String
    /// 上次运行时间（ISO-8601 原文）。没跑过就没有。
    public let lastRun: String?
    /// 下次运行时间（ISO-8601 原文）。
    public let nextRun: String?
    /// 现在是不是开着。关着的 flow 不会被时间表触发。
    public let enabled: Bool
    /// 提示词正文。CAO 读文件补上的，列表里也有。
    public let promptTemplate: String?

    public var id: String { name }

    public init(
        name: String,
        filePath: String = "",
        schedule: String = "",
        agentProfile: String = "",
        provider: String = "",
        engine: String? = nil,
        script: String = "",
        lastRun: String? = nil,
        nextRun: String? = nil,
        enabled: Bool = true,
        promptTemplate: String? = nil
    ) {
        self.name = name
        self.filePath = filePath
        self.schedule = schedule
        self.agentProfile = agentProfile
        self.provider = provider
        self.engine = engine
        self.script = script
        self.lastRun = lastRun
        self.nextRun = nextRun
        self.enabled = enabled
        self.promptTemplate = promptTemplate
    }

    /// 从 GET /flows 的一行（或 GET /flows/{name} 的正文）解析。缺 name 时这一行不算。
    public init?(json: [String: Any]) {
        let name = json["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }
        self.init(
            name: name,
            filePath: json["file_path"] as? String ?? "",
            schedule: json["schedule"] as? String ?? "",
            agentProfile: json["agent_profile"] as? String ?? "",
            provider: json["provider"] as? String ?? "",
            engine: json["engine"] as? String,
            script: json["script"] as? String ?? "",
            lastRun: json["last_run"] as? String,
            nextRun: json["next_run"] as? String,
            enabled: json["enabled"] as? Bool ?? true,
            promptTemplate: json["prompt_template"] as? String
        )
    }

    /// 状态的中文标签。
    public var enabledDisplayName: String {
        enabled ? "已启用" : "已停用"
    }
}

/// flow 列表界面要呈现的状态。空态、错误态都是明确的一态。
public enum CAOFlowListState: Equatable, Sendable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 一个 flow 都没有。
    case empty
    /// 读失败，带上人话错误说明。
    case failed(String)
    /// 读到了。
    case loaded([CAOFlow])

    /// 从「列表 + 错误 + 是否在加载」推出界面状态。
    public static func resolve(
        flows: [CAOFlow]?,
        errorMessage: String?,
        isLoading: Bool
    ) -> CAOFlowListState {
        if let errorMessage, !errorMessage.isEmpty {
            return .failed(errorMessage)
        }
        guard let flows else {
            return isLoading ? .loading : .idle
        }
        if flows.isEmpty {
            return .empty
        }
        return .loaded(flows)
    }
}

/// 读 flow 列表，并启用、停用、立即运行、创建与删除 flow。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOFlowListClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    // MARK: - 读

    /// GET /flows：所有 flow。
    public func fetchFlows() throws -> [CAOFlow] {
        let result = try client.get("/flows")
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO flow 列表 GET " + client.url(for: "/flows").absoluteString,
                usage: "GET /flows 返回一个 JSON 数组，每行是一个 flow",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOFlow(json: $0) }
    }

    /// GET /flows/{name}：单个 flow。
    public func fetchFlow(name: String) throws -> CAOFlow {
        let bare = try validatedName(name)
        let result = try client.get("/flows/" + bare)
        guard let object = result.jsonObject, let flow = CAOFlow(json: object) else {
            throw OperationError(
                location: "CAO flow 单条 GET /flows/" + bare,
                usage: "GET /flows/{name} 返回一个 flow 对象",
                nextStep: "点刷新重试；若 flow 已被删掉，列表里也不会再有它",
                cause: "响应正文里没有可解析的 flow：" + String(result.text.prefix(200))
            )
        }
        return flow
    }

    // MARK: - 写

    /// POST /flows：建一个 flow（201）。
    ///
    /// CAO 会写一个 `<name>.flow.md` 定义文件并登记到数据库。
    ///
    /// provider 留空时**不传这个键**，理由是「服务端只在字段缺失时才用自己的默认值」
    /// （CreateFlowRequest.provider 的默认值 kiro_cli 只在键缺失时生效；显式传一个值
    /// 走的是校验，不是默认值）。把「不传这个键」当成拿到服务端的默认 provider 的
    /// 唯一办法，两种情况下都不会错：
    /// - 传空串在 CAO 2.5.5 上会被 CreateFlowRequest 的 validate_not_empty 拒掉
    ///   （HTTP 422，detail: provider must not be empty），请求根本到不了 add_flow；
    /// - 就算某一版没有这条非空校验，add_flow 读 frontmatter 时用的是
    ///   `metadata.get("provider", DEFAULT_PROVIDER)` —— 键存在但值是空串时取到的
    ///   仍是空串，会原样落库成一个 provider 为空的 flow（那个键缺失才给默认值）。
    /// CAO Web UI 也是这么做的：下拉里选了第一个装好的 provider 就带上，没选就整个键不传
    /// （web/src/components/FlowsPanel.tsx 的 `provider: provider || undefined`）。
    public func createFlow(
        name: String,
        schedule: String,
        agentProfile: String,
        provider: String,
        promptTemplate: String
    ) throws -> CAOFlow {
        let bare = try validatedName(name)
        var payload: [String: Any] = [
            "name": bare,
            "schedule": schedule,
            "agent_profile": agentProfile,
            "prompt_template": promptTemplate
        ]
        let bareProvider = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        if !bareProvider.isEmpty {
            payload["provider"] = bareProvider
        }
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/flows"),
            json: payload
        )
        guard let object = result.jsonObject, let flow = CAOFlow(json: object) else {
            throw OperationError(
                location: "CAO flow 创建 POST " + client.url(for: "/flows").absoluteString,
                usage: "POST /flows 返回刚建好的 flow",
                nextStep: "确认名字、时间表与 profile 都填对了，再建一次",
                cause: "响应正文里没有可解析的 flow：" + String(result.text.prefix(200))
            )
        }
        return flow
    }

    /// DELETE /flows/{name}：删掉一个 flow。
    ///
    /// 注意：CAO 这一步只删数据库里的登记，定义文件 `<name>.flow.md` 留在磁盘上。
    public func deleteFlow(name: String) throws {
        let bare = try validatedName(name)
        _ = try client.request(method: "DELETE", url: client.url(for: "/flows/" + bare))
    }

    /// POST /flows/{name}/enable：启用 flow（会重算下次运行时间）。
    public func enableFlow(name: String) throws {
        let bare = try validatedName(name)
        _ = try client.request(method: "POST", url: client.url(for: "/flows/" + bare + "/enable"))
    }

    /// POST /flows/{name}/disable：停用 flow。
    public func disableFlow(name: String) throws {
        let bare = try validatedName(name)
        _ = try client.request(method: "POST", url: client.url(for: "/flows/" + bare + "/disable"))
    }

    /// POST /flows/{name}/run：立即运行一次 flow。
    ///
    /// 这一步会真起一个 agent 流程（CAO 建一个 cao-flow-&lt;name&gt; 的 CAO session），
    /// 所以要等 provider 初始化完：超时预算按服务端 provider_init_timeout 推，
    /// 与建 session 用的是同一套算法（CAOSessionCreator.createBudgetSeconds）。
    ///
    /// 返回值是 CAO 给的 executed：false 表示这次没真跑（比如判定脚本说不用跑）。
    public func runFlow(name: String) throws -> Bool {
        let bare = try validatedName(name)
        let budget = CAOSessionCreator(client: client).createBudgetSeconds()
        let result = try client.withTimeout(budget).request(
            method: "POST",
            url: client.url(for: "/flows/" + bare + "/run")
        )
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO flow 立即运行 POST /flows/" + bare + "/run",
                usage: "POST /flows/{name}/run 返回 {executed}",
                nextStep: "稍后点刷新看这个 flow 的上次运行时间有没有变",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return object["executed"] as? Bool ?? false
    }

    // MARK: - 内部实现

    /// 校验 flow 名。CAO 只认字母、数字、下划线与短横线（名字会变成文件名）。
    ///
    /// 字符集与长度都对齐 CAO：flow_service.add_flow 的规则是
    /// `^[A-Za-z0-9_-]{1,64}$` —— **只认 ASCII**（不是「Unicode 里的字母数字」）。
    /// 之前客户端用的是 CharacterSet.alphanumerics，它把中文、café 的 é、数学字母
    /// 都算成「字母数字」，这些名字过了客户端那道关，服务端却按 ASCII 规则拒掉
    /// （POST /flows 回 404，detail: Invalid flow name ...），而且服务端是先写
    /// `<name>.flow.md` 再登记，失败时那个定义文件会留在磁盘上。
    /// 改成与服务端同一套规则（逐个 ASCII 码点比），客户端与服务端就不会有分歧。
    ///
    /// 长度也是同一个数：名字只含 ASCII，一个字符就是一个码点，
    /// Swift 的 count（字素簇）与服务端按码点计的结果完全一致，没有差 1 的边界。
    private func validatedName(_ name: String) throws -> String {
        let bare = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bare.isEmpty else {
            throw OperationError(
                location: "CAO flow 操作",
                usage: "flow 名不能为空",
                nextStep: "在 flow 列表里选一个再操作",
                cause: "没有选中 flow"
            )
        }
        let allowed = CAOFlowName.allowedCharacters
        guard bare.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw OperationError(
                location: "CAO flow 操作",
                usage: "flow 名只含 ASCII 字母、数字、下划线与短横线",
                nextStep: "换一个名字再试",
                cause: "flow 名里有 CAO 不认的字符（CAO 只认 A-Z a-z 0-9 _ -）：" + bare
            )
        }
        guard bare.count <= 64 else {
            throw OperationError(
                location: "CAO flow 操作",
                usage: "flow 名最长 64 个字符（CAO 的规则是 ^[A-Za-z0-9_-]{1,64}$）",
                nextStep: "换一个短一点的名字再试",
                cause: "flow 名有 " + String(bare.count) + " 个字符，超过 64 个"
            )
        }
        return bare
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOFlowListClient: Sendable {}
