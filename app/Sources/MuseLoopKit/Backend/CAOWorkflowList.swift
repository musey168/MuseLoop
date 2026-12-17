import Foundation

/// 一个 workflow 定义（GET /workflows 的一行）。
///
/// 对应 CAO 后端的 WorkflowIndexRow：这是「有哪些 workflow」，不是「跑了哪些」。
public struct CAOWorkflowDefinition: Equatable, Sendable, Identifiable {
    /// workflow 名（路由里用的裸名）。
    public let name: String
    /// 定义文件在本机的路径。
    public let sourcePath: String
    /// 形态：脚本（script）或声明式（sequential 等）。
    public let mode: String
    /// 步数。脚本型 workflow 没有步数，CAO 给 null。
    public let stepCount: Int?
    /// 人写的说明。
    public let description: String
    /// 收录进索引的时间（ISO-8601 原文）。
    public let indexedAt: String

    public var id: String { name }

    public init(
        name: String,
        sourcePath: String,
        mode: String,
        stepCount: Int? = nil,
        description: String = "",
        indexedAt: String = ""
    ) {
        self.name = name
        self.sourcePath = sourcePath
        self.mode = mode
        self.stepCount = stepCount
        self.description = description
        self.indexedAt = indexedAt
    }

    /// 从 GET /workflows 的一行解析。缺 name 时这一行不算。
    public init?(json: [String: Any]) {
        let name = json["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }
        self.init(
            name: name,
            sourcePath: json["source_path"] as? String ?? "",
            mode: json["mode"] as? String ?? "unknown",
            stepCount: json["step_count"] as? Int,
            description: json["description"] as? String ?? "",
            indexedAt: json["indexed_at"] as? String ?? ""
        )
    }

    /// 是不是脚本型 workflow（Python）。脚本型运行要走人工批准（票 #33）。
    public var isScript: Bool {
        mode == "script" || sourcePath.hasSuffix(".py")
    }
}

/// 一次 workflow 运行（GET /workflows/runs 的一行）。
///
/// 对应 CAO 后端的 RunSummaryRow。运行详情（步骤、输出、事件）属于票 #28，
/// 这里只保留列表要显示的字段。
public struct CAOWorkflowRun: Equatable, Sendable, Identifiable {
    /// 运行标识。
    public let runID: String
    /// 跑的是哪个 workflow。
    public let workflowName: String
    /// 运行状态：running / completed / failed / cancelled 等。
    public let state: String
    /// 层级：script 或 yaml。
    public let tier: String
    /// 开始时间（ISO-8601 原文）。
    public let startedAt: String
    /// 结束时间（ISO-8601 原文）。还在跑就没有。
    public let finishedAt: String?
    /// 当前所在步骤。
    public let currentStepID: String?

    public var id: String { runID }

    public init(
        runID: String,
        workflowName: String,
        state: String,
        tier: String,
        startedAt: String,
        finishedAt: String? = nil,
        currentStepID: String? = nil
    ) {
        self.runID = runID
        self.workflowName = workflowName
        self.state = state
        self.tier = tier
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.currentStepID = currentStepID
    }

    /// 从 GET /workflows/runs 的一行解析。缺 run_id 时这一行不算。
    public init?(json: [String: Any]) {
        let runID = json["run_id"] as? String ?? ""
        guard !runID.isEmpty else { return nil }
        self.init(
            runID: runID,
            workflowName: json["workflow_name"] as? String ?? "",
            state: json["state"] as? String ?? "unknown",
            tier: json["tier"] as? String ?? "unknown",
            startedAt: json["started_at"] as? String ?? "",
            finishedAt: json["finished_at"] as? String,
            currentStepID: json["current_step_id"] as? String
        )
    }

    /// 状态的中文标签。认不出的原值按原文显示，不猜。
    public var stateDisplayName: String {
        switch state.lowercased() {
        case "running": return "在跑"
        case "completed": return "已完成"
        case "failed": return "失败"
        case "cancelled": return "已取消"
        case "pending": return "排队中"
        default: return state
        }
    }

    /// 是不是已经结束（不再变化）。
    public var isFinished: Bool {
        switch state.lowercased() {
        case "running", "pending": return false
        default: return true
        }
    }
}

/// 提交一次运行后 CAO 的回执（POST /workflows/runs:submit 的 202 响应）。
public struct CAOWorkflowRunAck: Equatable, Sendable {
    /// 运行标识。
    public let runID: String
    /// 提交后的状态（CAO 给 running）。
    public let state: String

    public init(runID: String, state: String) {
        self.runID = runID
        self.state = state
    }
}

/// 「有哪些 workflow、跑了哪些运行」的一次完整快照。
public struct CAOWorkflowSnapshot: Equatable, Sendable {
    /// 所有已收录的 workflow。
    public let workflows: [CAOWorkflowDefinition]
    /// 所有运行（新的在前）。
    public let runs: [CAOWorkflowRun]

    public init(workflows: [CAOWorkflowDefinition], runs: [CAOWorkflowRun]) {
        self.workflows = workflows
        self.runs = runs
    }

    /// 是不是两样都没有（空态）。
    public var isEmpty: Bool {
        workflows.isEmpty && runs.isEmpty
    }

    /// 某个 workflow 名下的运行。
    public func runs(ofWorkflow name: String) -> [CAOWorkflowRun] {
        runs.filter { $0.workflowName == name }
    }
}

/// 列表界面要呈现的状态。空态、错误态都是明确的一态。
public enum CAOWorkflowListState: Equatable, Sendable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 一个 workflow 都没有（也没有运行）。
    case empty
    /// 读失败，带上人话错误说明。
    case failed(String)
    /// 读到了。
    case loaded(CAOWorkflowSnapshot)

