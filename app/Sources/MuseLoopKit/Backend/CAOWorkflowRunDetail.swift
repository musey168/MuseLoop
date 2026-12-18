import Foundation

/// 一个步骤的最终答案（CAO 的 StepResultView）。
///
/// `text` 是步骤给回来的最后一段文字：做过脱敏（redacted），也可能是被截断的（truncated）。
/// `status` 是这一步自己记下的状态：`completed` 表示它答了，`failed` / `skipped` 表示它没答。
public struct CAOStepResultView: Equatable, Sendable {
    /// 步骤的最终回答正文。
    public let text: String
    /// 结果信封里记的状态。
    public let status: String
    /// 正文是不是被截断过。
    public let truncated: Bool
    /// 正文是不是做过脱敏。
    public let redacted: Bool

    public init(text: String, status: String, truncated: Bool, redacted: Bool) {
        self.text = text
        self.status = status
        self.truncated = truncated
        self.redacted = redacted
    }

    /// 从 JSON 里解析。`text` 缺了就是空字符串，不当错误（CAO 允许 result 为 null）。
    public init?(json: [String: Any]) {
        self.init(
            text: json["text"] as? String ?? "",
            status: json["status"] as? String ?? "",
            truncated: json["truncated"] as? Bool ?? false,
            redacted: json["redacted"] as? Bool ?? false
        )
    }
}

/// 一次运行里的一个步骤（CAO 的 StepInspection）。
///
/// 这一层只带本票要显示的东西：状态、输出、失败原因。
/// 步骤的终端画面是票 #29，事件流是票 #30，这里都不碰。
public struct CAOWorkflowStepDetail: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public let id: String
    /// 步骤状态：pending / running / completed / failed / skipped 等。
    public let state: String
    /// 试了几次。
    public let attempts: Int
    /// 步骤的结构化输出（CAO 给的是一段 JSON 文本）。
    public let outputJSON: String?
    /// 失败原因原文（服务端给什么就显示什么）。
    public let error: String?
    /// 失败种类：timeout / error / provider_error。
    public let errorKind: String?
    /// 步骤跑在哪个 terminal 上。票 #29 会用它接终端画面。
    public let terminalID: String?
    /// 被追问过几次。
    public let reprompted: Int?
    /// 步骤的最终答案。
    public let result: CAOStepResultView?

    public init(
        id: String,
        state: String,
        attempts: Int,
        outputJSON: String? = nil,
        error: String? = nil,
        errorKind: String? = nil,
        terminalID: String? = nil,
        reprompted: Int? = nil,
        result: CAOStepResultView? = nil
    ) {
        self.id = id
        self.state = state
        self.attempts = attempts
        self.outputJSON = outputJSON
        self.error = error
        self.errorKind = errorKind
        self.terminalID = terminalID
        self.reprompted = reprompted
        self.result = result
    }

    /// 从 RunInspection 里的一个步骤解析。缺 id 的不算一步。
    public init?(json: [String: Any]) {
        let id = json["id"] as? String ?? ""
        guard !id.isEmpty else { return nil }
        var result: CAOStepResultView?
        if let resultJSON = json["result"] as? [String: Any] {
            result = CAOStepResultView(json: resultJSON)
        }
        self.init(
            id: id,
            state: json["state"] as? String ?? "unknown",
            attempts: jsonIntValue(json["attempts"]) ?? 0,
            outputJSON: json["output_json"] as? String,
            error: json["error"] as? String,
            errorKind: json["error_kind"] as? String,
            terminalID: json["terminal_id"] as? String,
            reprompted: jsonIntValue(json["reprompted"]),
            result: result
        )
    }

    /// 状态的中文标签。认不出的原值按原文显示，不猜。
    public var stateDisplayName: String {
        switch state.lowercased() {
        case "pending": return "排队中"
        case "running": return "执行中"
        case "completed": return "已完成"
        case "completed_unvalidated": return "已完成（未校验）"
        case "failed": return "失败"
        case "skipped": return "已跳过"
        case "rerun_authorized": return "已批准重跑"
        case "replay_authorized": return "已批准复用结果"
        default: return state
        }
    }

    /// 这一步是不是正在执行（running）。
    ///
    /// 只有 running 才说明引擎正在驱动它，终端也才活着。
    public var isRunning: Bool {
        state.lowercased() == "running"
    }

    /// 这一步是不是已经结束了（状态不会再变）。
    ///
    /// 排队的（pending）与还没批准的（rerun_authorized 等）都不算结束。
    public var isSettled: Bool {
        switch state.lowercased() {
        case "completed", "completed_unvalidated", "failed", "skipped", "cancelled":
            return true
        default:
            return false
        }
    }

    /// 这一步是不是失败了。
    public var isFailed: Bool {
        state.lowercased() == "failed" || (error?.isEmpty == false)
    }

    /// 失败原因。服务端给了就有，没有就是 nil（不是空串）。
    public var failureReason: String? {
        guard let error, !error.isEmpty else { return nil }
        return error
    }

    /// 失败种类的中文标签。认不出的原值按原文显示。
    public var failureKindDisplayName: String? {
        guard let errorKind, !errorKind.isEmpty else { return nil }
        switch errorKind.lowercased() {
        case "timeout": return "超时"
        case "error": return "运行错误"
        case "provider_error": return "provider 报错"
        default: return errorKind
        }
    }

    /// 步骤输出（给人看的正文）。
    ///
    /// CAO 给的 `output_json` 是一段 JSON 文本；能解析就排版好显示，解析不了就按原文显示。
    /// 没有输出时是空串。
    public var outputText: String {
        guard let outputJSON, !outputJSON.isEmpty else { return "" }
        guard let data = outputJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return outputJSON
        }
        if JSONSerialization.isValidJSONObject(object),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: pretty, encoding: .utf8) {
            return text
        }
        return outputJSON
    }

    /// 有没有输出可显示。
    public var hasOutput: Bool {
        !outputText.isEmpty || !(result?.text.isEmpty ?? true)
    }
}

