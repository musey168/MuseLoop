import Foundation
import MuseLoopKit

/// 票 #14 的检查：断线重连与静默失败防护。
///
/// 一律跑真链路：真 cao-server、真终端 WebSocket、真 agent（真的 codex 终端）、
/// 真 herdr-core。不做 mock；真依赖不在场时显式 skip。
///
/// 对应验收标准：
/// - 断开连接后自动重连并恢复画面；
/// - 重连期间输入不丢、不重复送达；
/// - 静默失败要抓得到：永久性失败明说（不无限重试）、输入被服务端静默丢弃要能发现。
struct TerminalReconnectChecks {
    /// 真链路的观测结果。
    struct LiveScenario {
        /// 建过几次连接（大于 1 说明真的重连过）。
        var connectionCount = 0
        /// 收到过字节（PTY 原始字节）。
        var bytes: [UInt8] = []
        /// 断线前收到的字节数。
        var bytesBeforeDrop = 0
        /// 断线前已经送出去的帧数。
        var deliveredBeforeDrop = 0
        /// 断线期间排队的帧数（断线时打的字）。
        var queuedDuringDrop = 0
        /// 重连后送出去的帧数。
        var deliveredAfterDrop = 0
        /// 重连后还排队的帧数（应该是 0）。
        var queuedAfterDrop = 0
        /// 重连后收到的字节数（比断线前多，说明画面恢复了）。
        var bytesAfterDrop = 0
        /// 断线期间打的字在画面里出现了几次。
        var duringEchoCount = 0
        /// 重连以后打的字在画面里出现了几次（证明这条连接又活了）。
        var afterEchoCount = 0
        /// 状态轨迹（用来确认中间真的走过「重连中」）。
        var states: [String] = []
    }

    static func run(_ runner: CheckRunner) {
        checkBackoffPolicy(runner)
        checkLivenessRules(runner)
        checkPermanentCloseCodes(runner)
        checkIdentityWarningRule(runner)

        // 真服务端不在场就把依赖它的用例显式跳过，不记成失败。
        let client = CAOClient.fromEnvironment()
        var setupFailure: String? = nil
        do {
            _ = try client.health()
        } catch {
            setupFailure = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + describe(error)
        }

        if let setupFailure {
            runner.skip("断线重连：断开后自动重连并恢复画面", setupFailure)
            runner.skip("重连期间：输入不丢、不重复送达", setupFailure)
            runner.skip("静默失败：永久性失败要明说，不无限重试", setupFailure)
            runner.skip("静默失败：输入被服务端静默丢弃要能发现", setupFailure)
            return
        }

        checkPermanentFailure(runner, client: client)
        checkReconnectScenario(runner, client: client)
        checkLiveHealthProbe(runner, client: client)
    }

    // MARK: - 不依赖服务端的检查

    /// 重连退避：指数增长、封顶、抖动在预期范围内。
    private static func checkBackoffPolicy(_ runner: CheckRunner) {
        runner.check("重连节奏：间隔指数增长并封顶") {
            let policy = TerminalReconnectPolicy(
                baseDelay: 0.5,
                maxDelay: 5.0,
                multiplier: 2.0,
                jitterRatio: 0.25
            )
            // jitter = 0.5 时抖动系数正好是 1，结果是确定的。
            try requireEqual(policy.delay(forAttempt: 1, jitter: 0.5), 0.5, "第 1 次重连的间隔")
            try requireEqual(policy.delay(forAttempt: 2, jitter: 0.5), 1.0, "第 2 次重连的间隔")
            try requireEqual(policy.delay(forAttempt: 3, jitter: 0.5), 2.0, "第 3 次重连的间隔")
            try requireEqual(policy.delay(forAttempt: 4, jitter: 0.5), 4.0, "第 4 次重连的间隔")
            try requireEqual(policy.delay(forAttempt: 5, jitter: 0.5), 5.0, "第 5 次重连的间隔（封顶）")
            try requireEqual(policy.delay(forAttempt: 9, jitter: 0.5), 5.0, "第 9 次重连的间隔（还是封顶）")

            // 抖动范围：jitter=0 是 -25%，jitter=1 是 +25%。
            try requireEqual(policy.delay(forAttempt: 2, jitter: 0), 0.75, "jitter=0 时的间隔")
            try requireEqual(policy.delay(forAttempt: 2, jitter: 1), 1.25, "jitter=1 时的间隔")

            // 次数上限：到数以后不再重试（不然界面一直转圈）。
            let limited = TerminalReconnectPolicy(maxAttempts: 3)
            try require(limited.allowsRetry(attempt: 3), "第 3 次重连应该还允许")
            try require(!limited.allowsRetry(attempt: 4), "第 4 次重连不该再允许")
            print("      · 退避 0.5s→1s→2s→4s→5s 封顶，抖动 ±25%，最多 3 次时第 4 次就停")
        }
    }

