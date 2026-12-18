import Foundation

/// 取消一次运行的语义（服务端 POST /workflows/runs/{run_id}/cancel）。
///
/// 服务端行为（api/main.py 的 cancel_workflow_run_endpoint）：
/// - 这是**协作式**取消：正在跑的那一步会跑到自然结束，运行才落成 cancelled；
/// - 运行已经是终态（completed / failed / cancelled）→ 409，不能再取消；
/// - 运行不存在 → 404；
/// - 需要 cao:write 或 cao:admin 权限。
public struct CAOWorkflowRunCancelOutcome: Equatable, Sendable {
    /// 被取消的运行标识。
    public let runID: String
    /// 服务端确认取消（true 表示请求被接受）。
    public let accepted: Bool

    public init(runID: String, accepted: Bool) {
        self.runID = runID
        self.accepted = accepted
    }
}

/// 恢复一次运行的语义（服务端 POST /workflows/runs/{run_id}/resume）。
///
/// 服务端行为（api/main.py 的 resume_workflow_run_endpoint）：
/// - 只从 durable journal 里恢复，**重跑整段脚本**：跑完的步骤不跳过，
///   脚本型运行是从头再执行一遍；
/// - YAML 型运行从最后一个完成的步骤之后继续；
/// - 运行不存在 → 404；这个运行不允许恢复 → 409；
/// - 计划变了（plan inputs changed）→ 409，kind 是 plan_inputs_changed；
/// - 需要人工批准计划 → 403，detail 里带 plan_id；
/// - 快照坏了 → 422；
/// - 需要 cao:write 或 cao:admin 权限。
public struct CAOWorkflowRunResumeOutcome: Equatable, Sendable {
    /// 被恢复的运行标识。
    public let runID: String
    /// 服务端返回的运行状态。
    public let state: String?

    public init(runID: String, state: String?) {
        self.runID = runID
        self.state = state
    }
}

