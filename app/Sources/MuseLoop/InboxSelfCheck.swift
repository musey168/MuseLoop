import Foundation
import AppKit
import MuseLoopKit

/// 票 #20 的无界面自检：收件箱与回执。
///
/// 跑的是界面上真正那条路：
/// - InboxModel（收件箱界面的数据源）真读 CAO 的 inbox；
/// - 回执正文整段读回来；
/// - 未读/已读状态：先未读，点开之后已读，App 重开仍是已读；
/// - 手动发一条消息，对方 terminal 的 inbox 里真的有。
///
/// 从 worker 终端起 App 进程接不到窗口服务，所以这里不用窗口：
/// 真 cao-server、真 inbox 消息、真已读状态就是证据。
enum InboxSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        var json: String
        /// 有没有全过。
        var passed: Bool
    }

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false]
        let pid = String(ProcessInfo.processInfo.processIdentifier)

        // 1. 建真 session（夹具自己建自己删，名字带进程号）。
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        guard let profile = (try? catalog.fetchProfiles())?.first(where: { $0.loadable }),
              let provider = (try? catalog.fetchProviders())?.first(where: { $0.installed }) else {
            payload["stage"] = "profile"
            payload["error"] = "本机没有装好的 profile 或 provider"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        let creator = CAOSessionCreator(client: client)
        let created: CAOCreatedSession
        do {
            created = try creator.create(
                CAOSessionCreateRequest(
                    agentProfile: profile.name,
                    provider: provider.name,
                    sessionName: "museloop-ticket20-selfcheck-" + pid
                )
            )
        } catch {
            payload["stage"] = "create"
            payload["error"] = NewSessionModel.describe(error)
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        defer { deleteSession(client: client, sessionName: created.sessionName) }

        // 2. 隔离的 App 状态：自检不碰用户自己的「已读」记录。
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-ticket20-selfcheck-" + pid, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = "museloop.ticket20.selfcheck." + pid
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = AppStateStore(
            fileURL: directory.appendingPathComponent("app-state.json"),
            defaults: UserDefaults(suiteName: suite)
        )

        // 3. 真往这个 terminal 的 inbox 发一条回执（worker 交回给 conductor 的那种）。
        let receipt = """
        票 #20 收件箱与回执（自检消息）
        改动文件：app/Sources/MuseLoopKit/Backend/CAOInbox.swift
        自测：MuseLoop.app --inbox-check
        结果：真实 cao-server，收件箱读得到原文
        """
        let inbox = CAOInboxClient(client: client)
        let sent: CAOInboxSendResult
        do {
            sent = try inbox.send(message: receipt, toReceiverID: created.terminalID)
        } catch {
            payload["stage"] = "send"
            payload["error"] = NewSessionModel.describe(error)
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        payload["session"] = created.sessionName
        payload["terminal"] = created.terminalID
        payload["delivery"] = sent.delivery
        payload["messageId"] = sent.messageID ?? ""
        guard sent.success else {
            payload["stage"] = "send"
            payload["error"] = sent.error ?? "投递没有成功（" + sent.delivery + "）"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 4. 走界面上的数据源：InboxModel 真读一遍收件箱。
        let model = InboxModel(terminalID: created.terminalID, inboxClient: inbox, stateStore: store)
        model.load()
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, model.messages.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let messages = model.messages
        guard let message = messages.first(where: { $0.id == (sent.messageID ?? "") }) else {
            payload["stage"] = "read"
            payload["error"] = "收件箱里没有刚发的那条消息（读到 " + String(messages.count) + " 条）"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }

        // 回执正文整段读回来。
        let receiptIntact = message.message == receipt
        payload["receiptChars"] = message.message.count
        payload["receiptIntact"] = receiptIntact

        // 未读/已读：读到时是未读，点开之后是已读，App 重开仍是已读。
        let unreadBefore = model.unreadCount
        model.markRead(message)
        let unreadAfter = model.unreadCount
        let reopened = InboxModel(terminalID: created.terminalID, inboxClient: inbox, stateStore: store)
        reopened.load()
        let reopenDeadline = Date().addingTimeInterval(20)
        while Date() < reopenDeadline, reopened.messages.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let stillRead = reopened.messages.first(where: { $0.id == message.id }).map { reopened.isRead($0) } ?? false
        payload["unreadBefore"] = unreadBefore
        payload["unreadAfterMarkRead"] = unreadAfter
        payload["readAfterReopen"] = stillRead

        // 与 CAO 的数据一致：同一时刻，条数对得上。
        let caoCount = (try? inbox.fetchMessages(terminalID: created.terminalID, limit: 100))?.count ?? 0
        payload["caoMessageCount"] = caoCount
        payload["appMessageCount"] = reopened.messages.count
        let countsMatch = caoCount == reopened.messages.count
        payload["countsMatch"] = countsMatch

        // 5. 从 App 侧手动发一条消息：对方 terminal 的 inbox 里真的有。
        let manual = "MUSELOOP_T20_MANUAL_" + String(created.terminalID.prefix(4))
        model.sendText = manual
        model.send()
        let sendDeadline = Date().addingTimeInterval(30)
        while Date() < sendDeadline, model.isSending {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let manualReceived = ((try? inbox.fetchMessages(terminalID: created.terminalID)) ?? [])
            .contains { $0.message == manual }
        payload["manualSendReceived"] = manualReceived

        let ok = receiptIntact
            && unreadBefore == 1
            && unreadAfter == 0
            && stillRead
            && manualReceived
            && countsMatch
        payload["ok"] = ok
        payload["needsDesktopReview"] = "收件箱面板的排版与点击交互需要在有桌面会话处人工点验"
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: ok)
    }

    /// 用完的 session 删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }
}
