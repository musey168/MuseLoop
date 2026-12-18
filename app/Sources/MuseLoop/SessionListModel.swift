import Foundation
import Combine
import MuseLoopKit

/// 界面上「CAO session 与 terminal 列表」的数据源。
///
/// 读的是 CAO 的接口，状态直接用 CAO 给的 status（它源自 herdr-core 的原生状态），
/// 不解析屏幕内容。定时刷新 + 手动刷新都能拿到新建与结束的 terminal。
@MainActor
final class SessionListModel: ObservableObject {
    /// 最近一次读到的快照。
    @Published private(set) var snapshot: CAOSessionListSnapshot?
    /// 最近一次失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 最近一次的终端映射（票 #44）。hc 读不到时是 nil，列表退回 CAO 的原始列表。
    @Published private(set) var map: TerminalMapResult?
    /// 读映射失败时的说明（人话）。CAO 列表本身不受影响。
    @Published private(set) var mapErrorMessage: String?
    /// 每个 terminal 的未读消息数（票 #20）。
    ///
    /// 票 #48：值是「条数 + 这个数可不可信」：读不到时是 .unknown，
    /// 不能当成 0 条（那是把「不知道」说成「没有」）。
    @Published private(set) var inboxUnread: [String: CAOInboxUnread] = [:]

    /// 正在删除的 session 名（删除中禁用按钮，不让连点两次）。
    @Published private(set) var deletingSessionName: String?
    /// 最近一次动作的结果说明（人话）。例如「已删除 session cao-x」。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的说明（人话）。
    @Published private(set) var actionErrorMessage: String?
    /// 改 agent 描述失败时的说明（人话）。
    @Published private(set) var descriptionErrorMessage: String?

    private let listClient: CAOSessionListClient
    /// 删除 session 的数据源（票 #54 之后的 B8：DELETE /sessions/{name}）。
    private let deleteClient: CAOSessionDeleteClient
    /// 改单个 agent 描述的数据源（B8：PATCH /terminals/{id}/description）。
    private let descriptionClient: CAOAgentDescriptionClient
    /// 终端映射的数据源。缺省连真实的 cao-server 与真实的 hc。
    private let mapClient: TerminalMapClient?
    /// 收件箱的数据源（票 #20）：数未读消息。
    private let inboxClient: CAOInboxClient
    /// App 状态：记着哪些 inbox 消息读过了。
    private let stateStore: AppStateStore
    private var timer: Timer?
    /// 上次数未读的时间（未读数不需要 5 秒一跳，按这个间隔读就够了）。
    private var lastInboxUnreadRefresh: Date?
    /// 未读数的刷新间隔（秒）。
    private let inboxUnreadInterval: TimeInterval

    /// 自动刷新间隔。列表要能看出新建与结束的 terminal，所以定时重读。
    private let refreshInterval: TimeInterval

    init(
        listClient: CAOSessionListClient = CAOSessionListClient(),
        mapClient: TerminalMapClient? = TerminalMapClient(),
        inboxClient: CAOInboxClient = CAOInboxClient(),
        stateStore: AppStateStore = AppStateStore(),
        deleteClient: CAOSessionDeleteClient = CAOSessionDeleteClient(),
        descriptionClient: CAOAgentDescriptionClient = CAOAgentDescriptionClient(),
        refreshInterval: TimeInterval = 5,
        inboxUnreadInterval: TimeInterval = 15
    ) {
        self.listClient = listClient
        self.deleteClient = deleteClient
        self.descriptionClient = descriptionClient
        self.mapClient = mapClient
        self.inboxClient = inboxClient
        self.stateStore = stateStore
        self.refreshInterval = refreshInterval
        self.inboxUnreadInterval = inboxUnreadInterval
    }

