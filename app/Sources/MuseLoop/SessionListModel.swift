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

    private let listClient: CAOSessionListClient
    /// 终端映射的数据源。缺省连真实的 cao-server 与真实的 hc。
    private let mapClient: TerminalMapClient?
    private var timer: Timer?

    /// 自动刷新间隔。列表要能看出新建与结束的 terminal，所以定时重读。
    private let refreshInterval: TimeInterval

    init(
        listClient: CAOSessionListClient = CAOSessionListClient(),
        mapClient: TerminalMapClient? = TerminalMapClient(),
        refreshInterval: TimeInterval = 5
    ) {
        self.listClient = listClient
        self.mapClient = mapClient
        self.refreshInterval = refreshInterval
    }

    /// 界面要显示的行：一个 terminal 一行。
    ///
    /// 有映射时用映射的结果（身份是 CAO 的 terminal 标识，状态以 CAO 为准）；
    /// 没有映射时退回 CAO 的原始 terminal 列表，界面上仍然一个 terminal 一行。
    var displayTerminals: [MappedTerminal] {
        if let map {
            return map.terminals
        }
        return snapshot?.terminals.map { terminal in
            MappedTerminal(
                caoTerminalID: terminal.id,
                sessionName: terminal.sessionName,
                windowName: terminal.windowName,
                agentProfile: terminal.agentProfile,
                provider: terminal.provider,
                description: terminal.description,
                status: terminal.status
            )
        } ?? []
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
        Logger.shared.log(
            .info,
            "session.list.refreshed",
            "读到 CAO session 与 terminal 列表",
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
                "CAO terminal 与 herdr-core terminal 映射完成",
                fields: [
                    "subject": "terminal-map",
                    "terminals": String(map.terminals.count),
                    "mapped": String(map.mappedTerminals.count),
                    "anomalies": String(map.anomalies.count)
                ]
            )
        }
    }

    /// 读到终端映射（票 #44）。
    private func apply(map: TerminalMapResult?) {
        self.map = map
        self.mapErrorMessage = map == nil ? "没读到 herdr-core 的 terminal 列表，列表里暂时没有 hc 地址" : nil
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
                "读取 CAO session 列表失败：" + message,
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

