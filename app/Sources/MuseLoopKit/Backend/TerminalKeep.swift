import Foundation

/// keep 控制：让一个 terminal 在「丢失」之后原地恢复。
///
/// keep 是 herdr-core 的能力（terminal.keep）：
/// - 进程被信号打死这类丢失，会在同一个 terminal 里重启一个 shell；
/// - 正常退出或显式 kill 是终态，不会恢复。
///
/// CAO 的 terminal 标识与 herdr-core 的地址是两套 id，所以这里先用
/// 票 #44 的终端映射按标签反查地址，再调 terminal.keep。
public struct TerminalKeepController {
    /// 终端映射：CAO 标识 → hc 地址。
    public let mapClient: TerminalMapClient
    /// herdr-core 客户端。
    public let hcClient: HCClient

    public init(
        mapClient: TerminalMapClient? = nil,
        hcClient: HCClient = HCClient.fromEnvironment()
    ) {
        self.hcClient = hcClient
        self.mapClient = mapClient ?? TerminalMapClient(hcClient: hcClient)
    }

    /// 设置某个 CAO terminal 的 keep。
    ///
    /// - Parameters:
    ///   - caoTerminalID: CAO 的 terminal 标识（8 位十六进制）。
    ///   - keep: true 开启，false 关闭。
    /// - Returns: 设置之后的 terminal（含 keep 字段）。
    @discardableResult
    public func setKeep(caoTerminalID: String, keep: Bool) throws -> HCTerminal {
        let address = try resolveAddress(caoTerminalID: caoTerminalID)
        let terminal = try hcClient.setKeep(address, keep: keep)
        Logger.shared.log(
            .info,
            "terminal.keep.set",
            (keep ? "开启" : "关闭") + " terminal " + address + " 的 keep",
            fields: [
                "subject": "herdr-core",
                "address": address,
                "caoTerminalId": caoTerminalID,
                "keep": String(keep)
            ]
        )
        return terminal
    }

    /// 读某个 CAO terminal 现在是不是开着 keep。
    public func keepEnabled(caoTerminalID: String) throws -> Bool {
        let address = try resolveAddress(caoTerminalID: caoTerminalID)
        return try hcClient.terminalGet(address).keep
    }

    /// 找到 CAO terminal 对应的 hc 地址。
    private func resolveAddress(caoTerminalID: String) throws -> String {
        let map = try mapClient.fetchMap()
        guard let entry = map.terminals.first(where: { $0.caoTerminalID == caoTerminalID }) else {
            throw OperationError(
                location: "找 CAO terminal " + caoTerminalID + " 对应的 herdr-core 地址",
                usage: "CAO 的 terminal 标识与 hc 地址是两套 id，要靠标签反查",
                nextStep: "刷新 CAO 的 terminal 列表后再试；这个 terminal 可能已经结束了",
                cause: "CAO 的列表里没有 terminal " + caoTerminalID
            )
        }
        guard let address = entry.hcAddress else {
            throw OperationError(
                location: "找 CAO terminal " + caoTerminalID + " 对应的 herdr-core 地址",
                usage: "CAO 的 terminal 标识与 hc 地址是两套 id，要靠标签反查",
                nextStep: "看终端映射里的问题提示：" + (map.anomalies.first?.message ?? "暂时没有提示"),
                cause: "CAO 的 terminal " + caoTerminalID + " 没有对上 hc 的 terminal"
            )
        }
        return address
    }
}

/// keep 控制里只有不可变引用；HCClient 自己的调用有锁，跨线程用是安全的。
extension TerminalKeepController: @unchecked Sendable {}
