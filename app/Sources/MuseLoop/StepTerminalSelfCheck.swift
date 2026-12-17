import Foundation
import MuseLoopKit

/// 步骤终端的自检（票 #29）。
///
/// 走界面上那个数据源（StepTerminalModel）真读一次 CAO 的步骤终端：
/// 连实时流、收画面、记录状态变化，最后打印 JSON。
/// 没有真实运行记录时如实报错，不编造。
enum StepTerminalSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 观察一个运行的步骤终端（票 #29）。
    ///
    /// - Parameter runID: 看哪一次运行；不给就用最近一次带终端的运行。
    @MainActor
    static func run(runID: String? = nil, watchSeconds: TimeInterval = 30) -> Summary {
        let detailClient = CAOWorkflowRunDetailClient()
        let targetRunID: String
        let firstDetail: CAOWorkflowRunDetail
        do {
            if let runID, !runID.isEmpty {
                targetRunID = runID
                firstDetail = try detailClient.fetchDetail(runID: runID)
            } else {
                let runs = try CAOWorkflowListClient().fetchRuns(limit: 50)
                var found: CAOWorkflowRunDetail?
                for run in runs {
                    guard let detail = try? detailClient.fetchDetail(runID: run.runID) else { continue }
                    if detail.steps.contains(where: { $0.terminalID != nil && !$0.terminalID!.isEmpty }) {
                        found = detail
                        break
                    }
                }
                guard let found else {
                    return failure("CAO 上还没有带终端的运行，先跑一次 workflow")
                }
                targetRunID = found.runID
                firstDetail = found
            }
        } catch {
            return failure(describe(error))
        }

        // 步骤的终端是引擎建起来之后才记下的：等它出现。
        var step = firstDetail.steps.first(where: {
            if let terminalID = $0.terminalID { return !terminalID.isEmpty }
            return false
        })
        let terminalDeadline = Date().addingTimeInterval(60)
        while step == nil, Date() < terminalDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            guard let fresh = try? detailClient.fetchDetail(runID: targetRunID) else { continue }
            step = fresh.steps.first(where: {
                if let terminalID = $0.terminalID { return !terminalID.isEmpty }
                return false
            })
        }
        guard let step else {
            return failure("运行 " + targetRunID + " 里没有带终端的步骤")
        }

        let model = StepTerminalModel(runID: targetRunID, stepID: step.id)
        model.update(step: step)
        var history: [String] = [model.statusText]

        // 观察一段时间：运行详情会自己变，模型跟着变。
        let deadline = Date().addingTimeInterval(watchSeconds)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            if history.last != model.statusText {
                history.append(model.statusText)
            }
            if let fresh = try? detailClient.fetchDetail(runID: targetRunID),
               let freshStep = fresh.step(id: step.id) {
                model.update(step: freshStep)
            }
        }
        model.stop()

        let payload: [String: Any] = [
            "runId": targetRunID,
            "stepId": step.id,
            "terminalId": model.terminalID ?? NSNull(),
            "finalStatus": model.statusText,
            "statusHistory": history,
            "liveBytes": model.byteCount,
            "outputBytes": model.output.totalBytes,
            "recordLabel": model.recordLabel ?? NSNull(),
            "recordLength": model.recordText?.count ?? 0
        ]
        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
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
