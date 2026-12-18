import SwiftUI
import MuseLoopKit

/// 一次运行的回放与拖动条。
///
/// 结构照复刻基准（CAO Web UI 2.5.5）的回放面板：
/// 播放控制（首/上一个/播放暂停/下一个/尾）+ 拖动条（每个事件一个刻度，
/// 服务端声明的缺口用另一种颜色更粗的刻度，尾部缺口钉在最右端）
/// + 事件列表（选中哪条，列表就高亮哪条）。
///
/// 回放不重新执行运行：位置变了，只是把同一条事件时间线折叠到那一刻。
struct WorkflowPlaybackView: View {
    @ObservedObject var model: WorkflowPlaybackModel
    private let palette: BrandPalette

    /// 服务端声明的缺口用的颜色（与普通刻度区分开，不靠颜色深浅区分以外的信息）。
    private static let gapColor = Color(red: 0.85, green: 0.68, blue: 0.16)

    init(model: WorkflowPlaybackModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            transport
            scrubBar
            Text(model.positionText)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
            statePanel
            eventList
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .task {
            model.start()
        }
        .onDisappear {
            model.stop()
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Replay"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(L10n.s("Event ") + String(model.eventCount))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Text(L10n.s("Gap ") + String(model.playback.gaps.count))
                .font(.system(size: 11, weight: model.playback.gaps.count > 0 ? .semibold : .regular))
                .foregroundColor(palette.color(for: model.playback.gaps.count > 0 ? .ink : .muted))
            if model.isFollowing {
                Text(L10n.s("Follow the latest"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            Spacer()
            if let message = model.errorMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .lineLimit(2)
            }
        }
    }

    // MARK: - 播放控制

    private var transport: some View {
        HStack(spacing: 6) {
            transportButton("⏮", label: L10n.s("Back to the first event")) {
                model.goToStart()
            }
            transportButton("◀", label: L10n.s("Previous event")) {
                model.jump(by: -1)
            }
            transportButton(model.isPlaying ? "⏸" : "▶", label: model.isPlaying ? L10n.s("Pause") : L10n.s("Play")) {
                model.togglePlaying()
            }
            transportButton("▶", label: L10n.s("Next event")) {
                model.jump(by: 1)
            }
            transportButton("⏭", label: L10n.s("Jump to the last event")) {
                model.goToEnd()
            }
            Picker(L10n.s("Speed"), selection: Binding(
                get: { model.speed },
                set: { model.setSpeed($0) }
            )) {
                Text(L10n.s("1×")).tag(1)
                Text(L10n.s("2×")).tag(2)
                Text(L10n.s("4×")).tag(4)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 130)
            Button(L10n.s("Latest")) {
                model.goToLatest()
            }
            .font(.system(size: 12))
            .disabled(model.isFollowing)
        }
        .disabled(!model.canPlay)
    }

    private func transportButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12))
                .frame(minWidth: 26, minHeight: 20)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    // MARK: - 拖动条

    private var scrubBar: some View {
        WorkflowScrubBar(
            eventCount: model.eventCount,
            selectedIndex: model.selectedIndex,
            gapBeforeIndices: model.playback.gapBeforeIndices,
            trailingGapCount: model.playback.trailingGaps.count,
            palette: palette,
            positionText: model.positionText,
            onChange: { index in
                model.jump(toIndex: index)
            }
        )
    }

    // MARK: - 这一刻的状态

