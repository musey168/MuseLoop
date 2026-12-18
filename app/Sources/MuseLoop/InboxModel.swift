import Foundation
import Combine
import MuseLoopKit

/// 收件箱界面的数据源（票 #20）。
///
/// 数据来源：CAO 的 inbox 接口（`GET /terminals/{id}/inbox/messages`）。
/// worker 的回执原文、投递状态、发送方都在这里，App 不自己存正文。
///
/// 已读/未读：CAO 的 inbox 里没有「已读」字段（后端只记投递状态），
/// 所以「读过」记在 App 状态里（AppState.readInboxMessageIDs）：
/// 用户点开一条消息就算读过了，未读数 = CAO 里的消息数减去读过的条数。
@MainActor
final class InboxModel: ObservableObject {
    /// 收件箱的过滤条件。
    enum Filter: String, CaseIterable, Identifiable {
        /// 全部。
        case all
        /// 未读。
        case unread
        /// 待投递。
        case pending
        /// 已送达。
        case delivered
        /// 投递失败。
        case failed

        var id: String { rawValue }

        /// 标签上的中文名。
        var title: String {
            switch self {
            case .all: return L10n.s("All")
            case .unread: return L10n.s("Unread")
            case .pending: return L10n.s("Pending delivery")
            case .delivered: return L10n.s("Delivered")
            case .failed: return L10n.s("Failed")
            }
        }
    }

    /// 收件箱属于哪个 terminal。
    let terminalID: String
    /// 读到的消息（新的一条在前）。
    @Published private(set) var messages: [CAOInboxMessage] = []
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 读失败时的说明（人话）。
    @Published private(set) var errorMessage: String?
    /// 当前的过滤条件。
    @Published var filter: Filter = .all
    /// 要手动发出去的消息。
    @Published var sendText: String = ""
    /// 正在发。
    @Published private(set) var isSending = false
    /// 发消息的结果。
    @Published private(set) var sendResult: CAOInboxSendResult?
    /// 发失败的说明（人话）。
    @Published private(set) var sendErrorMessage: String?

    private let inboxClient: CAOInboxClient
    private let stateStore: AppStateStore
    /// 读过的消息标识（来自 App 状态）。
    private var readIDs: Set<String>
    private var timer: Timer?

    init(
        terminalID: String,
        inboxClient: CAOInboxClient = CAOInboxClient(),
        stateStore: AppStateStore = AppStateStore()
    ) {
        self.terminalID = terminalID
        self.inboxClient = inboxClient
        self.stateStore = stateStore
        self.readIDs = stateStore.load().readInboxMessageIDSet
    }

    // MARK: - 读

    /// 读一遍收件箱。
    func load() {
        isLoading = true
        let client = inboxClient
        let terminalID = self.terminalID
        Task { [weak self] in
            do {
                let fetched = try await Task.detached { try client.fetchSnapshot(terminalID: terminalID) }.value
                await MainActor.run { self?.apply(messages: fetched.messages) }
            } catch {
                await MainActor.run { self?.apply(error: error) }
            }
        }
    }

    /// 定时重读（CAO Web UI 的收件箱也是 5 秒一跳）。
    func startAutoRefresh(interval: TimeInterval = 5) {
        stopAutoRefresh()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.load()
            }
        }
        timer.tolerance = 1
        self.timer = timer
    }

    /// 停掉定时重读。
    func stopAutoRefresh() {
        timer?.invalidate()
        timer = nil
    }

    /// 读到新消息。
    private func apply(messages: [CAOInboxMessage]) {
        self.messages = messages
        self.errorMessage = nil
        self.isLoading = false
        Logger.shared.log(
            .info,
            "inbox.refreshed",
            L10n.s("Read the inbox message"),
            fields: [
                "subject": terminalID,
                "messages": String(messages.count),
                "unread": String(unreadCount)
            ]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        isLoading = false
        let message = Self.describe(error)
        errorMessage = message
        Logger.shared.log(
            .error,
            "inbox.read_failed",
            L10n.s("Failed to read the inbox: ") + message,
            fields: ["subject": terminalID]
        )
    }

    // MARK: - 已读/未读

    /// 这条消息读过没有。
    func isRead(_ message: CAOInboxMessage) -> Bool {
        readIDs.contains(message.id)
    }

    /// 未读条数：CAO 里有、但还没点开过的消息。
    var unreadCount: Int {
        messages.filter { !isRead($0) }.count
    }

    /// 点开一条消息 = 读过了。读过的事实写回 App 状态。
    func markRead(_ message: CAOInboxMessage) {
        guard !readIDs.contains(message.id) else { return }
        readIDs.insert(message.id)
        stateStore.recordInboxRead(messageIDs: [message.id])
        Logger.shared.log(
            .info,
            "inbox.message.read",
            L10n.s("Mark one inbox message as read"),
            fields: ["subject": terminalID, "message": message.id]
        )
    }

    /// 把当前所有消息标成已读（界面上「全部已读」按钮）。
    func markAllRead() {
        let ids = messages.map { $0.id }.filter { !readIDs.contains($0) }
        guard !ids.isEmpty else { return }
        readIDs.formUnion(ids)
        stateStore.recordInboxRead(messageIDs: ids)
    }

    // MARK: - 界面要显示的消息

    /// 按过滤条件筛出来的消息。
    var visibleMessages: [CAOInboxMessage] {
        switch filter {
        case .all:
            return messages
        case .unread:
            return messages.filter { !isRead($0) }
        case .pending:
            return messages.filter { $0.status == .pending }
        case .delivered:
            return messages.filter { $0.status == .delivered }
        case .failed:
            return messages.filter { $0.status == .failed }
        }
    }

    // MARK: - 手动发消息

    /// 能不能发：有文字、不在发送中。
    var canSend: Bool {
        !isSending && !sendText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 往这个 terminal 的 inbox 发一条消息。
    func send() {
        guard canSend else { return }
        let text = sendText
        let terminalID = self.terminalID
        let client = inboxClient
        isSending = true
        sendErrorMessage = nil
        sendResult = nil
        Task { [weak self] in
            do {
                let result = try await Task.detached {
                    try client.send(message: text, toReceiverID: terminalID)
                }.value
                await MainActor.run {
                    self?.isSending = false
                    self?.sendResult = result
                    if result.success {
                        self?.sendText = ""
                        self?.load()
                    } else {
                        self?.sendErrorMessage = result.error ?? L10n.s("Delivery failed (") + result.delivery + L10n.s(") #2")
                    }
                }
            } catch {
                await MainActor.run {
                    self?.isSending = false
                    self?.sendErrorMessage = Self.describe(error)
                }
            }
        }
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
