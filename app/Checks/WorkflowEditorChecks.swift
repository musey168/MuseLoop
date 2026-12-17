import Foundation
import MuseLoopKit

/// 票 #34 的检查：workflow 编辑器（读 spec、编辑步骤、校验、保存后真能跑）。
///
/// 一律跑真实 cao-server：真建夹具 workflow、真读 spec、真校验、真保存、真跑一次。
/// 夹具名带进程号、用完就删，不给 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum WorkflowEditorChecks {
    /// 本次检查的夹具名（带进程号，避免撞别人的 workflow）。
    static var fixtureName: String {
        "museloop-t34-editor-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let editorClient = CAOWorkflowEditorClient(client: client)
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
            runLiveChecks(runner, client: client, editorClient: editorClient, workflowClient: workflowClient)
            return
        }

        runner.skip("能查看 spec", serverDown)
        runner.skip("能可视化编辑步骤", serverDown)
        runner.skip("校验错误显示在界面上", serverDown)
        runner.skip("保存后真实可运行", serverDown)
        runner.skip("能新建 workflow", serverDown)
        runner.skip("脚本型 workflow 只读打开", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        editorClient: CAOWorkflowEditorClient,
        workflowClient: CAOWorkflowListClient
    ) {
        var created = false
        var runID: String?

        defer {
            // 收尾：运行与夹具都真实删掉。
            if let runID {
                _ = try? workflowClient.deleteRun(runID: runID)
            }
            if created {
                _ = try? workflowClient.deleteWorkflow(name: fixtureName)
            }
        }

        // 验收标准 1：能查看 spec。
        runner.check("能查看 spec") {
            try createFixture(client: client)
            created = true
            let document = try editorClient.fetchSpec(name: fixtureName)
            try requireEqual(document.name, fixtureName, "spec 里的 workflow 名")
            try requireEqual(document.mode, "sequential", "spec 里的形态")
            try requireEqual(document.steps.count, 1, "spec 里的步数")
            try requireEqual(document.steps.first?.id ?? "", "reply", "第一步的标识")
            try requireEqual(document.steps.first?.provider ?? "", "codex", "第一步的 provider")
            try requireEqual(document.steps.first?.agent ?? "", "reviewer", "第一步的 profile")
            try require(document.contentHash.count == 64, "spec 没有给出 content_hash")
            try require(document.source.contains("steps:"), "spec 的原文里没有 steps")
            let stepCount = document.steps.count
            let shortHash = String(document.contentHash.prefix(12))
            print("      · 读到 spec：" + String(stepCount) + " 步，content_hash " + shortHash + "…")
        }

        // 验收标准 2：能可视化编辑步骤。
        runner.check("能可视化编辑步骤") {
            let document = try editorClient.fetchSpec(name: fixtureName)
            guard case .ready(var draft) = WorkflowDraft.load(from: document) else {
                throw CheckFailure("夹具载入不进编辑器")
            }
            try requireEqual(draft.steps.count, 1, "载入后的步数")
            try requireEqual(draft.steps[0].prompt, "Reply with exactly: PASS", "载入后的指令")

            // 改指令、加一步、挪一步、删一步：都只改草稿。
            draft.updateStep(at: 0) { $0.prompt = "Reply with exactly: EDITED" }
            draft.addStep()
            try requireEqual(draft.steps.count, 2, "加完一步的步数")
            try requireEqual(draft.steps[1].id, "step-2", "新加一步的标识")
            draft.updateStep(at: 1) { step in
                step.provider = "codex"
                step.agent = "reviewer"
            }
            draft.moveStep(at: 1, offset: -1)
            try requireEqual(draft.steps[0].id, "step-2", "上移之后第一位的标识")
            draft.removeStep(at: 0)
            try requireEqual(draft.steps.count, 1, "删完一步的步数")

            // 生成的 YAML 里能看出改过的指令。
            let yaml = draft.yaml()
            let edited = "Reply with exactly: EDITED"
            try require(yaml.contains(edited), "生成的 YAML 里没有改过的指令")
            let providerLine = "provider: \"codex\""
            try require(yaml.contains(providerLine), "生成的 YAML 里没有 provider")
            let lineCount = yaml.split(separator: "\n").count
            print("      · 编辑草稿后生成 YAML：" + String(lineCount) + " 行")
        }

        // 验收标准 3：校验错误显示在界面上。
        runner.check("校验错误显示在界面上") {
            let document = try editorClient.fetchSpec(name: fixtureName)
            guard case .ready(var draft) = WorkflowDraft.load(from: document) else {
                throw CheckFailure("夹具载入不进编辑器")
            }

            // 本地错：字段路径上直接能拿到原因（界面照这个显示）。
            draft.updateStep(at: 0) { $0.prompt = "" }
            let localErrors = draft.validationErrors()
            try require(
                localErrors["steps.0.prompt"] != nil,
                "本地校验没报出 steps.0.prompt 的错"
            )
            try require(draft.error(at: "steps.0.prompt") != nil, "字段错取不到")
            print("      · 本地错：" + (localErrors["steps.0.prompt"] ?? ""))

            // 服务端错：不合法的步骤标识要回 fail 与错误说明。
            draft.updateStep(at: 0) { $0.prompt = "Reply with exactly: PASS" }
            draft.updateStep(at: 0) { $0.id = "bad id" }
            let validation = try editorClient.validate(source: draft.yaml(), tier: "yaml")
            try requireEqual(validation.status, "fail", "不合法的 spec 的校验结论")
            try require(!validation.errors.isEmpty, "校验没给出错误说明")
            try require(
                validation.errors.contains { $0.contains("bad id") },
                "错误说明里没有出错的步骤标识：" + validation.errors.joined(separator: "；")
            )
            print("      · 服务端错：" + validation.errors.joined(separator: "；"))

            // 改回来要能过。
            draft.updateStep(at: 0) { $0.id = "reply" }
            let good = try editorClient.validate(source: draft.yaml(), tier: "yaml")
            try require(good.isPass, "改回来还是没通过：" + good.errors.joined(separator: "；"))
            print("      · 改回来之后校验：" + good.statusDisplayName)
        }

        // 验收标准 4：保存后真实可运行。
        runner.check("保存后真实可运行") {
            let document = try editorClient.fetchSpec(name: fixtureName)
            guard case .ready(var draft) = WorkflowDraft.load(from: document) else {
                throw CheckFailure("夹具载入不进编辑器")
            }
            draft.updateStep(at: 0) { $0.prompt = "Reply with exactly: SAVED" }

            // 先校验再保存：不合法的 spec 不许落盘。
            let validation = try editorClient.validate(source: draft.yaml(), tier: "yaml")
            try require(validation.isPass, "保存前的校验没过")

            let write = try editorClient.update(
                name: fixtureName,
                source: draft.yaml(),
                expectedHash: document.contentHash,
                tier: "yaml"
            )
            try require(write.contentHash != document.contentHash, "保存之后 content_hash 没变")
            print("      · 已保存，新 content_hash " + String(write.contentHash.prefix(12)) + "…")

            // 再读一次：新的指令要真的落盘了。
            let reloaded = try editorClient.fetchSpec(name: fixtureName)
            try requireEqual(reloaded.steps.first?.prompt ?? "", "Reply with exactly: SAVED", "落盘的指令")
            try requireEqual(reloaded.contentHash, write.contentHash, "落盘后的 content_hash")

            // 真跑一次：保存后的 workflow 要能跑起来。
            let ack = try workflowClient.submitRun(workflowName: fixtureName)
            runID = ack.runID
            try require(!ack.runID.isEmpty, "提交后没有 run_id")
            let finished = try waitForRunFinished(
                runID: ack.runID,
                workflowClient: workflowClient,
                timeout: 300
            )
            try require(finished, "运行 " + ack.runID + " 没在 300 秒内结束")
            let runs = try workflowClient.fetchRuns()
            let row = runs.first { $0.runID == ack.runID }
            try requireEqual(row?.state ?? "", "completed", "运行结束时的状态")
            print("      · 运行 " + ack.runID + " 已完成（保存后的 spec 真能跑）")
        }
        // 额外：新建一个 workflow（编辑器的「新建」走的是同一条路）。
        runner.check("能新建 workflow") {
            let name = fixtureName + "-new"
            var createdNew = false
            defer {
                if createdNew {
                    _ = try? workflowClient.deleteWorkflow(name: name)
                }
            }
            let draft = WorkflowDraft(
                name: name,
                description: "票 34 新建夹具",
                steps: [
                    WorkflowDraftStep(
                        id: "reply",
                        provider: "codex",
                        agent: "reviewer",
                        prompt: "Reply with exactly: NEW"
                    )
                ]
            )
            let localErrors = draft.validationErrors()
            try require(localErrors.isEmpty, "新建的草稿本地校验没过")
            let write = try editorClient.create(name: name, source: draft.yaml(), tier: "yaml")
            createdNew = true
            try requireEqual(write.name, name, "新建返回的 workflow 名")
            try require(write.contentHash.count == 64, "新建没有返回 content_hash")

            let workflows = try workflowClient.fetchWorkflows()
            try require(
                workflows.contains { $0.name == name },
                "新建的 workflow 没出现在列表里"
            )
            let document = try editorClient.fetchSpec(name: name)
            try requireEqual(document.steps.first?.prompt ?? "", "Reply with exactly: NEW", "新建后读回来的指令")
            print("      · 新建的 workflow 已出现在列表里：" + name)
        }

        // 额外：脚本型 workflow 编辑器改不了，要只读打开并说清挡路的字段。
        runner.check("脚本型 workflow 只读打开") {
            let name = fixtureName + "-script"
            var createdScript = false
            defer {
                if createdScript {
                    _ = try? workflowClient.deleteWorkflow(name: name)
                }
            }
            let source = """
            from __future__ import annotations

            from cao_workflow import emit_output


            def main() -> None:
                emit_output({"ticket": 34})


            if __name__ == "__main__":
                main()
            """
            _ = try? workflowClient.deleteWorkflow(name: name)
            let result = try client.request(
                method: "POST",
                url: client.url(for: "/workflows"),
                json: ["name": name, "source": source, "tier": "python"]
            )
            try require(result.jsonObject != nil, "建脚本夹具失败")
            createdScript = true

            let document = try editorClient.fetchSpec(name: name)
            try require(document.isScript, "脚本型 workflow 没被认出来")
            guard case .blocked(let blocking) = WorkflowDraft.load(from: document) else {
                throw CheckFailure("脚本型 workflow 竟能编辑")
            }
            try require(!blocking.isEmpty, "没有说清挡路的是什么")
            print("      · 脚本型只读打开：" + blocking.joined(separator: "；"))
        }
    }

    // MARK: - 真实夹具

    /// 建一个声明式 workflow 夹具。
    private static func createFixture(client: CAOClient) throws {
        let source = """
        name: __FIXTURE_NAME__
        description: MuseLoop 票 34 的编辑器夹具
        mode: sequential
        steps:
          - id: reply
            provider: codex
            agent: reviewer
            prompt: "Reply with exactly: PASS"
        """
        .replacingOccurrences(of: "__FIXTURE_NAME__", with: fixtureName)
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + fixtureName))
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": fixtureName, "source": source, "tier": "yaml"]
        )
        guard result.jsonObject != nil else {
            throw CheckFailure("建夹具失败：" + String(result.text.prefix(200)))
        }
    }

    /// 轮询运行列表，等某个运行结束（不再 running）。
    private static func waitForRunFinished(
        runID: String,
        workflowClient: CAOWorkflowListClient,
        timeout: TimeInterval
    ) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let runs = try workflowClient.fetchRuns()
            if let row = runs.first(where: { $0.runID == runID }), row.isFinished {
                print("      · 运行 " + runID + " 已结束（状态 " + row.stateDisplayName + "）")
                return true
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return false
    }
}
