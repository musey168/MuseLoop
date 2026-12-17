import Foundation
import Combine
import MuseLoopKit

/// 等人批准的计划。
///
/// 服务端拦下一次脚本型 workflow 的运行时会给出 plan_id；
/// 人批准之后重跑才真的开始，拒绝则记进台账。
struct PendingWorkflowApproval: Equatable, Identifiable {
    /// 要批准的计划标识。
    let planID: String
    /// 这个计划属于哪个 workflow。
    let workflowName: String
    /// 服务端给的人话说明。
    let message: String

    var id: String { planID }
}

/// 界面上「workflow 与运行列表」的数据源。
///
/// 读的是 CAO 的接口：GET /workflows 拿定义，GET /workflows/runs 拿运行。
/// 启动运行走 POST /workflows/runs:submit，删除运行与脚本走各自的 DELETE 路由。
/// 脚本型 workflow 的首次运行会被服务端拦下等批准（票 #33）：
/// 批准后重跑才开始，拒绝记进本机台账。
@MainActor
final class WorkflowListModel: ObservableObject {
    /// 最近一次读到的快照。
    @Published private(set) var snapshot: CAOWorkflowSnapshot?
    /// 最近一次读失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 最近一次动作（启动/删除/审批）的结果说明。成功与失败都写这里。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的原因（人话）。有值就是失败。
    @Published private(set) var actionErrorMessage: String?
    /// 正在启动运行的 workflow 名。非空表示这个 workflow 正在被启动。
    @Published private(set) var runningWorkflowName: String?
    /// 正在删除的对象标识（运行 id 或 workflow 名）。
    @Published private(set) var deletingIdentifier: String?
    /// 最近一次成功启动的运行标识。
    @Published private(set) var lastStartedRunID: String?
    /// 等人批准的计划。非空就是有一个运行被服务端拦下了。
    @Published private(set) var pendingApproval: PendingWorkflowApproval?
    /// 审批决定记录（批准与拒绝都记），新的在最后。
    @Published private(set) var approvalDecisions: [WorkflowApprovalDecision] = []

    private let workflowClient: CAOWorkflowListClient
    private let approvalService: CAOWorkflowApprovalService
    private var timer: Timer?

    /// 自动刷新间隔。运行状态会自己变，定时重读才看得出变化。
    private let refreshInterval: TimeInterval

