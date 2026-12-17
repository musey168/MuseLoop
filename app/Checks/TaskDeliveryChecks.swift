import Foundation
import MuseLoopKit

/// 票 #19 的检查：给 conductor 发任务。
///
/// 一律跑真链路：真 cao-server、真 conductor terminal、真 agent。
/// 不做 mock；真依赖不在场时显式 skip。
///
/// 三条验收标准对应的检查：
/// - 任务真实送达 conductor（conductor 的画面里出现这段任务）；
/// - conductor 派活后新 worker 出现在这个 session 的 terminal 列表里并带状态；
/// - 发送失败时明确提示（不静默丢任务）。
///
/// 顺带记一条实测约束（票 #13 留下来的，别再踩）：
/// 文字与回车必须分两帧送、间隔约 2 秒；合成一帧 agent 不提交。
struct TaskDeliveryChecks {
    /// 真链路的观测结果。
    struct LiveScenario {
        /// conductor 的 terminal id。
        var conductorID = ""
        /// session 名。
        var sessionName = ""
        /// 送出去的任务文字。
        var task = ""
        /// 投递结果。
        var delivery: CAOTaskDeliveryResult?
        /// 投递之后新出现的 terminal（worker）。
        var spawned: [CAOTerminalSummary] = []
        /// 投递之后重新读到的 terminal 列表。
        var terminalsAfter: [CAOTerminalSummary] = []
        /// conductor 的画面尾部（排查用）。
        var conductorScreenTail = ""
    }

    static func run(_ runner: CheckRunner) {
        checkEchoToken(runner)
        checkEnterDelay(runner)

        let client = CAOClient.fromEnvironment()
        var setupFailure: String? = nil
        do {
            _ = try client.health()
        } catch {
            setupFailure = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + describe(error)
        }

        var scenario: LiveScenario?
        if setupFailure == nil {
            let result = runLiveScenario(client: client)
            if let failure = result.setupFailure {
                setupFailure = failure
            } else {
                scenario = result.scenario
            }
        }

        guard let scenario else {
            let reason = setupFailure ?? "真链路没有跑起来"
            runner.skip("任务投递：文字真实到达 conductor 的终端", reason)
            runner.skip("任务投递：conductor 派活后新 worker 出现在列表并带状态", reason)
            runner.skip("任务投递：发送失败时明确提示", reason)
            return
        }

        runner.check("任务投递：文字真实到达 conductor 的终端") {
            try checkDelivered(scenario)
        }
        runner.check("任务投递：conductor 派活后新 worker 出现在列表并带状态") {
            try checkWorkerAppeared(scenario)
        }
        runner.check("任务投递：发送失败时明确提示") {
            try checkFailureIsExplicit(client: client)
        }
    }

    // MARK: - 不依赖服务端的检查

    /// 对画面的标记要短：第一行开头几个字（TUI 会折行，整句匹配会失效）。
    private static func checkEchoToken(_ runner: CheckRunner) {
        runner.check("任务投递：画面标记取第一行前缀") {
            try requireEqual(
                CAOTaskDelivery.echoToken(for: "先做这一步\n再做那一步"),
                "先做这一步",
                "多行任务的第一行前缀"
            )
            try requireEqual(
                CAOTaskDelivery.echoToken(for: "   "),
                "   ",
                "空任务原样返回"
            )
        }
    }

    /// 文字与回车的间隔必须是 2 秒（票 #13 实测约束）。
    private static func checkEnterDelay(_ runner: CheckRunner) {
        runner.check("任务投递：文字与回车分两帧、间隔 2 秒") {
            try requireEqual(
                CAOTaskDelivery.enterDelaySeconds,
                2.0,
                "文字帧与回车帧的间隔（秒）"
            )
        }
    }

    // MARK: - 真链路

