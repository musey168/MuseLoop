import Foundation
import MuseLoopKit

/// 票 #52 的 B10 的检查：启动 workflow 时带输入。
///
/// 一律跑真实 cao-server：真建声明式 workflow、真带输入跑一次，
/// 用步骤输出与步骤终端存档作证（入参真的进了步骤），跑完把夹具与运行都删掉。
/// cao-server 不在场时显式 SKIP，不做 mock。
enum WorkflowInputFormChecks {
    /// 声明式夹具前缀。
    static let fixtureBase = "museloop-t52-input-fixture"

    /// 夹具源码：声明一个必填的字符串入参，步骤提示词把它原样带出来。
    static let yamlSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 52 的入参夹具
    mode: sequential
    inputs:
      token:
        type: string
        required: true
    steps:
      - id: echo
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: {{workflow.inputs.token}}"
    """

    /// 入参的取值：随机一段，跑到步骤输出里能认出来。
    static let tokenValue = "TOKEN-" + String(UUID().uuidString.prefix(8))

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let workflowClient = CAOWorkflowListClient(client: client)
        let detailClient = CAOWorkflowRunDetailClient(client: client)
        let stepTerminal = CAOStepTerminalClient(client: client)

        // 不依赖服务端的纯逻辑检查先跑（服务端在不在场都要报）。
        runPureChecks(runner)

        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        guard let serverDown else {
            runLiveChecks(
                runner,
                client: client,
                workflowClient: workflowClient,
                detailClient: detailClient,
                stepTerminal: stepTerminal
            )
            return
        }

        runner.skip("启动时入参真的传到步骤里", serverDown)
        runner.skip("缺必填入参时服务端会拒绝", serverDown)
    }

    /// 不依赖 cao-server 的两条：类型换算与表单行生成。
    ///
    /// 这是纯逻辑（不是 mock）：换算规则就在 MuseLoopKit 里，
    /// 服务端在不在场都不影响它的正确性。
    private static func runPureChecks(_ runner: CheckRunner) {
        // 验收标准 5：改了入参，之前那个待批的计划要作废。
        //
        // CAO 的计划绑定脚本与解析后的入参（服务端会回 plan_inputs_changed）：
        // 入参一改，旧计划批的就不是这次的入参，界面必须把它作废。
        runner.check("改了入参会让待批的计划作废") {
            let pending: [String: Any] = ["token": "TOKEN-A"]
            let changed = CAOWorkflowInputForm.payload(from: [
                CAOWorkflowInputRow(id: "a", key: "token", value: "TOKEN-B", type: "string")
            ])
            let same = CAOWorkflowInputForm.payload(from: [
                CAOWorkflowInputRow(id: "a", key: "token", value: "TOKEN-A", type: "string")
            ])
            try require(
                !CAOWorkflowInputForm.inputsMatch(changed, pending),
                "改了入参却还说计划作数"
            )
            try require(
                CAOWorkflowInputForm.inputsMatch(same, pending),
                "入参没变却说计划作废了"
            )
            print("      · 入参改了计划作废，入参没变计划留着")
        }

        // 验收标准 3：入参按声明的类型换算（int 发数字、bool 发布尔）。
        runner.check("入参按声明的类型换算") {
            let rows = [
                CAOWorkflowInputRow(id: "a", key: "count", value: "42", type: "int"),
                CAOWorkflowInputRow(id: "b", key: "flag", value: "true", type: "bool"),
                CAOWorkflowInputRow(id: "c", key: "name", value: "abc", type: "string")
            ]
            let payload = CAOWorkflowInputForm.payload(from: rows)
            try requireEqual(payload["count"] as? Int ?? 0, 42, "int 入参")
            try requireEqual(payload["flag"] as? Bool ?? false, true, "bool 入参")
            try requireEqual(payload["name"] as? String ?? "", "abc", "string 入参")

            // 填错的行要拦住：不能把 "abc" 当 int 发出去。
            let broken = CAOWorkflowInputRow(id: "d", key: "count", value: "abc", type: "int")
            let errors = CAOWorkflowInputForm.errors(in: [broken])
            try require(!errors.isEmpty, "填错的 int 行没有报错")
            let brokenPayload = CAOWorkflowInputForm.payload(from: [broken])
            try requireEqual(brokenPayload.count, 0, "填错的行进了 payload")
            print("      · int 发数字、bool 发布尔、填错的行被拦住：" + errors.joined(separator: "；"))
        }

        // 验收标准 4：声明的输入能生成表单行（必填在前、默认值填好）。
        runner.check("声明的输入能生成表单行") {
            let decls = [
                CAOWorkflowInputDecl(name: "token", type: "string", required: true),
                CAOWorkflowInputDecl(name: "times", type: "int", required: false, defaultValue: "3")
            ]
            let rows = CAOWorkflowInputForm.rows(from: decls)
            try requireEqual(rows.count, 2, "表单行数")
            try requireEqual(rows.first?.key ?? "", "token", "第一行（必填的排前面）")
            try requireEqual(rows.first?.value ?? "", "", "必填项没有默认值时留空")
            try requireEqual(rows.last?.key ?? "", "times", "第二行")
            try requireEqual(rows.last?.value ?? "", "3", "默认值填进去了")
            print("      · 声明的两个输入生成了 " + String(rows.count) + " 行，默认值都填好了")
        }
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        workflowClient: CAOWorkflowListClient,
        detailClient: CAOWorkflowRunDetailClient,
        stepTerminal: CAOStepTerminalClient
    ) {
        var fixtureName = ""
        var runID: String?

        defer {
            if let runID {
                _ = try? workflowClient.deleteRun(runID: runID)
            }
            if !fixtureName.isEmpty {
                WorkflowFixtures.delete(client: client, name: fixtureName)
            }
        }

        var fixtureReason: String? = nil
        do {
            fixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: fixtureBase,
                sourceTemplate: yamlSourceTemplate,
                tier: "yaml"
            )
        } catch {
            fixtureReason = "声明式夹具建不起来：" + describe(error)
        }

        // 验收标准 1：启动时入参真的传到步骤里（用步骤输出作证）。
        if let fixtureReason {
            runner.skip("启动时入参真的传到步骤里", fixtureReason)
            runner.skip("缺必填入参时服务端会拒绝", fixtureReason)
            return
        }

        runner.check("启动时入参真的传到步骤里") {
            let ack = try workflowClient.submitRun(
                workflowName: fixtureName,
                inputs: ["token": tokenValue]
            )
            runID = ack.runID
            try require(!ack.runID.isEmpty, "提交后没有 run_id")

            let finished = try waitForRunFinished(runID: ack.runID, workflowClient: workflowClient, timeout: 240)
            try require(finished, "运行 " + ack.runID + " 没在 240 秒内结束")

            let detail = try detailClient.fetchDetail(runID: ack.runID)
            guard let step = detail.steps.first(where: { $0.id == "echo" }) else {
                throw CheckFailure("运行详情里没有 echo 这一步")
            }
            // 作证用两处：步骤的最终输出与步骤终端的存档（存档里有真正发出去的提示词）。
            let output = step.outputText
            let transcript = (try? stepTerminal.fetchTranscript(runID: ack.runID, stepID: "echo"))
                .flatMap { $0 }
            let transcriptText = transcript?.text ?? ""
            try require(
                output.contains(tokenValue) || transcriptText.contains(tokenValue),
                "步骤输出与终端存档里都没有入参 " + tokenValue
                    + "，步骤输出：" + String(output.prefix(160))
                    + "；存档：" + String(transcriptText.prefix(160))
            )
            print("      · 入参到了步骤里：" + tokenValue)
            print("        步骤输出：" + String(output.prefix(80)))
            print("        终端存档：" + String(transcriptText.prefix(80)))
        }

        // 验收标准 2：缺必填入参时服务端会拒绝（表单必须挡住这种情况）。
        runner.check("缺必填入参时服务端会拒绝") {
            do {
                _ = try workflowClient.submitRun(workflowName: fixtureName, inputs: [:])
                throw CheckFailure("缺必填入参却跑起来了")
            } catch let error as CAOError {
                try requireEqual(error.statusCode ?? 0, 400, "缺必填入参的状态码")
                try require(!error.detail.isEmpty, "错误没有给出原因")
                print("      · 缺必填入参被拒：" + error.detail)
            }
        }
    }

    /// 轮询运行列表，等某个运行结束。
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

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
