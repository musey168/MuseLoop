import SwiftUI
import MuseLoopKit

/// 事件时间线选中一条事件后，下方显示的那一步的终端（票 B13）。
///
/// 口径照 CAO Web UI 2.5.5 的 SyncedTerminalPane：
/// - 事件带 step_id：显示**这一步现在的**终端（步骤在跑读实时画面，结束后读存档）；
/// - 事件是运行级的：没有终端，明确说没有（不显示一片空白）；
/// - 还没选事件：提示先选一条。
///
/// 画面复用票 #29 的 `StepTerminalModel`（不另起一套终端数据源），
/// 全程只读：这里不发输入帧，也不改终端尺寸。
struct SyncedTerminalPaneView: View {
    /// 选中的事件（没选就是 nil）。
    let event: CAOWorkflowEvent?
    /// 选中事件那一步的终端数据源（运行详情里还没这一步时是 nil）。
    let terminal: StepTerminalModel?
    /// 这一步在运行详情里的当前状态（运行详情比事件新，所以终端标识优先用它）。
    let context: CAOSyncedTerminalPaneContext?
    private let palette: BrandPalette

    init(
        event: CAOWorkflowEvent?,
        terminal: StepTerminalModel?,
        context: CAOSyncedTerminalPaneContext? = nil,
        palette: BrandPalette? = nil
    ) {
        self.event = event
        self.terminal = terminal
        self.context = context
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            content
        }
        .padding(8)
        .background(palette.color(for: .white))
    }

    /// 面板该怎么显示（决策放在 Kit 层，检查能直接验）。
    private var decision: CAOSyncedTerminalPaneDecision {
        guard let event else { return .noSelection }
        return event.syncedPaneDecision(context: context)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("步骤终端")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let stepID = decision.stepID {
                Text(stepID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let terminalID = decision.terminalID, !terminalID.isEmpty {
                Text(terminalID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch decision {
        case .noSelection:
            Text("选一条事件，这里显示它那一步的终端。")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
        case .runLevelEvent:
            Text("这条事件属于这次运行本身，没有对应的步骤终端。")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
        case .stepTerminal(let stepID, _):
            VStack(alignment: .leading, spacing: 4) {
                Text("显示的是步骤 " + stepID + " 现在的终端，不是事件发生那一刻的。")
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                if let terminal {
                    StepTerminalView(model: terminal, palette: palette)
                } else {
                    Text("还在等这一步的运行详情（运行详情读到后这里会自动接上）。")
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