    /// 真跑一遍：建真 session（conductor 是 supervisor 类 profile）、
    /// 真把任务送进它的终端、真等 conductor 派活、真看新 worker 出现。
    private static func runLiveScenario(client: CAOClient) -> (scenario: LiveScenario?, setupFailure: String?) {
        // 1. 找一个能当 conductor 的 profile：名字里带 supervisor 或 conductor 的优先。
        let catalog = CAOAgentCatalogClient(client: client)
        let profiles: [CAOAgentProfile]
        let providers: [CAOProvider]
        do {
            profiles = try catalog.fetchProfiles()
            providers = try catalog.fetchProviders()
        } catch {
            return (nil, "读不到真实 profile/provider 清单：" + describe(error))
        }
        guard let conductorProfile = profiles.first(where: { Self.looksLikeConductor($0.name) && $0.loadable })
            ?? profiles.first(where: { $0.loadable })
            ?? profiles.first else {
            return (nil, "服务端一个 profile 都没有")
        }
        guard let provider = providers.first(where: { $0.name == "codex" && $0.installed })
            ?? providers.first(where: { $0.installed }) else {
            return (nil, "本机没有装好的 provider")
        }

        // 2. 建真 session。
        let creator = CAOSessionCreator(client: client)
        let created: CAOCreatedSession
        do {
            created = try creator.create(
                CAOSessionCreateRequest(agentProfile: conductorProfile.name, provider: provider.name)
            )
        } catch {
            return (nil, "建不出真 session：" + describe(error))
        }
        defer { deleteSession(client: client, sessionName: created.sessionName) }

        var scenario = LiveScenario()
        scenario.conductorID = created.terminalID
        scenario.sessionName = created.sessionName

        // 3. 真把任务送进 conductor 的终端。
        let marker = "MUSELOOP_T19_" + String(created.terminalID.prefix(4))
        let taskText = marker + " 请立刻用你的 assign 工具派一个 worker（用 developer profile）去读一下 /tmp 目录下的文件名，把结果回报给我，回报里带上这串标记。不要先问我问题，直接派活。"
        scenario.task = taskText
        let delivery = runAsync {
            await CAOTaskDelivery(client: client).deliver(
                task: taskText,
                toTerminalID: created.terminalID
            )
        }
        scenario.delivery = delivery

        // 4. 等 conductor 派活：新出现的 terminal 就是 worker。
        //    看的是全量列表（界面上也是全量列表），不只看这个 session。
        let before = (try? CAOSessionListClient(client: client).fetchSnapshot())?.terminals ?? []
        let knownIDs = Set(before.map { $0.id })
        let deadline = Date().addingTimeInterval(180)
        var after = before
        var spawned: [CAOTerminalSummary] = []
        while Date() < deadline {
            awaitThreadSleep(3.0)
            let current = (try? CAOSessionListClient(client: client).fetchSnapshot())?.terminals ?? after
            after = current
            spawned = current.filter { !knownIDs.contains($0.id) }
            // 新 worker 刚起来时 CAO 可能还报不出状态（unknown），等它报出来。
            if spawned.contains(where: { $0.status != .unknown }) {
                break
            }
        }
        scenario.terminalsAfter = after
        scenario.spawned = spawned
        scenario.conductorScreenTail = screenTail(client: client, terminalID: created.terminalID)
        return (scenario, nil)
    }

    /// 验收标准 1：任务真实送达 conductor。
    private static func checkDelivered(_ scenario: LiveScenario) throws {
        guard let delivery = scenario.delivery else {
            throw CheckFailure("没有投递结果")
        }
        try require(
            delivery.failureReason == nil,
            "投递失败：" + (delivery.failureReason ?? "")
        )
        try require(
            delivery.echoed,
            "conductor 的画面里没有出现任务文字（" + String(delivery.framesSent) + " 帧发出去了）"
        )
        print("      · conductor " + String(scenario.conductorID.prefix(8))
            + " 的画面里出现了任务文字；" + delivery.submittedEvidence)
    }

    /// 验收标准 2：conductor 派活后新 worker 出现在列表并带状态。
    private static func checkWorkerAppeared(_ scenario: LiveScenario) throws {
        try require(
            !scenario.spawned.isEmpty,
            "等了三分钟，列表里没有多出 terminal（conductor 没派活）。conductor 的画面尾部："
                + scenario.conductorScreenTail
        )
        let lines = scenario.spawned.map { terminal -> String in
            terminal.agentProfile + " " + String(terminal.id.prefix(8)) + " " + terminal.status.displayName
        }
        print("      · 新 worker 出现在列表：" + lines.joined(separator: "、"))
        try require(
            scenario.spawned.contains { $0.status != .unknown },
            "新 worker 的状态一直报不出来（unknown），界面上显示不出它在干什么"
        )
    }

    /// 验收标准 3：发送失败时明确提示，不静默丢任务。
    private static func checkFailureIsExplicit(client: CAOClient) throws {
        let bogusID = "deadbeef"
        let result = runAsync {
            await CAOTaskDelivery(client: client).deliver(
                task: "这条任务注定送不到：" + String(UUID().uuidString),
                toTerminalID: bogusID
            )
        }
        try require(
            result.failureReason != nil,
            "给不存在的 terminal 发任务居然没有失败提示（静默丢任务）"
        )
        try require(
            !result.echoed,
            "给不存在的 terminal 发任务居然说送到了"
        )
        print("      · 发送失败有明确提示：" + (result.failureReason ?? ""))
    }

    // MARK: - 辅助

    /// 读 terminal 的画面尾部（排查用）。
    private static func screenTail(client: CAOClient, terminalID: String) -> String {
        guard var components = URLComponents(
            url: client.url(for: "/terminals/" + terminalID + "/output"),
            resolvingAgainstBaseURL: false
        ) else { return "" }
        components.queryItems = [URLQueryItem(name: "mode", value: "full")]
        guard let url = components.url,
              let result = try? client.request(method: "GET", url: url),
              let object = result.jsonObject,
              let output = object["output"] as? String else { return "" }
        return String(output.suffix(800))
    }

    /// profile 名看着像 conductor 吗。
    static func looksLikeConductor(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered.contains("supervisor") || lowered.contains("conductor") || lowered.contains("orchestrator")
    }

    /// 用完的 session 删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }

    /// 睡一会儿（检查跑在同步上下文里）。
    private static func awaitThreadSleep(_ seconds: Double) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// 在同步上下文里等一个异步调用跑完（检查 runner 是同步的）。
    private static func runAsync<T>(_ body: @escaping @Sendable () async -> T) -> T {
        let box = ValueBox<T>()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            let value = await body()
            box.store(value)
            semaphore.signal()
        }
        semaphore.wait()
        guard let value = box.value else {
            fatalError("runAsync 没拿到结果")
        }
        return value
    }

    /// 跨线程传一个值。
    final class ValueBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: T?

        func store(_ value: T) {
            lock.lock()
            storage = value
            lock.unlock()
        }

        var value: T? {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
