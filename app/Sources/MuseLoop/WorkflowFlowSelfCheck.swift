import Foundation
import MuseLoopKit

/// 流程图的自检（包 07 / B14）。
///
/// 走界面上那两个数据源：
/// - 编辑器（WorkflowEditorModel）：读 spec、改草稿，图与保存后的 spec 对得上；
/// - 运行详情（WorkflowRunDetailModel）：真跑一次多步骤 workflow，图上每步状态与服务端一致。
///
/// 夹具（workflow）用完就删，不给 CAO 留垃圾。
enum WorkflowFlowSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 夹具名：带进程号，避免撞别人的 workflow。
    static var fixtureName: String {
        "museloop-b14-app-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 2 步夹具的源码模板。
    private static let fixtureTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 包 07 的流程图自检夹具（2 步）
    mode: sequential
    steps:
      - id: first
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: FLOW1"
      - id: second
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: FLOW2"
    """

    /// 走界面上的那两个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let client = CAOClient.fromEnvironment()
        let workflowClient = CAOWorkflowListClient(client: client)
        var payload: [String: Any] = [:]
        var runID: String?

        defer {
            if let runID {
                _ = try? workflowClient.deleteRun(runID: runID)
            }
            _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + fixtureName))
        }

        // 1. 建 2 步夹具（真实 POST /workflows）。
        do {
            try createFixture(client: client)
        } catch {
            return failure("建夹具失败：" + describe(error))
        }

        // 2. 编辑器那条路：图与 spec 对得上。
        let editorModel = WorkflowEditorModel()
        editorModel.load(name: fixtureName)
        guard waitUntilTrue({ editorModel.isEditable }, timeout: 20) else {
            return failure("编辑器没打开")
        }
        guard let editorSpec = editorModel.spec else {
            return failure("编辑器没读到 spec")
        }
        let draftGraph = WorkflowFlowGraph.from(draft: editorModel.draft)
        let specGraph = WorkflowFlowGraph.from(spec: editorSpec)
        guard draftGraph.stepNodes.map({ $0.id }) == specGraph.stepNodes.map({ $0.id }),
              draftGraph.edges.map({ $0.label }) == specGraph.edges.map({ $0.label }) else {
            return failure("编辑器里的图与 spec 对不上")
        }
        payload["editorNodes"] = draftGraph.stepNodes.map { $0.id }
        payload["editorEdgeLabels"] = draftGraph.edges.map { $0.label }

        // 2b. 还没记下 step 行时退回用 spec 的步骤（对齐 CAO 的 runFlowSteps）。
        // 这一条走的是界面上同一个 WorkflowFlowGraph.from(run:spec:)。
        let freshRun = CAOWorkflowRunDetail(
            runID: "run-selfcheck-fresh",
            workflowName: fixtureName,
            state: "running",
            steps: []
        )
        let fallbackGraph = WorkflowFlowGraph.from(run: freshRun, spec: editorSpec)
        guard fallbackGraph.stepNodes.count == editorSpec.steps.count else {
            return failure("还没记下 step 行时图上退回的步数不对")
        }
        payload["fallbackNodes"] = fallbackGraph.stepNodes.map { $0.id }
        payload["reservedCalls"] = [
            "handoff": WorkflowFlowGraph.isReservedCall("handoff"),
            "send_message": WorkflowFlowGraph.isReservedCall("send_message")
        ]

        // 3. 真跑一次多步骤 workflow。
        do {
            let ack = try workflowClient.submitRun(workflowName: fixtureName)
            runID = ack.runID
            payload["runId"] = ack.runID
        } catch {
            return failure("启动运行失败：" + describe(error))
        }
        guard let targetRunID = runID else {
            return failure("没有拿到 run_id")
        }
        guard waitForRunFinished(runID: targetRunID, workflowClient: workflowClient, timeout: 600) else {
            return failure("运行 " + targetRunID + " 没在 600 秒内结束")
        }

        // 4. 运行详情那条路：图上每步状态与服务端一致。
        let detailModel = WorkflowRunDetailModel(runID: targetRunID)
        detailModel.refresh()
        guard waitUntilTrue({ detailModel.detail != nil || detailModel.errorMessage != nil }, timeout: 30) else {
            return failure("运行详情没读回来")
        }
        // spec 是另外读的（拿调用类型），等它一会儿。
        _ = waitUntilTrue({ detailModel.spec != nil || detailModel.specErrorMessage != nil }, timeout: 20)
        guard let detail = detailModel.detail else {
            return failure("没读到运行详情：" + (detailModel.errorMessage ?? "无原因"))
        }
        let graph = detailModel.flowGraph
        guard graph.stepNodes.count == detail.steps.count else {
            return failure("图上的步数与运行详情对不上")
        }
        var stepRows: [[String: Any]] = []
        for step in detail.steps {
            guard let node = graph.stepNodes.first(where: { $0.id == step.id }) else {
                return failure("图上少了这一步：" + step.id)
            }
            guard node.state == step.state else {
                return failure("步骤 " + step.id + " 的状态与服务端不一致")
            }
            let cue = WorkflowFlowStateCue.cue(for: step.state)
            stepRows.append([
                "id": step.id,
                "serverState": step.state,
                "serverStateLabel": step.stateDisplayName,
                "icon": cue.iconName,
                "glyph": cue.glyph,
                "flowText": cue.text,
                "call": node.call ?? ""
            ])
        }
        payload["runState"] = detail.state
        payload["steps"] = stepRows
        payload["flowCanvas"] = [Int(graph.canvasSize.width), Int(graph.canvasSize.height)]
        payload["overlappingNodes"] = graph.overlappingNodePairs().map { $0.displayName }
        payload["outOfBoundsNodes"] = graph.outOfBoundsNodeIDs()
        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 自检里的失败原因。
    struct WorkflowFlowSelfCheckError: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// 建声明式夹具 workflow。
    private static func createFixture(client: CAOClient) throws {
        let source = fixtureTemplate.replacingOccurrences(of: "__FIXTURE_NAME__", with: fixtureName)
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + fixtureName))
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": fixtureName, "source": source, "tier": "yaml"]
        )
        guard result.jsonObject != nil else {
            throw WorkflowFlowSelfCheckError("建 workflow 夹具 " + fixtureName + " 没有返回结果")
        }
    }

    /// 轮询运行列表，等某个运行结束。
    private static func waitForRunFinished(
        runID: String,
        workflowClient: CAOWorkflowListClient,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let runs = try? workflowClient.fetchRuns(),
               let row = runs.first(where: { $0.runID == runID }),
               row.isFinished {
                return true
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return false
    }

    /// 等一个条件成立（最多 timeout 秒）。
    @MainActor
    private static func waitUntilTrue(_ condition: () -> Bool, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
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
