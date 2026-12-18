import Foundation
import Combine
import MuseLoopKit

/// 「运行对比」的数据源。
///
/// 读 CAO 的 GET /workflows/runs/{run_id}/compare?against=...：
/// 把两次运行按步骤对齐，显式标出只在一边出现的步骤与有差别的步骤。
@MainActor
final class WorkflowRunCompareModel: ObservableObject {
    /// 正在看的运行（基线）。
    let runID: String
    /// 可以拿来对比的其它运行（不含自己）。
    @Published private(set) var candidates: [CAOWorkflowRun] = []
    /// 选中的对比目标。
    @Published var selectedRunID: String = ""
    /// 最近一次对比结果。
    @Published private(set) var comparison: CAORunComparison?
    /// 出错说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false

    private let compareClient: CAOWorkflowCompareClient
    private let listClient: CAOWorkflowListClient

    init(
        runID: String,
        compareClient: CAOWorkflowCompareClient = CAOWorkflowCompareClient(),
        listClient: CAOWorkflowListClient = CAOWorkflowListClient()
    ) {
        self.runID = runID
        self.compareClient = compareClient
        self.listClient = listClient
    }

    /// 有没有别的运行可以对比。
    var hasCandidates: Bool {
        !candidates.isEmpty
    }

    /// 读一遍运行列表，凑出可对比的其它运行。
    func loadCandidates() {
        let listClient = self.listClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let runs = try listClient.fetchRuns(limit: 50)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.candidates = runs.filter { $0.runID != self.runID }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.errorMessage = WorkflowRunDetailModel.describe(error)
                }
            }
        }
    }

    /// 对比选中的一次运行。
    func compare() {
        let target = selectedRunID
        guard !target.isEmpty else {
            errorMessage = L10n.s("Pick a run to compare first")
            return
        }
        isLoading = true
        errorMessage = nil
        let compareClient = self.compareClient
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try compareClient.fetchComparison(runID: runID, against: target)
                DispatchQueue.main.async {
                    self?.apply(comparison: result)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 对比结果回来了。
    private func apply(comparison: CAORunComparison) {
        self.comparison = comparison
        self.errorMessage = nil
        self.isLoading = false
        Logger.shared.log(
            .info,
            "workflow.compare.done",
            L10n.s("Comparison finished: baseline ") + comparison.baselineRunID + L10n.s(" and ") + comparison.compareRunID
                + L10n.s(", step ") + String(comparison.steps.count) + L10n.s(", with a difference of ")
                + String(comparison.differentSteps.count) + L10n.s(" "),
            fields: [
                "subject": "cao-server",
                "run_id": comparison.baselineRunID,
                "against": comparison.compareRunID,
                "steps": String(comparison.steps.count)
            ]
        )
    }

    /// 对比失败：清掉上一次的结果，错误单独呈现。
    private func apply(error: Error) {
        self.comparison = nil
        self.isLoading = false
        self.errorMessage = WorkflowRunDetailModel.describe(error)
        Logger.shared.log(
            .error,
            "workflow.compare.failed",
            L10n.s("The run comparison failed: ") + (self.errorMessage ?? ""),
            fields: ["subject": "cao-server", "run_id": self.runID]
        )
    }
}