/// 一次运行的详情（CAO 的 RunInspection）。
///
/// 这是本票的核心读模型：运行整体状态 + 每一步的状态、输出、失败原因。
public struct CAOWorkflowRunDetail: Equatable, Sendable {
    /// 运行标识。
    public let runID: String
    /// 跑的是哪个 workflow。
    public let workflowName: String
    /// 运行整体状态。
    public let state: String
    /// 当前所在步骤。
    public let currentStepID: String?
    /// 开始时间（ISO-8601 原文）。
    public let startedAt: String
    /// 结束时间（ISO-8601 原文）。
    public let finishedAt: String?
    /// 运行层级：yaml 或 script。
    public let tier: String
    /// 每一步的详情，按 CAO 给的顺序。
    public let steps: [CAOWorkflowStepDetail]
    /// 运行整体失败的原因原文（CAO 的 result 路由给的 warnings）。
    ///
    /// 步骤自己的失败原因在 `steps[].error`；这一条是「整个运行为什么失败」
    /// （例如脚本型运行抛异常时的调用栈）。CAO 没给就是 nil。
    public let runFailureReason: String?
    /// 运行整体失败的种类（CAO 的 failure_envelope.error_kind）。
    public let runFailureKind: String?

    public init(
        runID: String,
        workflowName: String,
        state: String,
        currentStepID: String? = nil,
        startedAt: String = "",
        finishedAt: String? = nil,
        tier: String = "",
        steps: [CAOWorkflowStepDetail] = [],
        runFailureReason: String? = nil,
        runFailureKind: String? = nil
    ) {
        self.runID = runID
        self.workflowName = workflowName
        self.state = state
        self.currentStepID = currentStepID
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.tier = tier
        self.steps = steps
        self.runFailureReason = runFailureReason
        self.runFailureKind = runFailureKind
    }

    /// 从 RunInspection 解析。缺 run_id 的不算一次运行。
    public init?(json: [String: Any]) {
        let runID = json["run_id"] as? String ?? ""
        guard !runID.isEmpty else { return nil }
        let stepRows = json["steps"] as? [[String: Any]] ?? []
        self.init(
            runID: runID,
            workflowName: json["workflow_name"] as? String ?? "",
            state: json["state"] as? String ?? "unknown",
            currentStepID: json["current_step_id"] as? String,
            startedAt: json["started_at"] as? String ?? "",
            finishedAt: json["finished_at"] as? String,
            tier: json["tier"] as? String ?? "",
            steps: stepRows.compactMap { CAOWorkflowStepDetail(json: $0) }
        )
    }

    /// 运行状态的中文标签。认不出的原值按原文显示。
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

    /// 是不是还在跑（还会继续变）。
    public var isRunning: Bool {
        state.lowercased() == "running" || state.lowercased() == "pending"
    }

    /// 失败的步骤。
    public var failedSteps: [CAOWorkflowStepDetail] {
        steps.filter { $0.isFailed }
    }

    /// 某个步骤（按 id 找）。
    public func step(id: String) -> CAOWorkflowStepDetail? {
        steps.first { $0.id == id }
    }

    /// 运行是不是已经进了终态（不会再变）。
    public var isTerminal: Bool {
        switch state.lowercased() {
        case "completed", "failed", "cancelled": return true
        default: return false
        }
    }

    /// 能不能取消。终态的运行不能再取消。
    public var canCancel: Bool {
        !isTerminal
    }

    /// 能不能恢复。跑砸了（失败）或被取消的运行可以尝试恢复。
    public var canResume: Bool {
        switch state.lowercased() {
        case "failed", "cancelled": return true
        default: return false
        }
    }

    /// 开始时间（解析成 Date）。服务端给的不是 ISO-8601 时是 nil。
    public var startedAtDate: Date? {
        ISO8601DateFormatter().date(from: startedAt)
    }

    /// 结束时间（解析成 Date）。没结束或格式不对时是 nil。
    public var finishedAtDate: Date? {
        guard let finishedAt, !finishedAt.isEmpty else { return nil }
        return ISO8601DateFormatter().date(from: finishedAt)
    }

