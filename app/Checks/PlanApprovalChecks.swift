import Foundation
import MuseLoopKit

/// 票 #33 的检查：计划审批。
///
/// 一律跑真实 cao-server：真建脚本型 workflow、真被拦下、真批准、真跑、真拒绝。
/// 夹具名带进程号、脚本内容带一次性随机串：每次跑的 plan_id 都是新的，
/// 不依赖上一次运行留下的批准状态。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum PlanApprovalChecks {
    /// 本次检查的夹具名（带进程号，避免撞别人的 workflow）。
    static var fixturePrefix: String {
        "museloop-t33-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        guard let serverDown else {
            runLiveChecks(runner, client: client)
            return
        }

        runner.skip("需要审批的运行不会自行执行", serverDown)
        runner.skip("批准后才开始执行", serverDown)
        runner.skip("拒绝有记录", serverDown)
        runner.skip("被拒绝的计划不会放行运行", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(_ runner: CheckRunner, client: CAOClient) {
        // 台账隔离到临时文件：不污染 App 自己的审批记录，也不依赖上一次留下的状态。
        let ledgerURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-ticket33-ledger-" + String(ProcessInfo.processInfo.processIdentifier) + ".json")
        try? FileManager.default.removeItem(at: ledgerURL)
        let ledger = WorkflowApprovalLedger(fileURL: ledgerURL)
        let service = CAOWorkflowApprovalService(
            workflowClient: CAOWorkflowListClient(client: client),
            planClient: CAOPlanApprovalClient(client: client),
            ledger: ledger
        )

        let approveFixtureName = fixturePrefix + "-approve"
        let rejectFixtureName = fixturePrefix + "-reject"
        var createdNames: [String] = []
        var runIDs: [String] = []

        defer {
            // 收尾：运行与夹具都真实删掉，台账临时文件也删掉。
            for runID in runIDs {
                _ = try? service.workflowClient.deleteRun(runID: runID)
            }
            for name in createdNames {
                _ = try? service.workflowClient.deleteWorkflow(name: name)
            }
            try? FileManager.default.removeItem(at: ledgerURL)
        }

        // 验收标准 1：需要审批的运行不会自行执行。
        runner.check("需要审批的运行不会自行执行") {
            do {
                try createScriptFixture(client: client, name: approveFixtureName)
                createdNames.append(approveFixtureName)
            } catch {
                throw CheckFailure("建脚本夹具失败：" + describe(error))
            }
            let outcome = startRun(service: service, workflowName: approveFixtureName, runIDs: &runIDs)
            guard case .approvalRequired(let refusal) = outcome else {
                throw CheckFailure("脚本型 workflow 首次运行没有被拦下，结果是 " + describeOutcome(outcome))
            }
            try require(refusal.kind == .approvalRequired, "拒绝的种类不是 approval_required")
            let planID = refusal.planID ?? ""
            try require(!planID.isEmpty, "审批拒绝里没有 plan_id")
            // 被拦下的运行不能有运行行：服务端在这之前就返回 403。
            Thread.sleep(forTimeInterval: 3)
            let runs = try service.workflowClient.fetchRuns()
            let started = runs.filter { $0.workflowName == approveFixtureName }
            try require(
                started.isEmpty,
                "被拦下的运行自己跑起来了：" + started.map { $0.runID }.joined(separator: ",")
            )
            print("      · 启动被拦下，plan_id = " + planID + "，没有运行行")
        }

        // 验收标准 2：批准后才开始执行。
        runner.check("批准后才开始执行") {
            let refusal = try startAgainForPlanID(
                service: service,
                workflowName: approveFixtureName,
                runIDs: &runIDs
            )
            let planID = refusal.planID ?? ""
            try require(!planID.isEmpty, "拿不到被拦下时的 plan_id")
            let outcome = service.approveAndStart(planID: planID, workflowName: approveFixtureName)
            guard case .started(let runID, _) = outcome else {
                throw CheckFailure("批准后仍然没跑起来，结果是 " + describeOutcome(outcome))
            }
            runIDs.append(runID)
            // 批准之后运行才出现。
            let appeared = try waitForRun(runID: runID, service: service, timeout: 30)
            try require(appeared, "批准后运行 " + runID + " 没出现在运行列表里")
            let finished = try waitForRunFinished(runID: runID, service: service, timeout: 180)
            try require(finished, "运行 " + runID + " 没在 180 秒内结束")
            // 服务端那边的计划状态：已批准，且就是刚才批准的那个计划。
            let plan = try service.plan(ofRunID: runID)
            try requireEqual(plan.planID ?? "", planID, "运行所属的 plan_id")
            try requireEqual(plan.approved ?? false, true, "运行的计划批准状态")
            // 批准这件事本身也有记录。
            let decision = ledger.decision(forPlanID: planID)
            try require(decision != nil, "台账里没有这次批准")
            try requireEqual(decision?.decision.rawValue ?? "", "approved", "台账里这次决定的种类")
            print("      · 批准后运行 " + runID + " 已完成，plan 状态为已批准")
        }

        // 验收标准 3：拒绝有记录。
        runner.check("拒绝有记录") {
            do {
                try createScriptFixture(client: client, name: rejectFixtureName)
                createdNames.append(rejectFixtureName)
            } catch {
                throw CheckFailure("建脚本夹具失败：" + describe(error))
            }
            let outcome = startRun(service: service, workflowName: rejectFixtureName, runIDs: &runIDs)
            guard case .approvalRequired(let refusal) = outcome else {
                throw CheckFailure("脚本型 workflow 首次运行没有被拦下，结果是 " + describeOutcome(outcome))
            }
            let planID = refusal.planID ?? ""
            try require(!planID.isEmpty, "审批拒绝里没有 plan_id")
            try service.reject(planID: planID, workflowName: rejectFixtureName, reason: "自检拒绝")
            let decision = ledger.decision(forPlanID: planID)
            try require(decision != nil, "台账里没有这次拒绝")
            try requireEqual(decision?.decision.rawValue ?? "", "rejected", "台账里这次决定的种类")
            try requireEqual(decision?.workflowName ?? "", rejectFixtureName, "台账里这次决定针对的 workflow 名")
            try require(!(decision?.decidedAt ?? "").isEmpty, "台账里这次决定没有时间")
            try requireEqual(decision?.note ?? "", "自检拒绝", "台账里这次拒绝的理由")
            print("      · 拒绝已记录：" + planID + "（" + (decision?.decidedAt ?? "") + "）")
        }

        // 验收标准 3 的另一半：拒绝不放行运行。
        runner.check("被拒绝的计划不会放行运行") {
            let outcome = startRun(service: service, workflowName: rejectFixtureName, runIDs: &runIDs)
            guard case .approvalRequired(let refusal) = outcome else {
                throw CheckFailure("被拒绝的计划居然跑起来了，结果是 " + describeOutcome(outcome))
            }
            let planID = refusal.planID ?? ""
            try require(!planID.isEmpty, "审批拒绝里没有 plan_id")
            Thread.sleep(forTimeInterval: 2)
            let runs = try service.workflowClient.fetchRuns()
            let started = runs.filter { $0.workflowName == rejectFixtureName }
            try require(
                started.isEmpty,
                "被拒绝的计划还是跑起来了：" + started.map { $0.runID }.joined(separator: ",")
            )
            // 决定台账里最新一条仍然是拒绝。
            let decision = ledger.decision(forPlanID: planID)
            try requireEqual(decision?.decision.rawValue ?? "", "rejected", "台账里这次决定的种类")
            print("      · 拒绝后仍被拦下，plan_id = " + planID)
        }
    }

    // MARK: - 真实夹具

    /// 建一个脚本型 workflow 夹具：只 emit_output，不跑任何 agent。
    ///
    /// 脚本内容带一次性随机串：plan_id 由脚本内容与入参算出，
    /// 内容变了 plan_id 就变了，所以每次跑的夹具都是「没批准过的新计划」。
    private static func createScriptFixture(client: CAOClient, name: String) throws {
        let nonce = UUID().uuidString
        let source = """
        from __future__ import annotations

        from cao_workflow import emit_output


        def main() -> None:
            emit_output({"ticket": 33, "nonce": "NONCE_PLACEHOLDER"})


        if __name__ == "__main__":
            main()
        """
        .replacingOccurrences(of: "NONCE_PLACEHOLDER", with: nonce)
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + name))
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": name, "source": source, "tier": "python"]
        )
        guard result.jsonObject != nil else {
            throw CheckFailure("建夹具 " + name + " 失败：" + String(result.text.prefix(200)))
        }
    }

    // MARK: - 辅助

    /// 再启动一次某个 workflow，拿到它被拦下时的 plan_id。
    ///
    /// 服务端对同一个未批准的计划每次都给同一个 plan_id，所以这里拿到的仍是同一个计划。
    private static func startAgainForPlanID(
        service: CAOWorkflowApprovalService,
        workflowName: String,
        runIDs: inout [String]
    ) throws -> CAOPlanApprovalRefusal {
        let outcome = startRun(service: service, workflowName: workflowName, runIDs: &runIDs)
        guard case .approvalRequired(let refusal) = outcome else {
            throw CheckFailure("再启动一次没有被拦下，结果是 " + describeOutcome(outcome))
        }
        return refusal
    }

    /// 启动一次运行，并把真的跑起来的运行标识记下来（收尾时删掉）。
    private static func startRun(
        service: CAOWorkflowApprovalService,
        workflowName: String,
        runIDs: inout [String]
    ) -> CAOWorkflowStartOutcome {
        let outcome = service.startRun(workflowName: workflowName)
        if case .started(let runID, _) = outcome {
            runIDs.append(runID)
        }
        return outcome
    }

    /// 轮询运行列表，等某个运行出现。
    private static func waitForRun(
        runID: String,
        service: CAOWorkflowApprovalService,
        timeout: TimeInterval
    ) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let runs = try service.workflowClient.fetchRuns()
            if runs.contains(where: { $0.runID == runID }) { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// 轮询运行列表，等某个运行结束（不再 running）。
    private static func waitForRunFinished(
        runID: String,
        service: CAOWorkflowApprovalService,
        timeout: TimeInterval
    ) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let runs = try service.workflowClient.fetchRuns()
            if let row = runs.first(where: { $0.runID == runID }), row.isFinished {
                print("      · 运行 " + runID + " 已结束（状态 " + row.stateDisplayName + "）")
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// 把结果翻成人话。
    private static func describeOutcome(_ outcome: CAOWorkflowStartOutcome) -> String {
        switch outcome {
        case .started(let runID, let state): return "已启动 " + runID + "（" + state + "）"
        case .approvalRequired(let refusal): return "被拦下，plan_id = " + (refusal.planID ?? "")
        case .failed(let message): return "失败：" + message
        }
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
