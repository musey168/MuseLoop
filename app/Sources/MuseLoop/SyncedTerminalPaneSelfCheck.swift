import Foundation
import MuseLoopKit

/// 票 B13 的自检：无界面真跑一遍「选中事件 → 联动那一步的终端」。
///
/// 走界面上那两个数据源：
/// - WorkflowEventTimelineModel 真读一次运行的事件时间线；
/// - WorkflowRunDetailModel 真读一次运行详情，选中一条带步骤的事件，
///   看联动面板判出来的是哪一步、哪个终端标识。
/// 没有真实运行记录时如实报错，不编造。
enum SyncedTerminalPaneSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 读最近一次运行，选一条带步骤的事件，联动它那一步的终端。
    @MainActor
    static func run(runID: String? = nil) -> Summary {
        let targetRunID: String
        if let runID, !runID.isEmpty {
            targetRunID = runID
        } else {
            do {
                let runs = try CAOWorkflowListClient().fetchRuns(limit: 1)
                guard let latest = runs.first else {
                    return failure("CAO 上还没有任何运行记录，先跑一次 workflow")
                }
                targetRunID = latest.runID
            } catch {
                return failure(WorkflowEventTimelineModel.describe(error))
            }
        }

        // 真读一次事件时间线。
        let timelineModel = WorkflowEventTimelineModel(runID: targetRunID)
        timelineModel.start()
        let timelineDeadline = Date().addingTimeInterval(20)
        while Date() < timelineDeadline, timelineModel.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        timelineModel.stop()
        if let error = timelineModel.errorMessage {
            return failure(error)
        }
        var events: [CAOWorkflowEvent] = []
        for entry in timelineModel.entries {
            if case .event(let event) = entry {
                events.append(event)
            }
        }
        guard !events.isEmpty else {
            return failure("运行 " + targetRunID + " 没有读到任何事件")
        }
        guard let stepEvent = events.first(where: { event in
            guard let stepID = event.stepID, !stepID.isEmpty else { return false }
            return true
        }) else {
            return failure("运行 " + targetRunID + " 的事件里没有带步骤的事件")
        }

        // 真读一次运行详情（联动面板的那一步从这里来）。
        let detailModel = WorkflowRunDetailModel(runID: targetRunID)
        detailModel.refresh()
        let detailDeadline = Date().addingTimeInterval(20)
        while Date() < detailDeadline, detailModel.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        if let error = detailModel.errorMessage {
            return failure(error)
        }

        // 选中那条事件：联动面板的判据与终端都要跟着变。
        detailModel.selectEvent(stepEvent)
        let decision = detailModel.syncedPaneDecision
        let context = detailModel.syncedPaneContext
        let terminal = detailModel.selectedStepTerminal

        var terminalInfo: [String: Any] = [:]
        if let terminal {
            terminalInfo = [
                "terminalId": terminal.terminalID ?? "",
                "status": terminal.statusText,
                "liveBytes": terminal.byteCount
            ]
        }

        let payload: [String: Any] = [
            "runId": targetRunID,
            "selectedSeq": stepEvent.seq,
            "selectedEventType": stepEvent.eventType,
            "selectedStepId": stepEvent.stepID ?? "",
            "decisionStepId": decision.stepID ?? "",
            "decisionTerminalId": decision.terminalID ?? "",
            "hasStepTerminal": decision.hasStepTerminal,
            "contextState": context?.stepState ?? "",
            "contextTerminalId": context?.terminalID ?? "",
            "terminal": terminalInfo
        ]
        let succeeded = decision.hasStepTerminal && decision.stepID == stepEvent.stepID
        return Summary(json: jsonText(payload), succeeded: succeeded)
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
