import SwiftUI
import MuseLoopKit

/// 一次运行的事件流与时间线。
///
/// 事件按 seq（服务端给的唯一排序依据）从上到下排。
/// 服务端声明的缺口单独画成一条标记，写清楚缺了几条、在哪一段、为什么。
struct WorkflowEventTimelineView: View {
    @ObservedObject var model: WorkflowEventTimelineModel
    /// 选中一条事件时的回调（联动显示那一步的终端，票 B13）。
    var onSelectEvent: ((CAOWorkflowEvent) -> Void)?
    /// 当前选中的事件序号（选中的那条高亮）。
    var selectedEventSeq: Int?
    private let palette: BrandPalette

    init(
        model: WorkflowEventTimelineModel,
        palette: BrandPalette? = nil,
        onSelectEvent: ((CAOWorkflowEvent) -> Void)? = nil,
        selectedEventSeq: Int? = nil
    ) {
        self.model = model
        self.onSelectEvent = onSelectEvent
        self.selectedEventSeq = selectedEventSeq
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content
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

    private var header: some View {
        HStack(spacing: 8) {
            Text("事件时间线")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("事件 " + String(model.eventCount))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Text("缺口 " + String(model.gapCount))
                .font(.system(size: 11, weight: model.gapCount > 0 ? .semibold : .regular))
                .foregroundColor(palette.color(for: model.gapCount > 0 ? .ink : .muted))
            if model.isFollowing {
                Text("跟随中")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            Text("点一条事件看它的步骤终端")
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
            Button("刷新") {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let message = model.errorMessage {
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到事件时间线")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
                    model.refresh()
                }
                .font(.system(size: 12))
            }
        } else if model.entries.isEmpty {
            Text(model.isLoading ? "正在读事件时间线…" : "这次运行还没有事件记录")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.entries) { entry in
                        switch entry {
                        case .event(let event):
                            eventRow(event)
                        case .gap(let gap):
                            gapRow(gap)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// 一个事件：序号、时间、类型、步骤、状态、失败原因。
    private func eventRow(_ event: CAOWorkflowEvent) -> some View {
        let isSelected = selectedEventSeq == event.seq
        return HStack(alignment: .top, spacing: 8) {
            Text(String(event.seq))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
                .frame(width: 28, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.typeDisplayName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: event.isFailure ? .ink : .ink))
                    if let stepID = event.stepID, !stepID.isEmpty {
                        Text(stepID)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                    }
                    if let attempt = event.attempt {
                        Text("第 " + String(attempt) + " 次")
                            .font(.system(size: 10))
                            .foregroundColor(palette.color(for: .muted))
                    }
                    Spacer()
                    Text(event.timeText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
                if let state = event.state, !state.isEmpty {
                    Text("状态 " + state)
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                }
                if let elapsed = event.elapsedText {
                    Text("耗时 " + elapsed)
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                }
                if let reason = event.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(6)
        .background(palette.color(for: isSelected ? .canvas : .white))
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectEvent?(event)
        }
    }

    /// 服务端声明的缺口：单独一条标记，写清楚缺了什么。
    private func gapRow(_ gap: CAOWorkflowEventGap) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("缺口")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
                .frame(width: 28, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(gap.displayText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text("服务端声明：这里有事件丢了，不是没发生")
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .padding(6)
        .background(palette.color(for: .canvas))
    }
}
