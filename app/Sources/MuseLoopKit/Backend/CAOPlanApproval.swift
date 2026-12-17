import Foundation

/// 服务端拦下一次运行时的「审批拒绝」。
///
/// 对应 CAO 后端的结构化失败体：
/// `{"detail": {"kind": "approval_required", "plan_id": "plan-v2:…", "message": "…"}}`（403），
/// 以及冻结失败时的 `{"kind": "plan_identity_unavailable", "plan_id": null, …}`（503）。
///
/// kind 是权威字段，调用方按它分支，不按状态码猜。
public struct CAOPlanApprovalRefusal: Equatable, Sendable {
    /// 拒绝的种类。
    public enum Kind: String, Equatable, Sendable {
        /// 这个计划还没被人批准过。
        case approvalRequired = "approval_required"
        /// CAO 自己读不出计划的标识（冻结失败），人无法批准。
        case planIdentityUnavailable = "plan_identity_unavailable"
    }

    /// 拒绝的种类。
    public let kind: Kind
    /// 要批准的计划标识。冻结失败时没有（nil）。
    public let planID: String?
    /// 服务端给的人话说明，原样保留。
    public let message: String

    public init(kind: Kind, planID: String?, message: String) {
        self.kind = kind
        self.planID = planID
        self.message = message
    }

    /// 从一次失败里解析出审批拒绝。不是审批拒绝就返回 nil。
    public static func parse(_ error: Error) -> CAOPlanApprovalRefusal? {
        guard let caoError = error as? CAOError,
              let rawKind = caoError.kind,
              let kind = Kind(rawValue: rawKind) else {
            return nil
        }
        // 票 #48：null 的 plan_id 不能变成字符串 "null" 这样的假标识。
        let planID = caoError.detailMeta["plan_id"].flatMap { value -> String? in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "null" || trimmed == "<null>" { return nil }
            return trimmed
        }
        return CAOPlanApprovalRefusal(
            kind: kind,
            planID: planID,
            message: caoError.detail.isEmpty ? caoError.description : caoError.detail
        )
    }

    /// 人可以批准吗（有没有可批准的标识）。
    public var isApprovable: Bool {
        kind == .approvalRequired && planID != nil
    }
}

/// 批准一个计划的回执（POST /workflows/plans/approve 的响应）。
///
/// `changed` 说明这一次调用是否真的记下了批准：重复批准同一个计划会返回
/// approved = true、changed = false，并带上当初的批准时间与批准人。
public struct CAOPlanApproval: Equatable, Sendable {
    /// 被批准的计划标识（原样，不做任何改写）。
    public let planID: String
    /// 批准后是不是已经生效。
    public let approved: Bool
    /// 这一次调用是不是新记下了批准。
    public let changed: Bool
    /// 批准时间（ISO-8601 原文）。
    public let approvedAt: String?
    /// 批准人（服务端解析出来的本机账号）。
    public let approvedBy: String?

    public init(
        planID: String,
        approved: Bool,
        changed: Bool,
        approvedAt: String? = nil,
        approvedBy: String? = nil
    ) {
        self.planID = planID
        self.approved = approved
        self.changed = changed
        self.approvedAt = approvedAt
        self.approvedBy = approvedBy
    }

    /// 从响应 JSON 解析。缺 plan_id 时这一行不算。
    public init?(json: [String: Any]) {
        let planID = json["plan_id"] as? String ?? ""
        guard !planID.isEmpty else { return nil }
        self.init(
            planID: planID,
            approved: json["approved"] as? Bool ?? false,
            changed: json["changed"] as? Bool ?? false,
            approvedAt: json["approved_at"] as? String,
            approvedBy: json["approved_by"] as? String
        )
    }
}

