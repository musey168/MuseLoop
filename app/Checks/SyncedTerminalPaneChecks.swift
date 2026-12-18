import Foundation
import MuseLoopKit

/// 票 B13 的检查：选中事件后，联动显示的那一步终端要与该步骤一致。
///
/// 两段：
/// - 判据（不依赖服务端）：事件带不带 step_id，决定了联动的是步骤终端还是「没有终端」；
/// - 真跑一次 workflow：真建夹具、真跑、真读事件与运行详情，
///   断言联动出来的那一步与事件所属的那一步是同一步（终端标识对得上），
///   再从服务端把这一步的屏幕/存档读出来作证。
/// 夹具与运行用完就删，不给别人的 CAO 留垃圾。
enum SyncedTerminalPaneChecks {
    /// 夹具名前缀：带进程号，别的进程不会撞。
    static let fixtureBase = "museloop-ticket-b13-" + String(ProcessInfo.processInfo.processIdentifier) + "-fixture"

    /// 声明式夹具源码模板：真跑一次，step 让 reviewer 回一句话。
    static let yamlSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 B13 的真实运行夹具
    mode: sequential
    steps:
      - id: reply
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: PASS"
    """

    static func run(_ runner: CheckRunner) {
        // 判据先验：不依赖服务端，随时能跑。
        runner.check("选中事件的联动判据") {
            // 运行级事件：没有步骤，没有终端。
            let runLevel = CAOWorkflowEvent(runID: "r", seq: 1, eventType: "run.started")
            try requireEqual(runLevel.syncedPaneDecision(), .runLevelEvent, "运行级事件的联动判据")

            // 步骤事件：联动到那一步的终端。
            let stepEvent = CAOWorkflowEvent(
                runID: "r",
                seq: 2,
                eventType: "step.started",
                stepID: "reply",
                terminalID: "term-1"
            )
            try requireEqual(
                stepEvent.syncedPaneDecision(),
                .stepTerminal(stepID: "reply", terminalID: "term-1"),
                "步骤事件的联动判据"
            )

            // 运行详情比事件新：终端标识以运行详情为准。
            let context = CAOSyncedTerminalPaneContext(stepState: "running", terminalID: "term-2")
            try requireEqual(
                stepEvent.syncedPaneDecision(context: context),
                .stepTerminal(stepID: "reply", terminalID: "term-2"),
                "运行详情覆盖事件后的联动判据"
            )
            try require(context.isRunning, "运行详情说这一步在跑")
            try require(stepEvent.syncedPaneDecision().hasStepTerminal, "步骤事件应当有步骤终端")

            // 字节窗口那一支（CAO 的 SyncedTerminalPane 第一支）：
            // 事件带了 terminal_offset_start / terminal_offset_len 时，
            // 优先读那一刻的那段字节，不显示步骤「现在」的终端。
            let offsetEvent = CAOWorkflowEvent(
                runID: "r",
                seq: 3,
                eventType: "step.output.received",
                stepID: "reply",
                terminalID: "term-1",
                terminalOffsetStart: 120,
                terminalOffsetLen: 64
            )
            try require(offsetEvent.hasTerminalOffsets, "带偏移的事件应当被认出来")
            try requireEqual(
                offsetEvent.syncedPaneDecision(),
                .offsetWindow(terminalID: "term-1", start: 120, length: 64),
                "带字节窗口的事件的联动判据"
            )
            // 缺 terminal_id 就不算字节窗口（与 CAO 的 hasTerminalOffsets 一个口径）。
            let halfEvent = CAOWorkflowEvent(
                runID: "r",
                seq: 4,
                eventType: "step.completed",
                stepID: "reply",
                terminalOffsetStart: 10,
                terminalOffsetLen: 5
            )
            try require(!halfEvent.hasTerminalOffsets, "没有 terminal_id 时不算字节窗口")
            try requireEqual(
                halfEvent.syncedPaneDecision(),
                .stepTerminal(stepID: "reply", terminalID: nil),
                "半个字节窗口的事件退回步骤分支"
            )
            print("      · 运行级事件 → 没有终端；步骤事件 → 联动到那一步；运行详情更新时终端标识以运行详情为准；"
                + "带字节窗口的事件 → 读那一刻的那段字节（缺 terminal_id 时不算）")
        }

        let client = CAOClient.fromEnvironment()
        let timelineClient = CAOWorkflowEventTimelineClient(client: client)
        let detailClient = CAOWorkflowRunDetailClient(client: client)
        let stepTerminalClient = CAOStepTerminalClient(client: client)

        // 真实 cao-server 在不在场：不在场就显式跳过。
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
                timelineClient: timelineClient,
                detailClient: detailClient,
                stepTerminalClient: stepTerminalClient
            )
            return
        }

        runner.skip("联动出来的终端与选中事件所属的那一步一致", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        timelineClient: CAOWorkflowEventTimelineClient,
        detailClient: CAOWorkflowRunDetailClient,
        stepTerminalClient: CAOStepTerminalClient
    ) {
        var created = false
        var fixtureName = ""
        var runID: String?

        defer {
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

        if let fixtureReason {
            runner.skip("联动出来的终端与选中事件所属的那一步一致", fixtureReason)
            return
        }

        runner.check("联动出来的终端与选中事件所属的那一步一致") {
            let ack = try CAOWorkflowListClient(client: client).submitRun(workflowName: fixtureName)
            runID = ack.runID
            try require(
                waitForRunFinished(runID: ack.runID, detailClient: detailClient, timeout: 240),
                "运行没在 240 秒内结束"
            )

            // 真跑出来的事件流：找一条属于步骤的事件。
            let timeline = try timelineClient.fetchTimeline(runID: ack.runID)
            try require(!timeline.events.isEmpty, "这次运行没有事件")
            guard let stepEvent = timeline.events.first(where: { event in
                guard let stepID = event.stepID, !stepID.isEmpty else { return false }
                return event.terminalID != nil
            }) ?? timeline.events.first(where: { event in event.stepID != nil }) else {
                throw CheckFailure("这次运行的事件里没有带步骤的事件")
            }
            let stepID = stepEvent.stepID ?? ""
            try require(!stepID.isEmpty, "选中的事件没有步骤标识")

            // 运行详情里必须真有这一步，联动才不是空指针。
            let detail = try detailClient.fetchDetail(runID: ack.runID)
            guard let step = detail.steps.first(where: { $0.id == stepID }) else {
                throw CheckFailure("运行详情里没有事件所属的那一步 " + stepID)
            }

            // 判据：联动出来的那一步，必须就是事件所属的那一步。
            let context = CAOSyncedTerminalPaneContext(stepState: step.state, terminalID: step.terminalID)
            let decision = stepEvent.syncedPaneDecision(context: context)
            try requireEqual(decision.stepID ?? "", stepID, "联动出来的步骤")
            try require(decision.hasStepTerminal, "联动出来的是步骤终端")
            if let eventTerminal = stepEvent.terminalID, let stepTerminal = step.terminalID {
                try requireEqual(decision.terminalID ?? "", stepTerminal, "联动面板显示的终端标识")
                try requireEqual(eventTerminal, stepTerminal, "事件与服务端运行详情里的终端标识")
            }

            // 作证：服务端这一步的屏幕/存档读得到（终端标识对得上）。
            let screen = stepTerminalClient.fetchScreen(runID: ack.runID, stepID: stepID)
            let transcript = try? stepTerminalClient.fetchTranscript(runID: ack.runID, stepID: stepID)
            let offsetEvents = timeline.events.filter { $0.hasTerminalOffsets }.count
            var evidence = "屏幕：" + describeScreen(screen)
            if let transcript {
                evidence += "；存档终端 " + transcript.terminalID + "，长度 " + String(transcript.text.count)
            } else {
                evidence += "；没有存档（步骤已经结束且服务端没留记录）"
            }
            print("      · 事件 " + String(stepEvent.seq) + " 属于步骤 " + stepID
                + "，联动终端标识 " + (decision.terminalID ?? "（无）") + "；服务端这一侧：" + evidence
                + "；这次运行里带字节窗口的事件有 " + String(offsetEvents) + " 条"
                + "（服务端今天还没填 offset 字段，这一支是留着给 CAO 填上就能用的）")
        }
    }

    /// 把屏幕结果翻成一句人话。
    private static func describeScreen(_ outcome: CAOStepScreenOutcome) -> String {
        switch outcome {
        case .screen(let screen):
            return "有画面（长度 " + String(screen.text.count) + "）"
        case .terminalEnded:
            return "终端已结束"
        case .notFound:
            return "终端还没建起来"
        case .failed(let reason):
            return "读不到（" + reason + "）"
        }
    }

    /// 轮询运行详情，等某个运行结束（不再 running）。
    private static func waitForRunFinished(
        runID: String,
        detailClient: CAOWorkflowRunDetailClient,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let detail = try? detailClient.fetchDetail(runID: runID), !detail.isRunning {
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
