import Foundation
import Combine
import AppKit
import MuseLoopKit

/// 「导出诊断包」的数据源。
///
/// 读 CAO 的 GET /workflows/runs/{run_id}/diagnostics，把服务端给的原始正文写成 JSON 文件。
/// 脱敏与限长都在服务端做，App 只负责原样落盘。
@MainActor
final class WorkflowRunDiagnosticsModel: ObservableObject {
    /// 正在看的运行。
    let runID: String
    /// 正在导出。
    @Published private(set) var isExporting = false
    /// 导出成功的文件地址。
    @Published private(set) var exportedPath: String?
    /// 出错说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?

    private let client: CAOWorkflowDiagnosticsClient

    init(runID: String, client: CAOWorkflowDiagnosticsClient = CAOWorkflowDiagnosticsClient()) {
        self.runID = runID
        self.client = client
    }

    /// 导出到指定文件（界面上的路径由用户选）。
    func export(toFile fileURL: URL) {
        isExporting = true
        errorMessage = nil
        let client = self.client
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let bundle = try client.fetchDiagnostics(runID: runID)
                let written = try CAODiagnosticsExporter.write(bundle: bundle, runID: runID, toFile: fileURL)
                DispatchQueue.main.async {
                    self?.apply(exported: written)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 导出到指定目录，文件名按运行标识自动取。
    func export(toDirectory directory: URL) {
        export(toFile: directory.appendingPathComponent(CAODiagnosticsExporter.fileName(runID: runID)))
    }

    /// 让用户选一个位置再导出（界面上的默认路径）。
    func exportWithSavePanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = CAODiagnosticsExporter.fileName(runID: runID)
        panel.title = L10n.s("Export diagnostics bundle")
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        export(toFile: url)
    }

    /// 导出成功。
    private func apply(exported: URL) {
        self.exportedPath = exported.path
        self.errorMessage = nil
        self.isExporting = false
        Logger.shared.log(
            .info,
            "workflow.diagnostics.exported",
            L10n.s("Diagnostics bundle exported: ") + exported.path,
            fields: ["subject": "cao-server", "run_id": self.runID, "path": exported.path]
        )
    }

    /// 导出失败。
    private func apply(error: Error) {
        self.isExporting = false
        self.errorMessage = WorkflowRunDetailModel.describe(error)
        Logger.shared.log(
            .error,
            "workflow.diagnostics.failed",
            L10n.s("Failed to export the diagnostics bundle: ") + (self.errorMessage ?? ""),
            fields: ["subject": "cao-server", "run_id": self.runID]
        )
    }
}