/// 某个运行的计划状态（GET /workflows/runs/{run_id}/plan 的响应）。
///
/// `plan_id` 为 nil 表示这个运行没有计划（声明式运行，或者脚本冻结失败）；
/// `approved` 为 nil 同理。这两种「没有」和「还没批准」要区别对待，所以分开两个字段。
public struct CAOWorkflowPlan: Equatable, Sendable {
    /// 运行标识。
    public let runID: String
    /// 运行形态：script 或 yaml。
    public let tier: String
    /// 计划标识。没有计划时是 nil。
    public let planID: String?
    /// 计划是否已经批准。没有计划时是 nil。
    public let approved: Bool?
    /// 批准时间（ISO-8601 原文）。
    public let approvedAt: String?
    /// 批准人。
    public let approvedBy: String?

    public init(
        runID: String,
        tier: String,
        planID: String? = nil,
        approved: Bool? = nil,
        approvedAt: String? = nil,
        approvedBy: String? = nil
    ) {
        self.runID = runID
        self.tier = tier
        self.planID = planID
        self.approved = approved
        self.approvedAt = approvedAt
        self.approvedBy = approvedBy
    }

    /// 从响应 JSON 解析。缺 run_id 时这一行不算。
    public init?(json: [String: Any]) {
        let runID = json["run_id"] as? String ?? ""
        guard !runID.isEmpty else { return nil }
        let planID = json["plan_id"] as? String
        self.init(
            runID: runID,
            tier: json["tier"] as? String ?? "unknown",
            planID: (planID?.isEmpty ?? true) ? nil : planID,
            approved: json["approved"] as? Bool,
            approvedAt: json["approved_at"] as? String,
            approvedBy: json["approved_by"] as? String
        )
    }
}

/// 计划审批的 HTTP 客户端。
///
/// 所有请求都走票 #9 的 CAOClient（CAOTransport 是唯一 HTTP 出口）。
public struct CAOPlanApprovalClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 批准一个计划：POST /workflows/plans/approve。
    ///
 /// 幂等：重复批准同一个计划不会报错，只会告诉你这一次没有改变任何东西
    /// （changed = false）。这条路由要 cao:admin 权限，本机默认关闭鉴权时直接通过。
    public func approve(planID: String) throws -> CAOPlanApproval {
        let id = planID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "批准 workflow 计划 POST /workflows/plans/approve",
                usage: "POST /workflows/plans/approve 必须带 plan_id（要批准的计划标识）",
                nextStep: "从服务端给的审批拒绝里复制 plan_id 再批准",
                cause: "没有计划标识"
            )
        }
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows/plans/approve"),
            json: ["plan_id": id]
        )
        guard let object = result.jsonObject, let approval = CAOPlanApproval(json: object) else {
            throw OperationError(
                location: "批准 workflow 计划 POST " + client.url(for: "/workflows/plans/approve").absoluteString,
                usage: "POST /workflows/plans/approve 返回 {plan_id, approved, changed, approved_at, approved_by}",
                nextStep: "稍后重试；若一直这样，查 cao-server 日志",
                cause: "响应正文里没有 plan_id：" + String(result.text.prefix(200))
            )
        }
        return approval
    }

    /// 读某个运行的计划状态：GET /workflows/runs/{run_id}/plan。
    public func fetchPlan(runID: String) throws -> CAOWorkflowPlan {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "读 workflow 运行的计划 GET /workflows/runs/{run_id}/plan",
                usage: "GET /workflows/runs/{run_id}/plan 需要一个运行标识",
                nextStep: "在运行列表里点某个运行再试",
                cause: "没有选中运行"
            )
        }
        let result = try client.request(method: "GET", url: try runURL(runID: id))
        guard let object = result.jsonObject, let plan = CAOWorkflowPlan(json: object) else {
            throw OperationError(
                location: "读 workflow 运行的计划 GET /workflows/runs/{run_id}/plan",
                usage: "GET /workflows/runs/{run_id}/plan 返回 {run_id, tier, plan_id, approved}",
                nextStep: "确认运行标识没过期，再试一次",
                cause: "响应正文里没有 run_id：" + String(result.text.prefix(200))
            )
        }
        return plan
    }

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String) throws -> URL {
        guard let encoded = runID.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "读 workflow 运行的计划 GET /workflows/runs/{run_id}/plan",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + runID
            )
        }
        return client.url(for: "/workflows/runs/" + encoded + "/plan")
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOPlanApprovalClient: Sendable {}
