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
    /// 当前选中的事件（票 B13：选中事件后，下方联动显示那一步的终端）。
    @Published private(set) var selectedEvent: CAOWorkflowEvent?

    /// 运行对比的数据源（票 #32）：挑一次别的运行，按步骤对齐看差异。
    let compareModel: WorkflowRunCompareModel
    /// 产物的数据源（票 #32）：列出这次运行产出的报告文件并查看正文。
    let artifactsModel: WorkflowRunArtifactsModel
    /// 诊断包导出的数据源（票 #32）：把这次运行的诊断信息导出成 JSON 文件。
    let diagnosticsModel: WorkflowRunDiagnosticsModel

    private let detailClient: CAOWorkflowRunDetailClient
    private var timer: Timer?
    /// 每一步的终端（票 #29）：按步骤标识存，界面按这个取。
    private var stepTerminals: [String: StepTerminalModel] = [:]
    /// 自动刷新间隔。运行状态会自己变，定时重读才看得出变化。
    private let refreshInterval: TimeInterval

    init(
        runID: String,
        detailClient: CAOWorkflowRunDetailClient = CAOWorkflowRunDetailClient(),
        refreshInterval: TimeInterval = 3,
        compareModel: WorkflowRunCompareModel? = nil,
        artifactsModel: WorkflowRunArtifactsModel? = nil,
        diagnosticsModel: WorkflowRunDiagnosticsModel? = nil
    ) {
        self.runID = runID
        self.detailClient = detailClient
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
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "workflow.detail.refreshed",
            "读到运行详情 " + detail.runID + "（" + detail.stateDisplayName + "）",
            fields: [
                "subject": "cao-server",
                "run_id": detail.runID,
                "state": detail.state,
                "steps": String(detail.steps.count)
            ]
        )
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
            "读取运行详情失败：" + message,
            fields: ["subject": "cao-server", "run_id": self.runID]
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
                // 跑完了就不必再读：状态不会再变。
                guard let self, self.detail?.isRunning != false else { return }
                self.refresh()
            }
        }
        timer.tolerance = 1
        self.timer = timer
    }
}
