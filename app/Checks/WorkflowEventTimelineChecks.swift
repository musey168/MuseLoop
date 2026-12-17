import Foundation
import MuseLoopKit

/// 票 #30 的检查：事件流的顺序、服务端声明的缺口、与真实运行的一致性。
///
/// 一律跑真实 cao-server：真建 workflow、真跑运行、真读事件时间线。
/// 用完把夹具与运行都删掉，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
///
/// 自给自足：夹具名带本次进程的进程号（多个 worker 并行跑不会互相踩），
/// 用之前先确保夹具在，夹具建不起来就显式 SKIP。
enum WorkflowEventTimelineChecks {
    /// 夹具名前缀：带进程号，别的进程不会撞。
    static let fixtureBase = "museloop-ticket30-" + String(ProcessInfo.processInfo.processIdentifier) + "-fixture"

    /// 声明式夹具源码模板：真跑一次，step 让 reviewer 回一句话。
    static let yamlSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 30 的真实运行夹具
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

        runner.skip("事件按顺序显示", serverDown)
        runner.skip("服务端声明的缺口有标记，不靠序号推算", serverDown)
        runner.skip("事件时间线与真实运行一致", serverDown)
        runner.skip("跟随事件流能接到服务端推的新事件", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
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

        // 夹具先备好：建不起来（权限、上游限制）就显式跳过依赖它的检查，不算失败。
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

        // 验收标准 1：事件按顺序显示（seq 严格递增）。
        if let fixtureReason {
            runner.skip("事件按顺序显示", fixtureReason)
        } else {
            runner.check("事件按顺序显示") {
                let ack = try CAOWorkflowListClient(client: client).submitRun(workflowName: fixtureName)
                runID = ack.runID
                let finished = try waitForRunFinished(runID: ack.runID, detailClient: detailClient, timeout: 240)
                try require(finished, "运行 " + ack.runID + " 没在 240 秒内结束")

                let timeline = try timelineClient.fetchTimeline(runID: ack.runID)
                try require(!timeline.events.isEmpty, "这次运行没有事件")
                var previous = 0
                for event in timeline.events {
                    try require(
                        event.seq > previous,
                        "事件序号没有递增：第 " + String(previous) + " 之后是 " + String(event.seq)
                    )
                    previous = event.seq
                }
                // 界面上的顺序就是数组顺序：条目里事件的 seq 必须也是递增的。
                var entryPrevious = 0
                for entry in timeline.entries {
                    if case .event(let event) = entry {
                        try require(
                            event.seq > entryPrevious,
                            "界面上的事件顺序不对：" + String(event.seq) + " 出现在 " + String(entryPrevious) + " 之后"
                        )
                        entryPrevious = event.seq
                    }
                }
                print("      · 事件按 seq 递增显示，共 " + String(timeline.events.count) + " 个事件")
            }
        }

        // 验收标准 2：服务端声明的缺口有标记，不靠序号推算。
        runner.check("服务端声明的缺口有标记，不靠序号推算") {
            // 2a. 序号跳号但服务端没声明缺口时，界面上不许自己画一个缺口。
            let jumping = CAOWorkflowEventTimeline(
                events: [
                    CAOWorkflowEvent(runID: "r", seq: 1, eventType: "run.started"),
                    CAOWorkflowEvent(runID: "r", seq: 3, eventType: "step.started")
                ],
                gaps: []
            )
            try requireEqual(jumping.gapCount, 0, "序号跳号时自己推算出的缺口数")
            try requireEqual(jumping.entries.count, 2, "序号跳号时的条目数")

            // 2b. 服务端声明了缺口时，缺口要画出来，并且落在服务端说的位置。
            let declared = CAOWorkflowEventTimeline(
                events: [
                    CAOWorkflowEvent(runID: "r", seq: 1, eventType: "run.started"),
                    CAOWorkflowEvent(runID: "r", seq: 4, eventType: "step.started")
                ],
                gaps: [
                    CAOWorkflowEventGap(afterSeq: 1, beforeSeq: 4, missingCount: 2, reason: "journal_append_failed")
                ]
            )
            try requireEqual(declared.gapCount, 1, "服务端声明的缺口数")
            try requireEqual(declared.entries.count, 3, "有缺口时的条目数")
            if case .gap(let gap) = declared.entries[1] {
                try requireEqual(gap.missingCount, 2, "缺口缺了几条")
                try requireEqual(gap.afterSeq, 1, "缺口的起点序号")
                try requireEqual(gap.beforeSeq, 4, "缺口的终点序号")
                try requireEqual(gap.reason, "journal_append_failed", "缺口的原因原文")
                try require(
                    gap.displayText.contains("journal_append_failed"),
                    "缺口标记里没有服务端给的原因：" + gap.displayText
                )
            } else {
                throw CheckFailure("服务端声明的缺口没有画在时间线上")
            }

            // 2c. 真实运行：界面上画的缺口数必须与服务端这次给的缺口数一致（不多不少）。
            if let fixtureReason {
                print("      · 真实运行的缺口数与服务端一致：夹具不可用，跳过这一段")
            } else if let target = runID {
                let server = try client.request(
                    method: "GET",
                    url: client.url(for: "/workflows/runs/" + target + "/events")
                )
                guard let object = server.jsonObject else {
                    throw CheckFailure("服务端的事件路由没有返回 JSON")
                }
                let serverGapCount = (object["gaps"] as? [[String: Any]] ?? []).count
                let timeline = try timelineClient.fetchTimeline(runID: target)
                try requireEqual(timeline.gapCount, serverGapCount, "界面上画的缺口数与服务端声明的缺口数")
                print("      · 真实运行：服务端声明 " + String(serverGapCount) + " 个缺口，界面画了 "
                    + String(timeline.gapCount) + " 个")
            }
        }

        // 验收标准 3：与真实运行一致（服务端事件流与 CAO 自己的读法对得上）。
        if let fixtureReason {
            runner.skip("事件时间线与真实运行一致", fixtureReason)
        } else {
            runner.check("事件时间线与真实运行一致") {
                guard let target = runID else {
                    throw CheckFailure("没有可读时间线的运行（上一条没跑成）")
                }
                let timeline = try timelineClient.fetchTimeline(runID: target)

                // 3a. 与运行详情对得上：时间线里出现过的步骤，就是这次运行的步骤。
                let detail = try detailClient.fetchDetail(runID: target)
                let stepIDs = Set(detail.steps.map { $0.id })
                let timelineStepIDs = Set(timeline.events.compactMap { $0.stepID })
                try require(!timelineStepIDs.isEmpty, "时间线里没有步骤事件")
                try require(
                    timelineStepIDs.isSubset(of: stepIDs),
                    "时间线里的步骤不在运行详情里：" + timelineStepIDs.subtracting(stepIDs).sorted().joined(separator: ",")
                )

                // 3b. 与服务端自己的事件流对得上：用 CAO 的命令行读同一次运行，逐条比。
                let cli = try readWithCAOCLI(runID: target)
                if let cli {
                    try requireEqual(cli.count, timeline.events.count, "命令行与界面上读到的事件数")
                    for (index, line) in cli.enumerated() {
                        let event = timeline.events[index]
                        try requireEqual(line.seq, event.seq, "第 " + String(index + 1) + " 个事件的序号")
                        try requireEqual(line.eventType, event.eventType, "第 " + String(index + 1) + " 个事件的类型")
                        try requireEqual(line.stepID ?? "", event.stepID ?? "", "第 " + String(index + 1) + " 个事件的步骤")
                        try requireEqual(line.state ?? "", event.state ?? "", "第 " + String(index + 1) + " 个事件的状态")
                    }
                    print("      · 与 CAO 命令行读到的 " + String(cli.count) + " 个事件逐条一致")
                } else {
                    print("      · CAO 命令行不可用，跳过逐条比对（服务端自身的数据仍是真读）")
                }

                // 3c. 运行结束的事件与服务端说的一致。
                // 注意：run.started 服务端不保证一定落库（实测有运行缺这一条），
                // 所以这里只要求「运行结束」这一条在——它是这次运行真的结束了的依据。
                let types = Set(timeline.events.map { $0.eventType })
                try require(
                    types.contains("run.completed") || types.contains("run.failed") || types.contains("run.cancelled"),
                    "时间线里没有运行结束的事件"
                )
                print("      · 运行状态与时间线一致：" + detail.stateDisplayName)
            }
        }

        // 跟随读：接服务端推的事件流（与批量读读到同样的事件）。
        if let fixtureReason {
            runner.skip("跟随事件流能接到服务端推的新事件", fixtureReason)
        } else {
            runner.check("跟随事件流能接到服务端推的新事件") {
                guard let target = runID else {
                    throw CheckFailure("没有可读时间线的运行（上一条没跑成）")
                }
                let batch = try timelineClient.fetchTimeline(runID: target)
                var streamed: [CAOWorkflowEvent] = []
                var streamedGaps: [CAOWorkflowEventGap] = []
                try timelineClient.follow(
                    runID: target,
                    afterSeq: nil,
                    onEvent: { event in streamed.append(event) },
                    onGap: { gap in streamedGaps.append(gap) }
                )
                try require(!streamed.isEmpty, "事件流没有推来任何事件")
                var previous = 0
                for event in streamed {
                    try require(event.seq > previous, "事件流里的序号没有递增")
                    previous = event.seq
                }
                try requireEqual(streamed.count, batch.events.count, "事件流与批量读的事件数")
                for (index, event) in streamed.enumerated() {
                    try requireEqual(event.seq, batch.events[index].seq, "第 " + String(index + 1) + " 个事件的序号")
                    try requireEqual(event.eventType, batch.events[index].eventType, "第 " + String(index + 1) + " 个事件的类型")
                }
                try requireEqual(streamedGaps.count, batch.gaps.count, "事件流与批量读的缺口数")
                print("      · 事件流推来 " + String(streamed.count) + " 个事件、"
                    + String(streamedGaps.count) + " 个缺口，与批量读一致")
            }
        }
    }

    /// CAO 命令行读到的一条事件。
    private struct CLIEvent {
        let seq: Int
        let eventType: String
        let stepID: String?
        let state: String?
    }

    /// 用 CAO 自己的命令行读一次运行的事件流（独立于 App 的读法）。
    ///
    /// 命令行不在时返回 nil：这一段跳过，不算失败。
    private static func readWithCAOCLI(runID: String) throws -> [CLIEvent]? {
        let result = try? Shell.run(
            "/usr/bin/env",
            arguments: ["cao", "workflow", "events", runID, "--json", "--no-follow"],
            workingDirectory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        )
        guard let result, result.exitCode == 0 else { return nil }
        guard let data = result.stdout.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["events"] as? [[String: Any]] else {
            return nil
        }
        return rows.compactMap { row in
            guard let seq = row["seq"] as? Int else { return nil }
            return CLIEvent(
                seq: seq,
                eventType: row["event_type"] as? String ?? "",
                stepID: row["step_id"] as? String,
                state: row["state"] as? String
            )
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
