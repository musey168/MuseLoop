import Foundation

/// 一次运行在对比里的单边（CAO 的 StepComparisonSide）。
///
/// 这一边只带 CAO 给的对比维度：尝试次数、耗时、provider、profile、校验结果、状态与失败种类。
/// 缺哪一项就是 nil（CAO 那一侧的事件没记这个），不当成 0。
public struct CAOComparisonSide: Equatable, Sendable {
    /// 试了几次。
    public let attempts: Int
    /// 这一步累计耗时（毫秒）。CAO 从事件里累加得出，没记就是 nil。
    public let durationMs: Int?
    /// 这一步跑在哪个 provider 下。
    public let provider: String?
    /// 这一步跑在哪个 profile 下。
    public let agentProfile: String?
    /// 这一步最后一次校验结果。
    public let validation: String?
    /// 这一步的状态。
    public let state: String
    /// 失败种类（timeout / error / provider_error 等）。
    public let errorKind: String?
    /// 被追问过几次。
    public let reprompted: Int?

    public init(
        attempts: Int,
        durationMs: Int? = nil,
        provider: String? = nil,
        agentProfile: String? = nil,
        validation: String? = nil,
        state: String,
        errorKind: String? = nil,
        reprompted: Int? = nil
    ) {
        self.attempts = attempts
        self.durationMs = durationMs
        self.provider = provider
        self.agentProfile = agentProfile
        self.validation = validation
        self.state = state
        self.errorKind = errorKind
        self.reprompted = reprompted
    }

    /// 从 CAO 的 StepComparisonSide 解析。缺 state 的不算一边。
    public init?(json: [String: Any]) {
        let state = json["state"] as? String ?? ""
        guard !state.isEmpty else { return nil }
        self.init(
            attempts: jsonIntValue(json["attempts"]) ?? 0,
            durationMs: jsonIntValue(json["duration_ms"]),
            provider: json["provider"] as? String,
            agentProfile: json["agent_profile"] as? String,
            validation: json["validation"] as? String,
            state: state,
            errorKind: json["error_kind"] as? String,
            reprompted: jsonIntValue(json["reprompted"])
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
        default: return state
        }
    }

    /// 这一边是不是失败了。
    public var isFailed: Bool {
        state.lowercased() == "failed" || (errorKind?.isEmpty == false)
    }

    /// 这一边摘要（一行显示用）：状态 + 尝试次数 + 耗时。
    public var summary: String {
        var text = stateDisplayName + " · 尝试 " + String(attempts) + " 次"
        if let durationMs {
            text += " · " + String(durationMs) + " ms"
        }
        return text
    }
}

/// 对齐后的一步（CAO 的 StepComparison）。
///
/// status 三种：aligned（两边都有）、added（只有对比的那次有）、removed（只有基线那次有）。
/// 只在一边出现的步骤永远显式标出来，不静默丢掉。
public struct CAOComparisonStep: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public let stepID: String
    /// 对齐状态：aligned / added / removed。
    public let status: String
    /// 基线那一次（URL 里的 run_id）的情况。
    public let baseline: CAOComparisonSide?
    /// 对比那一次（against）的情况。
    public let compare: CAOComparisonSide?

    public var id: String { stepID }

    public init(
        stepID: String,
        status: String,
        baseline: CAOComparisonSide? = nil,
        compare: CAOComparisonSide? = nil
    ) {
        self.stepID = stepID
        self.status = status
        self.baseline = baseline
        self.compare = compare
    }

    /// 从 CAO 的 StepComparison 解析。缺 step_id 的不算一步。
    public init?(json: [String: Any]) {
        let stepID = json["step_id"] as? String ?? ""
        guard !stepID.isEmpty else { return nil }
        var baseline: CAOComparisonSide?
        if let sideJSON = json["a"] as? [String: Any] {
            baseline = CAOComparisonSide(json: sideJSON)
        }
        var compare: CAOComparisonSide?
        if let sideJSON = json["b"] as? [String: Any] {
            compare = CAOComparisonSide(json: sideJSON)
        }
        self.init(
            stepID: stepID,
            status: json["status"] as? String ?? "aligned",
            baseline: baseline,
            compare: compare
        )
    }

    /// 对齐状态的中文标签。
    public var statusDisplayName: String {
        switch status.lowercased() {
        case "aligned": return "两边都有"
        case "added": return "只在对比那次有"
        case "removed": return "只在基线那次有"
        default: return status
        }
    }

    /// 这一步在两次运行之间有没有差别。
    ///
    /// 只看 CAO 给的对比维度：状态、尝试次数、失败种类、耗时。
    public var isDifferent: Bool {
        switch status.lowercased() {
        case "added", "removed":
            return true
        default:
            break
        }
        guard let baseline, let compare else { return true }
        if baseline.state != compare.state { return true }
        if baseline.attempts != compare.attempts { return true }
        if baseline.errorKind != compare.errorKind { return true }
        if baseline.durationMs != compare.durationMs { return true }
        return false
    }
}

