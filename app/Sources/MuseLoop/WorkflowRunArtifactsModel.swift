import Foundation
import Combine
import MuseLoopKit

/// 「产物」的数据源。
///
/// 读 CAO 的 GET /workflows/runs/{run_id}/artifacts 与 .../artifacts/{input}：
/// 服务器决定哪些输入算产物、能读哪些文件，App 只负责列出来与显示正文。
@MainActor
final class WorkflowRunArtifactsModel: ObservableObject {
    /// 正在看的运行。
    let runID: String
    /// 产物清单。
    @Published private(set) var artifacts: [CAOArtifactRef] = []
    /// 当前打开的产物。
    @Published private(set) var openArtifact: CAOArtifact?
    /// 出错说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false

    private let client: CAOWorkflowArtifactsClient

    init(runID: String, client: CAOWorkflowArtifactsClient = CAOWorkflowArtifactsClient()) {
        self.runID = runID
        self.client = client
    }

    /// 有没有产物。
    var hasArtifacts: Bool {
        !artifacts.isEmpty
    }

    /// 读一遍产物清单。
    func load() {
        isLoading = true
        let client = self.client
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let refs = try client.fetchArtifacts(runID: runID)
                DispatchQueue.main.async {
                    self?.apply(artifacts: refs)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 打开一份产物，读它的正文。
    func open(input: String) {
        let client = self.client
        let runID = self.runID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let artifact = try client.fetchArtifact(runID: runID, input: input)
                DispatchQueue.main.async {
                    self?.apply(artifact: artifact)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 关闭当前打开的产物。
    func close() {
        openArtifact = nil
    }

    private func apply(artifacts: [CAOArtifactRef]) {
        self.artifacts = artifacts
        self.errorMessage = nil
        self.isLoading = false
    }

    private func apply(artifact: CAOArtifact) {
        self.openArtifact = artifact
        self.errorMessage = nil
    }

    private func apply(error: Error) {
        self.isLoading = false
        self.errorMessage = WorkflowRunDetailModel.describe(error)
    }
}

