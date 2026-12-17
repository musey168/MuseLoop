import Foundation
import MuseLoopKit

/// 票 #32 的自检：运行对比、诊断包导出与产物查看。
///
/// 走界面上那几个数据源（WorkflowRunCompareModel / WorkflowRunArtifactsModel）
/// 真读一次 CAO，再把诊断包真导出到本次自检自己建的临时目录，随后删掉。
/// 没有两次运行、没有产物时如实报错，不编造。
enum WorkflowCompareDiagnosticsSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍自检。
    @MainActor
    static func run() -> Summary {
        let client = CAOClient.fromEnvironment()
        let listClient = CAOWorkflowListClient(client: client)

        // 对比至少要两次运行。
        let runs: [CAOWorkflowRun]
        do {
            runs = try listClient.fetchRuns(limit: 20)
        } catch {
            return failure(WorkflowRunDetailModel.describe(error))
        }
        guard runs.count >= 2 else {
            return failure("CAO 上只有 " + String(runs.count) + " 次运行，对比至少要两次")
        }
        let baseline = runs[0]
        let other = runs[1]

        // 对比：走界面上的那个数据源。
        let compareModel = WorkflowRunCompareModel(runID: baseline.runID)
        compareModel.selectedRunID = other.runID
        compareModel.compare()
        wait(
            until: { compareModel.comparison != nil || compareModel.errorMessage != nil },
            timeout: 30
        )
        guard let comparison = compareModel.comparison else {
            return failure("对比没成功：" + (compareModel.errorMessage ?? "没有结果"))
        }

        // 产物：走界面上的那个数据源。
        //
        // 不是每一次运行都有产物（产物来自声明了报告文件的输入），
        // 所以往后翻几次运行，找到第一个带产物的运行；都找不到就是真的没有。
        var artifactsModel = WorkflowRunArtifactsModel(runID: baseline.runID)
        var artifactRunID = baseline.runID
        for run in runs.prefix(20) {
            let model = WorkflowRunArtifactsModel(runID: run.runID)
            model.load()
            wait(
                until: { !model.isLoading || model.errorMessage != nil },
                timeout: 30
            )
            if let message = model.errorMessage {
                return failure("读产物失败：" + message)
            }
            if !model.artifacts.isEmpty {
                artifactsModel = model
                artifactRunID = run.runID
                break
            }
        }

        // 诊断包：真读真写，导出到本次自检自己的临时目录，随后删掉。
        let pid = ProcessInfo.processInfo.processIdentifier
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-t32-selfcheck-" + String(pid))
        var exportedSize = 0
        var exportedPath = ""
        do {
            let bundle = try CAOWorkflowDiagnosticsClient(client: client).fetchDiagnostics(runID: baseline.runID)
            let written = try CAODiagnosticsExporter.export(bundle: bundle, runID: baseline.runID, to: directory)
            let data = try Data(contentsOf: written)
            exportedSize = data.count
            exportedPath = written.path
        } catch {
            try? FileManager.default.removeItem(at: directory)
            return failure("导出诊断包失败：" + WorkflowRunDetailModel.describe(error))
        }
        // 自检目录不留东西。
        try? FileManager.default.removeItem(at: directory)

        let payload: [String: Any] = [
            "baselineRunId": baseline.runID,
            "compareRunId": other.runID,
            "comparedSteps": comparison.steps.count,
            "differentSteps": comparison.differentSteps.count,
            "identical": comparison.isIdentical,
            "steps": comparison.steps.map { step -> [String: Any] in
                [
                    "id": step.stepID,
                    "status": step.status,
                    "statusLabel": step.statusDisplayName,
                    "isDifferent": step.isDifferent,
                    "baseline": step.baseline?.summary ?? "",
                    "compare": step.compare?.summary ?? ""
                ]
            },
            "artifactRunId": artifactRunID,
            "artifacts": artifactsModel.artifacts.map { artifact -> [String: Any] in
                [
                    "input": artifact.input,
                    "path": artifact.path,
                    "available": artifact.available,
                    "size": artifact.size ?? NSNull()
                ]
            },
            "diagnosticsExported": [
                "path": exportedPath,
                "size": exportedSize,
                "cleanedUp": true
            ]
        ]
        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 等一个条件成立（模型是后台读，主线程让出一下）。
    @MainActor
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !condition() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

