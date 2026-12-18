import Foundation

/// 一次运行的结果信封（CAO 的 GET /workflows/runs/{run_id}/result）。
///
/// 与「运行详情」（GET /workflows/runs/{run_id}）的区别：
/// - 详情给的是**现在**的状态（步骤正在跑还是跑完了），会一直变；
/// - 结果给的是**跑完之后**留在 journal 里的那一份（state / kind / warnings / 每步输出），
///   跑完之后它就不再变。
///
/// 界面上「结果面板」读的是这一份。
public struct CAOWorkflowRunResult: Equatable, Sendable {
    /// 运行标识。
    public let runID: String
    /// 跑的是哪个 workflow。
    public let workflowName: String
    /// 运行最终状态。
    public let state: String
    /// 结果种类（yaml / script 之类），服务端没给就是 nil。
    public let kind: String?
    /// 开始时间（ISO-8601 原文）。
    public let startedAt: String
    /// 结束时间（ISO-8601 原文）。
    public let finishedAt: String?
    /// 服务端给的警告原文。
    public let warnings: [String]
    /// 每一步的结果。
    public let steps: [CAOWorkflowRunResultStep]
    /// 失败信封（终态失败/取消时才有）。
    public let failureEnvelope: CAOWorkflowFailureEnvelope?

    public init(
        runID: String,
        workflowName: String,
        state: String,
        kind: String? = nil,
        startedAt: String = "",
        finishedAt: String? = nil,
        warnings: [String] = [],
        steps: [CAOWorkflowRunResultStep] = [],
        failureEnvelope: CAOWorkflowFailureEnvelope? = nil
    ) {
        self.runID = runID
        self.workflowName = workflowName
        self.state = state
        self.kind = kind
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.warnings = warnings
        self.steps = steps
        self.failureEnvelope = failureEnvelope
    }

    /// 从结果路由的正文解析。
    public init?(json: [String: Any]) {
        let runID = json["run_id"] as? String ?? ""
        guard !runID.isEmpty else { return nil }
        let stepRows = json["steps"] as? [[String: Any]] ?? []
        var envelope: CAOWorkflowFailureEnvelope?
        if let raw = json["failure_envelope"] as? [String: Any] {
            envelope = CAOWorkflowFailureEnvelope(json: raw)
        }
        self.init(
            runID: runID,
            workflowName: json["workflow_name"] as? String ?? "",
            state: json["state"] as? String ?? "unknown",
            kind: json["kind"] as? String,
            startedAt: json["started_at"] as? String ?? "",
            finishedAt: json["finished_at"] as? String,
            warnings: (json["warnings"] as? [String]) ?? [],
            steps: stepRows.compactMap { CAOWorkflowRunResultStep(json: $0) },
            failureEnvelope: envelope
        )
    }

    /// 运行状态的中文标签。认不出的原值按原文显示。
    public var stateDisplayName: String {
        switch state.lowercased() {
        case "completed": return "已完成"
        case "failed": return "失败"
        case "cancelled": return "已取消"
        case "running": return "在跑"
        case "pending": return "排队中"
        default: return state
        }
    }

    /// 这次运行是不是已经进了终态（结果不会再变）。
    public var isTerminal: Bool {
        switch state.lowercased() {
        case "completed", "failed", "cancelled": return true
        default: return false
        }
    }

    /// 步骤进度：已经走到第几步、一共几步。
    public var progress: CAOWorkflowStepProgress {
        CAOWorkflowStepProgress(states: steps.map { $0.state })
    }

    /// 结果里提到的报告文件路径（用户在意的交付物）。
    ///
    /// 规则照 CAO Web UI 的 RunResultPanel：字段名带 report，
    /// 或者值本身以 .md 结尾，且值像个路径（以 / 开头或以 .md 结尾）。
    public var reportPaths: [String] {
        var found: [String] = []
        func visit(_ value: Any?, key: String) {
            if let text = value as? String {
                let looksLikeReport = key.lowercased().contains("report") || text.lowercased().hasSuffix(".md")
                let looksLikePath = text.hasPrefix("/") || text.lowercased().hasSuffix(".md")
                if looksLikeReport && looksLikePath && !found.contains(text) {
                    found.append(text)
                }
                return
            }
            if let dict = value as? [String: Any] {
                for (k, v) in dict { visit(v, key: k) }
                return
            }
            if let list = value as? [Any] {
                for item in list { visit(item, key: key) }
            }
        }
        for step in steps {
            visit(step.outputObject, key: "")
        }
        return found
    }
}

/// 失败信封：终态失败/取消时服务端给的那一段。
public struct CAOWorkflowFailureEnvelope: Equatable, Sendable {
    /// 失败种类（transient / artifact_defect / cancelled 等）。
    public let errorKind: String?
    /// 失败说明原文。
    public let message: String?
    /// 整个信封的 JSON 文本（原文保留，界面上可以展开看）。
    public let rawJSON: String

    public init(errorKind: String?, message: String?, rawJSON: String) {
        self.errorKind = errorKind
        self.message = message
        self.rawJSON = rawJSON
    }

    public init?(json: [String: Any]) {
        let message = json["message"] as? String ?? json["error"] as? String
        let kind = json["error_kind"] as? String ?? json["kind"] as? String
        let raw = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        self.init(errorKind: kind, message: message, rawJSON: raw)
    }

