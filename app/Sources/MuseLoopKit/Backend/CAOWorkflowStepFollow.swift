import Foundation

/// 「跟随运行中的步骤」这条规则的纯逻辑。
///
/// 口径照 CAO Web UI 2.5.5 的运行页：
/// - 运行还在跑、用户还没手动选步骤时，界面跟着正在跑的那一步走；
/// - 用户手动点了某一步，跟随就关掉（人说了算）；
/// - 再把跟随打开，又跟回正在跑的那一步。
///
/// 抽成纯类型是为了这条规则能被直接检查：界面上的开关只是它的一层皮。
public struct RunStepFollow: Equatable, Sendable {
    /// 跟随开关。
    public private(set) var isOn: Bool
    /// 当前选中的步骤。
    public private(set) var selectedStepID: String?

    public init(isOn: Bool = true, selectedStepID: String? = nil) {
        self.isOn = isOn
        self.selectedStepID = selectedStepID
    }

    /// 手动选了某一步：关掉跟随。
    public mutating func select(stepID: String) {
        selectedStepID = stepID
        isOn = false
    }

    /// 开关跟随。打开时立刻跟到正在跑的那一步（没有在跑的步骤就不动）。
    public mutating func set(on: Bool, runningStepID: String?) {
        isOn = on
        if on, let runningStepID {
            selectedStepID = runningStepID
        }
    }

    /// 读到了新的步骤状态：跟随开着时，选中项跟着正在跑的那一步走。
    public mutating func apply(steps: [CAOWorkflowStepDetail]) {
        guard isOn else { return }
        if let running = steps.first(where: { $0.isRunning })?.id {
            selectedStepID = running
        }
    }
}
