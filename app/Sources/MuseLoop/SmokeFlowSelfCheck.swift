import Foundation
import AppKit
import MuseLoopKit

/// 票 #50 的全新用户冒烟：一个进程里跑完整条真实链路。
///
/// 顺序就是新用户第一次双击打开 App 会走的那条路：
/// 依赖检测 → 起会话 → 派活 → 看 worker 的实时画面 → 收回执 → 清理现场。
///
/// 约定：
/// - 全程真实：真 cao-server、真 hc terminal、真 codex、真模型；没有 mock 兜底。
/// - 用界面上真正的数据源（TaskDeliveryModel、TerminalDetailModel、CAOInboxClient）。
/// - 从 worker 终端起 App 进程接不到窗口服务，所以画面证据用真字节流 + 渲染器，
///   窗口与鼠标交互留给人工真点清单。
enum SmokeFlowSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        let json: String
        /// 全流程有没有跑通。
        let passed: Bool
    }

    /// 跑一遍完整冒烟。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false]

        // 1. 依赖检测：codex 装没装、登没登、两个 daemon 在不在。
        let codex = CodexDetector().detect().report
        payload["codex"] = [
            "executablePath": codex.executablePath,
            "version": codex.version,
            "loginState": codex.loginState,
            "destination": codex.destination,
            "summary": codex.summary
        ]
        let daemons = DaemonSupervisor(specs: MuseLoopDaemons.defaultSpecs()).refresh()
        payload["daemons"] = daemons.map { state -> [String: Any] in
            ["id": state.id.rawValue, "status": state.status.rawValue, "detail": state.detail]
        }

        // 2. 起会话：真建，profile 挑一个像 conductor 的，provider 挑装好的。
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        guard let profile = conductorProfile(catalog: catalog),
              let provider = installedProvider(catalog: catalog) else {
            payload["stage"] = "profile"
            payload["error"] = "找不到可用的 conductor profile 或 provider"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        let creator = CAOSessionCreator(client: client)
        let created: CAOCreatedSession
        do {
            created = try creator.create(
                CAOSessionCreateRequest(
                    agentProfile: profile,
                    provider: provider,
                    sessionName: "museloop-smoke-" + String(ProcessInfo.processInfo.processIdentifier)
                )
            )
        } catch {
            payload["stage"] = "create"
            payload["error"] = NewSessionModel.describe(error)
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        defer { deleteSession(client: client, sessionName: created.sessionName) }
        payload["session"] = created.sessionName
        payload["conductorTerminal"] = created.terminalID
        payload["profile"] = created.agentProfile
        payload["provider"] = created.provider

        // 3. 派活：走界面上的数据源，把任务真送进 conductor 的终端。
        let model = TaskDeliveryModel()
        model.load()
        let loadDeadline = Date().addingTimeInterval(30)
        while Date() < loadDeadline, model.terminals.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        model.selectedTerminalID = created.terminalID
        let marker = "MUSELOOP_SMOKE_" + String(created.terminalID.prefix(4))
        model.taskText = marker
            + " 请立刻用你的 assign 工具派一个 worker（用 developer profile）去读一下 /tmp 目录下的文件名，"
            + "然后把结果回报给我，回报里带上这串标记。不要先问我问题，直接派活。"
        // 等 conductor 的终端真的在等输入（codex 起 TUI 要一会儿，
        // 太早发过去会掉进终端的输入缓冲里，agent 根本收不到）。
        let ready = waitForTerminalReady(terminalID: created.terminalID, timeout: 180)
        payload["conductorReady"] = ready
        // 送出。回显没出来就重发：这一条要的是「任务真的到了 conductor 面前」。
        var result: CAOTaskDeliveryResult?
        for attempt in 1...3 {
            if model.taskText.isEmpty {
                model.taskText = marker
                    + " 请立刻用你的 assign 工具派一个 worker（用 developer profile）去读一下 /tmp 目录下的文件名，"
                    + "然后把结果回报给我，回报里带上这串标记。不要先问我问题，直接派活。"
            }
            model.send()
            let sendDeadline = Date().addingTimeInterval(120)
            while Date() < sendDeadline, model.isSending {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            result = model.result
            if result?.echoed == true { break }
            RunLoop.current.run(until: Date().addingTimeInterval(10))
        }
        guard let result else {
            payload["stage"] = "send"
            payload["error"] = "发送没有结果"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        payload["taskMarker"] = marker
        payload["framesSent"] = result.framesSent
        payload["echoed"] = result.echoed
        payload["submitted"] = result.submitted
        payload["failureReason"] = result.failureReason ?? ""

        // 4. 等 conductor 派出来的 worker 出现。
        let workerDeadline = Date().addingTimeInterval(240)
        while Date() < workerDeadline, model.spawnedWorkers.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        let workers = model.spawnedWorkers
        payload["workers"] = workers.map { worker -> [String: Any] in
            [
                "id": worker.id,
                "profile": worker.agentProfile,
                "status": worker.status.rawValue,
                "statusLabel": worker.status.displayName
            ]
        }
        guard let worker = workers.first else {
            payload["stage"] = "worker"
            payload["error"] = "conductor 没有派出 worker"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 5. 看 worker 的实时画面：真连 WebSocket 收真字节，再渲染一遍。
        let collected = collectScreen(terminalID: worker.id, seconds: 10)
        let screen = TerminalScreen(cols: 100, rows: 30)
        screen.feed(collected.bytes)
        let rows = screen.visibleRows.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        payload["workerTerminal"] = worker.id
        payload["screenBytes"] = collected.bytes.count
        payload["screenFrames"] = collected.frames
        payload["screenError"] = collected.error
        payload["screenRows"] = Array(rows.prefix(12))
        payload["screenHasContent"] = !rows.isEmpty

        // 6. 收回执：worker 的回执落在 conductor 的 inbox 里。
        let inbox = CAOInboxClient(client: client)
        let receiptDeadline = Date().addingTimeInterval(300)
        var receipt = ""
        var receiptCount = 0
        while Date() < receiptDeadline {
            let messages = (try? inbox.fetchMessages(terminalID: created.terminalID, limit: 100)) ?? []
            receiptCount = messages.count
            // 回执 = worker 交回来的那条消息（发送方不是界面）。
            if let hit = messages.first(where: { $0.senderID != "ui" && !$0.message.isEmpty }) {
                receipt = hit.message
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        }
        payload["inboxMessages"] = receiptCount
        payload["receiptChars"] = receipt.count
        payload["receiptHead"] = String(receipt.prefix(400))
        payload["receiptHasMarker"] = receipt.contains(marker)

        let ok = result.succeeded
            && result.echoed
            && !rows.isEmpty
            && !receipt.isEmpty
        payload["ok"] = ok
        payload["needsDesktopReview"] =
            "窗口、菜单、鼠标点击与截屏需要人工真点清单里逐项点验（worker 终端起的 GUI 进程接不到窗口服务）"
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: ok)
    }

    // MARK: - 内部实现

    /// 等一个 terminal 进入「在等输入」的状态。
    ///
    /// 状态来自 CAO（原生状态），不是自己猜屏幕内容。
    private static func waitForTerminalReady(terminalID: String, timeout: TimeInterval) -> Bool {
        let client = CAOSessionListClient()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let snapshot = try? client.fetchSnapshot(),
               let terminal = snapshot.terminals.first(where: { $0.id == terminalID }),
               terminal.status == .idle {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        }
        return false
    }

    /// 收一段真字节：走 App 界面上那条终端 WebSocket。
    private static func collectScreen(terminalID: String, seconds: Double) -> TerminalStreamRun {
        let box = ScreenBox()
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            Task {
                box.store(await TerminalStreamClient.collect(terminalID: terminalID, seconds: seconds))
                done.signal()
            }
        }
        done.wait()
        return box.value ?? TerminalStreamRun(bytes: [], frames: 0, error: nil)
    }

    /// 跨线程传收流结果用的小盒子。
    private final class ScreenBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: TerminalStreamRun?

        func store(_ value: TerminalStreamRun) {
            lock.lock()
            storage = value
            lock.unlock()
        }

        var value: TerminalStreamRun? {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }
    /// 像 conductor 的 profile 名。
    private static func conductorProfile(catalog: CAOAgentCatalogClient) -> String? {
        guard let profiles = try? catalog.fetchProfiles() else { return nil }
        let candidates = profiles.filter { $0.loadable }
        return candidates.first { CAOTaskDelivery.looksLikeConductor(profile: $0.name) }?.name
            ?? candidates.first?.name
    }

    /// 装好的 provider（优先 codex）。
    private static func installedProvider(catalog: CAOAgentCatalogClient) -> String? {
        guard let providers = try? catalog.fetchProviders() else { return nil }
        return providers.first { $0.name == "codex" && $0.installed }?.name
            ?? providers.first { $0.installed }?.name
    }

    /// 用完的 session 删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }
}
