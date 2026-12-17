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

    private let listClient: CAOSessionListClient
    private var timer: Timer?

    /// 自动刷新间隔。列表要能看出新建与结束的 terminal，所以定时重读。
    private let refreshInterval: TimeInterval

    init(
        listClient: CAOSessionListClient = CAOSessionListClient(),
        refreshInterval: TimeInterval = 5
    ) {
        self.listClient = listClient
        self.refreshInterval = refreshInterval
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
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let snapshot = try client.fetchSnapshot()
                DispatchQueue.main.async {
                    self?.apply(snapshot: snapshot)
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

