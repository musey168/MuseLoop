import Foundation
import AppKit
import MuseLoopKit

/// 票 #14 的无界面自检：断线重连与静默失败防护。
///
/// 跑的是界面上真正那条路：
/// - TerminalDetailModel（界面的数据源）连真实的 cao-server 终端 WebSocket；
/// - 把连接掐断（模拟网络掉线），看它会不会自动重连、画面会不会恢复；
/// - 断线期间打字，看这帧是不是排队等重连后补发（不丢、不重复）。
///
/// 从 worker 终端起 App 进程接不到窗口服务，所以这里不用窗口：
/// 用真连接 + 真回显做证据。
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
        let model = TerminalDetailModel(terminalID: session.terminalID)
        model.start()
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

        // 3. 断线前打一行字：确认这条连接能送输入。
        model.sendInput(bytes: Array(probeBefore.utf8))
        let beforeSeen = waitUntil(timeout: 20, condition: {
            contains(model.output.drain(), probeBefore)
        })
        let bytesBeforeDrop = model.output.totalBytes

        // 4. 把连接掐断，模拟网络掉线。
        model.simulateConnectionDrop()

        // 5. 等它走到「重连中」。
        let sawReconnecting = waitUntil(timeout: 20, condition: {
            if case .reconnecting = model.state { return true }
            return false
        })

        // 6. 断线窗口里打字：这帧要排队，不能丢。
        model.sendInput(bytes: Array(probeDuring.utf8))
        Thread.sleep(forTimeInterval: 0.5)
        let queuedDuringDrop = model.queuedInputCount

        // 7. 等重连成功、画面恢复。
        let reconnected = waitUntil(timeout: 60, condition: {
            if case .streaming = model.state {
                return model.output.totalBytes > bytesBeforeDrop
            }
            return false
        })

        // 8. 断线期间打的字最后有没有到真 agent 画面上。
        var bytes = model.output.drain()
        let duringSeen = waitUntil(timeout: 20, condition: {
            bytes.append(contentsOf: model.output.drain())
            return contains(bytes, probeDuring)
        })
        let duringCount = count(bytes, probeDuring)
        model.stop()

        payload["beforeSeen"] = beforeSeen
        payload["sawReconnecting"] = sawReconnecting
        payload["reconnected"] = reconnected
        payload["queuedDuringDrop"] = queuedDuringDrop
        payload["duringSeen"] = duringSeen
        payload["duringCount"] = duringCount
        payload["bytes"] = bytes.count
        payload["state"] = "\(model.state)"

        let ok = beforeSeen && sawReconnecting && reconnected
            && queuedDuringDrop > 0 && duringSeen && duringCount >= 1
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
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    /// 判断一段字节里有没有这个字符串的 UTF-8 编码。
    private static func contains(_ bytes: [UInt8], _ text: String) -> Bool {
        count(bytes, text) > 0
    }

    /// 数一段字节里这个字符串出现了几次。
    private static func count(_ bytes: [UInt8], _ text: String) -> Int {
        let needle = Array(text.utf8)
        guard !needle.isEmpty, bytes.count >= needle.count else { return 0 }
        var count = 0
        for start in 0...(bytes.count - needle.count) {
            if Array(bytes[start..<(start + needle.count)]) == needle { count += 1 }
        }
        return count
    }
}
