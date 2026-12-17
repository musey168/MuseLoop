import Foundation
import MuseLoopKit

/// 运行详情的自检（票 #28）。
///
/// 走界面上那个数据源（WorkflowRunDetailModel）真读一次 CAO 的运行详情，
/// 把界面上会显示的内容原样打印出来：每一步的状态、输出、失败原因。
/// 没有真实运行记录时如实报错，不编造。
enum WorkflowRunDetailSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 读最近一次运行的详情并打印界面上会显示的内容。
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
                return failure(WorkflowRunDetailModel.describe(error))
            }
        }

        let model = WorkflowRunDetailModel(runID: targetRunID)
        model.refresh()
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, model.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard let detail = model.detail else {
            return failure(model.errorMessage ?? "没读到运行详情")
        }
        let payload: [String: Any] = [
            "runId": detail.runID,
            "workflowName": detail.workflowName,
            "state": detail.state,
            "stateLabel": detail.stateDisplayName,
            "tier": detail.tier,
            "startedAt": detail.startedAt,
            "finishedAt": detail.finishedAt ?? NSNull(),
            "runFailureReason": detail.runFailureReason ?? NSNull(),
            "runFailureKind": detail.runFailureKind ?? NSNull(),
            "steps": detail.steps.map { step -> [String: Any] in
                [
                    "id": step.id,
                    "state": step.state,
                    "stateLabel": step.stateDisplayName,
                    "attempts": step.attempts,
                    "isFailed": step.isFailed,
                    "failureReason": step.failureReason ?? NSNull(),
                    "failureKind": step.failureKindDisplayName ?? NSNull(),
                    "output": step.outputText,
                    "answer": step.result?.text ?? ""
                ]
            }
        ]
        return Summary(json: jsonText(payload), succeeded: true)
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
