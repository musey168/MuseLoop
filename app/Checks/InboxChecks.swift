import Foundation
import MuseLoopKit

/// 票 #20 的检查：收件箱与回执。
///
/// 一律跑真链路：真 cao-server、真 terminal、真 inbox 消息。
/// 不做 mock；真依赖不在场时显式 skip。
///
/// 三条验收标准对应的检查：
/// - 回执内容完整显示：发出去的回执原文，读回来一字不差；
/// - 未读与已读状态正确：没读过的算未读，点过之后算已读并记进 App 状态；
/// - 与 CAO 的 inbox 数据一致：条数、发送方、接收方、状态、正文都跟 CAO 对得上。
struct InboxChecks {
    /// 真链路的夹具：自己建一个 session，收件箱用完删掉。
    struct Fixture {
        /// session 名（带进程号，别人的 CAO 上不会有同名的东西）。
        var sessionName = ""
        /// 收消息的 terminal 标识。
        var terminalID = ""
        /// 发出去的那条回执正文。
        var receipt = ""
        /// CAO 给的消息标识。
        var messageID = ""
    }

    static func run(_ runner: CheckRunner) {
        // 已读/未读的账本不依赖服务端，先查它。
        runner.check("收件箱：没读过的消息算未读，读过之后算已读并记进 App 状态") {
            try checkReadLedger()
        }

        let client = CAOClient.fromEnvironment()
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        var fixture: Fixture?
        if serverDown == nil {
            let result = makeFixture(client: client)
            if let failure = result.failure {
                serverDown = failure
            } else {
                fixture = result.fixture
            }
        }

        guard let fixture else {
            let reason = serverDown ?? "真链路没有跑起来"
            runner.skip("收件箱：回执原文读回来一字不差", reason)
            runner.skip("收件箱：与 CAO 的 inbox 数据一致", reason)
            runner.skip("收件箱：按投递状态过滤能分开", reason)
            return
        }
        defer { deleteSession(client: client, sessionName: fixture.sessionName) }

        runner.check("收件箱：回执原文读回来一字不差") {
            try checkReceiptIntact(client: client, fixture: fixture)
        }
        runner.check("收件箱：与 CAO 的 inbox 数据一致") {
            try checkMatchesCAO(client: client, fixture: fixture)
        }
        runner.check("收件箱：按投递状态过滤能分开") {
            try checkStatusFilter(client: client, fixture: fixture)
        }
    }

    // MARK: - 已读/未读的账本

    /// 已读状态：没读过的算未读；读过之后记进 App 状态，重新加载还是已读。
    private static func checkReadLedger() throws {
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let suite = "museloop-ticket20-check-" + pid
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-ticket20-check-" + pid, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("app-state.json")
        defer {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults().removePersistentDomain(forName: suite)
        }

        let store = AppStateStore(fileURL: fileURL, defaults: UserDefaults(suiteName: suite))
        let messageID = "2001"
        try require(
            !store.load().readInboxMessageIDSet.contains(messageID),
            "刚建好的 App 状态里不该有读过的消息"
        )
        store.recordInboxRead(messageIDs: [messageID])
        try require(
            store.load().readInboxMessageIDSet.contains(messageID),
            "读过之后 App 状态里没有这条消息"
        )
        // 再读一次（模拟 App 重开）：还是已读。
        let reopened = AppStateStore(fileURL: fileURL, defaults: UserDefaults(suiteName: suite))
        try require(
            reopened.load().readInboxMessageIDSet.contains(messageID),
            "App 重开后读过的消息又变回未读了"
        )
        // 重复记不会重复计数。
        reopened.recordInboxRead(messageIDs: [messageID])
        try requireEqual(
            reopened.load().readInboxMessageIDSet.count,
            1,
            "重复标记同一条消息后的已读条数"
        )
        print("      · 未读→已读→重开仍是已读，都落在 App 状态里")
    }

    // MARK: - 真链路

    /// 建夹具：真建一个 session（名字带进程号），真往它的 inbox 发一条回执。
    private static func makeFixture(client: CAOClient) -> (fixture: Fixture?, failure: String?) {
        let catalog = CAOAgentCatalogClient(client: client)
        guard let profile = (try? catalog.fetchProfiles())?.first(where: { $0.loadable }),
              let provider = (try? catalog.fetchProviders())?.first(where: { $0.installed }) else {
            return (nil, "本机没有装好的 profile 或 provider")
        }
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let sessionName = "museloop-ticket20-check-" + pid
        let creator = CAOSessionCreator(client: client)
        let created: CAOCreatedSession
        do {
            created = try creator.create(
                CAOSessionCreateRequest(
                    agentProfile: profile.name,
                    provider: provider.name,
                    sessionName: sessionName
                )
            )
        } catch {
            return (nil, "建不出真 session：" + describe(error))
        }

        var fixture = Fixture()
        fixture.sessionName = created.sessionName
        fixture.terminalID = created.terminalID
        // 一份真的回执：改了哪些文件、怎么自测的，多行、带标点。
        fixture.receipt = """
        票 #20 收件箱与回执
        改动文件：app/Sources/MuseLoopKit/Backend/CAOInbox.swift、app/Sources/MuseLoop/InboxView.swift
        自测：swift run --package-path app --scratch-path .build MuseLoopChecks --inbox
        结果：全部通过（真实 cao-server）
        """
        do {
            let sent = try CAOInboxClient(client: client).send(
                message: fixture.receipt,
                toReceiverID: created.terminalID
            )
            guard sent.success else {
                return (nil, "消息没投递成功：" + (sent.error ?? sent.delivery))
            }
            fixture.messageID = sent.messageID ?? ""
        } catch {
            return (nil, "发 inbox 消息失败：" + describe(error))
        }
        return (fixture, nil)
    }

