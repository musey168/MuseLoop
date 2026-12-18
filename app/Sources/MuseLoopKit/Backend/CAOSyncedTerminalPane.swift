import Foundation

/// 选中一条事件后，下方那个「步骤终端」面板该显示什么。
///
/// 口径照 CAO Web UI 2.5.5 的 SyncedTerminalPane：
/// - 事件带 step_id：显示**该步骤现在的**终端（步骤在跑读实时画面，结束后读存档）；
/// - 事件是运行级的（没有 step_id）：没有终端，明确说没有；
/// - 还没选事件：提示先选一条。
public enum CAOSyncedTerminalPaneDecision: Equatable, Sendable {
    /// 还没选事件。
    case noSelection
    /// 选中的事件属于运行本身，没有对应的步骤终端。
    case runLevelEvent
    /// 选中的事件属于某一步，显示那一步的终端。
    case stepTerminal(stepID: String, terminalID: String?)

    /// 这一步是哪一个（不是步骤终端时为 nil）。
    public var stepID: String? {
        if case .stepTerminal(let stepID, _) = self { return stepID }
        return nil
    }

    /// 面板上要显示的终端标识（没有就是 nil）。
    public var terminalID: String? {
        if case .stepTerminal(_, let terminalID) = self { return terminalID }
        return nil
    }

    /// 是不是步骤终端（有终端可看）。
    public var hasStepTerminal: Bool {
        if case .stepTerminal = self { return true }
        return false
    }
}

/// 事件流里一个事件与「步骤终端面板」的关系。
public extension CAOWorkflowEvent {
    /// 这条事件该联动显示哪一个步骤的终端。
    ///
    /// - Parameter context: 这一步在运行详情里的当前状态与终端标识
    ///   （运行详情比事件新，所以优先用它；没有就用事件自带的终端标识）。
    func syncedPaneDecision(context: CAOSyncedTerminalPaneContext? = nil) -> CAOSyncedTerminalPaneDecision {
        guard let stepID, !stepID.isEmpty else {
            return .runLevelEvent
        }
        // 运行详情里的终端标识比事件新：优先用它，没有才用事件自带的。
        let resolvedTerminalID = context?.terminalID ?? self.terminalID
        return .stepTerminal(stepID: stepID, terminalID: resolvedTerminalID)
    }
}

/// 选中事件那一步的当前状态（来自运行详情）。
public struct CAOSyncedTerminalPaneContext: Equatable, Sendable {
    /// 步骤状态（running / completed / failed …）。
    public let stepState: String?
    /// 步骤跑在哪个终端上。
    public let terminalID: String?

    public init(stepState: String? = nil, terminalID: String? = nil) {
        self.stepState = stepState
        self.terminalID = terminalID
    }

    /// 这一步还在跑吗。
    public var isRunning: Bool {
        stepState?.lowercased() == "running"
    }
}