    @ViewBuilder
    private var statePanel: some View {
        let state = model.currentState
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L10n.s("This moment"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(runStateText(state.runState))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
            }
            if state.stepOrder.isEmpty {
                Text(L10n.s("No step appears before this moment"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                ForEach(state.stepOrder, id: \.self) { stepID in
                    HStack(spacing: 6) {
                        Text(stepID)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                        Text(state.stepState(stepID)?.displayName ?? L10n.s("Unknown"))
                            .font(.system(size: 11))
                            .foregroundColor(palette.color(for: .muted))
                        Spacer()
                    }
                }
            }
        }
        .padding(6)
        .background(palette.color(for: .white))
    }

    /// 运行整体状态的中文说法。服务端还没说过时就说「还不知道」。
    private func runStateText(_ state: String?) -> String {
        guard let state, !state.isEmpty else { return L10n.s("The run state is unknown") }
        switch state.lowercased() {
        case "running": return L10n.s("Running")
        case "completed": return L10n.s("The run finished")
        case "failed": return L10n.s("The run failed")
        case "cancelled": return L10n.s("The run was cancelled")
        default: return state
        }
    }

    // MARK: - 事件列表

    private var eventList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(model.playback.events.enumerated()), id: \.element.seq) { index, event in
                    eventRow(index: index, event: event)
                }
                // 尾部缺口：服务端声明运行结束时丢的事件，钉在最后。
                ForEach(model.playback.trailingGaps, id: \.id) { gap in
                    trailingGapRow(gap)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 120)
    }

    private func eventRow(index: Int, event: CAOWorkflowEvent) -> some View {
        let isSelected = index == model.selectedIndex
        return Button {
            model.jump(toIndex: index)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Text("#" + String(event.seq))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .frame(width: 32, alignment: .trailing)
                Text(event.timeText)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .frame(width: 130, alignment: .leading)
                Text(event.stepID ?? "")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .frame(width: 80, alignment: .leading)
                Text(model.playback.label(atIndex: index))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                if let outcome = model.playback.outcome(atIndex: index) {
                    Text(outcome.displayName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                }
            }
            .padding(4)
            .background(
                isSelected
                    ? palette.color(for: .brandBlue).opacity(0.18)
                    : palette.color(for: .white)
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Rectangle()
                        .fill(palette.color(for: .brandBlue))
                        .frame(width: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.s("Step  #2") + String(index + 1) + L10n.s(" events: ") + model.playback.label(atIndex: index))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func trailingGapRow(_ gap: CAOWorkflowEventGap) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(L10n.s("Gap"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
                .frame(width: 32, alignment: .trailing)
            Text(gap.displayText)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(4)
        .background(Self.gapColor.opacity(0.16))
    }
}

/// 拖动条：每个事件一个刻度，拖动或点一下就定位到那个时刻。
///
/// 服务端声明的缺口用更粗的另一种颜色刻度标出（缺口挂在哪条事件前面，
/// 就画在那条事件的位置上）；尾部缺口对不上任何事件，钉在最右端。
struct WorkflowScrubBar: View {
    /// 事件总数（刻度数）。
    let eventCount: Int
    /// 当前停在第几个事件。
    let selectedIndex: Int
    /// 哪些事件（下标）前面有服务端声明的缺口。
    let gapBeforeIndices: [Int]
    /// 尾部缺口的个数。
    let trailingGapCount: Int
    /// 品牌配色。
    let palette: BrandPalette
    /// 当前位置的一句话说明（给读屏用）。
    let positionText: String
    /// 位置变了就调它。
    let onChange: (Int) -> Void

    /// 缺口刻度的颜色。
    private static let gapColor = Color(red: 0.85, green: 0.68, blue: 0.16)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let last = max(1, eventCount - 1)
                let fraction = eventCount <= 1 ? 1 : Double(selectedIndex) / Double(last)
                ZStack(alignment: .leading) {
                    // 轨道
                    RoundedRectangle(cornerRadius: 3)
                        .fill(palette.color(for: .white))
                        .frame(height: 14)
                    // 已走过的部分
                    RoundedRectangle(cornerRadius: 3)
                        .fill(palette.color(for: .brandBlue).opacity(0.45))
                        .frame(width: width * fraction, height: 14)
                    // 每个事件一个刻度
                    ForEach(Array(tickPositions(width: width).enumerated()), id: \.offset) { index, x in
                        let isGap = gapBeforeIndices.contains(index)
                        Rectangle()
                            .fill(isGap ? Self.gapColor : palette.color(for: .muted).opacity(0.6))
                            .frame(width: isGap ? 3 : 1, height: isGap ? 14 : 8)
                            .offset(x: x)
                    }
                    // 尾部缺口：钉在最右端
                    if trailingGapCount > 0 {
                        Rectangle()
                            .fill(Self.gapColor)
                            .frame(width: 4, height: 14)
                            .offset(x: max(0, width - 4))
                    }
                    // 滑块
                    RoundedRectangle(cornerRadius: 2)
                        .fill(palette.color(for: .brandBlue))
                        .frame(width: 4, height: 20)
                        .offset(x: min(width - 4, max(0, width * fraction - 2)))
                }
                .frame(height: 20)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard eventCount > 0 else { return }
                            let ratio = min(max(0, value.location.x / width), 1)
                            let index = Int((ratio * Double(last)).rounded())
                            onChange(min(max(0, index), last))
                        }
                )
            }
            .frame(height: 20)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.s("Replay position"))
        .accessibilityValue(positionText)
        .accessibilityAdjustableAction { direction in
            guard eventCount > 0 else { return }
            switch direction {
            case .increment: onChange(min(selectedIndex + 1, max(0, eventCount - 1)))
            case .decrement: onChange(max(selectedIndex - 1, 0))
            @unknown default: break
            }
        }
    }

    /// 每个刻度的横坐标。
    private func tickPositions(width: CGFloat) -> [CGFloat] {
        guard eventCount > 0 else { return [] }
        let last = max(1, eventCount - 1)
        return (0..<eventCount).map { index in
            width * CGFloat(index) / CGFloat(last)
        }
    }

}