/// 输出引用层面的差异（CAO 的 OutputDiff）。
///
/// CAO 只比对引用（output_ref），不比正文——正文不进对比包。
public struct CAOOutputDiff: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public let stepID: String
    /// 基线那一次的输出引用。
    public let baselineRefs: [String]
    /// 对比那一次的输出引用。
    public let compareRefs: [String]

    public var id: String { stepID }

    public init(stepID: String, baselineRefs: [String], compareRefs: [String]) {
        self.stepID = stepID
        self.baselineRefs = baselineRefs
        self.compareRefs = compareRefs
    }

    /// 从 CAO 的 OutputDiff 解析。缺 step_id 的不算一条。
    public init?(json: [String: Any]) {
        let stepID = json["step_id"] as? String ?? ""
        guard !stepID.isEmpty else { return nil }
        self.init(
            stepID: stepID,
            baselineRefs: (json["a_refs"] as? [String]) ?? [],
            compareRefs: (json["b_refs"] as? [String]) ?? []
        )
    }
}

/// 两次运行的对比（CAO 的 RunComparison）。
public struct CAORunComparison: Equatable, Sendable {
    /// 基线运行标识（URL 里的那个）。
    public let baselineRunID: String
    /// 对比运行标识（against）。
    public let compareRunID: String
    /// 对齐后的每一步。
    public let steps: [CAOComparisonStep]
    /// 输出引用层面的差异。
    public let outputDiffs: [CAOOutputDiff]

    public init(
        baselineRunID: String,
        compareRunID: String,
        steps: [CAOComparisonStep] = [],
        outputDiffs: [CAOOutputDiff] = []
    ) {
        self.baselineRunID = baselineRunID
        self.compareRunID = compareRunID
        self.steps = steps
        self.outputDiffs = outputDiffs
    }

    /// 从 CAO 的 RunComparison 解析。缺 run_id 的不算一次对比。
    public init?(json: [String: Any]) {
        let baselineRunID = json["baseline_run_id"] as? String ?? ""
        let compareRunID = json["compare_run_id"] as? String ?? ""
        guard !baselineRunID.isEmpty, !compareRunID.isEmpty else { return nil }
        let stepRows = json["steps"] as? [[String: Any]] ?? []
        let diffRows = json["output_diffs"] as? [[String: Any]] ?? []
        self.init(
            baselineRunID: baselineRunID,
            compareRunID: compareRunID,
            steps: stepRows.compactMap { CAOComparisonStep(json: $0) },
            outputDiffs: diffRows.compactMap { CAOOutputDiff(json: $0) }
        )
    }

    /// 有差别的步骤。
    public var differentSteps: [CAOComparisonStep] {
        steps.filter { $0.isDifferent }
    }

    /// 两次运行完全一样（每一步都没有差别，也没有输出引用差异）。
    public var isIdentical: Bool {
        differentSteps.isEmpty && outputDiffs.isEmpty
    }
}

/// 对比两次运行：GET /workflows/runs/{run_id}/compare?against=...。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOWorkflowCompareClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 对比一次运行与另一次运行。
    ///
    /// - Parameters:
    ///   - runID: 基线运行标识。
    ///   - against: 对比运行标识。
    public func fetchComparison(runID: String, against: String) throws -> CAORunComparison {
        let base = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        let other = against.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !other.isEmpty else {
            throw OperationError(
                location: "CAO 运行对比 GET /workflows/runs/{run_id}/compare",
                usage: "对比需要两个运行标识：一个基线、一个 against",
                nextStep: "在运行列表里挑两次运行再试",
                cause: "没有选中要对比的运行"
            )
        }
        guard var components = URLComponents(
            url: try runURL(runID: base, suffix: "compare"),
            resolvingAgainstBaseURL: false
        ) else {
            throw OperationError(
                location: "CAO 运行对比 GET /workflows/runs/{run_id}/compare",
                usage: "GET /workflows/runs/{run_id}/compare?against=<run_id>",
                nextStep: "换一个运行再试",
                cause: "查询参数拼不出合法地址"
            )
        }
        components.queryItems = [URLQueryItem(name: "against", value: other)]
        guard let url = components.url else {
            throw OperationError(
                location: "CAO 运行对比 GET /workflows/runs/{run_id}/compare",
                usage: "GET /workflows/runs/{run_id}/compare?against=<run_id>",
                nextStep: "换一个运行再试",
                cause: "查询参数拼不出合法地址"
            )
        }
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject,
              let comparison = CAORunComparison(json: object) else {
            throw OperationError(
                location: "CAO 运行对比 GET " + url.absoluteString,
                usage: "GET /workflows/runs/{run_id}/compare 返回 RunComparison：{baseline_run_id, compare_run_id, steps:[{step_id, status, a, b}]}",
                nextStep: "确认 cao-server 正常，再点对比重试",
                cause: "响应正文里没有可解析的对比结果：" + String(result.text.prefix(200))
            )
        }
        return comparison
    }

    // MARK: - 内部实现

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String, suffix: String) throws -> URL {
        guard let encoded = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "CAO 运行对比 GET /workflows/runs/{run_id}/compare",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + runID
            )
        }
        return client.url(for: "/workflows/runs/" + encoded + "/" + suffix)
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOWorkflowCompareClient: Sendable {}

/// JSON 里的整数（CAO 可能给 Int，也可能给 Double）。没有就是 nil。
private func jsonIntValue(_ value: Any?) -> Int? {
    if value == nil || value is NSNull { return nil }
    if let int = value as? Int { return int }
    if let double = value as? Double { return Int(double) }
    if let number = value as? NSNumber { return number.intValue }
    return nil
}

