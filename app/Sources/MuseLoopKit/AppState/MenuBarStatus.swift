import Foundation

/// 菜单栏上显示的状态摘要（票 #21）。
///
/// 纯逻辑：给定 CAO 的 terminal 列表，算出菜单栏标题与菜单里的详细说明。
/// 状态以 CAO 给的为准（它源自 herdr-core 的原生状态）。
public struct MenuBarStatus: Equatable, Sendable {
    /// 一共多少个 terminal。
    public let totalTerminals: Int
    /// 在干活的 terminal 数。
    public let workingTerminals: Int
    /// 等回答的 terminal 数。
    public let waitingTerminals: Int
    /// 空闲的 terminal 数。
    public let idleTerminals: Int

    public init(
        totalTerminals: Int,
        workingTerminals: Int,
        waitingTerminals: Int,
        idleTerminals: Int
    ) {
        self.totalTerminals = totalTerminals
        self.workingTerminals = workingTerminals
        self.waitingTerminals = waitingTerminals
        self.idleTerminals = idleTerminals
    }

    /// 菜单栏上那一小块地方的短文本。
    public var title: String {
        if totalTerminals == 0 { return "空闲" }
        if workingTerminals > 0 { return String(workingTerminals) + " 干活" }
        if waitingTerminals > 0 { return String(waitingTerminals) + " 等回答" }
        return String(totalTerminals) + " 空闲"
    }

    /// 菜单里的详细说明：一句话说清状态构成。
    public var detail: String {
        if totalTerminals == 0 { return "没有 terminal 在跑" }
        var parts: [String] = []
        if workingTerminals > 0 { parts.append(String(workingTerminals) + " 干活") }
        if waitingTerminals > 0 { parts.append(String(waitingTerminals) + " 等回答") }
        if idleTerminals > 0 { parts.append(String(idleTerminals) + " 空闲") }
        return "共 " + String(totalTerminals) + " 个 terminal：" + parts.joined(separator: "、")
    }

    /// 按 CAO 的 terminal 列表算状态摘要。
    public static func resolve(terminals: [CAOTerminalSummary]) -> MenuBarStatus {
        var working = 0
        var waiting = 0
        var idle = 0
        for terminal in terminals {
            switch terminal.status {
            case .processing:
                working += 1
            case .waitingUserAnswer:
                waiting += 1
            case .idle, .completed, .stopped:
                idle += 1
            case .unknown, .error:
                break
            }
        }
        return MenuBarStatus(
            totalTerminals: terminals.count,
            workingTerminals: working,
            waitingTerminals: waiting,
            idleTerminals: idle
        )
    }
}