/// 取消/恢复一次运行。
///
/// HTTP 统一走 CAOClient → CAOTransport 这一个出口。
public struct CAOWorkflowRunControlClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 取消一次运行：POST /workflows/runs/{run_id}/cancel。
    public func cancel(runID: String) throws -> CAOWorkflowRunCancelOutcome {
        let id = try validatedRunID(runID, operation: "取消运行")
        let result = try client.request(
            method: "POST",
            url: try runURL(runID: id).appendingPathComponent("cancel")
        )
        let accepted = (result.jsonObject?["success"] as? Bool) ?? true
        return CAOWorkflowRunCancelOutcome(runID: id, accepted: accepted)
    }

    /// 恢复一次运行：POST /workflows/runs/{run_id}/resume。
    ///
    /// 这条路由是**阻塞**的：服务端把整段运行重新驱动一遍，跑完（或再失败）
    /// 才回响应。所以这里的超时给得比别的接口长（默认 10 分钟）。
    ///
    /// - Parameters:
    ///   - decisions: 脚本型运行在某个步骤停住时，人给的恢复决定
    ///     （step_id → rerun / skip）。只有脚本型运行认这个字段，
    ///     YAML 型运行传了会被服务端拒（400）。
    ///   - timeout: 等服务端跑完的秒数。
    public func resume(
        runID: String,
        decisions: [String: String]? = nil,
        timeout: TimeInterval = 600
    ) throws -> CAOWorkflowRunResumeOutcome {
        let id = try validatedRunID(runID, operation: "恢复运行")
        var body: [String: Any]? = nil
        if let decisions, !decisions.isEmpty {
            body = ["decisions": decisions]
        }
        let result = try resumeResponse(runID: id, body: body, timeout: timeout)
        let state = result.jsonObject?["state"] as? String
        return CAOWorkflowRunResumeOutcome(runID: id, state: state)
    }

    // MARK: - 内部实现

    /// 校验运行标识。
    private func validatedRunID(_ runID: String, operation: String) throws -> String {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: operation + " POST /workflows/runs/{run_id}",
                usage: "这个接口需要一个运行标识",
                nextStep: "在运行列表里点某个运行再试",
                cause: "没有选中运行"
            )
        }
        return id
    }

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String) throws -> URL {
        guard let encoded = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "运行控制 POST /workflows/runs/{run_id}",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + runID
            )
        }
        return client.url(for: "/workflows/runs/" + encoded)
    }

    /// 发恢复请求，把「客户端超时不代表服务端停了」这句补进错误里。
    private func resumeResponse(
        runID: String,
        body: [String: Any]?,
        timeout: TimeInterval
    ) throws -> CAOClient.Result {
        do {
            return try client.withTimeout(timeout).request(
                method: "POST",
                url: try runURL(runID: runID).appendingPathComponent("resume"),
                json: body
            )
        } catch let error as OperationError where CAOWorkflowRunControlClient.isTimeout(error) {
            // 客户端等超时了，**不代表服务端停了**：这条路由在服务端是阻塞重跑，
            // 客户端放弃等待时它可能还在跑。不说清这一点，用户会以为恢复没生效
            // 而去点第二次。
            throw OperationError(
                location: error.location,
                usage: error.usage,
                nextStep: CAOWorkflowRunControlClient.timeoutNextStep,
                cause: error.cause + "；客户端超时不代表服务端停了，服务端可能还在重跑这段运行"
            )
        }
    }

    // MARK: - 超时的语义

    /// 恢复结束后的说法。
    ///
    /// 恢复这条路由在服务端是**阻塞**的：服务端把整段运行重新驱动完才回响应。
    /// 所以这条消息出现时恢复已经结束了 —— 说「已请求」会骗人
    ///（界面看上去像「刚发出去，还没跑」）。
    public static func resumeFinishedMessage(runID: String, state: String?) -> String {
        let trimmed = state?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stateText = trimmed.isEmpty
            ? "未知（服务端没有回状态，刷新运行详情看最终状态）"
            : trimmed
        return "恢复已结束，" + runID + " 状态 " + stateText
    }

    /// 超时之后给用户看的话：客户端不等了，服务端可能还在跑。
    public static let timeoutNextStep = "客户端超时不代表服务端停了：服务端可能还在重跑这段运行。"
        + "稍后刷新运行详情看最终状态，别重复点恢复。"

    /// 这个错误是不是「等超时了」。
    ///
    /// 传输层把超时报成 OperationError，原因里带「超时」二字
    /// （CAOTransport：请求超时 / 连接超时）。这里按原因文本判，
    /// 与传输层的口径一致；判不出来就当不是超时（宁可少说一句，也不误报）。
    public static func isTimeout(_ error: Error) -> Bool {
        guard let operationError = error as? OperationError else { return false }
        return operationError.cause.contains("超时")
    }
}

/// 从「恢复失败」的错误里读出需要人工批准时的计划标识。
///
/// 服务端在计划需要批准时回 403，detail 是
/// {kind: "approval_required", plan_id: ..., message: ...}。
/// CAOError 已经把 detail 里的字符串字段收进 detailMeta，所以直接读 plan_id 即可。
public enum CAOWorkflowResumeApproval {
    /// 服务端拒的是「这个计划还没批准」时，返回它的 plan_id。
    public static func planID(from error: Error) -> String? {
        guard let caoError = error as? CAOError else { return nil }
        guard caoError.statusCode == 403 else { return nil }
        guard let kind = caoError.kind ?? caoError.detailMeta["kind"],
              kind.lowercased().contains("approval_required") else {
            return nil
        }
        guard let planID = caoError.detailMeta["plan_id"], !planID.isEmpty else { return nil }
        return planID
    }

    /// 人话说明：把「要批准哪个计划」和「下一步做什么」说清楚。
    public static func message(for error: Error) -> String? {
        guard let caoError = error as? CAOError else { return nil }
        guard let planID = planID(from: error) else { return nil }
        return "这个运行的计划还没批准，需要先批准计划 " + planID
            + "（在「工作流」的运行页点批准，或用 cao workflow approve " + planID + "），再点恢复。"
    }
}

extension CAOWorkflowRunControlClient: Sendable {}
