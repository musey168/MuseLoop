import Foundation

/// 一次「启动 workflow 运行」的结果。
///
/// 三种可能：跑起来了、被服务端拦下等批准、或者别的失败。
/// 拦下与失败分开，是因为拦下时人还有一个动作要做（批准或拒绝）。
public enum CAOWorkflowStartOutcome: Equatable, Sendable {
    /// 已经在跑。带着运行标识与运行状态。
    case started(runID: String, state: String)
    /// 被服务端拦下：这个计划要人批准才能跑。
    case approvalRequired(CAOPlanApprovalRefusal)
    /// 别的失败，一句人话说明。
    case failed(String)

    /// 是不是被拦下等批准。
    public var needsApproval: Bool {
        if case .approvalRequired = self { return true }
        return false
    }

    /// 跑起来了就返回运行标识，否则 nil。
    public var runID: String? {
        if case .started(let runID, _) = self { return runID }
        return nil
    }
}

/// 计划审批的服务：把「启动运行」「批准」「拒绝」串成一条人能操作的流程。
///
/// CAO 的规则（票 #33）：
/// - 脚本型 workflow 的每个新计划，第一次运行一律被拦下，返回 plan_id；
/// - 人批准（POST /workflows/plans/approve）之后重跑，运行才开始；
/// - 拒绝不放行运行，后端也没有拒绝接口，所以拒绝由本机台账留痕。
public struct CAOWorkflowApprovalService {
    /// workflow 与运行的客户端（票 #27）。
    public let workflowClient: CAOWorkflowListClient
    /// 计划审批的客户端。
    public let planClient: CAOPlanApprovalClient
    /// 审批决定的本机台账。
    public let ledger: WorkflowApprovalLedger

    public init(
        workflowClient: CAOWorkflowListClient = CAOWorkflowListClient(),
        planClient: CAOPlanApprovalClient = CAOPlanApprovalClient(),
        ledger: WorkflowApprovalLedger = WorkflowApprovalLedger()
    ) {
        self.workflowClient = workflowClient
        self.planClient = planClient
        self.ledger = ledger
    }

    // MARK: - 启动

    /// 启动一次运行。
    ///
    /// 服务端因为要审批而拦下时，返回 .approvalRequired（带 plan_id），
    /// 这时不会有运行行——被拦下的运行不算「跑过」。
    public func startRun(
        workflowName: String,
        inputs: [String: Any] = [:]
    ) -> CAOWorkflowStartOutcome {
        do {
            let ack = try workflowClient.submitRun(workflowName: workflowName, inputs: inputs)
            return .started(runID: ack.runID, state: ack.state)
        } catch {
            if let refusal = CAOPlanApprovalRefusal.parse(error) {
                Logger.shared.log(
                    .warn,
                    "workflow.plan.approval_required",
                    "workflow 运行被拦下，等人批准：" + workflowName,
                    fields: [
                        "subject": "cao-server",
                        "workflow": workflowName,
                        "kind": refusal.kind.rawValue,
                        "plan_id": refusal.planID ?? ""
                    ]
                )
                return .approvalRequired(refusal)
            }
            return .failed(Self.describe(error))
        }
    }

    // MARK: - 批准

    /// 批准一个计划，然后重跑这次运行。
    ///
    /// 批准先记台账（这次批准确实发生过），再重跑；
    /// 重跑仍然被拦下时（例如脚本或入参变了，plan_id 也就变了），
    /// 把新的 plan_id 原样交回，界面继续等下一次批准。
    public func approveAndStart(
        planID: String,
        workflowName: String,
        inputs: [String: Any] = [:]
    ) -> CAOWorkflowStartOutcome {
        do {
            let approval = try planClient.approve(planID: planID)
            try ledger.record(
                WorkflowApprovalDecision.make(
                    planID: approval.planID,
                    decision: .approved,
                    workflowName: workflowName
                )
            )
            Logger.shared.log(
                .info,
                "workflow.plan.approved",
                "已批准 workflow 计划：" + workflowName,
                fields: [
                    "subject": "cao-server",
                    "workflow": workflowName,
                    "plan_id": approval.planID,
                    "changed": approval.changed ? "true" : "false"
                ]
            )
            return startRun(workflowName: workflowName, inputs: inputs)
        } catch {
            return .failed(Self.describe(error))
        }
    }

    // MARK: - 拒绝

    /// 拒绝一个计划：记进台账，不放行运行。
    ///
    /// 后端没有拒绝接口，所以这里只留痕；下一次运行仍会被服务端拦下。
    /// 记不下来就抛错：拒绝没有记录不能装作记下了。
    public func reject(planID: String, workflowName: String, reason: String = "") throws {
        let decision = WorkflowApprovalDecision.make(
            planID: planID,
            decision: .rejected,
            workflowName: workflowName,
            note: reason
        )
        try ledger.record(decision)
        Logger.shared.log(
            .warn,
            "workflow.plan.rejected",
            "已拒绝 workflow 计划：" + workflowName,
            fields: [
                "subject": "cao-server",
                "workflow": workflowName,
                "plan_id": planID,
                "note": reason
            ]
        )
    }

    // MARK: - 查询

    /// 读某个运行的计划状态（GET /workflows/runs/{run_id}/plan）。
    public func plan(ofRunID runID: String) throws -> CAOWorkflowPlan {
        try planClient.fetchPlan(runID: runID)
    }

    /// 台账里的全部决定。
    public func decisions() -> [WorkflowApprovalDecision] {
        ledger.decisions()
    }

    // MARK: - 内部实现

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

// 三个组成部分都不可变，可以跨线程用。
extension CAOWorkflowApprovalService: Sendable {}
