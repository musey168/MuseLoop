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

    /// 运行对比的数据源（票 #32）：挑一次别的运行，按步骤对齐看差异。
    let compareModel: WorkflowRunCompareModel
    /// 产物的数据源（票 #32）：列出这次运行产出的报告文件并查看正文。
    let artifactsModel: WorkflowRunArtifactsModel
    /// 诊断包导出的数据源（票 #32）：把这次运行的诊断信息导出成 JSON 文件。
    let diagnosticsModel: WorkflowRunDiagnosticsModel

    private let detailClient: CAOWorkflowRunDetailClient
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
        editorClient: CAOWorkflowEditorClient = CAOWorkflowEditorClient(),
        refreshInterval: TimeInterval = 3,
        compareModel: WorkflowRunCompareModel? = nil,
        artifactsModel: WorkflowRunArtifactsModel? = nil,
        diagnosticsModel: WorkflowRunDiagnosticsModel? = nil
    ) {
        self.runID = runID
        self.detailClient = detailClient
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

    /// 流程图：编排器 + 每一步（带服务端给的状态）。
    var flowGraph: WorkflowFlowGraph {
        guard let detail else { return WorkflowFlowGraph.build(steps: []) }
        return WorkflowFlowGraph.from(run: detail, spec: spec)
    }

    /// 图下面要写明的说明（读不到 spec 时告诉人调用类型是未知的）。
    var flowNote: String? {
        if specErrorMessage != nil {
            return "读不到这个 workflow 的 spec，图上的调用类型是未知的：" + (specErrorMessage ?? "")
        }
        if spec == nil {
            return "还没读到 spec，图上的调用类型暂时是未知的。"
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

    /// 读一次这个 workflow 的 spec（拿调用类型）。
    ///
    /// 同一个 workflow 只读一次：运行详情每 3 秒刷一次，
    /// spec 不会跟着变，没必要一遍遍读。
    private func loadSpecIfNeeded(workflowName: String) {
        let name = workflowName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            specErrorMessage = "服务端没有给这个 workflow 的名字，读不到 spec。"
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
