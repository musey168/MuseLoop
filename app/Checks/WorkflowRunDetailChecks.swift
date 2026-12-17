import Foundation
import MuseLoopKit

/// 票 #28 的检查：运行详情里的步骤状态、步骤输出与失败原因。
///
/// 一律跑真实 cao-server：真建 workflow、真跑运行、真读详情。
/// 用完把夹具与运行都删掉，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum WorkflowRunDetailChecks {
    /// 声明式夹具：真跑一次，step 让 reviewer 回一句话。
    static let yamlFixtureName = "museloop-ticket28-yaml-fixture"
    /// 声明式失败夹具：prompt 引用一个不存在的步骤，CAO 会立刻让这一步失败。
    static let failFixtureName = "museloop-ticket28-fail-fixture"
    /// 脚本型夹具：直接抛异常，用来拿到真实的失败原因原文。
    static let scriptFixtureName = "museloop-ticket28-script-fixture"

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let detailClient = CAOWorkflowRunDetailClient(client: client)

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
            runLiveChecks(runner, client: client, detailClient: detailClient)
            return
        }

        runner.skip("步骤状态与真实运行一致", serverDown)
        runner.skip("步骤输出完整显示", serverDown)
        runner.skip("失败步骤显示失败原因", serverDown)
        runner.skip("失败运行显示失败原因原文", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        detailClient: CAOWorkflowRunDetailClient
    ) {
        var createdYAML = false
        var createdFail = false
        var createdScript = false
        var okRunID: String?
        var failRunID: String?
        var scriptRunID: String?

        defer {
            // 收尾：夹具与运行都真实删掉。
            for runID in [okRunID, failRunID, scriptRunID].compactMap({ $0 }) {
                _ = try? CAOWorkflowListClient(client: client).deleteRun(runID: runID)
            }
            if createdScript {
                _ = try? workflowDelete(client: client, name: scriptFixtureName)
            }
            if createdFail {
                _ = try? workflowDelete(client: client, name: failFixtureName)
            }
            if createdYAML {
                _ = try? workflowDelete(client: client, name: yamlFixtureName)
            }
        }

        // 验收标准 1：步骤状态与真实运行一致。
        runner.check("步骤状态与真实运行一致") {
            do {
                createdYAML = try createYAMLFixture(client: client)
            } catch {
                throw CheckFailure("建声明式夹具失败：" + describe(error))
            }
            let ack = try CAOWorkflowListClient(client: client).submitRun(workflowName: yamlFixtureName)
            okRunID = ack.runID
            let finished = try waitForRunFinished(runID: ack.runID, detailClient: detailClient, timeout: 240)
            try require(finished, "运行 " + ack.runID + " 没在 240 秒内结束")

            let detail = try detailClient.fetchDetail(runID: ack.runID)
            try requireEqual(detail.steps.count, 1, "详情里的步骤数")
            let step = detail.steps[0]
            try requireEqual(step.id, "reply", "步骤 id")
            try requireEqual(step.state, "completed", "步骤状态")
            try requireEqual(step.stateDisplayName, "已完成", "步骤状态的中文标签")
            try requireEqual(detail.state, "completed", "运行状态")
            try requireEqual(detail.stateDisplayName, "已完成", "运行状态的中文标签")

            // 与运行列表里的那一行对得上：详情与列表读的是同一次运行。
            let runs = try CAOWorkflowListClient(client: client).fetchRuns()
            let row = runs.first { $0.runID == ack.runID }
            try require(row != nil, "运行列表里没有 " + ack.runID)
            try requireEqual(row?.state ?? "", detail.state, "运行列表与详情里的运行状态")

            // 界面状态是明确的内容态。
            let state = CAOWorkflowRunDetailState.resolve(
                detail: detail,
                errorMessage: nil,
                isLoading: false
            )
            try requireEqual(state, .loaded(detail), "详情界面状态")
            print("      · 运行 " + detail.runID + " 状态 " + detail.stateDisplayName
                + "，步骤 " + step.id + " 状态 " + step.stateDisplayName)
        }

        // 验收标准 2：步骤输出完整显示。
        runner.check("步骤输出完整显示") {
            guard let runID = okRunID else {
                throw CheckFailure("没有可读详情的运行（上一条没跑成）")
            }
            let detail = try detailClient.fetchDetail(runID: runID)
            guard let step = detail.steps.first else {
                throw CheckFailure("详情里没有步骤")
            }

            // 步骤的最终回答（CAO 的 result）要完整带回来。
            let answer = step.result?.text ?? ""
            try require(!answer.isEmpty, "步骤没有回答")
            try require(answer.contains("PASS"), "步骤回答里没有 PASS：" + answer)
            try requireEqual(step.result?.truncated ?? true, false, "回答有没有被截断")

            // 结构化输出（CAO 的 output_json）要完整显示：显示出来的内容与原始 JSON 等价。
            if let raw = step.outputJSON, !raw.isEmpty {
                let shown = step.outputText
                try require(!shown.isEmpty, "结构化输出显示为空")
                let rawObject = try JSONSerialization.jsonObject(with: Data(raw.utf8))
                let shownObject = try JSONSerialization.jsonObject(with: Data(shown.utf8))
                let equal = NSDictionary(dictionary: (rawObject as? [String: Any]) ?? [:])
                    .isEqual(to: (shownObject as? [String: Any]) ?? [:])
                try require(equal, "显示出来的输出与原始 JSON 不等价")
                print("      · 结构化输出完整显示（" + String(shown.count) + " 字，与原始 JSON 等价）")
            }
            print("      · 步骤回答完整带回来（" + String(answer.count) + " 字，未截断）")
        }

        // 验收标准 3：失败步骤显示失败原因。
        runner.check("失败步骤显示失败原因") {
            do {
                createdFail = try createFailFixture(client: client)
            } catch {
                throw CheckFailure("建失败夹具失败：" + describe(error))
            }
            let ack = try CAOWorkflowListClient(client: client).submitRun(workflowName: failFixtureName)
            failRunID = ack.runID
            let finished = try waitForRunFinished(runID: ack.runID, detailClient: detailClient, timeout: 120)
            try require(finished, "失败夹具的运行没在 120 秒内结束")

            let detail = try detailClient.fetchDetail(runID: ack.runID)
            try requireEqual(detail.state, "failed", "失败运行的运行状态")
            try require(detail.isFailed, "运行没有被标成失败")
            guard let step = detail.steps.first else {
                throw CheckFailure("失败运行里没有步骤")
            }
            try requireEqual(step.state, "failed", "失败步骤的状态")
            try requireEqual(step.stateDisplayName, "失败", "失败步骤的状态标签")
            try require(step.isFailed, "失败步骤没有被标成失败")

            // 失败原因：CAO 记了步骤原因就原文一致；没记步骤原因时，运行级失败种类必须在，
            // 界面上要显示「为什么失败」这一段，而不是空白。
            if let reason = step.failureReason {
                try requireEqual(reason, step.error ?? "", "步骤失败原因原文")
                print("      · 步骤失败原因（CAO 原文）：" + reason)
            } else {
                try require(
                    detail.runFailureKind != nil,
                    "CAO 既没给步骤失败原因，也没给运行失败种类：界面上就没有失败原因可显示"
                )
                print("      · CAO 没记这一步的失败原文，但记了运行失败种类："
                    + (detail.runFailureKindDisplayName ?? detail.runFailureKind ?? ""))
            }
        }

        // 验收标准 3（续）：失败运行要显示失败原因原文。
        runner.check("失败运行显示失败原因原文") {
            do {
                createdScript = try createScriptFixture(client: client)
            } catch {
                throw CheckFailure("建脚本夹具失败：" + describe(error))
            }
            let workflowClient = CAOWorkflowListClient(client: client)
            // 脚本型运行第一次要人工批准（CAO 的设计）。这里只为夹具批准一次：
            // 批准动作的界面是票 #33，本票不碰界面，只用接口让夹具能跑起来。
            var ack: CAOWorkflowRunAck
            do {
                // 计划已经批准过（同一份脚本的 plan_id 不变），直接就能跑。
                ack = try workflowClient.submitRun(workflowName: scriptFixtureName)
            } catch let error as CAOError {
                guard let planID = error.detailMeta["plan_id"], !planID.isEmpty else {
                    throw CheckFailure("脚本型运行的拒绝里没有 plan_id：" + error.detail)
                }
                let approved = try client.request(
                    method: "POST",
                    url: client.url(for: "/workflows/plans/approve"),
                    json: ["plan_id": planID]
                )
                try require(approved.jsonObject != nil, "批准计划没有返回结果")
                ack = try workflowClient.submitRun(workflowName: scriptFixtureName)
            }
            scriptRunID = ack.runID
            let finished = try waitForRunFinished(runID: ack.runID, detailClient: detailClient, timeout: 120)
            try require(finished, "脚本夹具的运行没在 120 秒内结束")

            let detail = try detailClient.fetchDetail(runID: ack.runID)
            try requireEqual(detail.state, "failed", "脚本夹具的运行状态")
            let reason = detail.runFailureReason ?? ""
            try require(!reason.isEmpty, "失败运行没有失败原因原文")
            try require(
                reason.contains("deliberate failure"),
                "失败原因原文里没有脚本抛出的信息：" + reason
            )
            print("      · 失败原因原文（" + String(reason.count) + " 字）已带到界面数据源")
        }
    }

    // MARK: - 真实夹具

    /// 建一个声明式 workflow 夹具：真跑一次，step 让 reviewer 回一句话。
    private static func createYAMLFixture(client: CAOClient) throws -> Bool {
        let source = """
        name: __FIXTURE_NAME__
        description: MuseLoop 票 28 的真实运行夹具
        mode: sequential
        steps:
          - id: reply
            provider: codex
            agent: reviewer
            prompt: "Reply with exactly: PASS"
        """
        .replacingOccurrences(of: "__FIXTURE_NAME__", with: yamlFixtureName)
        _ = try? workflowDelete(client: client, name: yamlFixtureName)
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": yamlFixtureName, "source": source, "tier": "yaml"]
        )
        return result.jsonObject != nil
    }

    /// 建一个会失败的声明式夹具：prompt 引用一个不存在的步骤，CAO 立刻让这一步失败。
    private static func createFailFixture(client: CAOClient) throws -> Bool {
        let source = """
        name: __FIXTURE_NAME__
        description: MuseLoop 票 28 的失败夹具
        mode: sequential
        steps:
          - id: boom
            provider: codex
            agent: reviewer
            retries: 0
            prompt: "reply {{steps.no-such-step.output.text}}"
        """
        .replacingOccurrences(of: "__FIXTURE_NAME__", with: failFixtureName)
        _ = try? workflowDelete(client: client, name: failFixtureName)
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": failFixtureName, "source": source, "tier": "yaml"]
        )
        return result.jsonObject != nil
    }

    /// 建一个脚本型夹具：直接抛异常，CAO 会把调用栈当成失败原因。
    private static func createScriptFixture(client: CAOClient) throws -> Bool {
        let source = """
        from __future__ import annotations


        def main() -> None:
            raise RuntimeError("museloop ticket 28 deliberate failure")


        if __name__ == "__main__":
            main()
        """
        _ = try? workflowDelete(client: client, name: scriptFixtureName)
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": scriptFixtureName, "source": source, "tier": "python"]
        )
        return result.jsonObject != nil
    }

    /// 删掉可能存在的同名夹具（保证重建不撞 409）。
    private static func workflowDelete(client: CAOClient, name: String) throws {
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + name))
    }

    /// 轮询运行详情，等某个运行结束（不再 running）。
    private static func waitForRunFinished(
        runID: String,
        detailClient: CAOWorkflowRunDetailClient,
        timeout: TimeInterval
    ) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let detail = try detailClient.fetchDetail(runID: runID)
            if !detail.isRunning {
                print("      · 运行 " + runID + " 已结束（状态 " + detail.stateDisplayName + "）")
                return true
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return false
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
