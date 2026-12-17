import Foundation
import MuseLoopKit

/// 回放与拖动条的自检（票 #31）。
///
/// 走界面上那个数据源（WorkflowPlaybackModel）真读一次 CAO 的事件时间线，
/// 然后真的把位置拖到几个点上，把每一刻的派生状态原样打印出来，
/// 并和 CAO 当前给的运行详情对一遍。
/// 没有真实运行记录时如实报错，不编造。
enum WorkflowReplaySelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 读最近一次运行的回放并打印界面上会显示的内容。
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

        let model = WorkflowPlaybackModel(runID: targetRunID)
        model.start()
        // 等第一批事件读到（跟随流会在运行结束后由服务端关闭）。
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, model.eventCount == 0, model.errorMessage == nil {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        model.stop()

        if let error = model.errorMessage {
            return failure(error)
        }
        guard model.eventCount > 0 else {
            return failure("运行 " + targetRunID + " 没有读到任何事件")
        }

        // 真拖几个位置：开头、中间、末尾。
        var positions: [[String: Any]] = []
        let interesting = [0, model.eventCount / 2, model.lastIndex]
        for index in interesting {
            model.jump(toIndex: index)
            let state = model.currentState
            var steps: [String: Any] = [:]
            for stepID in state.stepOrder {
                steps[stepID] = state.stepState(stepID)?.displayName ?? "未知"
            }
            positions.append([
                "index": index,
                "positionText": model.positionText,
                "runState": state.runState.map { $0 as Any } ?? NSNull(),
                "steps": steps
            ])
        }

        // 回放到底的状态与 CAO 当前给的运行详情对一遍。
        model.jump(toIndex: model.lastIndex)
        let finalState = model.currentState
        var liveDetail: [String: Any] = [:]
        var consistent: Bool?
        do {
            let detail = try CAOWorkflowRunDetailClient().fetchDetail(runID: targetRunID)
            var liveSteps: [String: Any] = [:]
            for step in detail.steps {
                liveSteps[step.id] = step.stateDisplayName
            }
            liveDetail = [
                "state": detail.state,
                "stateDisplayName": detail.stateDisplayName,
                "steps": liveSteps
            ]
            consistent = (finalState.runState ?? "") == detail.state.lowercased()
        } catch {
            liveDetail = ["error": WorkflowEventTimelineModel.describe(error)]
            consistent = false
        }

        let payload: [String: Any] = [
            "runId": targetRunID,
            "eventCount": model.eventCount,
            "gapCount": model.playback.gaps.count,
            "gapBeforeIndices": model.playback.gapBeforeIndices,
            "trailingGapCount": model.playback.trailingGaps.count,
            "positions": positions,
            "finalState": [
                "runState": finalState.runState.map { $0 as Any } ?? NSNull(),
                "steps": finalState.stepOrder.reduce(into: [String: Any]()) { acc, stepID in
                    acc[stepID] = finalState.stepState(stepID)?.displayName ?? "未知"
                }
            ],
            "liveRunDetail": liveDetail,
            "consistentWithLive": consistent.map { $0 as Any } ?? NSNull()
        ]
        return Summary(json: jsonText(payload), succeeded: consistent == true)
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
