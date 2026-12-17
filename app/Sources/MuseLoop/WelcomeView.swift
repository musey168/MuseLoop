import SwiftUI
import MuseLoopKit

/// 第一版的空壳界面：品牌配色 + 吉祥物 + 一句说明 + daemon 状态面板。
/// 界面结构后续按 CAO Web UI 2.5.5 的复刻清单逐块替换，这一版先把视觉基线立住。
struct WelcomeView: View {
    @ObservedObject var daemonModel: DaemonStatusModel
    @StateObject private var sessionListModel = SessionListModel()
    @StateObject private var workflowListModel = WorkflowListModel()
    /// 正在看的 terminal（点开它就看它的实时画面）。
    @State private var openedTerminal: CAOTerminalSummary?
    private let palette: BrandPalette

    init(daemonModel: DaemonStatusModel, palette: BrandPalette? = nil) {
        self.daemonModel = daemonModel
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(spacing: 16) {
            Image("mascot-cutout", bundle: MuseLoopResources.bundle)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 220)

            Text("MuseLoop")
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            Text("用原生界面驱动 CAO 编排多智能体")
                .font(.system(size: 14))
                .foregroundColor(palette.color(for: .muted))

            DaemonStatusView(model: daemonModel, palette: palette)

            // 首页直接列出所有 CAO session 与 terminal，带各自的原生状态。
            SessionListView(
                model: sessionListModel,
                onOpenTerminal: { openedTerminal = $0 },
                palette: palette
            )

            // workflow 与运行：能看有哪些 workflow、能启动一次运行、能删运行与脚本。
            WorkflowListView(model: workflowListModel, palette: palette)
        }
        .frame(minWidth: 620, minHeight: 520)
        .padding(32)
        .background(palette.color(for: .canvas))
        .task {
            // 首次进入窗口时：没在跑的 daemon 自动拉起来，然后开始定时探活。
            daemonModel.bootstrap()
            // 同时开始读 CAO 的 session 与 terminal 列表（定时刷新）。
            sessionListModel.start()
            // 同时开始读 CAO 的 workflow 与运行列表（定时刷新）。
            workflowListModel.start()
        }
        .onDisappear {
            sessionListModel.stop()
            workflowListModel.stop()
        }
        .sheet(item: $openedTerminal) { terminal in
            // 终端实时画面（只读）。
            TerminalDetailView(
                model: TerminalDetailModel(terminalID: terminal.id),
                terminal: terminal,
                palette: palette
            )
            .frame(minWidth: 640, minHeight: 460)
        }
    }
}
