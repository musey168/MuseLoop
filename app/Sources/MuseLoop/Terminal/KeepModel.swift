import Foundation
import Combine
import MuseLoopKit

/// 界面上的「保活」开关：控制一个 terminal 的 keep。
///
/// keep 是 herdr-core 的能力（terminal.keep）：进程被信号打死这类「丢失」后，
/// 同一个 terminal 会原地重启一个 shell；正常退出或显式 kill 是终态。
///
/// 两种 terminal 都支持：
/// - 模板起的 terminal：直接按 hc 地址设置；
/// - CAO 的 terminal：先用终端映射反查 hc 地址再设置。
@MainActor
final class KeepModel: ObservableObject {
    /// 要控制哪个 terminal。
    enum Target {
        /// 模板起的 terminal：herdr-core 地址。
        case hcAddress(String)
        /// CAO 的 terminal：CAO 标识（8 位十六进制）。
        case caoTerminalID(String)
    }

    /// 现在是不是开着 keep。
    @Published private(set) var isOn: Bool
    /// 正在设置。
    @Published private(set) var isWorking = false
    /// 出错时的说明（人话）。
    @Published private(set) var errorMessage: String?

    private let target: Target
    private let hcClient: HCClient
    private let keepController: TerminalKeepController

    init(
        target: Target,
        initialKeep: Bool = false,
        hcClient: HCClient = HCClient.fromEnvironment(),
        keepController: TerminalKeepController? = nil
    ) {
        self.target = target
        self.isOn = initialKeep
        self.hcClient = hcClient
        self.keepController = keepController ?? TerminalKeepController(hcClient: hcClient)
    }

    /// 读一次现在的 keep 状态。
    ///
    /// 界面刚打开时不知道对方是开是关，先读一次真实值再让用户点。
    func refresh() {
        let target = self.target
        let hcClient = self.hcClient
        let controller = self.keepController
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let enabled: Bool?
            do {
                switch target {
                case .hcAddress(let address):
                    enabled = try hcClient.terminalGet(address).keep
                case .caoTerminalID(let identifier):
                    enabled = try controller.keepEnabled(caoTerminalID: identifier)
                }
            } catch {
                enabled = nil
            }
            DispatchQueue.main.async {
                if let enabled {
                    self?.isOn = enabled
                }
            }
        }
    }

    /// 打开或关闭 keep。
    func setKeep(_ on: Bool) {
        isWorking = true
        errorMessage = nil
        let target = self.target
        let hcClient = self.hcClient
        let controller = self.keepController
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                switch target {
                case .hcAddress(let address):
                    _ = try hcClient.setKeep(address, keep: on)
                case .caoTerminalID(let identifier):
                    _ = try controller.setKeep(caoTerminalID: identifier, keep: on)
                }
                DispatchQueue.main.async {
                    self?.isOn = on
                    self?.isWorking = false
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isWorking = false
                    self?.errorMessage = KeepModel.describe(error)
                }
            }
        }
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let operationError = error as? OperationError { return operationError.description }
        if let rpcError = error as? HCRPCError { return rpcError.description }
        return String(describing: error)
    }
}
