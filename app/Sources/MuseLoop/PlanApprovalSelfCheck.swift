import Foundation
import MuseLoopKit

/// 计划审批的 App 自检：真走界面上的那条路。
///
/// 界面在 worker 终端里看不到（GUI 进程接不到窗口服务），
/// 所以用 App 进程自己跑：走界面上的那个数据源（WorkflowListModel），
/// 也就是点「运行」会走的那几个方法，把每一步的真实结果打印成 JSON。
///
/// 夹具名带进程号、脚本内容带一次性随机串：每次跑都是没批准过的新计划，
/// 不依赖上一次留下的状态。台账走 MUSELOOP_APPROVAL_LEDGER_FILE 指定的临时文件，
/// 不污染 App 自己的审批记录。
enum PlanApprovalSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = WorkflowListModel()
        let client = CAOClient.fromEnvironment()
        let suffix = String(ProcessInfo.processInfo.processIdentifier)
        let approveFixtureName = "museloop-t33-app-" + suffix + "-approve"
        let rejectFixtureName = "museloop-t33-app-" + suffix + "-reject"
        var createdNames: [String] = []
        var runIDs: [String] = []

        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        guard model.snapshot != nil else {
            return failure("没读到 workflow 列表：" + (model.errorMessage ?? "无错误说明"))
        }

        defer {
            // 收尾：运行与夹具都真实删掉。
            // 夹具名下的运行也一并删（万一哪一步意外跑起来了，不给 CAO 留垃圾）。
            for runID in runIDs {
                _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/runs/" + runID))
            }
            if let runs = try? CAOWorkflowListClient(client: client).fetchRuns() {
                for run in runs where createdNames.contains(run.workflowName) {
                    _ = try? client.request(
                        method: "DELETE",
                        url: client.url(for: "/workflows/runs/" + run.runID)
                    )
                }
            }
            for name in createdNames {
                _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + name))
            }
        }

        var payload: [String: Any] = ["fixtureApprove": approveFixtureName, "fixtureReject": rejectFixtureName]

        // 1. 建脚本型夹具（真 POST /workflows）。
        do {
            try createFixture(client: client, name: approveFixtureName)
            createdNames.append(approveFixtureName)
            try createFixture(client: client, name: rejectFixtureName)
            createdNames.append(rejectFixtureName)
        } catch {
            return failure("建夹具失败：" + describe(error))
        }

        // 2. 点「运行」：服务端应拦下，界面上出现待批准的计划，运行不开始。
        model.run(workflowName: approveFixtureName)
        wait(until: { model.pendingApproval != nil }, timeout: 60)
        guard let pending = model.pendingApproval else {
            return failure("脚本型 workflow 没被拦下：" + (model.actionErrorMessage ?? model.actionMessage ?? "无说明"))
        }
        payload["pendingPlanID"] = pending.planID
        payload["pendingWorkflow"] = pending.workflowName
        payload["pendingMessage"] = pending.message

        Thread.sleep(forTimeInterval: 3)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let startedBeforeApproval = model.runs.filter { $0.workflowName == approveFixtureName }
        payload["runsBeforeApproval"] = startedBeforeApproval.count
        if !startedBeforeApproval.isEmpty {
            return failure("被拦下的运行自己跑起来了：" + startedBeforeApproval.map { $0.runID }.joined(separator: ","))
        }

        // 3. 点「批准并运行」：这时才真的开始跑。
        model.approvePendingApproval()
        wait(until: { model.lastStartedRunID != nil }, timeout: 90)
        guard let runID = model.lastStartedRunID else {
            return failure("批准后没有启动运行：" + (model.actionErrorMessage ?? model.actionMessage ?? "无说明"))
        }
        runIDs.append(runID)
        payload["approvedRunID"] = runID
        payload["approvedMessage"] = model.actionMessage ?? ""
        payload["pendingClearedAfterApproval"] = model.pendingApproval == nil

        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        payload["runAppearedAfterApproval"] = model.runs.contains { $0.runID == runID }
        if !model.runs.contains(where: { $0.runID == runID }) {
            return failure("批准后运行 " + runID + " 没出现在运行列表里")
        }

        // 4. 批准这件事有记录。
        model.refreshApprovalDecisions()
        wait(until: { !model.approvalDecisions.isEmpty }, timeout: 20)
        let approvedDecision = model.approvalDecisions.last { $0.planID == pending.planID }
        payload["approvedDecisionRecorded"] = approvedDecision != nil
        payload["approvedDecisionKind"] = approvedDecision?.decisionDisplayName ?? ""
        if approvedDecision == nil {
            return failure("批准没有记进台账")
        }

        // 5. 另一个夹具：点「拒绝」，记录要有，运行不能开始。
        model.run(workflowName: rejectFixtureName)
        wait(until: { model.pendingApproval != nil }, timeout: 60)
        guard let rejectPending = model.pendingApproval else {
            return failure("第二个脚本型 workflow 没被拦下")
        }
        payload["rejectedPlanID"] = rejectPending.planID

        model.rejectPendingApproval(reason: "App 自检拒绝")
        wait(until: { model.pendingApproval == nil }, timeout: 30)
        wait(until: { !model.approvalDecisions.isEmpty }, timeout: 20)
        let rejectedDecision = model.approvalDecisions.last { $0.planID == rejectPending.planID }
        payload["rejectedDecisionRecorded"] = rejectedDecision != nil
        payload["rejectedDecisionKind"] = rejectedDecision?.decisionDisplayName ?? ""
        payload["rejectedDecisionNote"] = rejectedDecision?.note ?? ""
        payload["pendingClearedAfterReject"] = model.pendingApproval == nil
        if rejectedDecision == nil {
            return failure("拒绝没有记进台账")
        }
        payload["rejectMessage"] = model.actionMessage ?? ""

        Thread.sleep(forTimeInterval: 2)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let startedAfterReject = model.runs.filter { $0.workflowName == rejectFixtureName }
        payload["runsAfterReject"] = startedAfterReject.count
        if !startedAfterReject.isEmpty {
            return failure("被拒绝的计划还是跑起来了：" + startedAfterReject.map { $0.runID }.joined(separator: ","))
        }

        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 建脚本型夹具：脚本内容带一次性随机串，保证是没批准过的新计划。
    private static func createFixture(client: CAOClient, name: String) throws {
        let source = """
        from __future__ import annotations

        from cao_workflow import emit_output


        def main() -> None:
            emit_output({"ticket": 33, "nonce": "NONCE_PLACEHOLDER"})


        if __name__ == "__main__":
            main()
        """
        .replacingOccurrences(of: "NONCE_PLACEHOLDER", with: UUID().uuidString)
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + name))
        _ = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": name, "source": source, "tier": "python"]
        )
    }

    /// 等一个条件成立（最多 timeout 秒）。
    @MainActor
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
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
