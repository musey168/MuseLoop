import Foundation
import Combine
import MuseLoopKit

/// 界面上「一次运行详情」的数据源。
///
/// 读的是 CAO 的 GET /workflows/runs/{run_id}：运行整体状态 + 每一步的状态、输出、失败原因。
/// 运行还在跑时定时重读，状态变化才看得出。
/// 步骤终端画面是票 #29，事件流是票 #30，这里都不碰。
@MainActor
final class WorkflowRunDetailModel: ObservableObject {
    /// 正在看的运行标识。
    let runID: String
    /// 最近一次读到的详情。
    @Published private(set) var detail: CAOWorkflowRunDetail?
    /// 最近一次读失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 这次运行的 workflow 的 spec（用来知道每一步的调用类型）。
    ///
    /// 运行详情本身不带调用类型，spec 里才有。读不到就写明「调用类型未知」，不猜。
    @Published private(set) var spec: CAOWorkflowSpecDocument?
    /// 读 spec 失败的原因（人话）。有值就是读不到。
    @Published private(set) var specErrorMessage: String?

    // MARK: - B9：结果面板、取消/恢复、跟随运行中的步骤、进度与时长

    /// 运行结果面板的数据（终态才有）。
    @Published private(set) var result: CAOWorkflowRunResult?
    /// 读结果失败的说明（人话）。
    @Published private(set) var resultErrorMessage: String?
    /// 正在读结果。
    @Published private(set) var isLoadingResult = false
    /// 取消/恢复的动作在飞（在飞时按钮禁用，不让连点）。
    @Published private(set) var isActing = false
    /// 动作的结果说明（人话）。
    @Published private(set) var actionMessage: String?
    /// 动作失败的说明（人话）。
    @Published private(set) var actionErrorMessage: String?
    /// 「跟随运行中的步骤」的状态（开关 + 当前选中的步骤）。
    ///
    /// 规则本身在 MuseLoopKit 的 RunStepFollow 里（纯逻辑，可直接检查），
    /// 这里只负责把结果发到界面上。
    @Published private(set) var follow: RunStepFollow = RunStepFollow()
    /// 当前选中的事件（票 B13：选中事件后，下方联动显示那一步的终端）。
    @Published private(set) var selectedEvent: CAOWorkflowEvent?

    /// 运行对比的数据源（票 #32）：挑一次别的运行，按步骤对齐看差异。
    let compareModel: WorkflowRunCompareModel
    /// 产物的数据源（票 #32）：列出这次运行产出的报告文件并查看正文。
    let artifactsModel: WorkflowRunArtifactsModel
    /// 诊断包导出的数据源（票 #32）：把这次运行的诊断信息导出成 JSON 文件。
    let diagnosticsModel: WorkflowRunDiagnosticsModel

    private let detailClient: CAOWorkflowRunDetailClient
    /// 读运行结果的数据源（GET /workflows/runs/{id}/result）。
    private let resultClient: CAOWorkflowRunResultClient
    /// 取消/恢复运行的数据源。
    private let controlClient: CAOWorkflowRunControlClient
    /// 已经读过结果的那次运行状态（变了才重读，避免每 3 秒刷一次）。
    private var resultLoadedForState: String?
    /// 读 spec（拿调用类型）。
    private let editorClient: CAOWorkflowEditorClient
    /// 已经读过 spec 的 workflow 名：同一个 workflow 不重复读。
    private var loadedSpecName: String?
    private var timer: Timer?
    /// 每一步的终端（票 #29）：按步骤标识存，界面按这个取。
    private var stepTerminals: [String: StepTerminalModel] = [:]
    /// 自动刷新间隔。运行状态会自己变，定时重读才看得出变化。
    private let refreshInterval: TimeInterval