    /// 从「快照 + 错误 + 是否在加载」推出界面状态。
    public static func resolve(
        snapshot: CAOWorkflowSnapshot?,
        errorMessage: String?,
        isLoading: Bool
    ) -> CAOWorkflowListState {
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

/// 读 workflow 与运行，并启动/删除运行与脚本。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
/// 运行详情（步骤、事件、产物）属于票 #28，本票不碰。
public struct CAOWorkflowListClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    // MARK: - 读

    /// 读一次完整快照：workflow 定义 + 运行列表。
    public func fetchSnapshot(runLimit: Int = 50) throws -> CAOWorkflowSnapshot {
        CAOWorkflowSnapshot(
            workflows: try fetchWorkflows(),
            runs: try fetchRuns(limit: runLimit)
        )
    }

    /// GET /workflows：所有已收录的 workflow。
    public func fetchWorkflows() throws -> [CAOWorkflowDefinition] {
        let result = try client.get("/workflows")
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO workflow 列表 GET " + client.url(for: "/workflows").absoluteString,
                usage: "GET /workflows 返回一个 JSON 数组，每行是一个 workflow 定义",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOWorkflowDefinition(json: $0) }
    }

    /// GET /workflows/runs：所有运行（新的在前）。
    public func fetchRuns(limit: Int = 50) throws -> [CAOWorkflowRun] {
        var components = URLComponents(
            url: client.url(for: "/workflows/runs"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        guard let url = components?.url else {
            throw OperationError(
                location: "CAO workflow 运行列表 GET /workflows/runs",
                usage: "GET /workflows/runs 返回一个 JSON 数组，每行是一次运行",
                nextStep: "改完 limit 再点刷新重试",
                cause: "查询参数拼不出合法地址"
            )
        }
        let result = try client.request(method: "GET", url: url)
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO workflow 运行列表 GET " + url.absoluteString,
                usage: "GET /workflows/runs 返回一个 JSON 数组，每行是一次运行",
                nextStep: "确认 cao-server 正常，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOWorkflowRun(json: $0) }
    }

    // MARK: - 启动与删除

    /// 启动一次运行：POST /workflows/runs:submit（202 立即回执，后台驱动）。
    ///
    /// 失败时服务端会给原因（例如脚本型 workflow 首次运行要人工批准：
    /// detail 是 {kind: approval_required, plan_id, message}），这里原样带上。
    public func submitRun(workflowName: String, inputs: [String: Any] = [:]) throws -> CAOWorkflowRunAck {
        let name = workflowName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw OperationError(
                location: "启动 workflow 运行 POST /workflows/runs:submit",
                usage: "POST /workflows/runs:submit 必须带 name_or_path（要跑的 workflow 名）",
                nextStep: "在 workflow 列表里点某个 workflow 的「运行」再试",
                cause: "没有选 workflow"
            )
        }
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows/runs:submit"),
            json: ["name_or_path": name, "inputs": inputs]
        )
        guard let object = result.jsonObject,
              let runID = object["run_id"] as? String,
              !runID.isEmpty else {
            throw OperationError(
                location: "启动 workflow 运行 POST " + client.url(for: "/workflows/runs:submit").absoluteString,
                usage: "POST /workflows/runs:submit 返回 {run_id, state} —— 202 表示已受理并在后台跑",
                nextStep: "稍后点刷新看运行列表里有没有它；没有就查 cao-server 日志",
                cause: "响应正文里没有 run_id：" + String(result.text.prefix(200))
            )
        }
        return CAOWorkflowRunAck(
            runID: runID,
            state: object["state"] as? String ?? "running"
        )
    }

    /// 删除一次运行：DELETE /workflows/runs/{run_id}（204）。
    public func deleteRun(runID: String) throws {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "删除 workflow 运行 DELETE /workflows/runs/{run_id}",
                usage: "DELETE /workflows/runs/{run_id} 需要一个运行标识",
                nextStep: "在运行列表里点某个运行的「删除」再试",
                cause: "没有选中运行"
            )
        }
        _ = try client.request(method: "DELETE", url: try runURL(runID: id))
    }

    /// 删除 workflow 脚本：DELETE /workflows/{name}。
    ///
    /// 这条路由要 cao:admin 权限；本机默认关闭鉴权时直接通过。
    public func deleteWorkflow(name: String) throws {
        let bare = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bare.isEmpty else {
            throw OperationError(
                location: "删除 workflow DELETE /workflows/{name}",
                usage: "DELETE /workflows/{name} 需要一个 workflow 名",
                nextStep: "在 workflow 列表里点某个 workflow 的「删除」再试",
                cause: "没有选中 workflow"
            )
        }
        _ = try client.request(method: "DELETE", url: try workflowURL(name: bare))
    }

    // MARK: - 内部实现

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String) throws -> URL {
        guard let encoded = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "删除 workflow 运行 DELETE /workflows/runs/{run_id}",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + runID
            )
        }
        return client.url(for: "/workflows/runs/" + encoded)
    }

    /// 一个 workflow 的地址。名字做百分号编码。
    private func workflowURL(name: String) throws -> URL {
        guard let encoded = name.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "删除 workflow DELETE /workflows/{name}",
                usage: "workflow 名只含字母数字与 -._~",
                nextStep: "换一个 workflow 再试",
                cause: "workflow 名编不出合法地址：" + name
            )
        }
        return client.url(for: "/workflows/" + encoded)
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOWorkflowListClient: Sendable {}
