import AppKit
import Foundation
import MuseLoopKit

/// 票 #22 的 App 侧自检：通知真的走一遍。
///
/// 跑的是真实链路：真的 cao-server、真的派发器、真的系统通知出口、真的日志。
/// 夹具自己建自己删，名字带进程号。
enum NotificationSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍通知链路。
    static func run() -> Summary {
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        // 隔离：状态文件与 UserDefaults 都用自己的，不碰用户自己的。
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-notification-" + pid, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        setenv("MUSELOOP_APP_STATE_FILE", base.appendingPathComponent("app-state.json").path, 1)
        setenv("MUSELOOP_APP_STATE_SUITE", "museloop.notification.check." + pid, 1)
        defer {
            try? FileManager.default.removeItem(at: base)
        }

        var problems: [String] = []

        // 1. 真实列表：连真的 cao-server。
        var snapshot: CAOSessionListSnapshot?
        var caoError = ""
        do {
            snapshot = try CAOSessionListClient().fetchSnapshot()
        } catch {
            caoError = String(describing: error)
        }

        // 2. 造一次状态变化：在真实列表上把一个 terminal 从「在干活」推到「已完成」。
        //    没有真实 terminal 时自己造一个（夹具带进程号，用完就删）。
        let fixtureSession = "museloop-notification-" + pid
        let baseTerminals: [CAOTerminalSummary]
        let changedTerminals: [CAOTerminalSummary]
        let trigger: CAOTerminalSummary
        if let snapshot, let first = snapshot.terminals.first {
            let working = Self.withStatus(first, .processing)
            let done = Self.withStatus(first, .completed)
            baseTerminals = snapshot.terminals.map { $0.id == first.id ? working : $0 }
            changedTerminals = snapshot.terminals.map { $0.id == first.id ? done : $0 }
            trigger = done
        } else {
            let made = CAOTerminalSummary(
                id: "f1x" + pid.suffix(4),
                sessionName: fixtureSession,
                windowName: "w1",
                provider: "codex",
                agentProfile: "developer",
                description: nil,
                model: nil,
                workingDirectory: base.path,
                lastActive: nil,
                pendingInboxCount: 0,
                status: .completed
            )
            baseTerminals = [Self.withStatus(made, .processing)]
            changedTerminals = [made]
            trigger = made
        }

        // 3. 状态变化触发通知。
        var watcher = TerminalStatusWatcher()
        let baselineEvents = watcher.process(terminals: baseTerminals)
        let events = watcher.process(terminals: changedTerminals)
        if !baselineEvents.isEmpty {
            problems.append("第一次看到 terminal 就通知了（基线不该通知）")
        }
        if events.count != 1 {
            problems.append("状态变了但没有通知：拿到 " + String(events.count) + " 条事件")
        }
        let event = events.first
        if event?.kind != .completed {
            problems.append("通知种类不对：" + String(describing: event?.kind))
        }
        if event?.sessionName != trigger.sessionName {
            problems.append("通知里的 CAO session 不对")
        }

        // 4. 真的派发：走真的系统通知出口，日志记下通知内容与去重键。
        let dispatcher = NotificationDispatcher(poster: SystemNotificationPoster())
        let sent = dispatcher.dispatch(events)
        let repeated = dispatcher.dispatch(events)
        if sent.count != 1 {
            problems.append("应该发出 1 条通知，实际发出 " + String(sent.count) + " 条")
        }
        if !repeated.isEmpty {
            problems.append("同一个事件重复通知了")
        }
        let request = sent.first

        // 5. 通知能跳回对应会话：走「用户点了通知」那一段。
        let delegate = AppDelegate()
        delegate.installNotifications()
        var openedSession: String?
        var openedWindow = false
        delegate.openMainWindow = { openedWindow = true }
        delegate.openSession = { name in openedSession = name }
        let bridge = NotificationCenterBridge.shared
        bridge.onOpenSession = { [weak delegate] sessionName, terminalID in
            delegate?.handleNotificationOpen(sessionName: sessionName, terminalID: terminalID)
        }
        var clicked: (sessionName: String, terminalID: String?)?
        if let request {
            clicked = bridge.handleClick(identifier: request.identifier, userInfo: request.userInfo)
        }
        if clicked?.sessionName != trigger.sessionName {
            problems.append("点通知没有回到对应的 CAO session")
        }
        if openedSession != trigger.sessionName {
            problems.append("点通知没有把界面定位到对应的 CAO session")
        }
        if !openedWindow {
            problems.append("点通知没有把主窗口叫到前面")
        }
        let pendingTerminal = AppStateStore().load().pendingTerminalID
        if pendingTerminal != trigger.id {
            problems.append("点通知没有把对应 terminal 的画面挂上")
        }

        // 6. 日志证据：通知请求、内容、去重键都在日志里。
        let logLines = Self.notificationLogLines()
        let posted = logLines.filter { $0.contains("app.notification.posted") }
        let suppressed = logLines.filter { $0.contains("app.notification.suppressed") }
        if posted.isEmpty {
            problems.append("日志里没有 app.notification.posted")
        }
        if suppressed.isEmpty {
            problems.append("日志里没有 app.notification.suppressed（去重没有留痕）")
        }

        let payload: [String: Any] = [
            "caoServer": caoError.isEmpty ? "ok" : caoError,
            "realTerminalCount": snapshot?.terminals.count ?? 0,
            "realSessionCount": snapshot?.sessions.count ?? 0,
            "baselineEvents": baselineEvents.count,
            "eventCount": events.count,
            "notification": request.map { request -> [String: Any] in
                [
                    "identifier": request.identifier,
                    "title": request.title,
                    "body": request.body,
                    "dedupeKey": request.dedupeKey,
                    "session": request.sessionName,
                    "terminal": request.terminalID,
                    "kind": request.kind.rawValue,
                    "userInfo": request.userInfo
                ]
            } ?? [:],
            "repeatedDispatchCount": repeated.count,
            "systemNotificationAvailable": SystemNotificationPoster.isAvailable,
            "clickRoute": clicked.map { route -> [String: Any] in
                ["session": route.sessionName, "terminal": route.terminalID ?? ""]
            } ?? [:],
            "openedSession": openedSession ?? "",
            "openedWindow": openedWindow,
            "pendingTerminalID": pendingTerminal ?? "",
            "logPostedLines": posted,
            "logSuppressedLines": suppressed,
            "problems": problems
        ]
        return Summary(json: jsonText(payload), succeeded: problems.isEmpty)
    }

    /// 造一个状态不同的 terminal 副本。
    private static func withStatus(_ terminal: CAOTerminalSummary, _ status: CAOTerminalStatus) -> CAOTerminalSummary {
        CAOTerminalSummary(
            id: terminal.id,
            sessionName: terminal.sessionName,
            windowName: terminal.windowName,
            provider: terminal.provider,
            agentProfile: terminal.agentProfile,
            description: terminal.description,
            model: terminal.model,
            workingDirectory: terminal.workingDirectory,
            lastActive: terminal.lastActive,
            pendingInboxCount: terminal.pendingInboxCount,
            status: status
        )
    }

    /// 日志里与通知有关的行（证据）。
    private static func notificationLogLines() -> [String] {
        let url = LogStore.logFileURL
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text
            .split(separator: "\n")
            .map(String.init)
            .filter { $0.contains("app.notification") }
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
