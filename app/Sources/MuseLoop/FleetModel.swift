import Foundation
import Combine
import MuseLoopKit

/// 界面上「fleet 概况与 worker 列表」的数据源。
///
/// 读的是 CAO 的 fleet 路由：GET /fleet/status 拿概况，GET /fleet/workers 拿 worker 列表。
/// 两个路由都是只读的，fleet 不可用时（最常见是本机没部署 fleet，cao-server 回 503）
/// 界面显示服务端自己的说明，不显示空白。
@MainActor
final class FleetModel: ObservableObject {
    /// 最近一次读到的快照。
    @Published private(set) var snapshot: CAOFleetSnapshot?
    /// 最近一次失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 连已经结算的租约一起列出来（对应 cao worker list --all）。
    @Published var includeSettled: Bool = false {
        didSet {
            guard includeSettled != oldValue else { return }
            refresh()
        }
    }

    private let fleetClient: CAOFleetClient
    private var timer: Timer?

    /// 自动刷新间隔。fleet 的租约状态会自己变，定时重读才看得出变化。
    private let refreshInterval: TimeInterval

    init(
        fleetClient: CAOFleetClient = CAOFleetClient(),
        refreshInterval: TimeInterval = 10
    ) {
        self.fleetClient = fleetClient
        self.refreshInterval = refreshInterval
    }

    /// 界面状态：加载中 / 错误态 / 内容态。
    var state: CAOFleetState {
        CAOFleetState.resolve(
            snapshot: snapshot,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// fleet 概况。还没读到就是 nil。
    var status: CAOFleetStatus? {
        snapshot?.status
    }

    /// worker 列表。还没读到就是空数组（界面据此显示「没有 worker」，不是空白）。
    var workers: [CAOFleetWorker] {
        snapshot?.workers ?? []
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

    /// 手动刷新：重新读一遍 fleet。
    func refresh() {
        isLoading = true
        let client = fleetClient
        let includeSettled = includeSettled
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let snapshot = try client.fetchSnapshot(includeSettled: includeSettled)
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
    private func apply(snapshot: CAOFleetSnapshot) {
        self.snapshot = snapshot
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "fleet.refreshed",
            L10n.s("Read the fleet overview and worker list"),
            fields: [
                "subject": "cao-server",
                "live": String(snapshot.status.live),
                "workers": String(snapshot.workers.count)
            ]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        self.isLoading = false
        let message = CAOFleetMessage.describe(error)
        self.errorMessage = message
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "fleet.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "fleet.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "fleet.failed",
                L10n.s("Failed to read the fleet overview: ") + message,
                fields: ["subject": "cao-server"]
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
