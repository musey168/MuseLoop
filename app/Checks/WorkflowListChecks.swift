import Foundation
import MuseLoopKit

/// 票 #27 的检查：workflow 列表、启动运行、删除运行与脚本。
///
/// 一律跑真实 cao-server：真建 workflow、真启动运行、真删掉。
/// 用例自带的 workflow 夹具（fixture）用完就删，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
///
/// 自给自足：夹具名带本次运行的随机后缀（多个 worker 并行跑不会互相踩），
/// 每条要用夹具的检查都先确保夹具在，夹具建不起来就显式 SKIP。
enum WorkflowListChecks {
    /// 脚本型夹具前缀：只用来验证「列出」与「删除脚本」，不真跑（脚本型运行要人工批准）。
    static let scriptFixtureBase = "museloop-ticket27-script-fixture"
    /// 声明式夹具前缀：用来真跑一次（YAML 型运行不需要批准）。
    static let yamlFixtureBase = "museloop-ticket27-yaml-fixture"

    /// 脚本型夹具源码模板（`__FIXTURE_NAME__` 会被换成夹具名）。
    static let scriptSourceTemplate = """
    from __future__ import annotations

    from cao_workflow import emit_output


    def main() -> None:
        emit_output({"ticket": 27})


    if __name__ == "__main__":
        main()
    """

