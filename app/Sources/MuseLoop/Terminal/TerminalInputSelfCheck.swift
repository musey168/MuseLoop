import Foundation
import AppKit
import SwiftTerm
import MuseLoopKit

/// 票 #13 的无界面自检：终端输入与尺寸。
///
/// 跑的是界面上真正那条路：
/// - TerminalDetailModel（界面的数据源）连真实的 cao-server 终端 WebSocket；
/// - 用模型发输入与尺寸，看输入有没有真的送到服务端、真的写进 PTY；
/// - 用 TerminalSurface.Coordinator（界面的键盘/尺寸委托）验证按键与尺寸真的被递上来。
///
/// 票 #53 改了断言方式：以前这里等 agent 打出 "Working(" 之类的干活标记才算过，
/// 于是红不红取决于 agent 那一刻有没有吐字。现在改成：
/// 1. **先等终端就绪**（OSC 7501 状态上报，或首个输出字节）——不需要 agent 干活；
/// 2. 再发输入，断言「输入送达」（连接管家数出帧真的送出去了）+「状态变化」
///    （服务端屏幕上出现了我们打的字，说明字节真的写进了 PTY 并被终端渲染）；
/// 3. 不断言 agent 的具体输出内容。
///
/// 从 worker 终端起 App 进程接不到窗口服务，所以这里不用窗口：
/// 用真连接 + 真送达 + 真屏幕做证据。
enum TerminalInputSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        var json: String
        /// 有没有全过。
        var passed: Bool
    }

    /// 探针文字：会打进真 agent 的输入框。
    static let probe = "MUSELOOP_APP_PROBE 中文"

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false, "probe": probe]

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
        //    连接管家自己拿着：要它的「已送达帧数」当送达证据（票 #53）。
        let coordinator = TerminalStreamCoordinator(terminalID: session.terminalID)
        let model = TerminalDetailModel(terminalID: session.terminalID, coordinator: coordinator)
        model.start()
        var bytes = [UInt8]()
        let connectDeadline = Date().addingTimeInterval(30)
        var modelState = "connecting"
        while Date() < connectDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            bytes.append(contentsOf: model.output.drain())
            if case .streaming = model.state {
                modelState = "streaming"
                break
            }
            if case .failed = model.state {
                break
            }
        }
        payload["modelState"] = modelState
        guard modelState == "streaming" else {
            payload["stage"] = "connect"
            payload["error"] = "终端连不上"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 3. 等终端就绪（票 #53）：等 OSC 7501 状态上报，或等首个输出字节。
        //    不等 agent 干活，就绪与 agent 的输出时机无关。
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

        // 4. 界面那一层的委托：按键与尺寸真的被递上来吗。
        let wiring = checkSurfaceWiring()

        // 5. 发尺寸（界面上拖窗口走的就是这条路）。
        model.sendResize(rows: 40, cols: 120)
        let sizeOK = TerminalSelfCheckSupport.waitUntil(timeout: 20) {
            TerminalSelfCheckSupport.serverSize(terminalID: session.terminalID)?.cols == 120
                && TerminalSelfCheckSupport.serverSize(terminalID: session.terminalID)?.rows == 40
        }
        let serverSize = TerminalSelfCheckSupport.serverSize(terminalID: session.terminalID)

        // 6. 发输入（只发文字，不补回车：不需要 agent 干活，也不依赖它的输出）。
        let deliveredBefore = coordinator.deliveredFrameCount
        let bytesBefore = coordinator.receivedByteCount
        model.sendInput(bytes: Array(probe.utf8))

        //    输入送达：连接管家数出这一帧真的送出去了（线上的证据）。
        let inputDelivered = TerminalSelfCheckSupport.waitUntil(timeout: 20) {
            coordinator.deliveredFrameCount > deliveredBefore
        }

        //    状态变化：终端对这次输入有反应（画面又变了）。
        let screenChanged = TerminalSelfCheckSupport.waitUntil(timeout: 30) {
            coordinator.receivedByteCount > bytesBefore
        }
        bytes.append(contentsOf: model.output.drain())
        model.stop()

        // 7. 服务端真实屏幕：证明字节真的写进了 PTY，并且被终端渲染出来了。
        //    终端渲染有延迟，所以这里轮询一小会儿，不是读一次就下结论。
        var screen = ""
        _ = TerminalSelfCheckSupport.waitUntil(timeout: 30) {
            screen = TerminalSelfCheckSupport.serverScreen(terminalID: session.terminalID)
            return screen.contains("MUSELOOP_APP_PROBE")
        }
        let screenHasProbe = TerminalSelfCheckSupport.contains(screen, "MUSELOOP_APP_PROBE")
        let screenHasChinese = TerminalSelfCheckSupport.contains(screen, "中")
            && TerminalSelfCheckSupport.contains(screen, "文")
        let noReplacement = !screen.contains("\u{FFFD}")

        payload["inputDelivered"] = inputDelivered
        payload["deliveredFrames"] = coordinator.deliveredFrameCount
        payload["screenChanged"] = screenChanged
        payload["streamBytes"] = coordinator.receivedByteCount
        payload["screenHasProbe"] = screenHasProbe
        payload["screenHasChinese"] = screenHasChinese
        payload["screenNoReplacement"] = noReplacement
        payload["sentInputCount"] = model.sentInputCount
        payload["sentSize"] = model.sentSize?.displayText ?? ""
        payload["serverSize"] = serverSize.map { String($0.cols) + "x" + String($0.rows) } ?? ""
        payload["serverAgentState"] = TerminalSelfCheckSupport.serverAgentState(terminalID: session.terminalID)
        payload["wiringInput"] = wiring.inputOK
        payload["wiringSize"] = wiring.sizeOK
        payload["plainTail"] = String(Self.stripANSI(bytes).suffix(400))

        let ok = inputDelivered
            && screenHasProbe
            && screenHasChinese
            && noReplacement
            && sizeOK
            && model.sentInputCount > 0
            && model.sentSize == TerminalSize(rows: 40, cols: 120)
            && serverSize?.cols == 120
            && serverSize?.rows == 40
            && wiring.inputOK
            && wiring.sizeOK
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

    // MARK: - 界面那一层

    /// 界面上的委托：按键与尺寸变化有没有真的递上来。
    ///
    /// 用的是真的 SwiftTerm 终端视图与真的协调器，只是手动把事件喂进去，
    /// 这样无界面也能验这一层的接线。
    @MainActor
    private static func checkSurfaceWiring() -> (inputOK: Bool, sizeOK: Bool) {
        let view = TerminalView(
            frame: NSRect(x: 0, y: 0, width: 800, height: 400),
            font: TerminalTheme.font
        )
        let coordinator = TerminalSurface.Coordinator()
        var received: [UInt8] = []
        var receivedSize: (rows: Int, cols: Int)?
        coordinator.onInput = { received = $0 }
        coordinator.onSizeChange = { rows, cols in receivedSize = (rows: rows, cols: cols) }

        let keys = Array("中A".utf8)
        coordinator.send(source: view, data: keys[...])
        coordinator.sizeChanged(source: view, newCols: 120, newRows: 40)

        let inputOK = received == keys
        let sizeOK = receivedSize?.rows == 40 && receivedSize?.cols == 120
        return (inputOK, sizeOK)
    }

    // MARK: - 字节工具

    /// 去掉 ANSI 转义序列，只留人看的文字。
    private static func stripANSI(_ bytes: [UInt8]) -> String {
        let characters = Array(String(decoding: bytes, as: UTF8.self))
        var output = ""
        var index = 0
        while index < characters.count {
            if characters[index] == "\u{1B}", index + 1 < characters.count, characters[index + 1] == "[" {
                var cursor = index + 2
                while cursor < characters.count, !("a"..."z").contains(characters[cursor]) {
                    cursor += 1
                }
                index = min(cursor + 1, characters.count)
                continue
            }
            output.append(characters[index])
            index += 1
        }
        return output
    }
}
