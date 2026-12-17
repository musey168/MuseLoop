import SwiftUI
import MuseLoopKit

/// 第一版的空壳界面：品牌配色 + 吉祥物 + 一句说明 + daemon 状态面板。
/// 界面结构后续按 CAO Web UI 2.5.5 的复刻清单逐块替换，这一版先把视觉基线立住。
///
/// 现在有三块内容：CAO session 与 terminal 列表、workflow 与运行列表、系统页
/// （承载 CAO 命令行独有能力的那一页，靠起 cao 子进程跑），
/// 以及 machine 管理页（管理 herdr-core 记住的另一台机器）。
struct WelcomeView: View {
    /// 工作区里的两块内容。
    enum WorkspaceTab: String, CaseIterable, Identifiable {
        /// CAO session 与 terminal 列表。
        case sessions
        /// workflow 与运行列表。
        case workflows
        /// 系统页：CAO 命令行独有能力。
        case system
        /// machine 管理：添加、列出、连接、重命名、移除另一台机器。
        case machines
        /// profile 页：列出所有 profile，从模板安装或新建。
        case profiles

        var id: String { self.rawValue }

        /// 标签上的中文名。
        var title: String {
            switch self {
            case .sessions: return "会话"
            case .workflows: return "workflow"
            case .system: return "系统页"
            case .machines: return "machine"
            case .profiles: return "Profile"
            }
        }
    }

    @ObservedObject var daemonModel: DaemonStatusModel
    @StateObject private var sessionListModel = SessionListModel()
    @StateObject private var workflowListModel = WorkflowListModel()
    @StateObject private var systemPageModel = SystemPageModel()
    @StateObject private var machineListModel = MachineListModel()
    @StateObject private var profileListModel = ProfileListModel()
    @State private var tab: WorkspaceTab = .sessions
    /// 当前打开的详情面板。终端画面与运行详情共用一个 sheet。
    @State private var openedSheet: DetailSheet?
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

            Picker("", selection: $tab) {
                ForEach(WorkspaceTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            // 首页直接列出所有 CAO session 与 terminal，带各自的原生状态。
            if tab == .sessions {
                SessionListView(
                    model: sessionListModel,
                    onOpenTerminal: { openedSheet = .terminal($0) },
                    palette: palette
                )
            } else if tab == .profiles {
                ProfileListView(model: profileListModel, palette: palette)
            } else if tab == .workflows {
                // workflow 与运行：能看有哪些 workflow、能启动一次运行、能删运行与脚本。
                WorkflowListView(
                    model: workflowListModel,
                    onOpenRun: { openedSheet = .run($0) },
                    palette: palette
                )
            } else if tab == .machines {
                // machine 管理：另一台 core（herdr-core 记住的机器）。
                MachineListView(model: machineListModel, palette: palette)
            } else {
                SystemPageView(model: systemPageModel, palette: palette)
            }
        }
        .frame(minWidth: 620, minHeight: 520)
        .padding(32)
        .background(palette.color(for: .canvas))
        .task {
            // 首次进入窗口时：没在跑的 daemon 自动拉起来，然后开始定时探活。
            daemonModel.bootstrap()
            // 同时开始读 CAO 的 session 与 terminal 列表（定时刷新）。
            sessionListModel.start()
            // profile 页的数据源：进页面时读一次。
            profileListModel.refresh()
            // 同时开始读 CAO 的 workflow 与运行列表（定时刷新）。
            workflowListModel.start()
            // 同时读一遍 machine 列表（herdr-core 记住的那些机器）。
            machineListModel.refresh()
        }
        .onDisappear {
            sessionListModel.stop()
            workflowListModel.stop()
        }
        .sheet(item: $openedSheet) { sheet in
            switch sheet {
            case .terminal(let terminal):
                // 终端实时画面（只读）。
                TerminalDetailView(
                    model: TerminalDetailModel(terminalID: terminal.id),
                    terminal: terminal,
                    palette: palette
                )
                .frame(minWidth: 640, minHeight: 460)
            case .run(let run):
                // 运行详情：每一步的状态、输出与失败原因（票 #28）。
                WorkflowRunDetailView(
                    model: WorkflowRunDetailModel(runID: run.runID),
                    palette: palette
                )
                .frame(minWidth: 680, minHeight: 480)
            }
        }
    }

    /// 详情面板打开的东西。
    private enum DetailSheet: Identifiable {
        case terminal(CAOTerminalSummary)
        case run(CAOWorkflowRun)

        var id: String {
            switch self {
            case .terminal(let terminal): return "terminal-" + terminal.id
            case .run(let run): return "run-" + run.runID
            }
        }
    }
}