    /// 声明式夹具源码模板：真跑一次，step 让 reviewer 回一句话。
    static let yamlSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 27 的真实运行夹具
    mode: sequential
    steps:
      - id: reply
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: PASS"
    """

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let workflowClient = CAOWorkflowListClient(client: client)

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
            runLiveChecks(runner, client: client, workflowClient: workflowClient)
            return
        }

        runner.skip("列表显示所有 workflow", serverDown)
        runner.skip("能启动一次运行并看到运行出现", serverDown)
        runner.skip("能删除运行", serverDown)
        runner.skip("能删除脚本", serverDown)
        runner.skip("失败时给出原因", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        workflowClient: CAOWorkflowListClient
    ) {
        var runID: String?
        var scriptFixtureName = ""
        var yamlFixtureName = ""

        defer {
            // 收尾：夹具与运行都真实删掉。
            if let runID {
                _ = try? workflowClient.deleteRun(runID: runID)
            }
            if !yamlFixtureName.isEmpty {
                WorkflowFixtures.delete(client: client, name: yamlFixtureName)
            }
            if !scriptFixtureName.isEmpty {
                WorkflowFixtures.delete(client: client, name: scriptFixtureName)
            }
        }

        // 夹具先备好：建不起来（权限、上游限制）就显式跳过依赖它的检查，不算失败。
        var scriptFixtureReason: String? = nil
        do {
            scriptFixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: scriptFixtureBase,
                sourceTemplate: scriptSourceTemplate,
                tier: "python"
            )
        } catch {
            scriptFixtureReason = "脚本夹具建不起来：" + describe(error)
        }
        var yamlFixtureReason: String? = nil
        do {
            yamlFixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: yamlFixtureBase,
                sourceTemplate: yamlSourceTemplate,
                tier: "yaml"
            )
        } catch {
            yamlFixtureReason = "声明式夹具建不起来：" + describe(error)
        }

        // 验收标准 1：列表显示所有 workflow。
        if let scriptFixtureReason {
            runner.skip("列表显示所有 workflow", scriptFixtureReason)
        } else {
            runner.check("列表显示所有 workflow") {
                let workflows = try workflowClient.fetchWorkflows()
                try require(
                    workflows.contains { $0.name == scriptFixtureName },
                    "列表里没有刚建的脚本夹具"
                )
                for workflow in workflows {
                    try require(!workflow.name.isEmpty, "有一条 workflow 缺名字")
                    try require(!workflow.mode.isEmpty, "workflow " + workflow.name + " 缺形态")
                }
                print("      · 读到 " + String(workflows.count) + " 个 workflow，含刚建的脚本夹具")
            }
        }

        // 验收标准 2 与 3：能启动一次运行并看到运行出现、能删除运行。
        if let yamlFixtureReason {
            runner.skip("能启动一次运行并看到运行出现", yamlFixtureReason)
            runner.skip("能删除运行", "上一步没跑成，没有可删的运行")
        } else {
            runner.check("能启动一次运行并看到运行出现") {
                let ack = try workflowClient.submitRun(workflowName: yamlFixtureName)
                runID = ack.runID
                try require(!ack.runID.isEmpty, "提交后没有 run_id")
                // 运行是后台驱动的：轮询运行列表，直到它出现。
                let appeared = try waitForRun(runID: ack.runID, workflowClient: workflowClient, timeout: 30)
                try require(
                    appeared,
                    "运行 " + ack.runID + " 没出现在运行列表里"
                )
                let runs = try workflowClient.fetchRuns()
                let row = runs.first { $0.runID == ack.runID }
                try require(row != nil, "运行列表里没有 " + ack.runID)
                try requireEqual(row?.workflowName ?? "", yamlFixtureName, "运行所属的 workflow 名")
                print("      · 运行 " + ack.runID + " 已出现在运行列表（状态 " + (row?.stateDisplayName ?? "?") + "）")
                // 在跑的运行删不掉（服务端回 409，要先结束），所以等它跑完。
                let finished = try waitForRunFinished(
                    runID: ack.runID,
                    workflowClient: workflowClient,
                    timeout: 180
                )
                try require(finished, "运行 " + ack.runID + " 没在 180 秒内结束")
            }

            // 验收标准 3：能删除运行。
            runner.check("能删除运行") {
                guard let existingRunID = runID else {
                    throw CheckFailure("没有可删的运行（上一条没跑成）")
                }
                let target = existingRunID
                try workflowClient.deleteRun(runID: target)
                let runs = try workflowClient.fetchRuns()
                try require(
                    !runs.contains { $0.runID == target },
                    "运行 " + target + " 删掉后还在列表里"
                )
                runID = nil
                print("      · 运行 " + target + " 已删除，列表里没有它了")
            }
        }

        // 验收标准 4：能删除脚本。
        // 自给自足：夹具可能已经被别的进程删过，这里再备一次，备不起来就显式跳过。
        var deleteFixtureReady = true
        var deleteFixtureReason = ""
        do {
            scriptFixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: scriptFixtureBase,
                sourceTemplate: scriptSourceTemplate,
                tier: "python"
            )
        } catch {
            deleteFixtureReady = false
            deleteFixtureReason = "脚本夹具建不起来：" + describe(error)
        }
        if deleteFixtureReady {
            runner.check("能删除脚本") {
                let target = scriptFixtureName
                try workflowClient.deleteWorkflow(name: target)
                let workflows = try workflowClient.fetchWorkflows()
                try require(
                    !workflows.contains { $0.name == target },
                    "脚本 " + target + " 删掉后还在列表里"
                )
                print("      · 脚本 " + target + " 已删除，列表里没有它了")
            }
        } else {
            runner.skip("能删除脚本", deleteFixtureReason)
        }

        // 验收标准 5：失败时给出原因。
        runner.check("失败时给出原因") {
            let missing = "museloop-ticket27-not-exist-" + String(UUID().uuidString.prefix(8))
            do {
                _ = try workflowClient.submitRun(workflowName: missing)
                throw CheckFailure("跑一个不存在的 workflow 却成功了")
            } catch let error as CAOError {
                try requireEqual(error.statusCode ?? 0, 404, "跑不存在的 workflow 的状态码")
                try require(!error.detail.isEmpty, "错误没有给出原因")
                try require(
                    error.detail.contains(missing),
                    "错误原因里没有 workflow 名：" + error.detail
                )
                // 界面状态也必须是明确的失败态。
                let message = WorkflowListMessage.describe(error)
                let state = CAOWorkflowListState.resolve(
                    snapshot: nil,
                    errorMessage: message,
                    isLoading: false
                )
                try requireEqual(state, .failed(message), "失败时的界面状态")
                print("      · 失败原因：" + error.detail)
            }
        }
    }

    // MARK: - 真实运行的等待

    /// 轮询运行列表，等某个运行结束（不再 running）。
    private static func waitForRunFinished(
        runID: String,
        workflowClient: CAOWorkflowListClient,
        timeout: TimeInterval
    ) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let runs = try workflowClient.fetchRuns()
            if let row = runs.first(where: { $0.runID == runID }) {
                if row.isFinished {
                    print("      · 运行 " + runID + " 已结束（状态 " + row.stateDisplayName + "）")
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return false
    }

    /// 轮询运行列表，等某个运行出现。
    private static func waitForRun(
        runID: String,
        workflowClient: CAOWorkflowListClient,
        timeout: TimeInterval
    ) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let runs = try workflowClient.fetchRuns()
            if runs.contains(where: { $0.runID == runID }) { return true }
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

/// 错误翻成人话的小工具：与界面用的是同一套规则。
enum WorkflowListMessage {
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
