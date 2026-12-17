import SwiftUI
import MuseLoopKit

/// flow 列表：能看到所有 flow，能启用、能停用、能立即运行一次。
///
/// 结构照票 #27 的 workflow 面板：一行一个 flow，右侧三个动作按钮。
/// 空态、错误态、动作失败都是明确的一态，失败原因原样显示。
struct FlowListView: View {
    @ObservedObject var model: FlowListModel
    private let palette: BrandPalette

    init(model: FlowListModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            actionBanner
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("flow（定时流程）")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button("刷新") {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// 动作结果与失败原因：失败时必须看得到原因。
    @ViewBuilder
    private var actionBanner: some View {
        if let message = model.actionMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
        }
        if let error = model.actionErrorMessage {
            Text(error)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text("还没读列表")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读 CAO 的 flow 列表…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text("还没有 flow")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text("cao-server 起来了，但它一个 flow 都没有。建一个 flow 后点刷新。")
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到 CAO 的 flow 列表")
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
        case .loaded(let flows):
            VStack(alignment: .leading, spacing: 6) {
                Text("共 " + String(flows.count) + " 个 flow")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                ForEach(flows) { flow in
                    flowRow(flow)
                }
            }
        }
    }

    private func flowRow(_ flow: CAOFlow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(flow.name)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                Text(flow.enabledDisplayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: flow.enabled ? .brandBlue : .muted))
                Text(flow.schedule)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                Text(flow.agentProfile + "/" + flow.provider)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                Spacer()
                toggleButton(flow)
                runButton(flow)
            }
            HStack(spacing: 6) {
                Text("上次运行 " + (flow.lastRun ?? "—"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                Text("下次运行 " + (flow.nextRun ?? "—"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .padding(.vertical, 2)
    }

    /// 启用与停用：同一个按钮，按当前状态切换。
    private func toggleButton(_ flow: CAOFlow) -> some View {
        let isBusy = model.actingFlowName == flow.name
        return Button(flow.enabled ? "停用" : "启用") {
            if flow.enabled {
                model.disable(flowName: flow.name)
            } else {
                model.enable(flowName: flow.name)
            }
        }
        .font(.system(size: 11))
        .disabled(model.actingFlowName != nil || isBusy)
    }

    /// 立即运行：会真起一个 agent 流程，所以按钮上写清楚。
    private func runButton(_ flow: CAOFlow) -> some View {
        let isBusy = model.actingFlowName == flow.name
        return Button(isBusy ? "运行中…" : "立即运行") {
            model.runNow(flowName: flow.name)
        }
        .font(.system(size: 11))
        .disabled(model.actingFlowName != nil || isBusy)
    }

    /// 时间只显示到分秒。
    static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
