import Foundation
import MuseLoopKit

/// 票 #31 的检查：回放、拖动条与实时数据的一致性。
///
/// 一律跑真实 cao-server：真建 workflow、真跑运行、真读事件时间线。
/// 用完把夹具与运行都删掉，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
///
/// 自给自足：夹具名带本次进程的进程号（多个 worker 并行跑不会互相踩），
/// 用之前先确保夹具在，夹具建不起来就显式 SKIP。
enum WorkflowReplayChecks {
    /// 夹具名前缀：带进程号，别的进程不会撞。
    static let fixtureBase = "museloop-ticket31-" + String(ProcessInfo.processInfo.processIdentifier) + "-fixture"

    /// 声明式夹具源码模板：真跑一次，step 让 reviewer 回一句话。
    static let yamlSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 31 的真实运行夹具
    mode: sequential
    steps:
      - id: reply
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: PASS"
    """

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let timelineClient = CAOWorkflowEventTimelineClient(client: client)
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
            runLiveChecks(runner, client: client, timelineClient: timelineClient, detailClient: detailClient)
            return
        }

        runner.skip("回放按事件顺序重建运行过程", serverDown)
        runner.skip("拖动能定位到对应时刻", serverDown)
        runner.skip("服务端声明的缺口在拖动条上有自己的刻度", serverDown)
        runner.skip("回放数据与实时数据一致", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        timelineClient: CAOWorkflowEventTimelineClient,
        detailClient: CAOWorkflowRunDetailClient
    ) {
        // 验收标准 1：回放按事件顺序重建运行过程。
        runner.check("回放按事件顺序重建运行过程") {
            let playback = CAOWorkflowPlayback(events: sampleEvents())
            try requireEqual(playback.eventCount, 5, "回放里的事件数")

            // 第一步开始之后：这一步在跑，运行也在跑。
            let running = playback.state(atIndex: 1)
            try requireEqual(running.stepState("reply"), .running, "步骤开始之后的派生状态")
            try requireEqual(running.runState, "running", "步骤开始时的运行状态")

            // 步骤完成之后：这一步落终态，运行还没结束。
            let done = playback.state(atIndex: 3)
            try requireEqual(done.stepState("reply"), .completed, "步骤完成之后的派生状态")
            try requireEqual(done.runState, "running", "步骤完成时的运行状态")

            // 运行结束之后：整体落终态。
            let finished = playback.state(atIndex: 4)
            try requireEqual(finished.runState, "completed", "运行结束时的整体状态")
            try requireEqual(finished.stepState("reply"), .completed, "运行结束时的步骤状态")

            // 折叠是确定性的：同样位置再折一次，结果必须一样。
            try requireEqual(playback.state(atIndex: 3), done, "同一位置第二次折叠的结果")

            // 说明文字也要对得上事件类型。
            try requireEqual(playback.label(atIndex: 0), "步骤开始", "第 1 个事件的说明")
            try requireEqual(playback.label(atIndex: 2), "终端已创建", "第 3 个事件的说明")
            try requireEqual(playback.label(atIndex: 4), "运行完成", "第 5 个事件的说明")
            print("      · 回放重建出 " + String(playback.eventCount) + " 帧，终态："
                + (playback.runState(atIndex: playback.lastIndex) ?? "未知"))
        }

        // 验收标准 2：拖动能定位到对应时刻。
        runner.check("拖动能定位到对应时刻") {
            let playback = CAOWorkflowPlayback(events: sampleEvents())

            // 拖到不同位置，看到的状态要跟着变。
            try requireEqual(playback.stepState(atIndex: 0, stepID: "reply"), .running, "拖到步骤开始时的步骤状态")
            try requireEqual(playback.stepState(atIndex: 2, stepID: "reply"), .running, "拖到尝试开始时的步骤状态")
            try requireEqual(playback.stepState(atIndex: 3, stepID: "reply"), .completed, "拖到步骤完成时的步骤状态")
            try requireEqual(playback.runState(atIndex: 3), "running", "拖到步骤完成时的运行状态")
            try requireEqual(playback.runState(atIndex: 4), "completed", "拖到运行完成时的运行状态")

            // 越界的位置要被夹住（拖动条不会拖出界外）。
            try requireEqual(playback.stepState(atIndex: 99, stepID: "reply"), .completed, "拖过末尾时的步骤状态")
            try requireEqual(playback.stepState(atIndex: -5, stepID: "reply"), .running, "拖到起点之前时的步骤状态")

            // 位置说明要说清楚现在在第几个事件。
            let text = playback.positionText(atIndex: 3)
            try require(text.contains("第 4 个事件"), "位置说明里没有事件序号：" + text)
            try require(text.contains("共 5 个"), "位置说明里没有事件总数：" + text)
            print("      · 拖动定位：" + text)
        }

        // 验收标准 3：服务端声明的缺口在拖动条上有自己的刻度。
        runner.check("服务端声明的缺口在拖动条上有自己的刻度") {
            var events = sampleEvents()
            events.append(CAOWorkflowEvent(runID: "r", seq: 6, eventType: "run.completed", state: "completed"))
            let playback = CAOWorkflowPlayback(
                events: events,
                gaps: [
                    // 挂在第 3 条事件（seq 3）前面。
                    CAOWorkflowEventGap(afterSeq: 2, beforeSeq: 3, missingCount: 2, reason: "journal_append_failed"),
                    // 尾部缺口：位置在最后一条事件之后。
                    CAOWorkflowEventGap(afterSeq: 6, beforeSeq: 7, missingCount: 3, reason: "run_ended")
                ]
            )
            try requireEqual(playback.gapBeforeIndices, [2], "挂在事件前面的缺口下标")
            try requireEqual(playback.trailingGaps.count, 1, "尾部缺口的个数")
            try requireEqual(playback.trailingGaps.first?.missingCount, 3, "尾部缺口缺了几条")
            // 序号跳号但服务端没声明缺口时，不许自己画缺口。
            let noGap = CAOWorkflowPlayback(events: [
                CAOWorkflowEvent(runID: "r", seq: 1, eventType: "run.started"),
                CAOWorkflowEvent(runID: "r", seq: 9, eventType: "run.completed")
            ])
            try requireEqual(noGap.gapBeforeIndices, [], "自己推算出的缺口位置")
            try requireEqual(noGap.trailingGaps.count, 0, "自己推算出的尾部缺口")
            print("      · 缺口刻度：挂在第 3 条前面 1 个，尾部 1 个")
        }

        // 验收标准 4：回放数据与实时数据一致（真跑一次 workflow）。
        runConsistencyCheck(runner, client: client, timelineClient: timelineClient, detailClient: detailClient)
    }

    /// 真跑一次 workflow，然后把回放的数据与实时读到的数据逐条比对。
    private static func runConsistencyCheck(
        _ runner: CheckRunner,
        client: CAOClient,
        timelineClient: CAOWorkflowEventTimelineClient,
        detailClient: CAOWorkflowRunDetailClient
    ) {
        var created = false
        var fixtureName = ""
        var runID: String?

        defer {
            // 收尾：夹具与运行都真实删掉。
            if let runID {
                _ = try? CAOWorkflowListClient(client: client).deleteRun(runID: runID)
            }
            if created {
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
            created = true
        } catch {
            fixtureReason = "夹具建不起来：" + describe(error)
        }

        guard fixtureReason == nil else {
            runner.skip("回放数据与实时数据一致", fixtureReason!)
            return
        }

        runner.check("回放数据与实时数据一致") {
            // 真跑一次。
            let ack = try CAOWorkflowListClient(client: client).submitRun(workflowName: fixtureName)
            runID = ack.runID
            let finished = try waitForRunFinished(runID: ack.runID, detailClient: detailClient, timeout: 240)
            try require(finished, "运行 " + ack.runID + " 没在 240 秒内结束")

            // 回放的数据源：批量读一次事件时间线。
            let timeline = try timelineClient.fetchTimeline(runID: ack.runID)
            try require(!timeline.events.isEmpty, "这次运行没有事件")
            let playback = CAOWorkflowPlayback(timeline: timeline)

            // 4a. 实时的那一侧：跟着服务端的事件流读同一运行。
            var streamed: [CAOWorkflowEvent] = []
            try timelineClient.follow(
                runID: ack.runID,
                afterSeq: nil,
                onEvent: { event in streamed.append(event) },
                onGap: { _ in }
            )
            try requireEqual(streamed.count, playback.eventCount, "实时事件流与回放的事件数")
            for index in 0..<playback.eventCount {
                let replayed = playback.events[index]
                let live = streamed[index]
                try requireEqual(live.seq, replayed.seq, "第 " + String(index + 1) + " 个事件的序号（实时 vs 回放）")
                try requireEqual(live.eventType, replayed.eventType, "第 " + String(index + 1) + " 个事件的类型（实时 vs 回放）")
                try requireEqual(live.stepID ?? "", replayed.stepID ?? "", "第 " + String(index + 1) + " 个事件的步骤（实时 vs 回放）")
                try requireEqual(live.state ?? "", replayed.state ?? "", "第 " + String(index + 1) + " 个事件的状态（实时 vs 回放）")
            }

            // 4b. 回放到最后，与服务端当前给的运行详情一致。
            let detail = try detailClient.fetchDetail(runID: ack.runID)
            let finalState = playback.state(atIndex: playback.lastIndex)
            try requireEqual(finalState.runState ?? "", detail.state.lowercased(), "回放到底的运行状态与实时运行详情")
            for step in detail.steps {
                let replayed = finalState.stepState(step.id)
                guard let replayed else {
                    throw CheckFailure("运行详情里的步骤 " + step.id + " 在回放里没有出现")
                }
                try requireEqual(
                    replayed.rawValue,
                    normalizedState(step.state),
                    "步骤 " + step.id + " 的回放状态与实时运行详情"
                )
            }

            // 4c. 拖动定位：拖到运行结束之前，整体状态还不该是终态。
            let endIndex = playback.events.lastIndex {
                $0.eventType == "run.completed" || $0.eventType == "run.failed" || $0.eventType == "run.cancelled"
            }
            if let endIndex, endIndex > 0 {
                try require(
                    playback.runState(atIndex: endIndex - 1) != detail.state.lowercased(),
                    "拖到运行结束之前，整体状态就已经是终态了"
                )
                try requireEqual(playback.runState(atIndex: endIndex), detail.state.lowercased(), "拖到运行结束那一刻的整体状态")
            }

            print("      · 实时事件流 " + String(streamed.count) + " 条，与回放逐条一致")
            print("      · 回放到底：运行 " + detail.stateDisplayName + "，步骤 "
                + String(detail.steps.count) + " 个，与实时运行详情一致")
        }
    }

    /// 检查用的样例事件：一小段真实形状的运行。
    private static func sampleEvents() -> [CAOWorkflowEvent] {
        [
            CAOWorkflowEvent(runID: "r", seq: 1, eventType: "step.started", ts: "2026-12-17T16:57:08Z", stepID: "reply", state: "running"),
            CAOWorkflowEvent(runID: "r", seq: 2, eventType: "step.attempt.started", ts: "2026-12-17T16:57:08Z", stepID: "reply", attempt: 1),
            CAOWorkflowEvent(runID: "r", seq: 3, eventType: "terminal.created", ts: "2026-12-17T16:57:14Z", stepID: "reply", attempt: 1, terminalID: "t1"),
            CAOWorkflowEvent(runID: "r", seq: 4, eventType: "step.completed", ts: "2026-12-17T16:57:33Z", stepID: "reply", attempt: 1, state: "completed"),
            CAOWorkflowEvent(runID: "r", seq: 5, eventType: "run.completed", ts: "2026-12-17T16:57:33Z", state: "completed")
        ]
    }

    /// 服务端的步骤状态 → 回放的派生状态名。
    ///
    /// completed_unvalidated 与 completed 都是「跑完了、不是失败」，归到同一类；
    /// 认不出的状态不参与比对（回放没有对应说法，不硬套）。
    private static func normalizedState(_ state: String) -> String {
        switch state.lowercased() {
        case "completed", "completed_unvalidated": return CAODerivedStepState.completed.rawValue
        case "failed": return CAODerivedStepState.failed.rawValue
        case "skipped": return CAODerivedStepState.skipped.rawValue
        case "running": return CAODerivedStepState.running.rawValue
        case "pending": return CAODerivedStepState.pending.rawValue
        default: return state.lowercased()
        }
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
