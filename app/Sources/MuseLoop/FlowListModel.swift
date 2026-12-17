import Foundation
import Combine
import MuseLoopKit

/// 界面上「flow 列表」的数据源。
///
/// 读的是 CAO 的接口：GET /flows 拿所有 flow；启用、停用、立即运行各有各的路由。
@MainActor
final class FlowListModel: ObservableObject {
    /// 最近一次读到的 flow 列表。
    @Published private(set) var flows: [CAOFlow] = []
    /// 最近一次读失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 最近一次动作（启用/停用/立即运行）的结果说明。成功与失败都写这里。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的原因（人话）。有值就是失败。
    @Published private(set) var actionErrorMessage: String?
    /// 正在操作的那个 flow 名。非空表示这个 flow 正在被操作。
    @Published private(set) var actingFlowName: String?
    /// 最近一次立即运行的 flow 名。
    @Published private(set) var lastRunFlowName: String?

    private let flowClient: CAOFlowListClient
    private var timer: Timer?

    /// 自动刷新间隔。flow 的启用状态与上次运行时间会自己变，定时重读才看得出变化。
    private let refreshInterval: TimeInterval

    init(
        flowClient: CAOFlowListClient = CAOFlowListClient(),
        refreshInterval: TimeInterval = 5
    ) {
        self.flowClient = flowClient
        self.refreshInterval = refreshInterval
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: CAOFlowListState {
        CAOFlowListState.resolve(
            flows: flows.isEmpty && lastUpdated == nil ? nil : flows,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 进入界面时调用：先读一次，然后开始定时刷新。
    func start() {
        refresh()
        startTimer()
    }

    /// 停止定时刷新。
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 手动刷新：重新读一遍 CAO。
    func refresh() {
        isLoading = true
        let client = flowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let flows = try client.fetchFlows()
                DispatchQueue.main.async {
                    self?.apply(flows: flows)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 启用一个 flow。
    func enable(flowName: String) {
        perform(flowName: flowName, action: "启用") { client in
            try client.enableFlow(name: flowName)
            return "已启用 " + flowName
        }
    }

    /// 停用一个 flow。
    func disable(flowName: String) {
        perform(flowName: flowName, action: "停用") { client in
            try client.disableFlow(name: flowName)
            return "已停用 " + flowName
        }
    }

    /// 立即运行一个 flow。
    ///
    /// 这一步会真起一个 agent 流程（CAO 建一个 cao-flow-&lt;name&gt; 的 CAO session），
    /// 所以要等服务端把 provider 初始化完，可能要等几十秒。
    func runNow(flowName: String) {
        perform(flowName: flowName, action: "立即运行") { client in
            let executed = try client.runFlow(name: flowName)
            return executed ? "已立即运行 " + flowName : "CAO 说这次没真跑（executed=false）：" + flowName
        }
    }

    /// 跑一个动作，成功后刷新列表，失败时原因原样显示。
    private func perform(
        flowName: String,
        action: String,
        _ body: @escaping (CAOFlowListClient) throws -> String
    ) {
        guard actingFlowName == nil else { return }
        actingFlowName = flowName
        actionMessage = nil
        actionErrorMessage = nil
        let client = flowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let message = try body(client)
                DispatchQueue.main.async {
                    self?.actingFlowName = nil
                    if action == "立即运行" {
                        self?.lastRunFlowName = flowName
                    }
                    self?.actionMessage = message
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.actingFlowName = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: action, error: error)
                }
            }
        }
    }

    /// 读到新的列表。
    private func apply(flows: [CAOFlow]) {
        self.flows = flows
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "flow.list.refreshed",
            "读到 CAO flow 列表",
            fields: [
                "subject": "cao-server",
                "flows": String(flows.count)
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
                event: "flow.list.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "flow.list.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "flow.list.failed",
                "读取 CAO flow 列表失败：" + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 动作失败：把原因写进日志（界面上给 actionErrorMessage）。
    private func logFailure(action: String, error: Error) {
        Logger.shared.log(
            .error,
            "flow.action.failed",
            action + "失败：" + Self.describe(error),
            fields: ["subject": "cao-server", "action": action]
        )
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
