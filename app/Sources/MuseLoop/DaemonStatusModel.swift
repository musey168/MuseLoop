import Foundation
import Combine
import MuseLoopKit

/// 界面上 daemon 状态的数据源：定时探活，出问题时可以手动重新拉起。
@MainActor
final class DaemonStatusModel: ObservableObject {
    /// 各 daemon 的最新状态。
    @Published private(set) var states: [DaemonState] = []
    /// 正在做拉起/重启这类动作。
    @Published private(set) var isWorking = false
    /// 最近一次操作的结果说明（成功或失败都写这里）。
    @Published private(set) var lastActionMessage: String?

    private let supervisor: DaemonSupervisor
    private var timer: Timer?

    init(supervisor: DaemonSupervisor = DaemonSupervisor(specs: MuseLoopDaemons.defaultSpecs())) {
        self.supervisor = supervisor
    }

    /// 界面上用的提示文案；全部健康时为 nil。
    var alertMessage: String? {
        DaemonAlert.message(for: states)
    }

    /// App 启动时调用：没跑就拉起（自带运行时，全新用户开机即用），已经在跑的不动。
    ///
    /// C 端产品不能假设用户机器上装过 CAO / herdr-core（用户 2026-12-18）。
    func bootstrap() {
        if states.isEmpty {
            states = supervisor.ensureRunning()
        }
        startTimer()
    }

    /// 定时探活。
    func refresh() {
        states = supervisor.refresh()
    }

    /// 手动重新拉起某个 daemon。
    func restart(_ id: DaemonID) {
        guard let spec = supervisor.managedSpecs.first(where: { $0.id == id }) else { return }
        isWorking = true
        defer { isWorking = false }
        let result = supervisor.restart(spec)
        states = supervisor.refresh()
        lastActionMessage = result.status == .healthy
            ? "\(result.displayName) 已重新拉起"
            : "\(result.displayName) 重新拉起失败：\(result.detail)"
    }

    /// 停止定时探活（App 退出时调用）。
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func startTimer() {
        stop()
        let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        timer.tolerance = 1
        self.timer = timer
    }
}