    /// 心跳看门狗与画面停滞判定。
    private static func checkLivenessRules(_ runner: CheckRunner) {
        runner.check("静默失败：心跳没回应要判死，画面没更新要提示") {
            var watchdog = TerminalLivenessWatchdog(now: 0)
            try require(!watchdog.isDead(now: 5, timeout: 10), "刚确认过活着就不该判死")
            watchdog.recordAlive(at: 5)
            try require(!watchdog.isDead(now: 14, timeout: 10), "9 秒没回应还没到阈值")
            try require(watchdog.isDead(now: 16, timeout: 10), "11 秒没回应应该判死（连接挂着但没反应）")

            var stall = TerminalStallDetector(now: 0)
            try require(!stall.isStalled(now: 30, threshold: 120), "30 秒没更新还不算停滞")
            stall.recordBytes(at: 30)
            try require(!stall.isStalled(now: 100, threshold: 120), "刚有字节不算停滞")
            try require(stall.isStalled(now: 200, threshold: 120), "170 秒没新画面应该算停滞")
            print("      · 心跳超时判死与画面停滞判定都对")
        }
    }

    /// 永久性关闭码：再连也没用的那些不能无限重试。
    private static func checkPermanentCloseCodes(_ runner: CheckRunner) {
        runner.check("静默失败：永久性失败不再无限重试") {
            for code in [4003, 4004, 4401, 4403, 4409] {
                try require(
                    TerminalStreamCoordinator.isPermanentCloseCode(code),
                    "关闭码 " + String(code) + " 应该算永久性失败"
                )
            }
            for code in [1000, 1006, 1011] {
                try require(
                    !TerminalStreamCoordinator.isPermanentCloseCode(code),
                    "关闭码 " + String(code) + " 应该还能重试"
                )
            }
            print("      · 4003/4004/4401/4403/4409 判为永久性失败，其它可以重试")
        }
    }

    /// 身份没验证通过 → 输入会被服务端静默丢弃，要能提示出来。
    private static func checkIdentityWarningRule(_ runner: CheckRunner) {
        runner.check("静默失败：输入被服务端静默丢弃要能发现") {
            let warning = TerminalHealthProbe.warning(forIdentityVerified: false)
            try require(warning != nil, "identity_verified = false 时必须有提示")
            try require(
                (warning ?? "").contains("静默丢弃"),
                "提示里要点明是「静默丢弃」：" + (warning ?? "")
            )
            try require(
                TerminalHealthProbe.warning(forIdentityVerified: true) == nil,
                "identity_verified = true 时不该有提示"
            )
            try require(
                TerminalHealthProbe.warning(forIdentityVerified: nil) == nil,
                "服务端没给这个字段时不该乱提示"
            )
            print("      · identity_verified=false 会提示「输入被静默丢弃」，true/nil 不提示")
        }
    }

    // MARK: - 真链路