    init(
        runID: String,
        detailClient: CAOWorkflowRunDetailClient = CAOWorkflowRunDetailClient(),
        resultClient: CAOWorkflowRunResultClient = CAOWorkflowRunResultClient(),
        controlClient: CAOWorkflowRunControlClient = CAOWorkflowRunControlClient(),
        editorClient: CAOWorkflowEditorClient = CAOWorkflowEditorClient(),
        refreshInterval: TimeInterval = 3,
        compareModel: WorkflowRunCompareModel? = nil,
        artifactsModel: WorkflowRunArtifactsModel? = nil,
        diagnosticsModel: WorkflowRunDiagnosticsModel? = nil
    ) {
        self.runID = runID
        self.detailClient = detailClient
        self.resultClient = resultClient
        self.controlClient = controlClient
        self.editorClient = editorClient
        self.refreshInterval = refreshInterval
        self.compareModel = compareModel ?? WorkflowRunCompareModel(runID: runID)
        self.artifactsModel = artifactsModel ?? WorkflowRunArtifactsModel(runID: runID)
        self.diagnosticsModel = diagnosticsModel ?? WorkflowRunDiagnosticsModel(runID: runID)
    }

    /// 界面状态：加载中 / 错误态 / 内容态。
    var state: CAOWorkflowRunDetailState {
        CAOWorkflowRunDetailState.resolve(
            detail: detail,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 每一步的详情。
    var steps: [CAOWorkflowStepDetail] {
        detail?.steps ?? []
    }

    /// 失败的步骤。
    var failedSteps: [CAOWorkflowStepDetail] {
        detail?.failedSteps ?? []
    }

    /// 步骤进度（已结束 / 总数）。
    var stepProgress: CAOWorkflowStepProgress {
        detail?.stepProgress ?? CAOWorkflowStepProgress(states: [])
    }

    /// 正在跑的那一步的标识。没有在跑的步骤时是 nil。
    var runningStepID: String? {
        detail?.steps.first(where: { $0.isRunning })?.id
    }

    /// 选中某一步。手动选了就关掉「跟随运行中的步骤」（跟 CAO Web UI 一个口径）。
    func selectStep(id: String) {
        var next = follow
        next.select(stepID: id)
        follow = next
    }

    /// 开关「跟随运行中的步骤」。打开时立刻跟到正在跑的那一步。
    func setFollowRunningStep(_ on: Bool) {
        var next = follow
        next.set(on: on, runningStepID: runningStepID)
        follow = next
    }

    /// 读一次运行结果（终态才有意义）。
    ///
    /// - Parameter force: true 时不管之前读没读过都重读（取消/恢复之后要重读）。
    func loadResult(force: Bool = false) {
        guard !isLoadingResult else { return }
        if !force, let result, resultLoadedForState == result.state {
            return
        }
        isLoadingResult = true
        resultErrorMessage = nil
        let client = resultClient
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let value = try client.fetchResult(runID: runID)
                DispatchQueue.main.async {
                    self?.isLoadingResult = false
                    self?.result = value
                    self?.resultLoadedForState = value.state
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isLoadingResult = false
                    self?.resultErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Read the run result"), error: error)
                }
            }
        }
    }

