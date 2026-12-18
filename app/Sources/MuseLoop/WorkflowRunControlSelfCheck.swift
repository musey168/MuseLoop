import Foundation
import MuseLoopKit

/// B9 的自检：真跑一遍界面上的运行详情数据源。
///
/// 读的是最近一次已经结束的运行（真实数据）：运行详情、结果面板、
/// 进度与时长、跟随规则，全部走界面上那个数据源（WorkflowRunDetailModel）。
enum WorkflowRunControlSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    @MainActor
    static func run() -> Summary {
        let client = CAOClient.fromEnvironment()
        let runs: [CAOWorkflowRun]
        do {
            runs = try CAOWorkflowListClient(client: client).fetchRuns()
        } catch {
            return failure(SessionListModel.describe(error))
        }
        let finished = runs.filter { $0.isFinished }
        guard let run = finished.first else {
            return failure("cao-server 上一个跑完的运行都没有，没法读结果")
        }

        let model = WorkflowRunDetailModel(runID: run.runID)
        model.start()
        if !waitUntil(timeout: 30, { model.detail != nil && !model.isLoading }) {
            model.stop()
            return failure("读运行详情超时")
        }
        // 结果面板：终态才会读出来。
        if !waitUntil(timeout: 30, { model.result != nil || model.resultErrorMessage != nil }) {
            model.stop()
            return failure("读运行结果超时")
        }
        model.stop()

        if let failureMessage = model.resultErrorMessage {
            return failure(failureMessage)
        }
        guard let detail = model.detail, let result = model.result else {
            return failure("没读到运行详情或运行结果")
        }

        let payload: [String: Any] = [
            "runId": detail.runID,
            "state": detail.state,
            "stateLabel": detail.stateDisplayName,
            "resultState": result.state,
            "resultSteps": result.steps.map { $0.id },
            "resultWarnings": result.warnings,
            "reportPaths": result.reportPaths,
            "progress": model.stepProgress.displayText ?? "",
            "durationSeconds": detail.durationSeconds ?? -1,
            "canCancel": detail.canCancel,
            "canResume": detail.canResume,
            "followOn": model.follow.isOn,
            "succeeded": result.runID == detail.runID
        ]
        return Summary(
            json: jsonText(payload),
            succeeded: result.runID == detail.runID && result.state == detail.state
        )
    }

    /// 跑主循环，直到条件成立或超时。
    private static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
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
