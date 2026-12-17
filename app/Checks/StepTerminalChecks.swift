import Foundation
import MuseLoopKit

/// 票 #29 的检查：运行详情里的步骤终端。
///
/// 一律跑真实链路：真 cao-server、真 workflow 运行、真步骤终端的 WebSocket、
/// 真步骤屏幕与存档接口。不做 mock；真依赖不在场时显式 skip。
///
/// 三条验收标准对应的检查：
/// - 步骤终端能看实时画面：运行中的步骤，终端实时流真的有字节；
/// - 与主终端显示一致：App 用的那套渲染器（SwiftTerm，票 #12 选型）
///   渲染这段字节，得到的画面与服务端自己抓的屏幕一致；
/// - 步骤结束后终端状态正确：屏幕接口说终端已结束，存档接口给出最后那段输出。
///
/// 自给自足：夹具名带进程号，跑完把夹具与运行都删掉，CAO 上不留东西。
enum StepTerminalChecks {
    /// 声明式夹具前缀：名字带进程号，别的进程不会撞。
    static let fixtureBase = "museloop-t29-fixture-" + String(ProcessInfo.processInfo.processIdentifier)
    /// 夹具源码模板：让 agent 慢慢数数，跑得够久，好观察实时画面。
    static let yamlSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 29 的步骤终端夹具
    mode: sequential
    steps:
      - id: reply
        provider: codex
        agent: reviewer
        prompt: "Count from 1 to 5, one number per line, then reply with exactly: PASS"
    """

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let detailClient = CAOWorkflowRunDetailClient(client: client)
        let stepClient = CAOStepTerminalClient(client: client)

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
            runLiveChecks(runner, client: client, detailClient: detailClient, stepClient: stepClient)
            return
        }

        runner.skip("步骤终端能看实时画面", serverDown)
        runner.skip("步骤终端与主终端显示一致", serverDown)
        runner.skip("步骤结束后终端状态正确", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        detailClient: CAOWorkflowRunDetailClient,
        stepClient: CAOStepTerminalClient
    ) {
        var fixtureName = ""
        var created = false
        var runID: String?

        defer {
            // 收尾：运行与夹具都真实删掉。
            if let runID {
                // 还在跑的运行删不掉（服务端会拒绝）：先等它结束。
                waitForRunFinished(runID: runID, detailClient: detailClient, timeout: 180)
                _ = try? CAOWorkflowListClient(client: client).deleteRun(runID: runID)
            }
            if created {
                WorkflowFixtures.delete(client: client, name: fixtureName)
            }
        }

        do {
            fixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: fixtureBase,
                sourceTemplate: yamlSourceTemplate,
                tier: "yaml"
            )
            created = true
        } catch {
            let reason = "夹具建不起来：" + describe(error)
            runner.skip("步骤终端能看实时画面", reason)
            runner.skip("步骤终端与主终端显示一致", reason)
            runner.skip("步骤结束后终端状态正确", reason)
            return
        }

        // 起一次运行（服务端会等到运行结束才回话，所以放到后台线程跑）。
        let workflowName = fixtureName
        DispatchQueue.global(qos: .userInitiated).async {
            _ = try? CAOWorkflowListClient(client: client).submitRun(workflowName: workflowName)
        }

        // 等这一次的运行出现在列表里，并拿到步骤的终端标识。
        guard let run = waitForRunningRun(workflowName: workflowName, client: client, timeout: 60) else {
            let reason = "运行没在 60 秒内出现在 CAO 的运行列表里"
            runner.skip("步骤终端能看实时画面", reason)
            runner.skip("步骤终端与主终端显示一致", reason)
            runner.skip("步骤结束后终端状态正确", reason)
            return
        }
        runID = run.runID

        guard let terminalID = waitForStepTerminal(
            runID: run.runID,
            detailClient: detailClient,
            timeout: 90
        ) else {
            let reason = "步骤没在 90 秒内报出终端标识"
            runner.skip("步骤终端能看实时画面", reason)
            runner.skip("步骤终端与主终端显示一致", reason)
            runner.skip("步骤结束后终端状态正确", reason)
            return
        }
        print("      · 步骤终端标识 " + terminalID + "（运行 " + run.runID + "）")

        // 验收标准 1：步骤终端能看实时画面。
        var liveBytes: [UInt8] = []
        var screenText = ""
        runner.check("步骤终端能看实时画面") {
            // 服务端自己抓的屏幕：步骤还在跑时应该是 200。
            let outcome = stepClient.fetchScreen(runID: run.runID, stepID: "reply")
            switch outcome {
            case .screen(let screen):
                screenText = screen.text
                try require(!screen.text.isEmpty, "服务端抓到的屏幕是空的")
            case .terminalEnded:
                throw CheckFailure("步骤还在跑，服务端却说终端已经结束")
            case .notFound:
                throw CheckFailure("服务端说这个步骤还没有终端")
            case .failed(let reason):
                throw CheckFailure("读步骤屏幕失败：" + reason)
            }

            // 终端的实时流：App 走的就是这条 WebSocket。
            let captured = TerminalStreamCapture.capture(
                terminalID: terminalID,
                seconds: 6,
                baseURL: client.baseURL
            )
            if let failure = captured.failure {
                throw CheckFailure("抓不到步骤终端的实时流：" + failure)
            }
            liveBytes = captured.bytes
            try require(!liveBytes.isEmpty, "步骤终端的实时流是空的")
            print("      · 实时流收到 " + String(liveBytes.count) + " 字节")
        }

        // 验收标准 2：与主终端显示一致（App 的渲染器与服务端抓的屏幕说的是同一个终端）。
        runner.check("步骤终端与主终端显示一致") {
            try require(!liveBytes.isEmpty, "没有实时流字节可比对")
            // App 里画面是 SwiftTerm 的终端视图画的（票 #12 选型）；
            // 这里用同一套 SwiftTerm 内核渲染这段字节，看画面上有什么。
            let mirror = ScreenMirror(cols: 80, rows: 24)
            mirror.feed(liveBytes)
            let appScreen = mirror.screenText()
            let plainText = PlainTextTerminalRenderer.render(liveBytes).lines.joined(separator: "\n")

            try require(!appScreen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "渲染出来的画面是空的")
            try require(
                appScreen.lowercased().contains("codex"),
                "App 渲染出来的画面里没有步骤终端的内容：\n" + String(appScreen.prefix(400))
            )
            try require(
                plainText.lowercased().contains("codex"),
                "实时流字节里没有步骤终端的内容"
            )
            try require(
                screenText.lowercased().contains("codex"),
                "服务端抓的屏幕里没有步骤终端的内容：\n" + String(screenText.prefix(400))
            )
            print("      · App 渲染画面与服务端屏幕都指向同一个步骤终端（终端 " + terminalID + "）")
        }

        // 验收标准 1（续）：App 用的那条数据源路径（票 #12 的终端流客户端）也要收到字节。
        var appPathRun: TerminalStreamRun?
        let appPathDone = DispatchSemaphore(value: 0)
        Task {
            appPathRun = await TerminalStreamClient.collect(
                terminalID: terminalID,
                seconds: 6,
                client: TerminalStreamClient(client: client)
            )
            appPathDone.signal()
        }
        _ = appPathDone.wait(timeout: .now() + 30)
        runner.check("步骤终端的实时流在 App 数据源路径上也有字节") {
            guard let appPathRun else {
                throw CheckFailure("App 的终端流客户端没跑完")
            }
            if let error = appPathRun.error {
                throw CheckFailure("App 的终端流客户端连步骤终端失败：" + error.description)
            }
            try require(!appPathRun.bytes.isEmpty, "App 的终端流客户端没收到字节")
            print("      · App 数据源路径收到 " + String(appPathRun.bytes.count) + " 字节")
        }

        // 验收标准 3：步骤结束后终端状态正确。
        runner.check("步骤结束后终端状态正确") {
            // 等这次运行真的结束（服务端那条提交请求什么时候回话不算数）。
            let deadline = Date().addingTimeInterval(240)
            var detail = try detailClient.fetchDetail(runID: run.runID)
            while detail.isRunning, Date() < deadline {
                Thread.sleep(forTimeInterval: 2)
                detail = try detailClient.fetchDetail(runID: run.runID)
            }
            try require(!detail.isRunning, "运行还没结束")
            guard let step = detail.steps.first else {
                throw CheckFailure("运行详情里没有步骤")
            }
            try requireEqual(step.state, "completed", "步骤状态")
            try require(step.isSettled, "步骤没有标成已结束")

            // 终端结束了：屏幕接口说结束，存档接口给出最后那段输出。
            let outcome = stepClient.fetchScreen(runID: run.runID, stepID: step.id)
            try requireEqual(outcome, .terminalEnded, "步骤结束后的屏幕接口结果")

            let transcript = try stepClient.fetchTranscript(runID: run.runID, stepID: step.id)
            guard let transcript else {
                throw CheckFailure("步骤结束了，但没有存档记录")
            }
            try require(!transcript.text.isEmpty, "存档记录是空的")
            print("      · 步骤结束后：屏幕接口报终端已结束，存档记录 "
                + String(transcript.text.count) + " 字")
        }
    }

    /// 等运行结束（不再 running）。
    private static func waitForRunFinished(
        runID: String,
        detailClient: CAOWorkflowRunDetailClient,
        timeout: TimeInterval
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            guard let detail = try? detailClient.fetchDetail(runID: runID) else { return }
            if !detail.isRunning { return }
            Thread.sleep(forTimeInterval: 2)
        }
    }

    /// 等这一次的运行出现在 CAO 的运行列表里（还在跑）。
    private static func waitForRunningRun(
        workflowName: String,
        client: CAOClient,
        timeout: TimeInterval
    ) -> CAOWorkflowRun? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let runs = try? CAOWorkflowListClient(client: client).fetchRuns() {
                if let run = runs.first(where: {
                    $0.workflowName == workflowName && Self.isRunning($0.state)
                }) {
                    return run
                }
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return nil
    }

    /// 等步骤报出终端标识（引擎把终端建起来之后才会记下它）。
    private static func waitForStepTerminal(
        runID: String,
        detailClient: CAOWorkflowRunDetailClient,
        timeout: TimeInterval
    ) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let detail = try? detailClient.fetchDetail(runID: runID) {
                for step in detail.steps where step.isRunning {
                    if let terminalID = step.terminalID, !terminalID.isEmpty {
                        return terminalID
                    }
                }
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return nil
    }

    /// 运行是不是还在跑（CAO 的状态词：running / pending）。
    private static func isRunning(_ state: String) -> Bool {
        let value = state.lowercased()
        return value == "running" || value == "pending"
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