    /// 取消这次运行。
    ///
    /// 服务端是**协作式**取消：正在跑的那一步会跑到自然结束，运行才落成 cancelled。
    func cancelRun() {
        guard !isActing else { return }
        isActing = true
        actionMessage = nil
        actionErrorMessage = nil
        let client = controlClient
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let outcome = try client.cancel(runID: runID)
                DispatchQueue.main.async {
                    self?.isActing = false
                    self?.actionMessage = outcome.accepted
                        ? L10n.s("Cancellation requested ") + runID + L10n.s(" (the running step finishes first, then the run becomes cancelled)")
                        : L10n.s("The server did not accept the cancellation request")
                    self?.resultLoadedForState = nil
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isActing = false
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Cancelled run ") + runID, error: error)
                }
            }
        }
    }

    /// 恢复这次运行。
    ///
    /// 语义要点（服务端语义，不是猜的）：
    /// - 脚本型运行会**从头重跑**（跑完的步骤不跳过）；
    /// - YAML 型运行从最后一个完成的步骤之后继续；
    /// - 计划没批准时服务端回 403，界面要把要批准的 plan_id 说清楚。
    func resumeRun() {
        guard !isActing else { return }
        isActing = true
        actionMessage = nil
        actionErrorMessage = nil
        let client = controlClient
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let outcome = try client.resume(runID: runID)
                DispatchQueue.main.async {
                    self?.isActing = false
                    // 恢复是**阻塞**的：服务端把整段运行重新驱动完才回响应。
                    // 所以这条消息出现时恢复已经结束了，说「已请求」会骗人
                    // （界面看上去像「刚发出去了，还没跑」）。
                    self?.actionMessage = CAOWorkflowRunControlClient.resumeFinishedMessage(
                        runID: runID,
                        state: outcome.state
                    )
                    self?.resultLoadedForState = nil
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isActing = false
                    // 需要人工批准计划时，把要批准的 plan_id 与下一步说清楚。
                    self?.actionErrorMessage = CAOWorkflowResumeApproval.message(for: error)
                        ?? Self.describe(error)
                    self?.logFailure(action: L10n.s("Resumed run ") + runID, error: error)
                }
            }
        }
    }

    /// 流程图：编排器 + 每一步（带服务端给的状态）。
    var flowGraph: WorkflowFlowGraph {
        guard let detail else { return WorkflowFlowGraph.build(steps: []) }
        return WorkflowFlowGraph.from(run: detail, spec: spec)
    }

    /// 图下面要写明的说明（读不到 spec 时告诉人调用类型是未知的）。
    var flowNote: String? {
        if specErrorMessage != nil {
            return L10n.s("Cannot read the spec of this workflow — the call type on the graph is unknown: ") + (specErrorMessage ?? "")
        }
        if spec == nil {
            return L10n.s("The spec has not been read yet, so the call type on the graph is unknown for now.")
        }
        return nil
    }

    /// 进入界面时调用：先读一次，然后在运行期间定时刷新。
    func start() {
        refresh()
        startTimer()
    }

    /// 停止定时刷新（连带把各步骤的终端收掉）。
    func stop() {
        timer?.invalidate()
        timer = nil
        for terminal in stepTerminals.values {
            terminal.stop()
        }
        stepTerminals.removeAll()
    }

    /// 某个步骤的终端画面数据源。没有这一项时返回 nil（这一步没有终端）。
    func stepTerminal(for step: CAOWorkflowStepDetail) -> StepTerminalModel? {
        stepTerminals[step.id]
    }

    // MARK: - 事件联动（票 B13）

    /// 选中一条事件（再点一次同一条不算取消；传 nil 取消选择）。
    func selectEvent(_ event: CAOWorkflowEvent?) {
        selectedEvent = event
    }

    /// 联动面板的决策：这一步有没有终端可看。
    ///
    /// 判据放在 Kit 层（CAOSyncedTerminalPaneDecision），检查能直接验，
    /// 界面与检查不会各说各话。
    var syncedPaneDecision: CAOSyncedTerminalPaneDecision {
        selectedEvent?.syncedPaneDecision(context: syncedPaneContext) ?? .noSelection
    }

    /// 选中事件那一步在运行详情里的当前状态（运行详情比事件新）。
    var syncedPaneContext: CAOSyncedTerminalPaneContext? {
        // 这里直接看事件里的步骤标识，不走 syncedPaneDecision：
        // 那个判据要拿这里的上下文，走一圈就成死循环了。
        guard let event = selectedEvent,
              let stepID = event.stepID,
              !stepID.isEmpty else { return nil }
        guard let step = steps.first(where: { $0.id == stepID }) else { return nil }
        return CAOSyncedTerminalPaneContext(stepState: step.state, terminalID: step.terminalID)
    }

    /// 选中事件那一步的终端数据源（票 #29 的那一个，不另起一套）。
    var selectedStepTerminal: StepTerminalModel? {
        guard let stepID = syncedPaneDecision.stepID else { return nil }
        return stepTerminals[stepID]
    }

    /// 手动刷新：重新读一遍 CAO。
    func refresh() {
        isLoading = true
        let client = detailClient
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let detail = try client.fetchDetail(runID: runID)
                DispatchQueue.main.async {
                    self?.apply(detail: detail)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 读到新详情。
    private func apply(detail: CAOWorkflowRunDetail) {
        self.detail = detail
        updateStepTerminals(detail: detail)
        loadSpecIfNeeded(workflowName: detail.workflowName)
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        // 跟随运行中的步骤：开着时选中项跟着正在跑的那一步走。
        var nextFollow = follow
        nextFollow.apply(steps: detail.steps)
        follow = nextFollow
        // 终态才有结果面板：状态变了才重读一次，不每 3 秒刷一次结果。
        if detail.isTerminal, resultLoadedForState != detail.state {
            loadResult(force: resultLoadedForState == nil)
        }
        Logger.shared.log(
            .info,
            "workflow.detail.refreshed",
            L10n.s("Read the run details ") + detail.runID + L10n.s("(") + detail.stateDisplayName + L10n.s(") #2"),
            fields: [
                "subject": "cao-server",
                "run_id": detail.runID,
                "state": detail.state,
                "steps": String(detail.steps.count)
            ]
        )
    }

    /// 读一次这个 workflow 的 spec（拿调用类型）。
    ///
    /// 同一个 workflow 只读一次：运行详情每 3 秒刷一次，
    /// spec 不会跟着变，没必要一遍遍读。
    private func loadSpecIfNeeded(workflowName: String) {
        let name = workflowName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            specErrorMessage = L10n.s("The server gave no name for this workflow, so the spec cannot be read.")
            return
        }
        guard loadedSpecName != name else { return }
        loadedSpecName = name
        let client = editorClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let document = try client.fetchSpec(name: name)
                DispatchQueue.main.async {
                    self?.spec = document
                    self?.specErrorMessage = nil
                }
            } catch {
                DispatchQueue.main.async {
                    self?.spec = nil
                    self?.specErrorMessage = Self.describe(error)
                    // 读失败不算「读过了」：把已读标记清回去，下次刷新再试一次。
                    // 不清的话这次失败就变成永久的：spec 再也读不到了，
                    // 图上的调用类型会一直是「未知」。
                    self?.loadedSpecName = nil
                }
            }
        }
    }

    /// 把每一步的最新状态喂给它的终端（票 #29）。
    ///
    /// 终端标识、步骤状态都是 CAO 告诉运行详情的，这里只负责转交。
    private func updateStepTerminals(detail: CAOWorkflowRunDetail) {
        for step in detail.steps {
            let terminal: StepTerminalModel
            if let existing = stepTerminals[step.id] {
                terminal = existing
            } else {
                terminal = StepTerminalModel(runID: detail.runID, stepID: step.id)
                stepTerminals[step.id] = terminal
            }
            terminal.update(step: step)
        }
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        self.isLoading = false
        let message = Self.describe(error)
        self.errorMessage = message
        Logger.shared.log(
            .error,
            "workflow.detail.failed",
            L10n.s("Failed to read the run details: ") + message,
            fields: ["subject": "cao-server", "run_id": self.runID]
        )
    }

    /// 记一次失败。错误走既有日志通道。
    private func logFailure(action: String, error: Error) {
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "workflow.detail.action.failed",
                fields: ["subject": "cao-server", "run_id": self.runID, "action": action]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "workflow.detail.action.failed",
                fields: [
                    "subject": "cao-server",
                    "run_id": self.runID,
                    "action": action,
                    "status_code": String(caoError.statusCode ?? -1)
                ]
            )
        } else {
            Logger.shared.log(
                .error,
                "workflow.detail.action.failed",
                action + L10n.s("Failed: ") + Self.describe(error),
                fields: ["subject": "cao-server", "run_id": self.runID]
            )
        }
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
                // 跑完了就不必再读：状态不会再变。
                guard let self, self.detail?.isRunning != false else { return }
                self.refresh()
            }
        }
        timer.tolerance = 1
        self.timer = timer
    }
}