    /// 验收标准 1：回执内容完整显示。读回来的正文与发出去的一字不差。
    private static func checkReceiptIntact(client: CAOClient, fixture: Fixture) throws {
        let messages = try CAOInboxClient(client: client).fetchMessages(terminalID: fixture.terminalID)
        let found = messages.first { $0.id == fixture.messageID }
        try require(found != nil, "发出去的消息不在收件箱里（消息标识 " + fixture.messageID + "）")
        guard let message = found else { return }
        try requireEqual(message.message, fixture.receipt, "回执正文")
        // 多行回执一行都不能少。
        try require(
            message.message.split(separator: "\n", omittingEmptySubsequences: false).count
                == fixture.receipt.split(separator: "\n", omittingEmptySubsequences: false).count,
            "回执正文少了几行"
        )
        try requireEqual(message.senderID, "ui", "回执的发送方")
        try requireEqual(message.receiverID, fixture.terminalID, "回执的接收方")
        print("      · 回执原文 " + String(fixture.receipt.count) + " 个字符一字不差地读回来了")
    }

    /// 验收标准 3：与 CAO 的 inbox 数据一致。
    private static func checkMatchesCAO(client: CAOClient, fixture: Fixture) throws {
        // 直接问 CAO 要一份原始的（带查询参数，要用 URLComponents 拼）。
        var components = URLComponents(
            url: client.url(for: "/terminals/" + fixture.terminalID + "/inbox/messages"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "order", value: "desc")
        ]
        guard let url = components?.url else {
            throw CheckFailure("拼不出收件箱的请求地址")
        }
        let raw = try client.request(method: "GET", url: url).jsonArray ?? []
        let ours = try CAOInboxClient(client: client).fetchMessages(terminalID: fixture.terminalID, limit: 100)
        try requireEqual(ours.count, raw.count, "收件箱里的消息条数")
        for row in raw {
            let id = CAOInboxMessage.string(from: row["id"]) ?? ""
            guard let mine = ours.first(where: { $0.id == id }) else {
                throw CheckFailure("CAO 有消息 " + id + "，App 侧没有")
            }
            try requireEqual(mine.message, row["message"] as? String ?? "", "消息 " + id + " 的正文")
            try requireEqual(mine.senderID, row["sender_id"] as? String ?? "", "消息 " + id + " 的发送方")
            try requireEqual(mine.receiverID, row["receiver_id"] as? String ?? "", "消息 " + id + " 的接收方")
            try requireEqual(
                mine.status.rawValue,
                (row["status"] as? String ?? "").lowercased(),
                "消息 " + id + " 的投递状态"
            )
        }
        print("      · 与 CAO 的 inbox 数据一致：" + String(raw.count) + " 条消息逐条对得上")
    }

    /// 投递状态过滤：能按状态把消息分开。
    private static func checkStatusFilter(client: CAOClient, fixture: Fixture) throws {
        let inbox = CAOInboxClient(client: client)
        let all = try inbox.fetchMessages(terminalID: fixture.terminalID, limit: 100)
        guard let target = all.first(where: { $0.id == fixture.messageID }) else {
            throw CheckFailure("收件箱里找不到刚发的那条消息")
        }
        let sameStatus = try inbox.fetchMessages(
            terminalID: fixture.terminalID,
            limit: 100,
            status: target.status
        )
        try require(
            sameStatus.contains { $0.id == fixture.messageID },
            "按状态 " + target.status.rawValue + " 过滤时把这条消息滤掉了"
        )
        for other in CAOInboxStatus.allCases where other != target.status {
            let others = try inbox.fetchMessages(terminalID: fixture.terminalID, limit: 100, status: other)
            try require(
                !others.contains { $0.id == fixture.messageID },
                "状态是 " + target.status.rawValue + " 的消息出现在 " + other.rawValue + " 的过滤结果里"
            )
        }
        print("      · 按投递状态过滤能分开（这条消息是 " + target.status.displayName + "）")
    }

    // MARK: - 辅助

    /// 用完的 session 删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
