import Foundation
import MuseLoopKit

/// 包 07（B14）的检查：workflow 流程图。
///
/// 三条验收各自有对应的一条检查：
/// 1. 真跑一个多步骤 workflow，图上每步状态与服务端一致（图标 + 字形 + 文案作证）；
/// 2. 编辑器里的图与保存后的 spec 一致（节点、连线、调用类型）；
/// 3. 步骤多时不出界、不重叠（9 步的夹具）。
///
/// 一律跑真实 cao-server：真建夹具 workflow、真读 spec、真保存、真跑一次。
/// 夹具名带本次运行的随机后缀、用完就删，不给 CAO 留垃圾。
/// cao-server 不在场时显式 SKIP，不做 mock。
enum WorkflowFlowChecks {
    /// 9 步夹具的源码模板（用来试「节点多时不出界不重叠」）。
    private static let nineStepTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 包 07 的流程图夹具（9 步）
    mode: sequential
    steps:
      - id: step-1
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P1"
      - id: step-2
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P2"
      - id: step-3
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P3"
      - id: step-4
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P4"
      - id: step-5
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P5"
      - id: step-6
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P6"
      - id: step-7
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P7"
      - id: step-8
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P8"
      - id: step-9
        provider: codex
        agent: reviewer
        call: handoff
        prompt: "Reply with exactly: P9"
    """

    /// 2 步夹具的源码模板（用来真跑一次多步骤 workflow）。
    private static let twoStepTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 包 07 的流程图夹具（2 步，用来真跑一次）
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

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let editorClient = CAOWorkflowEditorClient(client: client)
        let workflowClient = CAOWorkflowListClient(client: client)
        let detailClient = CAOWorkflowRunDetailClient(client: client)

        // 不依赖服务端的规则先跑：退回规则、调用类型的归一与「还没建成」的判定。
        runner.check("运行还没记下 step 行时退回用 spec 的步骤") {
            try checkRunFallback()
        }
        runner.check("spec 里没有 call 字段按 handoff 画；非 handoff 一律算还没建成") {
            try checkCallRules()
        }

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            let base: String = client.baseURL.absoluteString
            var down: String = "cao-server 连不上（" + base + "）："
            down += error.cause
            serverDown = down
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        guard let serverDown else {
            runLiveChecks(
                runner,
                client: client,
                editorClient: editorClient,
                workflowClient: workflowClient,
                detailClient: detailClient
            )
            return
        }

        runner.skip("编辑器里的图与保存后的 spec 一致", serverDown)
        runner.skip("运行页的图上每步状态与服务端一致", serverDown)
        runner.skip("步骤多时不出界不重叠", serverDown)
        runner.skip("状态线索不只靠颜色", serverDown)
    }

    // MARK: - 纯规则检查（不依赖服务端）

    /// 运行还没写出 step 行时，图上退回用 spec 的步骤。
    ///
    /// 对齐 CAO 的 runFlowSteps：
    /// `const ids = run.steps.length > 0 ? run.steps.map(s => s.id) : (specSteps ?? []).map(s => s.id)`。
    /// 少了这条退回，刚起跑那一瞬运行页会显示「这个 workflow 还没有步骤」，
    /// 而编辑器里能看到全部步骤。
    private static func checkRunFallback() throws {
        let spec = makeSpec(steps: [
            makeSpecStep(id: "first", call: "handoff"),
            makeSpecStep(id: "second", call: "assign")
        ])

        // 还没记下 step 行：退回 spec 的步骤。
        let fresh = CAOWorkflowRunDetail(
            runID: "run-fresh",
            workflowName: "wf",
            state: "running",
            steps: []
        )
        let fallback = WorkflowFlowGraph.from(run: fresh, spec: spec)
        try requireEqual(fallback.stepNodes.count, 2, "退回后图上的步数")
        try requireEqual(
            fallback.stepNodes.map { $0.id },
            ["first", "second"],
            "退回后图上的节点标识"
        )
        try requireEqual(
            fallback.stepNodes.map { $0.call ?? "" },
            ["handoff", "assign"],
            "退回后图上的调用类型"
        )
        // 退回时还没有状态可画。
        try require(
            fallback.stepNodes.allSatisfy { $0.state == nil },
            "退回的步骤不该带状态"
        )

        // 有 step 行时以运行为准（状态来自服务端）。
        let running = CAOWorkflowRunDetail(
            runID: "run-live",
            workflowName: "wf",
            state: "running",
            steps: [CAOWorkflowStepDetail(id: "first", state: "running", attempts: 1)]
        )
        let live = WorkflowFlowGraph.from(run: running, spec: spec)
        try requireEqual(live.stepNodes.count, 1, "有 step 行时的步数")
        try requireEqual(live.stepNodes.first?.state ?? "", "running", "有 step 行时的状态")

        // 既没有 step 行也没有 spec：图上只有编排器（这时才该说「没有步骤」）。
        let empty = WorkflowFlowGraph.from(run: fresh, spec: nil)
        try requireEqual(empty.stepNodes.count, 0, "没有 step 行也没有 spec 时的步数")
        print("      · 还没记下 step 行时退回用 spec 的步骤；有 step 行时以运行为准")
    }

    /// 调用类型的归一与「还没建成」的判定。
    private static func checkCallRules() throws {
        // 归一：spec 里没写 call 字段就是 handoff；nil 是「不知道」。
        try requireEqual(WorkflowFlowGraph.resolvedCall(nil) ?? "<nil>", "<nil>", "nil 不该当成 handoff")
        try requireEqual(WorkflowFlowGraph.resolvedCall("") ?? "<nil>", "handoff", "空 call 按 handoff")
        try requireEqual(WorkflowFlowGraph.resolvedCall("  ") ?? "<nil>", "handoff", "空白 call 按 handoff")
        try requireEqual(WorkflowFlowGraph.resolvedCall("assign") ?? "<nil>", "assign", "assign 归一后不变")

        // 「还没建成」：任何非 handoff 的 call 都算（服务端对非 handoff 一律拒跑）。
        try require(!WorkflowFlowGraph.isReservedCall("handoff"), "handoff 不该算还没建成")
        try require(WorkflowFlowGraph.isReservedCall("assign"), "assign 算还没建成")
        try require(WorkflowFlowGraph.isReservedCall("send_message"), "send_message 算还没建成")
        try require(
            WorkflowFlowGraph.isReservedCall("some_new_call"),
            "没见过的非 handoff call 也算还没建成"
        )
        try require(!WorkflowFlowGraph.isReservedCall(nil), "不知道的调用类型不算还没建成")

        // 图上体现出来：空 call 的步骤画成 handoff，未知的仍是「未知」。
        let graph = WorkflowFlowGraph.build(steps: [
            WorkflowFlowStep(id: "a", call: ""),
            WorkflowFlowStep(id: "b", call: nil),
            WorkflowFlowStep(id: "c", call: "send_message")
        ])
        try requireEqual(graph.stepNodes.map { $0.call ?? "<nil>" }, ["handoff", "<nil>", "send_message"], "图上的调用类型")
        try requireEqual(graph.edges.map { $0.label }, ["1 · handoff", "2 · 调用类型未知", "3 · send_message"], "连线标签")
        try require(!graph.stepNodes[0].isReserved, "handoff 不该是保留调用")
        try require(!graph.stepNodes[1].isReserved, "未知调用类型不该是保留调用")
        try require(graph.stepNodes[2].isReserved, "send_message 是保留调用")
        try require(graph.edges[2].isReserved, "保留调用的连线要标出来")
        print("      · 空 call 按 handoff；非 handoff 一律标「还没建成」")
    }

    /// 造一份 spec 文档（纯规则检查用）。
    private static func makeSpec(steps: [CAOWorkflowSpecStep]) -> CAOWorkflowSpecDocument {
        CAOWorkflowSpecDocument(
            name: "wf",
            description: "纯规则检查用的 spec",
            mode: "sequential",
            inputs: [],
            steps: steps,
            path: "/tmp/wf.yaml",
            source: "name: wf",
            contentHash: "hash"
        )
    }

    /// 造一个 spec 步骤（纯规则检查用）。
    private static func makeSpecStep(id: String, call: String) -> CAOWorkflowSpecStep {
        CAOWorkflowSpecStep(
            id: id,
            provider: "codex",
            agent: "reviewer",
            prompt: "hi",
            call: call,
            params: [],
            retries: nil,
            onFailure: nil,
            blockingFields: []
        )
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        editorClient: CAOWorkflowEditorClient,
        workflowClient: CAOWorkflowListClient,
        detailClient: CAOWorkflowRunDetailClient
    ) {
        // 建过的夹具名：收尾时一个不留。
        var fixtureNames: [String] = []
        var runID: String?

        defer {
            if let runID {
                _ = try? workflowClient.deleteRun(runID: runID)
            }
            for name in fixtureNames {
                WorkflowFixtures.delete(client: client, name: name)
            }
        }

        // 验收 2：编辑器里的图与保存后的 spec 一致（节点、连线、调用类型）。
        runner.check("编辑器里的图与保存后的 spec 一致") {
            let name = try WorkflowFixtures.ensure(
                client: client,
                base: "museloop-b14-editor",
                sourceTemplate: nineStepTemplate,
                tier: "yaml"
            )
            fixtureNames.append(name)

            let document = try editorClient.fetchSpec(name: name)
            guard case .ready(var draft) = WorkflowDraft.load(from: document) else {
                throw CheckFailure("夹具载入不进编辑器")
            }
            let draftGraph = WorkflowFlowGraph.from(draft: draft)
            let specGraph = WorkflowFlowGraph.from(spec: document)

            try requireEqual(draftGraph.stepNodes.count, 9, "编辑器图上的步数")
            try requireEqual(
                draftGraph.stepNodes.map { $0.id },
                specGraph.stepNodes.map { $0.id },
                "编辑器图与 spec 的节点标识"
            )
            try requireEqual(
                draftGraph.stepNodes.map { $0.call ?? "" },
                specGraph.stepNodes.map { $0.call ?? "" },
                "编辑器图与 spec 的调用类型"
            )
            try requireEqual(
                draftGraph.stepNodes.map { $0.frame },
                specGraph.stepNodes.map { $0.frame },
                "编辑器图与 spec 的节点位置"
            )
            try requireEqual(
                draftGraph.edges.map { $0.label },
                specGraph.edges.map { $0.label },
                "编辑器图与 spec 的连线标签"
            )

            // 改一步再保存：保存后读回来的 spec 与编辑器里的图仍然一致。
            draft.updateStep(at: 0) { $0.prompt = "Reply with exactly: EDITED" }
            let validation = try editorClient.validate(source: draft.yaml(), tier: "yaml")
            try require(validation.isPass, "保存前的校验没过：" + validation.errors.joined(separator: "；"))
            _ = try editorClient.update(
                name: name,
                source: draft.yaml(),
                expectedHash: document.contentHash,
                tier: "yaml"
            )
            let saved = try editorClient.fetchSpec(name: name)
            let savedGraph = WorkflowFlowGraph.from(spec: saved)
            try requireEqual(
                savedGraph.stepNodes.map { $0.id },
                draftGraph.stepNodes.map { $0.id },
                "保存后 spec 与编辑器图的节点标识"
            )
            try requireEqual(
                savedGraph.edges.map { $0.label },
                draftGraph.edges.map { $0.label },
                "保存后 spec 与编辑器图的连线标签"
            )
            try requireEqual(saved.steps.first?.prompt ?? "", "Reply with exactly: EDITED", "保存后落盘的指令")
            print("      · 编辑器图与 spec 一致：9 个节点，连线标签 " + (savedGraph.edges.first?.label ?? "无"))
        }

        // 验收 1：真跑一个多步骤 workflow，图上每步状态与服务端一致。
        runner.check("运行页的图上每步状态与服务端一致") {
            let name = try WorkflowFixtures.ensure(
                client: client,
                base: "museloop-b14-run",
                sourceTemplate: twoStepTemplate,
                tier: "yaml"
            )
            fixtureNames.append(name)

            let ack = try workflowClient.submitRun(workflowName: name)
            runID = ack.runID
            try require(!ack.runID.isEmpty, "提交后没有 run_id")
            let finished = try waitForRunFinished(
                runID: ack.runID,
                workflowClient: workflowClient,
                timeout: 600
            )
            try require(finished, "运行 " + ack.runID + " 没在 600 秒内结束")

            let detail = try detailClient.fetchDetail(runID: ack.runID)
            let spec = try editorClient.fetchSpec(name: name)
            let graph = WorkflowFlowGraph.from(run: detail, spec: spec)

            try requireEqual(graph.stepNodes.count, detail.steps.count, "图上的步数")
            try requireEqual(
                graph.stepNodes.map { $0.id },
                detail.steps.map { $0.id },
                "图上的节点标识"
            )
            for step in detail.steps {
                let node = graph.stepNodes.first { $0.id == step.id }
                guard let node else {
                    throw CheckFailure("图上少了这一步：" + step.id)
                }
                // 状态就是服务端给的状态。
                try requireEqual(node.state ?? "", step.state, "步骤 " + step.id + " 的状态")
                let cue = WorkflowFlowStateCue.cue(for: step.state)
                try require(!cue.iconName.isEmpty, "状态 " + step.state + " 没有图标")
                try require(!cue.glyph.isEmpty, "状态 " + step.state + " 没有字形")
                try require(!cue.text.isEmpty, "状态 " + step.state + " 没有文案")
                // 服务端状态认得出来时，图上的文案与步骤列表里的说法一致。
                if WorkflowFlowStateCue.isKnown(step.state) {
                    try requireEqual(cue.text, step.stateDisplayName, "步骤 " + step.id + " 的状态文案")
                }
                var cueText: String = cue.iconName + " " + cue.glyph
                cueText += " " + cue.text
                var cueLine: String = "      · " + step.id + "："
                cueLine += cueText
                print(cueLine + "（服务端：" + step.state + "）")
            }
            // 调用类型从 spec 里查来，图上要写出来。
            try require(
                graph.edges.allSatisfy { $0.label.contains("handoff") },
                "图上的连线没有写出调用类型：" + graph.edges.map { $0.label }.joined(separator: "；")
            )
            let nodeTotal: Int = graph.stepNodes.count
            print("      · 运行 " + ack.runID + " 的图上有 " + String(nodeTotal) + " 个节点")
        }

        // 验收 3：步骤多时不出界、不重叠。
        runner.check("步骤多时不出界不重叠") {
            let name = try WorkflowFixtures.ensure(
                client: client,
                base: "museloop-b14-layout",
                sourceTemplate: nineStepTemplate,
                tier: "yaml"
            )
            fixtureNames.append(name)

            let document = try editorClient.fetchSpec(name: name)
            let graph = WorkflowFlowGraph.from(spec: document)
            try requireEqual(graph.stepNodes.count, 9, "图上的步数")
            let overlaps = graph.overlappingNodePairs()
            try require(
                overlaps.isEmpty,
                "有节点压在一起：" + overlaps.map { $0.displayName }.joined(separator: "；")
            )
            let outOfBounds = graph.outOfBoundsNodeIDs()
            try require(outOfBounds.isEmpty, "有节点出了画布：" + outOfBounds.joined(separator: "；"))
            // 步数再多也只是一张更长的图：节点按调用顺序从上往下排。
            let numbers = graph.stepNodes.map { $0.number }
            try requireEqual(numbers, Array(1...9), "节点序号")
            let tops = graph.stepNodes.map { $0.frame.minY }
            try requireEqual(tops, tops.sorted(), "节点从上往下排")
            let canvasWidth: Int = Int(graph.canvasSize.width)
            let canvasHeight: Int = Int(graph.canvasSize.height)
            var sizeText: String = String(canvasWidth)
            sizeText += "×" + String(canvasHeight)
            print("      · 9 步的图：" + sizeText + " 点，没有重叠、没有出界")
        }

        // 额外：状态线索不能只靠颜色——每种状态都有自己的图标、字形与文案。
        runner.check("状态线索不只靠颜色") {
            let states = [
                "pending", "running", "completed", "completed_unvalidated",
                "failed", "skipped", "rerun_authorized", "replay_authorized"
            ]
            var seen: [String: String] = [:]
            for state in states {
                let cue = WorkflowFlowStateCue.cue(for: state)
                try require(!cue.iconName.isEmpty, "状态 " + state + " 没有图标")
                try require(!cue.glyph.isEmpty, "状态 " + state + " 没有字形")
                try require(!cue.text.isEmpty, "状态 " + state + " 没有文案")
                let signature: String = cue.iconName + "|" + cue.glyph + "|" + cue.text
                if let previous = seen[signature] {
                    throw CheckFailure("状态 " + state + " 与 " + previous + " 的线索一样，看不出区别")
                }
                seen[signature] = state
            }
            // 认不出的状态按原文显示，不猜。
            let unknown = WorkflowFlowStateCue.cue(for: "weird_state")
            try requireEqual(unknown.text, "weird_state", "认不出的状态的文案")
            print("      · " + String(states.count) + " 种状态各有自己的图标、字形与文案")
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