    /// 已经跑了多少秒。还在跑时是 nil（界面用当前时间自己算）。
    public var durationSeconds: TimeInterval? {
        guard let started = startedAtDate, let finished = finishedAtDate else { return nil }
        return finished.timeIntervalSince(started)
    }

    /// 步骤进度（已结束 / 总数）。
    public var stepProgress: CAOWorkflowStepProgress {
        CAOWorkflowStepProgress(states: steps.map { $0.state })
    }

    /// 运行是不是失败了。
    public var isFailed: Bool {
        state.lowercased() == "failed" || runFailureReason != nil
    }

    /// 运行整体失败原因的中文标签（种类）。
    public var runFailureKindDisplayName: String? {
        guard let runFailureKind, !runFailureKind.isEmpty else { return nil }
        switch runFailureKind.lowercased() {
        case "timeout": return "超时"
        case "error": return "运行错误"
        case "provider_error": return "provider 报错"
        case "transient": return "临时故障"
        case "artifact_defect": return "产物不合法"
        case "cancelled": return "已取消"
        default: return runFailureKind
        }
    }
}

/// 详情界面的状态。空态、错误态都是明确的一态。
public enum CAOWorkflowRunDetailState: Equatable, Sendable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 读失败，带上人话错误说明。
    case failed(String)
    /// 读到了。
    case loaded(CAOWorkflowRunDetail)

    /// 从「详情 + 错误 + 是否在加载」推出界面状态。
    public static func resolve(
        detail: CAOWorkflowRunDetail?,
        errorMessage: String?,
        isLoading: Bool
    ) -> CAOWorkflowRunDetailState {
        if let errorMessage, !errorMessage.isEmpty {
            return .failed(errorMessage)
        }
        guard let detail else {
            return isLoading ? .loading : .idle
        }
        return .loaded(detail)
    }
}

/// 读一次运行的详情：GET /workflows/runs/{run_id}。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOWorkflowRunDetailClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一次运行的详情：运行状态 + 每一步的状态、输出与失败原因。
    public func fetchDetail(runID: String) throws -> CAOWorkflowRunDetail {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "CAO 运行详情 GET /workflows/runs/{run_id}",
                usage: "GET /workflows/runs/{run_id} 需要一个运行标识",
                nextStep: "在运行列表里点某个运行的「详情」再试",
                cause: "没有选中运行"
            )
        }
        let result = try client.request(method: "GET", url: try runURL(runID: id))
        guard let object = result.jsonObject,
              let detail = CAOWorkflowRunDetail(json: object) else {
            throw OperationError(
                location: "CAO 运行详情 GET " + client.url(for: "/workflows/runs/" + id).absoluteString,
                usage: "GET /workflows/runs/{run_id} 返回 RunInspection：{run_id, state, steps:[{id, state, output_json, error}]}",
                nextStep: "确认 cao-server 正常，再点刷新重试",
                cause: "响应正文里没有可解析的运行详情：" + String(result.text.prefix(200))
            )
        }
        // 运行整体失败的原因在 result 路由里（脚本型运行的调用栈在那儿）。
        // 这一步读不到不算失败：步骤自己的原因已经在 detail 里了。
        let failure = (try? fetchRunFailure(runID: id)) ?? (reason: nil, kind: nil)
        guard failure.reason != nil || failure.kind != nil else { return detail }
        return CAOWorkflowRunDetail(
            runID: detail.runID,
            workflowName: detail.workflowName,
            state: detail.state,
            currentStepID: detail.currentStepID,
            startedAt: detail.startedAt,
            finishedAt: detail.finishedAt,
            tier: detail.tier,
            steps: detail.steps,
            runFailureReason: failure.reason,
            runFailureKind: failure.kind
        )
    }

    /// 读一次运行整体失败的原因：GET /workflows/runs/{run_id}/result。
    ///
    /// 没有失败原因时两项都是 nil（正常结束）。
    public func fetchRunFailure(runID: String) throws -> (reason: String?, kind: String?) {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return (nil, nil) }
        let result = try client.request(
            method: "GET",
            url: try runURL(runID: id).appendingPathComponent("result")
        )
        guard let object = result.jsonObject else { return (nil, nil) }
        let kind = (object["failure_envelope"] as? [String: Any])?["error_kind"] as? String
        // warnings 是 CAO 给的失败说明原文（脚本型运行是调用栈）。
        let warnings = (object["warnings"] as? [String]) ?? []
        let reason = warnings.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (reason, kind)
    }

    // MARK: - 内部实现

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String) throws -> URL {
        guard let encoded = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "CAO 运行详情 GET /workflows/runs/{run_id}",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + runID
            )
        }
        return client.url(for: "/workflows/runs/" + encoded)
    }

}

/// JSON 里的整数（CAO 可能给 Int，也可能给 Double）。没有就是 nil。
private func jsonIntValue(_ value: Any?) -> Int? {
    if value == nil || value is NSNull { return nil }
    if let int = value as? Int { return int }
    if let double = value as? Double { return Int(double) }
    if let number = value as? NSNumber { return number.intValue }
    return nil
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOWorkflowRunDetailClient: Sendable {}
