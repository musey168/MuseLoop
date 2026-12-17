import Foundation
import MuseLoopKit

/// 事件流与时间线的自检（票 #30）。
///
/// 走界面上那个数据源（WorkflowEventTimelineModel）真读一次 CAO 的事件时间线，
/// 把界面上会显示的内容原样打印出来：按 seq 排的事件、服务端声明的缺口。
/// 没有真实运行记录时如实报错，不编造。
enum WorkflowEventTimelineSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 读最近一次运行的时间线并打印界面上会显示的内容。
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

        let model = WorkflowEventTimelineModel(runID: targetRunID)
        model.start()
        // 等第一批事件读到（跟随流会在运行结束后由服务端关闭）。
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, model.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        model.stop()
        guard let error = model.errorMessage else {
            if model.entries.isEmpty {
                return failure("运行 " + targetRunID + " 没有读到任何事件")
            }
            return Summary(json: jsonText(payload(model: model)), succeeded: true)
        }
        return failure(error)
    }

    /// 界面上会显示的内容。
    @MainActor
    private static func payload(model: WorkflowEventTimelineModel) -> [String: Any] {
        var events: [[String: Any]] = []
        var gaps: [[String: Any]] = []
        for entry in model.entries {
            switch entry {
            case .event(let event):
                events.append([
                    "seq": event.seq,
                    "eventType": event.eventType,
                    "label": event.typeDisplayName,
                    "stepId": event.stepID ?? NSNull(),
                    "state": event.state ?? NSNull(),
                    "ts": event.ts
                ])
            case .gap(let gap):
                gaps.append([
                    "afterSeq": gap.afterSeq,
                    "beforeSeq": gap.beforeSeq,
                    "missingCount": gap.missingCount,
                    "reason": gap.reason,
                    "text": gap.displayText
                ])
            }
        }
        return [
            "runId": model.runID,
            "eventCount": model.eventCount,
            "gapCount": model.gapCount,
            "events": events,
            "gaps": gaps
        ]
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