    /// 界面要显示的行：一个 terminal 一行。
    ///
    /// 有映射时用映射的结果（身份是 CAO 的 terminal 标识，状态以 CAO 为准）；
    /// 没有映射时退回 CAO 的原始 terminal 列表，界面上仍然一个 terminal 一行。
    var displayTerminals: [MappedTerminal] {
        if let map {
            return map.terminals
        }
        return snapshot?.terminals.map { MappedTerminal(caoTerminal: $0) } ?? []
    }

    /// 映射里冒出来的问题（映射错位在这里露出来）。
    var mapAnomalies: [TerminalMapAnomaly] {
        map?.anomalies ?? []
    }

    /// 某个 CAO session 名下的行。
    func displayTerminals(inSession name: String) -> [MappedTerminal] {
        displayTerminals.filter { $0.sessionName == name }
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: CAOSessionListState {
        CAOSessionListState.resolve(
            snapshot: snapshot,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 进入界面时调用：先读一次，然后开始定时刷新。
    func start() {
        refresh()
        startTimer()
    }

    /// 停止定时刷新（退出时调用）。
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 手动刷新：重新读一遍 CAO，读完更新界面。
    func refresh() {
        isLoading = true
        let client = listClient
        let mapper = mapClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let snapshot = try client.fetchSnapshot()
                // 映射单独读：hc 读不到也不影响 CAO 的列表与状态。
                let map = try? mapper?.fetchMap()
                DispatchQueue.main.async {
                    self?.apply(snapshot: snapshot)
                    self?.apply(map: map)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 读到新快照。
    private func apply(snapshot: CAOSessionListSnapshot) {
        self.snapshot = snapshot
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        refreshInboxUnread()
        Logger.shared.log(
            .info,
            "session.list.refreshed",
            L10n.s("Read the CAO session and terminal list"),
            fields: [
                "subject": "cao-server",
                "sessions": String(snapshot.sessions.count),
                "terminals": String(snapshot.terminals.count)
            ]
        )
        if let map {
            Logger.shared.log(
                .info,
                "terminal.map.refreshed",
                L10n.s("CAO terminal to herdr-core terminal mapping is complete"),
                fields: [
                    "subject": "terminal-map",
                    "terminals": String(map.terminals.count),
                    "mapped": String(map.mappedTerminals.count),
                    "anomalies": String(map.anomalies.count)
                ]
            )
        }
    }

    /// 数一遍各 terminal 的未读消息数（票 #20）。
    ///
    /// 未读 = CAO 的 inbox 里有、但用户在 App 里还没点开过的消息。
    /// 默认按 15 秒的间隔读（列表本身是 5 秒一跳，未读数不用那么密）。
    /// - Parameter force: true 时忽略间隔立刻读（用户在收件箱里点过消息后要马上更新角标）。
    func refreshInboxUnread(force: Bool = false) {
        let now = Date()
        if !force, let last = lastInboxUnreadRefresh,
           now.timeIntervalSince(last) < inboxUnreadInterval {
            return
        }
        lastInboxUnreadRefresh = now
        let terminalIDs = displayTerminals.map { $0.caoTerminalID }
        guard !terminalIDs.isEmpty else {
            inboxUnread = [:]
            return
        }
        let client = inboxClient
        let readIDs = stateStore.load().readInboxMessageIDSet
        Task { [weak self] in
            var counts: [String: CAOInboxUnread] = [:]
            for terminalID in terminalIDs {
                // 读不到就记成「读不到」，不能当成 0 条（票 #48）。
                let unread = await Task.detached {
                    client.fetchUnread(terminalID: terminalID, readMessageIDs: readIDs)
                }.value
                counts[terminalID] = unread
            }
            await MainActor.run {
                self?.inboxUnread = counts
            }
        }
    }

    /// 读到终端映射（票 #44）。
    private func apply(map: TerminalMapResult?) {
        self.map = map
        self.mapErrorMessage = map == nil ? L10n.s("The herdr-core terminal list was not read, so it has no hc address yet") : nil
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        self.isLoading = false
        let message = Self.describe(error)
        self.errorMessage = message
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "session.list.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "session.list.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "session.list.failed",
                L10n.s("Failed to read the CAO session list: ") + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    // MARK: - B8：删除 session、改单个 agent 的描述

    /// 删除一个 CAO session。
    ///
    /// 删除会连这个 session 名下的所有 terminal 一起拆掉（不可撤销），
    /// 所以界面上必须先弹确认框把会没的 terminal 列出来再调用这里。
    ///
    /// 删完会重读列表：服务端对一个本来就不存在的 session 也回 200，
    /// 「列表里还有没有」才是判断依据。
    func deleteSession(name: String) {
        guard deletingSessionName == nil else { return }
        deletingSessionName = name
        actionMessage = nil
        actionErrorMessage = nil
        let client = deleteClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let outcome = try client.deleteSession(name: name)
                DispatchQueue.main.async {
                    self?.deletingSessionName = nil
                    self?.actionMessage = outcome.summary
                    // 409 不是失败，是「收尾推迟」：记一条 warn 便于事后追。
                    if outcome.cleanupDeferred {
                        Logger.shared.log(
                            .warn,
                            "session.delete.deferred",
                            "session " + name + L10n.s(" deleted, cleanup did not finish"),
                            fields: [
                                "subject": "cao-server",
                                "session": name,
                                "reason": outcome.deferredReason ?? ""
                            ]
                        )
                    }
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.deletingSessionName = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Deleted session ") + name, error: error)
                }
            }
        }
    }

    /// 改一个 terminal 的描述（CAO 的 AgentDescription）。
    ///
    /// 这个描述说的是**这个 agent 实例**在干什么，
    /// 跟 profile 的职责说明不是一回事，界面上要分开标注。
    func updateDescription(terminalID: String, description: String?) {
        descriptionErrorMessage = nil
        let client = descriptionClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let saved = try client.updateDescription(terminalID: terminalID, description: description)
                DispatchQueue.main.async {
                    self?.applyDescription(saved, terminalID: terminalID)
                    self?.actionMessage = L10n.s("Updated ") + String(terminalID.prefix(8)) + L10n.s(" description")
                }
            } catch {
                DispatchQueue.main.async {
                    self?.descriptionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Change agent description ") + terminalID, error: error)
                }
            }
        }
    }

    /// 把服务端存下来的描述写回本地快照（不用等下一次刷新）。
    private func applyDescription(_ description: String?, terminalID: String) {
        guard let snapshot else { return }
        let terminals = snapshot.terminals.map { terminal in
            guard terminal.id == terminalID else { return terminal }
            return CAOTerminalSummary(
                id: terminal.id,
                sessionName: terminal.sessionName,
                windowName: terminal.windowName,
                provider: terminal.provider,
                agentProfile: terminal.agentProfile,
                description: description,
                model: terminal.model,
                workingDirectory: terminal.workingDirectory,
                lastActive: terminal.lastActive,
                pendingInboxCount: terminal.pendingInboxCount,
                status: terminal.status
            )
        }
        self.snapshot = CAOSessionListSnapshot(sessions: snapshot.sessions, terminals: terminals)
    }

    /// 记一次失败。错误走既有日志通道，成功失败都带请求 ID。
    private func logFailure(action: String, error: Error) {
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "session.action.failed",
                fields: ["subject": "cao-server", "action": action]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "session.action.failed",
                fields: [
                    "subject": "cao-server",
                    "action": action,
                    "status_code": String(caoError.statusCode ?? -1)
                ]
            )
        } else {
            Logger.shared.log(
                .error,
                "session.action.failed",
                action + L10n.s("Failed: ") + Self.describe(error),
                fields: ["subject": "cao-server", "action": action]
            )
        }
    }

    private func startTimer() {
        stop()
        let timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        timer.tolerance = 1
        self.timer = timer
    }
}

