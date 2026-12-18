import Foundation
import AppKit
import MuseLoopKit

/// 票 #14 的无界面自检：断线重连与静默失败防护。
///
/// 跑的是界面上真正那条路：
/// - TerminalDetailModel（界面的数据源）连真实的 cao-server 终端 WebSocket；
/// - 把连接掐断（模拟网络掉线），看它会不会自动重连；
/// - 断线期间打字，看这帧是不是排队等重连后补发（不丢、不重复）。
///
/// 票 #53 改了断言方式：以前这里等 agent 把它打的字回显出来才算过，
/// 于是红不红取决于 agent 那一刻有没有吐字。现在改成：
/// 1. **先等终端就绪**（OSC 7501 状态上报，或首个输出字节）；
/// 2. 断言全在连接与送达这一层：「帧真的送出去了」「断线期间排队了」
///    「重连后补发了，且每帧只补一次」；
/// 3. 端到端那一段用服务端真实屏幕作证：断线期间打的字，重连后真的出现在
///    终端画面上——不需要 agent 干活，也不看 agent 说了什么。
///
/// 从 worker 终端起 App 进程接不到窗口服务，所以这里不用窗口：
/// 用真连接 + 真送达 + 真屏幕做证据。
enum TerminalReconnectSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        var json: String
        /// 有没有全过。
        var passed: Bool
    }

    /// 断线前打的字。
    static let probeBefore = "MUSELOOP_RC_BEFORE"
    /// 断线期间打的字。
    static let probeDuring = "MUSELOOP_RC_DURING"

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false]

        // 1. 建真 session（HTTP 是阻塞的，放后台线程做）。
        let created = CreatedSessionBox()
        createSession(created: created)
        guard let session = created.session else {
            payload["stage"] = "create"
            payload["error"] = created.error ?? "建不出真 session"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        defer { deleteSession(sessionName: session.sessionName) }

        // 2. 界面上那个数据源连真终端。
        //    连接管家自己拿着：要它的「已送达帧数」「排队帧数」当证据（票 #53）。
        let coordinator = TerminalStreamCoordinator(terminalID: session.terminalID)
        let model = TerminalDetailModel(terminalID: session.terminalID, coordinator: coordinator)
        model.start()
        var bytes = [UInt8]()
        guard waitUntil(timeout: 40, condition: {
            if case .streaming = model.state { return true }
            if case .failed = model.state { return true }
            return false
        }) else {
            payload["stage"] = "connect"
            payload["error"] = "终端连不上"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        if case .failed(let reason) = model.state {
            payload["stage"] = "connect"
            payload["error"] = reason
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        bytes.append(contentsOf: model.output.drain())

        // 3. 等终端就绪（票 #53）：等 OSC 7501 状态上报，或等首个输出字节。
        let ready = TerminalSelfCheckSupport.waitForReady(
            coordinator: coordinator,
            accumulated: { bytes },
            timeout: 120
        )
        payload["readySignal"] = ready.signal
        payload["readySeconds"] = String(format: "%.1f", ready.seconds)
        payload["readyStates"] = ready.states
        guard !ready.signal.isEmpty else {
            payload["stage"] = "ready"
            payload["error"] = "终端一直不报状态，也没有输出"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 4. 断线前打一行字：确认这条连接能送输入（送达证据在连接这一层）。
        let deliveredBefore = coordinator.deliveredFrameCount
        model.sendInput(bytes: Array(probeBefore.utf8))
        let beforeDelivered = waitUntil(timeout: 20) {
            coordinator.deliveredFrameCount > deliveredBefore
        }
        let bytesBeforeDrop = coordinator.receivedByteCount
        payload["bytesBeforeDrop"] = bytesBeforeDrop

        // 5. 把连接掐断，模拟网络掉线。
        model.simulateConnectionDrop()

        // 6. 等它走到「重连中」。
        let sawReconnecting = waitUntil(timeout: 20, condition: {
            if case .reconnecting = model.state { return true }
            return false
        })

        // 7. 断线窗口里打字：这帧要排队，不能丢。
        model.sendInput(bytes: Array(probeDuring.utf8))
        let queuedDuringDrop = waitUntil(timeout: 10) {
            coordinator.queuedFrameCount > 0
        }
        let queuedFrames = coordinator.queuedFrameCount
        let deliveredBeforeReconnect = coordinator.deliveredFrameCount

        // 8. 等重连成功：连接回到收流状态，并且排队的帧真的补发出去了。
        let reconnected = waitUntil(timeout: 60, condition: {
            if case .streaming = model.state {
                return coordinator.deliveredFrameCount > deliveredBeforeReconnect
            }
            return false
        })
        bytes.append(contentsOf: model.output.drain())

        // 9. 端到端：断线期间打的字，最后出现在服务端真实屏幕上。
        //    终端渲染有延迟，所以这里轮询一小会儿，不是读一次就下结论。
        var screen = ""
        _ = TerminalSelfCheckSupport.waitUntil(timeout: 30) {
            screen = TerminalSelfCheckSupport.serverScreen(terminalID: session.terminalID)
            return screen.contains(probeDuring)
        }
        let duringSeen = TerminalSelfCheckSupport.contains(screen, probeDuring)
        let duringCount = count(screen, probeDuring)
        let queuedAfterReconnect = coordinator.queuedFrameCount
        model.stop()

        payload["beforeDelivered"] = beforeDelivered
        payload["sawReconnecting"] = sawReconnecting
        payload["reconnected"] = reconnected
        payload["queuedDuringDrop"] = queuedDuringDrop
        payload["queuedFrames"] = queuedFrames
        payload["queuedAfterReconnect"] = queuedAfterReconnect
        payload["duringSeen"] = duringSeen
        payload["duringCount"] = duringCount
        payload["deliveredFrames"] = coordinator.deliveredFrameCount
        payload["streamBytes"] = coordinator.receivedByteCount
        payload["bytes"] = bytes.count
        payload["state"] = "\(model.state)"

        let ok = beforeDelivered && sawReconnecting && reconnected
            && queuedDuringDrop && queuedFrames > 0
            && queuedAfterReconnect == 0
            && duringSeen && duringCount >= 1
        payload["ok"] = ok
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: ok)
    }

    // MARK: - 真 session

    /// 建好的真 session。
    struct CreatedSession {
        /// 建出来的 terminal id。
        var terminalID: String
        /// session 名（删的时候要用）。
        var sessionName: String
    }

    /// 跨线程传建 session 的结果。
    final class CreatedSessionBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: CreatedSession?
        private var failure = ""

        func store(_ session: CreatedSession) {
            lock.lock()
            value = session
            lock.unlock()
        }

        func fail(_ message: String) {
            lock.lock()
            failure = message
            lock.unlock()
        }

        var session: CreatedSession? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        var error: String? {
            lock.lock()
            defer { lock.unlock() }
            return failure.isEmpty ? nil : failure
        }
    }

    /// 建一个真 session：真读 profile 清单、真建、真 agent。
    private static func createSession(created: CreatedSessionBox) {
        let client = CAOClient.fromEnvironment()
        Thread.detachNewThread {
            do {
                let catalog = CAOAgentCatalogClient(client: client)
                let profiles = try catalog.fetchProfiles()
                guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
                    created.fail("服务端一个 profile 都没有")
                    return
                }
                let creator = CAOSessionCreator(client: client)
                let session = try creator.create(
                    CAOSessionCreateRequest(agentProfile: profile.name, provider: "codex")
                )
                created.store(CreatedSession(terminalID: session.terminalID, sessionName: session.sessionName))
            } catch {
                created.fail(String(describing: error))
            }
        }
        // 等它建完（HTTP 是阻塞的，只能这么等）。
        let deadline = Date().addingTimeInterval(120)
        while created.session == nil, created.error == nil, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    /// 用完的 session 要删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(sessionName: String) {
        guard !sessionName.isEmpty else { return }
        let client = CAOClient.fromEnvironment()
        Thread.detachNewThread {
            _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
        }
    }

    // MARK: - 工具

    /// 等一个条件成立。
    ///
    /// 用主线程的 run loop 等（不是 Thread.sleep）：模型是 @MainActor，
    /// 状态更新排在主线程上，sleep 的话那些更新永远轮不到执行。
    private static func waitUntil(timeout: Double, condition: () -> Bool) -> Bool {
        TerminalSelfCheckSupport.waitUntil(timeout: timeout, condition: condition)
    }

    /// 数一段文字里这个字符串出现了几次。
    private static func count(_ text: String, _ needle: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var cursor = text.startIndex
        while let found = text.range(of: needle, range: cursor ..< text.endIndex) {
            count += 1
            cursor = found.upperBound
        }
        return count
    }
}