    init(
        workflowClient: CAOWorkflowListClient = CAOWorkflowListClient(),
        approvalService: CAOWorkflowApprovalService? = nil,
        refreshInterval: TimeInterval = 5
    ) {
        self.workflowClient = workflowClient
        self.approvalService = approvalService ?? CAOWorkflowApprovalService(
            workflowClient: workflowClient,
            planClient: CAOPlanApprovalClient(client: workflowClient.client),
            ledger: WorkflowApprovalLedger()
        )
        self.refreshInterval = refreshInterval
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: CAOWorkflowListState {
        CAOWorkflowListState.resolve(
            snapshot: snapshot,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 所有 workflow 定义。
    var workflows: [CAOWorkflowDefinition] {
        snapshot?.workflows ?? []
    }

    /// 所有运行。
    var runs: [CAOWorkflowRun] {
        snapshot?.runs ?? []
    }

    /// 进入界面时调用：先读一次，然后开始定时刷新。
    func start() {
        refresh()
        refreshApprovalDecisions()
        startTimer()
    }

    /// 停止定时刷新。
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 手动刷新：重新读一遍 CAO。
    func refresh() {
        isLoading = true
        let client = workflowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let snapshot = try client.fetchSnapshot()
                DispatchQueue.main.async {
                    self?.apply(snapshot: snapshot)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 启动一次运行。
    ///
    /// 成功后刷新列表（新运行会出现在运行列表里），并把运行 id 报给界面。
    /// 服务端因为要审批而拦下时（脚本型 workflow 的新计划），
    /// 把 plan_id 放进 pendingApproval，等人批准或拒绝。
    func run(workflowName: String) {
        guard runningWorkflowName == nil else { return }
        runningWorkflowName = workflowName
        actionMessage = nil
        actionErrorMessage = nil
        let service = approvalService
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = service.startRun(workflowName: workflowName)
            DispatchQueue.main.async {
                self?.runningWorkflowName = nil
                self?.applyStartOutcome(outcome, workflowName: workflowName)
            }
        }
    }

    /// 删除一次运行。
    func deleteRun(runID: String) {
        guard deletingIdentifier == nil else { return }
        deletingIdentifier = runID
        actionMessage = nil
        actionErrorMessage = nil
        let client = workflowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try client.deleteRun(runID: runID)
                DispatchQueue.main.async {
                    self?.deletingIdentifier = nil
                    self?.actionMessage = "已删除运行 " + runID
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.deletingIdentifier = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: "删除运行", error: error)
                }
            }
        }
    }

    /// 删除一个 workflow 脚本。
    func deleteWorkflow(name: String) {
        guard deletingIdentifier == nil else { return }
        deletingIdentifier = name
        actionMessage = nil
        actionErrorMessage = nil
        let client = workflowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try client.deleteWorkflow(name: name)
                DispatchQueue.main.async {
                    self?.deletingIdentifier = nil
                    self?.actionMessage = "已删除 workflow " + name
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.deletingIdentifier = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: "删除 workflow", error: error)
                }
            }
        }
    }

    /// 批准等着的那个计划，然后重跑。
    ///
    /// 批准之后运行才开始；脚本或入参变了的话，服务端会再拦一次，
    /// 新的 plan_id 继续等下一次批准。
    func approvePendingApproval() {
        guard let pending = pendingApproval else { return }
        guard runningWorkflowName == nil else { return }
        runningWorkflowName = pending.workflowName
        actionMessage = nil
        actionErrorMessage = nil
        let service = approvalService
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = service.approveAndStart(
                planID: pending.planID,
                workflowName: pending.workflowName
            )
            DispatchQueue.main.async {
                self?.runningWorkflowName = nil
                self?.applyStartOutcome(outcome, workflowName: pending.workflowName)
                self?.refreshApprovalDecisions()
            }
        }
    }

    /// 拒绝等着的那个计划：记进台账，不放行运行。
    func rejectPendingApproval(reason: String = "") {
        guard let pending = pendingApproval else { return }
        actionMessage = nil
        actionErrorMessage = nil
        let service = approvalService
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try service.reject(
                    planID: pending.planID,
                    workflowName: pending.workflowName,
                    reason: reason
                )
                DispatchQueue.main.async {
                    self?.pendingApproval = nil
                    self?.actionMessage = "已拒绝计划 " + pending.planID + "（已记录）"
                    self?.refreshApprovalDecisions()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: "拒绝计划", error: error)
                }
            }
        }
    }

    /// 重读审批决定记录。
    func refreshApprovalDecisions() {
        let service = approvalService
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let decisions = service.decisions()
            DispatchQueue.main.async {
                self?.approvalDecisions = decisions
            }
        }
    }

    /// 启动结果落到界面上。
    private func applyStartOutcome(_ outcome: CAOWorkflowStartOutcome, workflowName: String) {
        switch outcome {
        case .started(let runID, let state):
            pendingApproval = nil
            lastStartedRunID = runID
            actionMessage = "已启动运行 " + runID + "（" + state + "）"
            refresh()
        case .approvalRequired(let refusal):
            pendingApproval = PendingWorkflowApproval(
                planID: refusal.planID ?? "",
                workflowName: workflowName,
                message: refusal.message
            )
            actionMessage = "这个计划要人批准才能运行：" + workflowName
            actionErrorMessage = nil
        case .failed(let message):
            actionErrorMessage = message
        }
    }

    /// 读到新快照。
    private func apply(snapshot: CAOWorkflowSnapshot) {
        self.snapshot = snapshot
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "workflow.list.refreshed",
            "读到 CAO workflow 与运行列表",
            fields: [
                "subject": "cao-server",
                "workflows": String(snapshot.workflows.count),
                "runs": String(snapshot.runs.count)
            ]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        self.isLoading = false
        let message = Self.describe(error)
        self.errorMessage = message
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "workflow.list.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "workflow.list.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "workflow.list.failed",
                "读取 CAO workflow 列表失败：" + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 动作失败：把原因写进日志（界面上给 actionErrorMessage）。
    private func logFailure(action: String, error: Error) {
        let message = Self.describe(error)
        Logger.shared.log(
            .error,
            "workflow.action.failed",
            action + "失败：" + message,
            fields: ["subject": "cao-server", "action": action]
        )
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    private func startTimer() {
        stop()
        let timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        timer.tolerance = 1
        self.timer = timer
    }
}
