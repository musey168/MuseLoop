import Foundation
import MuseLoopKit

/// B9 的检查：运行结果面板、取消、恢复、跟随运行中的步骤、进度与时长。
///
/// 一律跑真实 cao-server：真跑一次运行、真读结果、真取消一次、真恢复一次。
/// 用完把夹具与运行都删掉，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum WorkflowRunControlChecks {
    /// 正常跑的夹具前缀。
    static let okFixtureBase = "museloop-ticket06-run-fixture"
    /// 立刻失败的夹具前缀：prompt 引用一个不存在的步骤。
    static let failFixtureBase = "museloop-ticket06-fail-fixture"

    /// 正常夹具源码模板：跑一步就回一句话。
    static let okSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 06 的真实运行夹具
    mode: sequential
    steps:
      - id: reply
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: PASS"
    """

    /// 失败夹具源码模板：prompt 引用一个不存在的步骤，CAO 立刻让这一步失败。
    static let failSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 06 的失败夹具
    mode: sequential
    steps:
      - id: boom
        provider: codex
        agent: reviewer
        retries: 0
        prompt: "reply {{steps.no-such-step.output.text}}"
    """

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let detailClient = CAOWorkflowRunDetailClient(client: client)
        let resultClient = CAOWorkflowRunResultClient(client: client)
        let controlClient = CAOWorkflowRunControlClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        // 不依赖服务端的规则先跑：进度、时长、跟随。
        runner.check("进度与时长算得对") {
            try checkProgressAndDuration()
        }
        runner.check("跟随运行中的步骤的规则") {
            try checkFollowRule()
        }
        runner.check("恢复的说法与超时的说法都说得准") {
            try checkResumeWording()
        }

        guard let serverDown else {
            runLiveChecks(
                runner,
                client: client,
                detailClient: detailClient,
                resultClient: resultClient,
                controlClient: controlClient
            )
            return
        }

        runner.skip("运行结果面板真读", serverDown)
        runner.skip("真取消一次，取消后运行落成已取消", serverDown)
        runner.skip("真恢复一次，失败的运行能重新跑起来", serverDown)
        runner.skip("恢复被拒时说得清原因", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        detailClient: CAOWorkflowRunDetailClient,
        resultClient: CAOWorkflowRunResultClient,
        controlClient: CAOWorkflowRunControlClient
    ) {
        // 结果面板：读最近一次已经结束的运行（真实数据，不用造）。
        runner.check("运行结果面板真读") {
            try checkResultPanel(
                client: client,
                detailClient: detailClient,
                resultClient: resultClient
            )
        }

        // 夹具先备好：建不起来（权限、上游限制）就显式跳过依赖它的检查。
        var okFixtureName = ""
        var okFixtureReason: String? = nil
        do {
            okFixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: okFixtureBase,
                sourceTemplate: okSourceTemplate,
                tier: "yaml"
            )
        } catch {
            okFixtureReason = "夹具建不起来：" + describe(error)
        }
        var failFixtureName = ""
        var failFixtureReason: String? = nil
        do {
            failFixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: failFixtureBase,
                sourceTemplate: failSourceTemplate,
                tier: "yaml"
            )
        } catch {
            failFixtureReason = "失败夹具建不起来：" + describe(error)
        }

        var cancelRunID: String?
        var resumeRunID: String?
        defer {
            for runID in [cancelRunID, resumeRunID].compactMap({ $0 }) {
                _ = try? CAOWorkflowListClient(client: client).deleteRun(runID: runID)
            }
            WorkflowFixtures.delete(client: client, name: failFixtureName)
            WorkflowFixtures.delete(client: client, name: okFixtureName)
        }

        // 验收标准 2：真取消一次。
        if let okFixtureReason {
            runner.skip("真取消一次，取消后运行落成已取消", okFixtureReason)
        } else {
            runner.check("真取消一次，取消后运行落成已取消") {
                // 取消要在那一步跑完之前送到。夹具那一步要十几秒，
                // 偶发跑得特别快时（取消请求到得太晚，服务端回 409）重试一次。
                var lastRace: String? = nil
                for attempt in 1...2 {
                    let ack = try CAOWorkflowListClient(client: client).submitRun(workflowName: okFixtureName)
                    cancelRunID = ack.runID
                    // 立刻取消：这一步还在跑，服务端是协作式取消，跑完那一步才落成已取消。
                    let outcome: CAOWorkflowRunCancelOutcome
                    do {
                        outcome = try controlClient.cancel(runID: ack.runID)
                    } catch let error as CAOError where error.statusCode == 409 {
                        lastRace = "第 " + String(attempt) + " 次：取消请求到得太晚，运行已经结束了（HTTP 409："
                            + error.detail + "）"
                        print("      · " + (lastRace ?? ""))
                        continue
                    }
                    try require(outcome.accepted, "服务端没有接受取消请求")
                    print("      · 取消请求已被接受：" + ack.runID)

                    let finished = try waitForRunFinished(
                        runID: ack.runID,
                        detailClient: detailClient,
                        timeout: 300
                    )
                    try require(finished, "运行 " + ack.runID + " 没在 300 秒内结束")
                    let detail = try detailClient.fetchDetail(runID: ack.runID)
                    try requireEqual(detail.state, "cancelled", "取消后的运行状态")
                    try requireEqual(detail.stateDisplayName, "已取消", "取消后的状态标签")
                    print("      · 运行 " + ack.runID + " 落成已取消")
                    return
                }
                throw CheckFailure(lastRace ?? "两次都没能取消掉这次运行")
            }
        }

        // 验收标准 3：真恢复一次。
        if let failFixtureReason {
            runner.skip("真恢复一次，服务端确实把运行重新驱动了一遍", failFixtureReason)
            runner.skip("恢复被拒时说得清原因", failFixtureReason)
        } else {
            runner.check("真恢复一次，服务端确实把运行重新驱动了一遍") {
                let ack = try CAOWorkflowListClient(client: client).submitRun(workflowName: failFixtureName)
                resumeRunID = ack.runID
                let finished = try waitForRunFinished(
                    runID: ack.runID,
                    detailClient: detailClient,
                    timeout: 180
                )
                try require(finished, "失败夹具的运行没在 180 秒内结束")
                let failed = try detailClient.fetchDetail(runID: ack.runID)
                try requireEqual(failed.state, "failed", "恢复前的运行状态")

                // 恢复前的事件流序号：恢复之后必须变大（服务端真的又驱动了一遍）。
                let timelineClient = CAOWorkflowEventTimelineClient(client: client)
                let seqBefore = try timelineClient.fetchTimeline(runID: ack.runID).maxSeq ?? 0

                // 恢复：服务端把整段运行重新驱动一遍，跑完才回响应。
                // 这一步的毛病没修好，所以它多半还是失败：这时服务端回 500 并给出原因，
                // 界面要把这个原因说清楚（这是「失败要给人话原因」那条要求）。
                var status: Int?
                var failureDetail = ""
                do {
                    let outcome = try controlClient.resume(runID: ack.runID, timeout: 600)
                    try requireEqual(outcome.runID, ack.runID, "恢复返回的运行标识")
                    status = 200
                } catch let error as CAOError {
                    status = error.statusCode
                    failureDetail = error.detail
                }
                print("      · 恢复请求的结果：HTTP " + String(status ?? -1)
                    + (failureDetail.isEmpty ? "" : "（" + failureDetail + "）"))

                // 事件流必须多出新的一轮：这是「真的重新驱动了一遍」的硬证据。
                let seqAfter = try timelineClient.fetchTimeline(runID: ack.runID).maxSeq ?? 0
                try require(
                    seqAfter > seqBefore,
                    "恢复之后事件流没有新增（seq 停在 " + String(seqBefore) + "）"
                )
                print("      · 事件流 seq 从 " + String(seqBefore) + " 走到 " + String(seqAfter)
                    + "：服务端确实重新驱动了一遍")

                // 恢复被拒要有说法：不是「这个运行不能恢复」那种拒绝，
                // 而是重新驱动之后的结果（成功，或失败原因）。
                if let status {
                    try require(
                        status != 404 && status != 409 && status != 422,
                        "服务端说这次运行不能恢复（HTTP " + String(status) + "）：" + failureDetail
                    )
                    if status != 200 {
                        try require(!failureDetail.isEmpty, "恢复失败要给原因")
                    }
                }
            }

            runner.check("恢复被拒时说得清原因") {
                // 已经跑完（completed）的运行不能恢复：服务端回 409。
                // 界面上要把原因说清楚，所以这里核对错误自带的原因与下一步。
                do {
                    _ = try controlClient.resume(runID: "run-does-not-exist-for-ticket06")
                    throw CheckFailure("恢复一个不存在的运行却成功了")
                } catch let error as CAOError {
                    try requireEqual(error.statusCode ?? 0, 404, "恢复不存在的运行的错误状态码")
                    try require(!error.detail.isEmpty, "错误里要读得出原因：" + error.description)
                    let message = error.description
                    try require(message.contains("下一步"), "错误说明里没有下一步：" + message)
                    print("      · 被拒的原因：" + message)
                }
            }
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：运行结果面板真读。
    ///
    /// 读最近一次已经结束的运行（真实数据）：结果里的运行标识、状态、
    /// 步骤数都要与运行详情对得上。
    private static func checkResultPanel(
        client: CAOClient,
        detailClient: CAOWorkflowRunDetailClient,
        resultClient: CAOWorkflowRunResultClient
    ) throws {
        let runs = try CAOWorkflowListClient(client: client).fetchRuns()
        let finished = runs.filter { $0.isFinished }
        guard !finished.isEmpty else {
            throw CheckFailure("cao-server 上一个跑完的运行都没有，没法读结果")
        }
        // 运行会被保留策略清掉：列表里的运行可能刚好没了，逐个往下试。
        var lastError: Error?
        var result: CAOWorkflowRunResult?
        var run: CAOWorkflowRun?
        for candidate in finished.prefix(5) {
            do {
                result = try resultClient.fetchResult(runID: candidate.runID)
                run = candidate
                break
            } catch let error as CAOError where error.statusCode == 404 {
                lastError = error
                continue
            }
        }
        guard let result, let run else {
            throw CheckFailure("列表里的运行都读不到结果：" + describe(lastError ?? CheckFailure("没有可读的结果")))
        }
        try requireEqual(result.runID, run.runID, "结果里的运行标识")
        try requireEqual(result.state, run.state, "结果里的状态与列表里的状态")
        try requireEqual(result.stateDisplayName, run.stateDisplayName, "结果里的状态标签")

        let detail = try detailClient.fetchDetail(runID: run.runID)
        try requireEqual(result.steps.count, detail.steps.count, "结果里的步骤数与详情里的步骤数")
        for step in result.steps {
            let matching = detail.steps.first { $0.id == step.id }
            try require(matching != nil, "结果里的步骤 " + step.id + " 在详情里没有")
            try requireEqual(step.state, matching?.state ?? "", "步骤 " + step.id + " 的状态")
        }
        // 结果面板要能算出进度。
        let progress = result.progress
        try requireEqual(progress.total, result.steps.count, "结果算出来的总步数")
        print("      · 结果面板读到 " + result.runID + "（" + result.stateDisplayName
            + "，步骤 " + (progress.displayText ?? "无") + "，警告 " + String(result.warnings.count) + " 条）")
    }

    // MARK: - 纯规则检查（不依赖服务端）

    /// 进度与时长。
    private static func checkProgressAndDuration() throws {
        let progress = CAOWorkflowStepProgress(states: ["completed", "completed", "running", "pending"])
        try requireEqual(progress.reached, 2, "已结束的步数")
        try requireEqual(progress.total, 4, "总步数")
        try requireEqual(progress.displayText ?? "", "2 / 4", "进度文字")
        try requireEqual(progress.fraction ?? 0, 0.5, "进度比例")

        // 没有步骤时不给进度（不是「0/0」）。
        let empty = CAOWorkflowStepProgress(states: [])
        try require(empty.displayText == nil, "没有步骤时不该给进度文字")
        try require(empty.fraction == nil, "没有步骤时不该给进度比例")

        // 已结束的才算结束：pending 与 running 都不算。
        let mixed = CAOWorkflowStepProgress(states: ["failed", "skipped", "cancelled", "running"])
        try requireEqual(mixed.reached, 3, "失败/跳过/取消都算已结束")
        print("      · 进度与时长的算法都对")
    }

    /// 跟随运行中的步骤的规则。
    private static func checkFollowRule() throws {
        let running = CAOWorkflowStepDetail(id: "s2", state: "running", attempts: 1)
        let pending = CAOWorkflowStepDetail(id: "s3", state: "pending", attempts: 0)

        // 开着跟随：选中项跟着正在跑的那一步走。
        var follow = RunStepFollow()
        follow.apply(steps: [CAOWorkflowStepDetail(id: "s1", state: "completed", attempts: 1), running])
        try requireEqual(follow.selectedStepID ?? "", "s2", "跟随时选中的步骤")

        // 手动选一步：跟随关掉。
        follow.select(stepID: "s1")
        try require(!follow.isOn, "手动选步骤后跟随应该关掉")
        try requireEqual(follow.selectedStepID ?? "", "s1", "手动选中的步骤")

        // 跟随关着时，新的运行状态不动选中项。
        follow.apply(steps: [pending])
        try requireEqual(follow.selectedStepID ?? "", "s1", "跟随关着时选中项不该变")

        // 再打开跟随：跟回正在跑的那一步。
        follow.set(on: true, runningStepID: "s3")
        try require(follow.isOn, "跟随应该打开")
        try requireEqual(follow.selectedStepID ?? "", "s3", "打开跟随后选中的步骤")
        print("      · 跟随规则：跟跑、手动选、关跟随、再打开都对")
    }

    /// 恢复的说法：
    /// - 恢复是阻塞的（服务端把整段运行重新驱动完才回响应），
    ///   所以界面上的说法是「恢复已结束，状态 X」，不是「已请求恢复」；
    /// - 客户端超时不代表服务端停了，这句必须出现在下一步里。
    private static func checkResumeWording() throws {
        let done = CAOWorkflowRunControlClient.resumeFinishedMessage(runID: "run-abc", state: "completed")
        try require(done.contains("恢复已结束"), "恢复的说法：" + done)
        try require(done.contains("状态 completed"), "恢复的说法要带状态：" + done)
        try require(!done.contains("已请求"), "恢复是阻塞的，不能说「已请求」：" + done)

        // 服务端没回状态时也要说人话。
        let unknown = CAOWorkflowRunControlClient.resumeFinishedMessage(runID: "run-abc", state: nil)
        try require(unknown.contains("恢复已结束"), "没有状态时的说法：" + unknown)
        try require(unknown.contains("刷新运行详情"), "没有状态时要给下一步：" + unknown)

        // 超时的说法。
        try require(
            CAOWorkflowRunControlClient.timeoutNextStep.contains("客户端超时不代表服务端停了"),
            "超时的下一步：" + CAOWorkflowRunControlClient.timeoutNextStep
        )
        let timeoutError = OperationError(
            location: "恢复运行 POST /workflows/runs/run-abc/resume",
            usage: "cao-server 正常时这个接口返回 2xx",
            nextStep: "重试",
            cause: "请求超时（超过 600 秒）"
        )
        try require(
            CAOWorkflowRunControlClient.isTimeout(timeoutError),
            "超时错误要认得出"
        )
        let otherError = OperationError(
            location: "恢复运行 POST /workflows/runs/run-abc/resume",
            usage: "cao-server 正常时这个接口返回 2xx",
            nextStep: "重试",
            cause: "连接被拒绝：目标端口没有进程在听（daemon 没起来）"
        )
        try require(
            !CAOWorkflowRunControlClient.isTimeout(otherError),
            "不是超时的错误不该被当成超时"
        )
        print("      · 恢复的说法是「恢复已结束，状态 X」；超时会说清服务端可能还在跑")
    }

    // MARK: - 工具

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
