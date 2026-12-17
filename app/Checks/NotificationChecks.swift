import Foundation
import MuseLoopKit

/// 票 #22 的检查：通知。
///
/// 纯逻辑的部分真跑本地实现；需要真实依赖的部分连真实的 cao-server，
/// 跑不了就显式 skip，不做假兜底。
enum NotificationChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("状态变化触发通知") {
            try checkStatusChangeTriggersNotification()
        }
        runner.check("同一事件不重复通知") {
            try checkNoDuplicateNotification()
        }
        runner.check("通知能跳回对应会话") {
            try checkNotificationRoutesToSession()
        }
        runner.check("真实 CAO 列表能算出通知事件") {
            try checkLiveSnapshot()
        }
        runner.check("系统通知出口真的被走到") {
            try checkSystemPoster()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：状态变化触发通知。
    private static func checkStatusChangeTriggersNotification() throws {
        var watcher = TerminalStatusWatcher()
        // 第一次看到它只是建立基线，不该通知。
        let baseline = watcher.process(terminals: [terminal("a1b2c3d4", status: .processing)])
        try require(baseline.isEmpty, "第一次看到 terminal 就通知了：拿到 " + String(baseline.count) + " 条")

        // 状态从「在干活」变成「已完成」：要通知。
        let events = watcher.process(terminals: [terminal("a1b2c3d4", status: .completed)])
        try requireEqual(events.count, 1, "状态变了之后的通知条数")
        let event = events[0]
        try requireEqual(event.kind, .completed, "通知种类")
        try requireEqual(event.sessionName, "cao-check", "通知里的 CAO session")
        try requireEqual(event.terminalID, "a1b2c3d4", "通知里的 terminal 标识")
        try require(event.title.contains("完成"), "通知标题没说要完成了：" + event.title)
        try require(event.body.contains("cao-check"), "通知正文里没有 CAO session：" + event.body)
        try require(!event.dedupeKey.isEmpty, "通知没有去重键")

        // 等回答也算「需要处理」。
        var asking = TerminalStatusWatcher()
        _ = asking.process(terminals: [terminal("b1", status: .processing)])
        let attention = asking.process(terminals: [terminal("b1", status: .waitingUserAnswer)])
        try requireEqual(attention.count, 1, "等回答的通知条数")
        try requireEqual(attention.first?.kind, .needsAttention, "等回答的通知种类")

        // 干活中的状态变化不通知。
        var working = TerminalStatusWatcher()
        _ = working.process(terminals: [terminal("c1", status: .idle)])
        let quiet = working.process(terminals: [terminal("c1", status: .processing)])
        try require(quiet.isEmpty, "干活中不该通知")
        print("      · 在干活→已完成 触发 1 条「已完成」通知；在干活→等回答 触发 1 条「需要处理」通知")
    }

    /// 验收标准 2：同一事件不重复通知。
    private static func checkNoDuplicateNotification() throws {
        // 状态不变：不重复产生事件。
        var watcher = TerminalStatusWatcher()
        _ = watcher.process(terminals: [terminal("a1b2c3d4", status: .completed)])
        let again = watcher.process(terminals: [terminal("a1b2c3d4", status: .completed)])
        try require(again.isEmpty, "状态没变又通知了一次")

        // 派发层再挡一道：同一个去重键发两次，只发出一条。
        let sink = CapturingLogSink()
        let logger = Logger(sink: sink)
        let poster = RecordingNotificationPoster()
        let dispatcher = NotificationDispatcher(poster: poster, logger: logger)
        let event = NotificationEvent(
            kind: .completed,
            terminalID: "a1b2c3d4",
            sessionName: "cao-check",
            agentProfile: "developer",
            title: "worker 完成了任务",
            body: "developer 在 CAO session cao-check 里完成了任务",
            dedupeKey: "a1b2c3d4|completed|completed|1"
        )
        let first = dispatcher.dispatch([event])
        let second = dispatcher.dispatch([event])
        try requireEqual(first.count, 1, "第一次派发发出的通知条数")
        try require(second.isEmpty, "同一个事件被通知了两次")
        try requireEqual(poster.count, 1, "通知出口实际收到的条数")
        try requireEqual(dispatcher.postedCount, 1, "派发器记下的去重键数")

        // 去重要有留痕：日志里能看到被挡掉的那一次。
        let suppressed = sink.lines.filter { $0.contains("app.notification.suppressed") }
        try requireEqual(suppressed.count, 1, "去重留痕的日志条数")
        try require(suppressed[0].contains("a1b2c3d4|completed|completed|1"), "去重日志里没有去重键")
        let posted = sink.lines.filter { $0.contains("app.notification.posted") }
        try requireEqual(posted.count, 1, "发出通知的日志条数")
        try require(posted[0].contains("cao-check"), "通知日志里没有 CAO session")
        print("      · 同一个去重键只发出一条通知，日志里有一条 posted、一条 suppressed")
    }

    /// 验收标准 3：通知能跳回对应会话。
    private static func checkNotificationRoutesToSession() throws {
        let identifier = NotificationRouter.makeIdentifier(
            sessionName: "cao-2c82b074",
            terminalID: "a1b2c3d4",
            kind: .completed,
            epoch: 1
        )
        // 从标识解析（兜底路径）。
        try requireEqual(NotificationRouter.sessionName(fromIdentifier: identifier) ?? "", "cao-2c82b074", "标识里的 CAO session")
        try requireEqual(NotificationRouter.terminalID(fromIdentifier: identifier) ?? "", "a1b2c3d4", "标识里的 terminal")

        // 从 userInfo 解析（主路径）。
        let userInfo: [AnyHashable: Any] = [
            NotificationRouter.sessionKey: "cao-2c82b074",
            NotificationRouter.terminalKey: "a1b2c3d4"
        ]
        let route = NotificationRouter.route(identifier: identifier, userInfo: userInfo)
        try requireEqual(route?.sessionName ?? "", "cao-2c82b074", "路由到的 CAO session")
        try requireEqual(route?.terminalID ?? "", "a1b2c3d4", "路由到的 terminal")

        // 派发出去的请求本身要带着这些信息：点通知才跳得回去。
        let poster = RecordingNotificationPoster()
        let dispatcher = NotificationDispatcher(poster: poster, logger: Logger(sink: CapturingLogSink()))
        let sent = dispatcher.dispatch([NotificationEvent(
            kind: .completed,
            terminalID: "a1b2c3d4",
            sessionName: "cao-2c82b074",
            agentProfile: "developer",
            title: "worker 完成了任务",
            body: "developer 在 CAO session cao-2c82b074 里完成了任务",
            dedupeKey: "a1b2c3d4|completed|completed|1"
        )])
        let request = try requireNotNil(sent.first, "派发没有产出通知请求")
        try requireEqual(request.userInfo[NotificationRouter.sessionKey] ?? "", "cao-2c82b074", "请求里的 CAO session")
        try requireEqual(NotificationRouter.route(identifier: request.identifier, userInfo: request.userInfo)?.sessionName ?? "", "cao-2c82b074", "请求解析出来的 CAO session")

        // 认不出来的标识不乱跳。
        try require(NotificationRouter.route(identifier: "别的东西") == nil, "不认识的标识也解析出了跳转目标")
        print("      · 通知标识与 userInfo 都能解析回 CAO session cao-2c82b074")
    }

    /// 真实数据：真的连 cao-server，把真实列表喂给监视器。
    private static func checkLiveSnapshot() throws {
        let snapshot = try CAOSessionListClient().fetchSnapshot()
        var watcher = TerminalStatusWatcher()
        let baseline = watcher.process(terminals: snapshot.terminals)
        try require(baseline.isEmpty, "真实列表第一次进监视器就产生了事件")
        // 把第一个 terminal 推到「已完成」，真实数据上要能算出事件。
        guard let first = snapshot.terminals.first else {
            print("      · 真实 CAO 列表里没有 terminal，只验证了基线不产生事件")
            return
        }
        var changed = snapshot.terminals
        changed[0] = CAOTerminalSummary(
            id: first.id,
            sessionName: first.sessionName,
            windowName: first.windowName,
            provider: first.provider,
            agentProfile: first.agentProfile,
            description: first.description,
            model: first.model,
            workingDirectory: first.workingDirectory,
            lastActive: first.lastActive,
            pendingInboxCount: first.pendingInboxCount,
            status: .completed
        )
        let events = watcher.process(terminals: changed)
        try requireEqual(events.count, 1, "真实 terminal 变成已完成后的通知条数")
        try requireEqual(events[0].sessionName, first.sessionName, "真实通知里的 CAO session")
        print("      · 真实 CAO 列表（" + String(snapshot.terminals.count) + " 个 terminal）算出 1 条通知："
            + events[0].title + "｜" + events[0].body)
    }

    /// 真的走一次系统通知出口：看这一步是不是真被走到了。
    private static func checkSystemPoster() throws {
        let poster = SystemNotificationPoster()
        let request = NotificationRequest(
            identifier: NotificationRouter.makeIdentifier(
                sessionName: "cao-check",
                terminalID: "a1b2c3d4",
                kind: .completed,
                epoch: 1
            ),
            title: "worker 完成了任务",
            body: "developer 在 CAO session cao-check 里完成了任务",
            dedupeKey: "a1b2c3d4|completed|completed|1",
            terminalID: "a1b2c3d4",
            sessionName: "cao-check",
            kind: .completed,
            userInfo: [
                NotificationRouter.sessionKey: "cao-check",
                NotificationRouter.terminalKey: "a1b2c3d4"
            ]
        )
        let delivery = poster.post(request)
        switch delivery {
        case .delivered:
            print("      · 系统通知出口：请求已经交给 macOS 通知中心")
        case .loggedOnly(let reason):
            print("      · 系统通知出口：只记了日志（" + reason + "）")
        }
    }

    // MARK: - 小工具

    /// 造一条 terminal 记录。
    private static func terminal(_ id: String, status: CAOTerminalStatus) -> CAOTerminalSummary {
        CAOTerminalSummary(
            id: id,
            sessionName: "cao-check",
            windowName: "w1",
            provider: "codex",
            agentProfile: "developer",
            description: nil,
            model: nil,
            workingDirectory: "/tmp",
            lastActive: nil,
            pendingInboxCount: 0,
            status: status
        )
    }
}

/// 取一个非 nil 的值，否则抛错。
func requireNotNil<T>(_ value: T?, _ message: @autoclosure () -> String) throws -> T {
    guard let value else { throw CheckFailure(message()) }
    return value
}
