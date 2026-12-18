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
    /// 被拦下那次的入参。批准后带同样的入参重跑。
    let inputs: [String: Any]

    var id: String { planID }

    /// 入参的值可能是数字或布尔，没法直接比，
    /// 所以相等只看计划标识、workflow 名与说明这三样。
    static func == (lhs: PendingWorkflowApproval, rhs: PendingWorkflowApproval) -> Bool {
        lhs.planID == rhs.planID
            && lhs.workflowName == rhs.workflowName
            && lhs.message == rhs.message
    }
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
    /// 输入表单正在为哪个 workflow 服务。空就是表单没开。
    @Published private(set) var formWorkflowName: String?
    /// 输入表单的行（按声明生成的键值行）。
    @Published private(set) var inputRows: [CAOWorkflowInputRow] = []
    /// 输入表单的错（读不到声明，或某一行填错了）。
    @Published private(set) var inputFormError: String?

    private let workflowClient: CAOWorkflowListClient
    private let approvalService: CAOWorkflowApprovalService
    private let editorClient: CAOWorkflowEditorClient
    private var timer: Timer?

    /// 自动刷新间隔。运行状态会自己变，定时重读才看得出变化。
    private let refreshInterval: TimeInterval

    init(
        workflowClient: CAOWorkflowListClient = CAOWorkflowListClient(),
        approvalService: CAOWorkflowApprovalService? = nil,
        editorClient: CAOWorkflowEditorClient? = nil,
        refreshInterval: TimeInterval = 5
    ) {
        self.workflowClient = workflowClient
        self.editorClient = editorClient ?? CAOWorkflowEditorClient(client: workflowClient.client)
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
        startRun(workflowName: workflowName, inputs: [:])
    }

    /// 带输入表单里的入参启动一次运行（票 #52 的 B10）。
    ///
    /// 入参按 workflow 声明的类型换算（int 发数字、bool 发布尔），
    /// 换算不出来的行会让这次启动被拦下并把原因写在表单上。
    func runWithInputs(workflowName: String) {
        let errors = CAOWorkflowInputForm.errors(in: inputRows)
        guard errors.isEmpty else {
            inputFormError = errors.joined(separator: L10n.s("; "))
            actionMessage = nil
            actionErrorMessage = inputFormError
            return
        }
        inputFormError = nil
        startRun(workflowName: workflowName, inputs: CAOWorkflowInputForm.payload(from: inputRows))
    }

    /// 打开输入表单：按 workflow 声明的 inputs 生成键值行。
    func openInputForm(workflowName: String) {
        formWorkflowName = workflowName
        inputFormError = nil
        let client = editorClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let spec = try client.fetchSpec(name: workflowName)
                let rows = CAOWorkflowInputForm.rows(from: spec.inputs)
                DispatchQueue.main.async {
                    self?.inputRows = rows
                    self?.inputFormError = nil
                }
            } catch {
                DispatchQueue.main.async {
                    // 读不到声明就留一行空的：用户还能自己填名字与值。
                    self?.inputRows = []
                    self?.inputFormError = L10n.s("Cannot read ") + workflowName + L10n.s(" input declaration, you can fill it in yourself: ")
                        + Self.describe(error)
                }
            }
        }
    }

    /// 关掉输入表单。
    func closeInputForm() {
        formWorkflowName = nil
        inputRows = []
        inputFormError = nil
    }

    /// 加一行空输入。
    func addInputRow() {
        inputRows.append(
            CAOWorkflowInputRow(id: "manual:" + UUID().uuidString, key: "", value: "")
        )
        invalidatePendingApprovalIfInputsChanged()
    }

    /// 删掉一行输入。
    func removeInputRow(id: String) {
        inputRows.removeAll { $0.id == id }
        invalidatePendingApprovalIfInputsChanged()
    }

    /// 改一行输入（键或值）。
    func updateInputRow(id: String, key: String? = nil, value: String? = nil) {
        guard let index = inputRows.firstIndex(where: { $0.id == id }) else { return }
        if let key { inputRows[index].key = key }
        if let value { inputRows[index].value = value }
        inputFormError = nil
        invalidatePendingApprovalIfInputsChanged()
    }

    /// 入参真改了，之前那个待批的计划就作废。
    ///
    /// CAO 的计划绑定脚本与入参（服务端会回 plan_inputs_changed）：
    /// 入参改了还批准旧计划，跑的就是旧入参。
    /// 所以这里直接把待批的计划清掉，让人重新运行一次拿新的计划。
    /// 改了个寂寞（值没变）就留着计划：它覆盖的还是同一份入参。
    private func invalidatePendingApprovalIfInputsChanged() {
        guard let pending = pendingApproval else { return }
        let current = CAOWorkflowInputForm.payload(from: inputRows)
        guard !CAOWorkflowInputForm.inputsMatch(current, pending.inputs) else { return }
        pendingApproval = nil
        actionMessage = L10n.s("The input arguments changed, so the pending plan is void — run it again")
        actionErrorMessage = nil
    }

    /// 启动一次运行（带入参）。
    private func startRun(workflowName: String, inputs: [String: Any]) {
        guard runningWorkflowName == nil else { return }
        runningWorkflowName = workflowName
        actionMessage = nil
        actionErrorMessage = nil
        let service = approvalService
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = service.startRun(workflowName: workflowName, inputs: inputs)
            DispatchQueue.main.async {
                self?.runningWorkflowName = nil
                self?.applyStartOutcome(outcome, workflowName: workflowName, inputs: inputs)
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
                    self?.actionMessage = L10n.s("Deleted run ") + runID
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.deletingIdentifier = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Delete run"), error: error)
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
                    self?.actionMessage = L10n.s("Deleted workflow ") + name
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.deletingIdentifier = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Delete workflow"), error: error)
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
        let inputs = pending.inputs
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = service.approveAndStart(
                planID: pending.planID,
                workflowName: pending.workflowName,
                inputs: inputs
            )
            DispatchQueue.main.async {
                self?.runningWorkflowName = nil
                self?.applyStartOutcome(outcome, workflowName: pending.workflowName, inputs: inputs)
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
                    self?.actionMessage = L10n.s("Rejected plan ") + pending.planID + L10n.s(" (recorded)")
                    self?.refreshApprovalDecisions()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Reject plan"), error: error)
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
    private func applyStartOutcome(
        _ outcome: CAOWorkflowStartOutcome,
        workflowName: String,
        inputs: [String: Any]
    ) {
        switch outcome {
        case .started(let runID, let state):
            pendingApproval = nil
            lastStartedRunID = runID
            actionMessage = L10n.s("Started run ") + runID + L10n.s("(") + state + L10n.s(") #2")
            refresh()
        case .approvalRequired(let refusal):
            pendingApproval = PendingWorkflowApproval(
                planID: refusal.planID ?? "",
                workflowName: workflowName,
                message: refusal.message,
                inputs: inputs
            )
            actionMessage = L10n.s("This plan needs human approval before it can run: ") + workflowName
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
            L10n.s("Read the CAO workflow and run list"),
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
                L10n.s("Failed to read the CAO workflow list: ") + message,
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
            action + L10n.s("Failed: ") + message,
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