    /// 失败种类的中文标签。认不出的原值按原文显示。
    public var errorKindDisplayName: String? {
        guard let errorKind, !errorKind.isEmpty else { return nil }
        switch errorKind.lowercased() {
        case "transient": return "临时故障（可以重试）"
        case "artifact_defect": return "产物不合法（改完再跑）"
        case "cancelled": return "已取消"
        case "timeout": return "超时"
        case "error": return "运行错误"
        case "provider_error": return "provider 报错"
        default: return errorKind
        }
    }
}

/// 结果里的一个步骤。
public struct CAOWorkflowRunResultStep: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public let id: String
    /// 步骤终态。
    public let state: String
    /// 试了几次。
    public let attempts: Int
    /// 步骤的结构化输出（解析不了就存原文）。
    public let output: String?
    /// 失败原因原文。
    public let error: String?
    /// 失败种类。
    public let errorKind: String?

    public init(
        id: String,
        state: String,
        attempts: Int,
        output: String? = nil,
        error: String? = nil,
        errorKind: String? = nil
    ) {
        self.id = id
        self.state = state
        self.attempts = attempts
        self.output = output
        self.error = error
        self.errorKind = errorKind
    }

    public init?(json: [String: Any]) {
        let id = json["id"] as? String ?? ""
        guard !id.isEmpty else { return nil }
        // 结果路由给的输出是结构化对象（详情路由给的是 output_json 文本）。
        // 两种都收成一段 JSON 文本：原始对象由 outputObject 现解现用。
        var outputText: String?
        if let text = json["output_json"] as? String {
            outputText = text
        } else if let object = json["output"] {
            if JSONSerialization.isValidJSONObject(object),
               let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
               let text = String(data: data, encoding: .utf8) {
                outputText = text
            } else {
                outputText = String(describing: object)
            }
        }
        self.init(
            id: id,
            state: json["state"] as? String ?? "unknown",
            attempts: (json["attempts"] as? Int) ?? 0,
            output: outputText,
            error: json["error"] as? String,
            errorKind: json["error_kind"] as? String
        )
    }

    /// 步骤状态的中文标签。认不出的原值按原文显示。
    public var stateDisplayName: String {
        switch state.lowercased() {
        case "completed": return "已完成"
        case "failed": return "失败"
        case "skipped": return "已跳过"
        case "cancelled": return "已取消"
        case "running": return "执行中"
        case "pending": return "排队中"
        default: return state
        }
    }

    /// 这一步的结构化输出对象（原始形态，找报告路径时用）。
    var outputObject: Any? {
        guard let output, !output.isEmpty else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(output.utf8))
    }
}

/// 步骤进度：已经走到第几步、一共几步。
public struct CAOWorkflowStepProgress: Equatable, Sendable {
    /// 已经结束的步数。
    public let reached: Int
    /// 总步数。
    public let total: Int

    public init(reached: Int, total: Int) {
        self.reached = reached
        self.total = total
    }

    /// 从每一步的状态推进度。
    ///
    /// 「结束」指 completed / failed / skipped / cancelled —— 这些状态不会再变；
    /// pending 与 running 都不算结束。
    public init(states: [String]) {
        let settled = states.filter { state in
            switch state.lowercased() {
            case "completed", "failed", "skipped", "cancelled": return true
            default: return false
            }
        }
        self.reached = settled.count
        self.total = states.count
    }

    /// 「3 / 5」这样的进度文字。总步数是 0 时不给进度（不是「0/0」）。
    public var displayText: String? {
        guard total > 0 else { return nil }
        return String(reached) + " / " + String(total)
    }

    /// 进度比例（0…1）。总步数是 0 时是 nil（界面不画空进度条）。
    public var fraction: Double? {
        guard total > 0 else { return nil }
        return min(1, max(0, Double(reached) / Double(total)))
    }
}

/// 读一次运行的结果：GET /workflows/runs/{run_id}/result。
///
/// HTTP 统一走 CAOClient → CAOTransport 这一个出口。
public struct CAOWorkflowRunResultClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一次运行的结果。
    public func fetchResult(runID: String) throws -> CAOWorkflowRunResult {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "CAO 运行结果 GET /workflows/runs/{run_id}/result",
                usage: "GET /workflows/runs/{run_id}/result 需要一个运行标识",
                nextStep: "在运行列表里点某个运行的「详情」再试",
                cause: "没有选中运行"
            )
        }
        let result = try client.request(
            method: "GET",
            url: try runURL(runID: id).appendingPathComponent("result")
        )
        guard let object = result.jsonObject,
              let value = CAOWorkflowRunResult(json: object) else {
            throw OperationError(
                location: "CAO 运行结果 GET " + client.url(for: "/workflows/runs/" + id + "/result").absoluteString,
                usage: "GET /workflows/runs/{run_id}/result 返回 {run_id, state, steps, warnings}",
                nextStep: "确认 cao-server 正常，再点刷新重试",
                cause: "响应正文里没有可解析的运行结果：" + String(result.text.prefix(200))
            )
        }
        return value
    }

    // MARK: - 内部实现

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String) throws -> URL {
        guard let encoded = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "CAO 运行结果 GET /workflows/runs/{run_id}/result",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + runID
            )
        }
        return client.url(for: "/workflows/runs/" + encoded)
    }
}

extension CAOWorkflowRunResultClient: Sendable {}