    /// 真链路一：terminal 不存在时，连接要明说失败，不能一直重试。
    private static func checkPermanentFailure(_ runner: CheckRunner, client: CAOClient) {
        let lock = NSLock()
        var connectionCount = 0
        let coordinator = TerminalStreamCoordinator(
            terminalID: "deadbeef",
            client: client,
            policy: TerminalReconnectPolicy(baseDelay: 0.5, maxDelay: 1.0, jitterRatio: 0),
            sessionFactory: { request in
                lock.lock()
                connectionCount += 1
                lock.unlock()
                return TerminalStreamSession(request: request)
            }
        )
        defer { coordinator.stop() }

        let stateBox = StateBox()
        coordinator.onState = { state in stateBox.append(describeState(state)) }

        coordinator.start()

        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if case .failed = coordinator.state { break }
            Thread.sleep(forTimeInterval: 0.1)
        }

        runner.check("静默失败：永久性失败要明说，不无限重试") {
            guard case .failed(let reason, let retryable) = coordinator.state else {
                throw CheckFailure("连一个不存在的 terminal 之后状态不是 failed，而是 " + stateBox.value)
            }
            try require(
                reason.contains("terminal") || reason.contains("不存在"),
                "失败原因要说得清是 terminal 的问题：" + reason
            )
            try require(!retryable, "terminal 不存在属于永久性失败，不该再自动重试")
            lock.lock()
            let attempts = connectionCount
            lock.unlock()
            try requireEqual(attempts, 1, "建连接的次数（不该一直重试）")
            print("      · 状态：" + stateBox.value + "；建连接次数：" + String(attempts))
        }
    }

    /// 真链路二：断线后自动重连并恢复画面；断线期间输入不丢、不重复送达。
    private static func checkReconnectScenario(_ runner: CheckRunner, client: CAOClient) {
        let scenario = runReconnectScenario(client: client)

        runner.check("断线重连：断开后自动重连并恢复画面") {
            try require(
                scenario.connectionCount >= 2,
                "断线以后没有重连（只建了 " + String(scenario.connectionCount) + " 次连接）"
            )
            try require(
                scenario.states.contains { $0.contains("重连") },
                "状态轨迹里没有「重连中」这一步：" + scenario.states.joined(separator: " → ")
            )
            try require(
                scenario.bytesAfterDrop > scenario.bytesBeforeDrop,
                "重连以后没有新画面（断线前 " + String(scenario.bytesBeforeDrop)
                    + " 字节，重连后 " + String(scenario.bytesAfterDrop) + " 字节）"
            )
            try require(
                scenario.afterEchoCount >= 1,
                "重连以后打的字没有回到真 agent 的画面里（说明这条连接没有恢复）"
            )
            print("      · 建连接 " + String(scenario.connectionCount) + " 次；状态轨迹："
                + scenario.states.joined(separator: " → ")
                + "；画面字节 " + String(scenario.bytesBeforeDrop) + " → " + String(scenario.bytesAfterDrop)
                + "；重连后输入回显 " + String(scenario.afterEchoCount) + " 次")
        }

        runner.check("重连期间：输入不丢、不重复送达") {
            try requireEqual(
                scenario.queuedDuringDrop,
                1,
                "断线期间打的字应该正好排了 1 帧（不丢）"
            )
            try requireEqual(
                scenario.deliveredAfterDrop - scenario.deliveredBeforeDrop,
                1,
                "重连以后这一帧应该恰好送出 1 次（不重复送达）"
            )
            try requireEqual(
                scenario.queuedAfterDrop,
                0,
                "重连以后不应该还有帧排队"
            )
            try require(
                scenario.duringEchoCount >= 1,
                "断线期间打的字没有出现在真 agent 的画面里（说明没送到）"
            )
            print("      · 断线期间排队 " + String(scenario.queuedDuringDrop) + " 帧，重连后送出 "
                + String(scenario.deliveredAfterDrop - scenario.deliveredBeforeDrop) + " 帧，"
                + "画面里出现 " + String(scenario.duringEchoCount) + " 次")
        }
    }

    /// 跑真链路：建真 session、真连终端、把连接掐断、看重连。
    private static func runReconnectScenario(client: CAOClient) -> LiveScenario {
        var scenario = LiveScenario()

        // 1. 建真 session（provider 用 codex：本机的 codex CLI 是装好的）。
        let catalog = CAOAgentCatalogClient(client: client)
        guard let profiles = try? catalog.fetchProfiles(),
              let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            return scenario
        }
        let creator = CAOSessionCreator(client: client)
        guard let created = try? creator.create(
            CAOSessionCreateRequest(agentProfile: profile.name, provider: "codex")
        ) else {
            return scenario
        }
        defer { deleteSession(client: client, sessionName: created.sessionName) }

        // 2. 连接管家：退避固定 2 秒（这样断线窗口够长，能在窗口里打字）。
        let lock = NSLock()
        let sink = ByteSink()
        let stateBox = StateBox()
        let coordinator = TerminalStreamCoordinator(
            terminalID: created.terminalID,
            client: client,
            policy: TerminalReconnectPolicy(
                baseDelay: 2.0,
                maxDelay: 4.0,
                multiplier: 2.0,
                jitterRatio: 0,
                pingInterval: 60,
                pongTimeout: 10
            ),
            sessionFactory: { request in
                lock.lock()
                scenario.connectionCount += 1
                lock.unlock()
                return TerminalStreamSession(request: request)
            }
        )
        coordinator.onBytes = { bytes in sink.append(bytes) }
        coordinator.onState = { state in stateBox.append(describeState(state)) }
        defer { coordinator.stop() }

        coordinator.start()

        // 3. 等第一次连上并收到画面。
        guard waitUntil(timeout: 40, condition: { sink.bytes.count > 0 }) else {
            return scenario
        }

        // 4. 断线前打一行字，确认这条连接真的能送输入。
        coordinator.sendInput(text: "MUSELOOP_RC_BEFORE")
        _ = waitUntil(timeout: 20, condition: {
            containsUTF8(sink.bytes, "MUSELOOP_RC_BEFORE")
        })
        scenario.bytesBeforeDrop = sink.bytes.count
        scenario.deliveredBeforeDrop = coordinator.deliveredFrameCount

        // 5. 把连接掐断，模拟网络掉线。
        coordinator.abortCurrentConnection()

        // 6. 等状态走到「重连中」。
        _ = waitUntil(timeout: 20, condition: {
            stateBox.value.contains("重连")
        })

        // 7. 断线窗口里打字：这一帧要排队，不能丢。
        coordinator.sendInput(text: "MUSELOOP_RC_DURING")
        Thread.sleep(forTimeInterval: 0.3)
        scenario.queuedDuringDrop = coordinator.queuedFrameCount

        // 8. 等重连成功、画面恢复。
        _ = waitUntil(timeout: 60, condition: {
            if case .connected = coordinator.state { return sink.bytes.count > scenario.bytesBeforeDrop }
            return false
        })
        scenario.bytesAfterDrop = sink.bytes.count
        scenario.deliveredAfterDrop = coordinator.deliveredFrameCount
        scenario.queuedAfterDrop = coordinator.queuedFrameCount
        scenario.states = stateBox.all

        // 8b. 重连以后再打一行字：证明这条连接真的活了（画面恢复、输入恢复）。
        coordinator.sendInput(text: "MUSELOOP_RC_AFTER")
        _ = waitUntil(timeout: 20, condition: {
            containsUTF8(sink.bytes, "MUSELOOP_RC_AFTER")
        })
        scenario.afterEchoCount = countUTF8(sink.bytes, "MUSELOOP_RC_AFTER")

        // 9. 断线期间打的字最后有没有到真 agent 画面上。
        _ = waitUntil(timeout: 20, condition: {
            containsUTF8(sink.bytes, "MUSELOOP_RC_DURING")
        })
        scenario.duringEchoCount = countUTF8(sink.bytes, "MUSELOOP_RC_DURING")
        return scenario
    }

    /// 真链路三：健康探针跟服务端说的对得上。
    private static func checkLiveHealthProbe(_ runner: CheckRunner, client: CAOClient) {
        runner.check("静默失败：健康探针跟服务端对得上") {
            let probe = TerminalHealthProbe(client: client)

            // 不存在的 terminal：要说清楚没了。
            let missing = probe.probe(terminalID: "deadbeef")
            try require(!missing.exists, "不存在的 terminal 应该报「不在服务端」")
            try require(
                missing.warnings.joined(separator: " ").contains("404"),
                "不存在的 terminal 要给出 404 的说明：" + missing.warnings.joined(separator: " ")
            )

            // 真 terminal：我们的解读要跟服务端返回的字段一致。
            guard let sessions = try? client.get("/sessions").jsonArray else {
                throw CheckFailure("读不到真实的 terminal 清单")
            }
            var checked = 0
            for session in sessions {
                guard let name = session["name"] as? String else { continue }
                guard let detail = try? client.get("/sessions/" + name).jsonObject,
                      let list = detail["terminals"] as? [[String: Any]] else { continue }
                for terminal in list {
                    guard let id = terminal["id"] as? String else { continue }
                    let report = probe.probe(terminalID: id)
                    let serverIdentity = (terminal["identity_verified"] as? NSNumber)?.boolValue
                    try requireEqual(
                        report.identityVerified,
                        serverIdentity,
                        "terminal " + id + " 的 identity_verified"
                    )
                    try require(report.exists, "真 terminal 应该查得到")
                    try requireEqual(
                        report.inputDroppedSilently,
                        serverIdentity == false,
                        "terminal " + id + " 的「输入被静默丢弃」判定"
                    )
                    checked += 1
                    if checked >= 3 { break }
                }
                if checked >= 3 { break }
            }
            try require(checked > 0, "一个真 terminal 都没查到，这条检查没意义")
            print("      · 查了 " + String(checked) + " 个真 terminal，identity_verified 的解读跟服务端一致")
        }
    }

    // MARK: - 工具

    /// 等一个条件成立。
    private static func waitUntil(timeout: Double, condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return condition()
    }

    /// 状态翻成人话（用于状态轨迹与断言）。
    private static func describeState(_ state: TerminalStreamState) -> String {
        switch state {
        case .idle: return "还没开始"
        case .connecting: return "正在连接"
        case .connected: return "已连接"
        case .reconnecting(let attempt, let delay):
            return "重连中（第 " + String(attempt) + " 次）" + String(format: "（等 %.1f 秒）", delay)
        case .failed(let reason, _): return "失败：" + reason
        }
    }

    /// 用完的 session 要删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }

    /// 判断一段字节里有没有这个字符串的 UTF-8 编码。
    private static func containsUTF8(_ bytes: [UInt8], _ text: String) -> Bool {
        countUTF8(bytes, text) > 0
    }

    /// 数一段字节里这个字符串出现了几次。
    private static func countUTF8(_ bytes: [UInt8], _ text: String) -> Int {
        let needle = Array(text.utf8)
        guard !needle.isEmpty, bytes.count >= needle.count else { return 0 }
        var count = 0
        for start in 0...(bytes.count - needle.count) {
            if Array(bytes[start..<(start + needle.count)]) == needle { count += 1 }
        }
        return count
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// 跨线程收字节的小口袋。
    final class ByteSink: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [UInt8] = []

        func append(_ bytes: [UInt8]) {
            lock.lock()
            storage.append(contentsOf: bytes)
            lock.unlock()
        }

        var bytes: [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }

    /// 跨线程记状态的小口袋。
    final class StateBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String] = []

        func append(_ text: String) {
            lock.lock()
            storage.append(text)
            lock.unlock()
        }

        func store(_ text: String) {
            lock.lock()
            storage = [text]
            lock.unlock()
        }

        var value: String {
            lock.lock()
            defer { lock.unlock() }
            return storage.last ?? ""
        }

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }
}
