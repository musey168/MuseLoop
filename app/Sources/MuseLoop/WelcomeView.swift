import SwiftUI
import MuseLoopKit

/// 第一版的空壳界面：品牌配色 + 吉祥物 + 一句说明 + daemon 状态面板。
/// 界面结构后续按 CAO Web UI 2.5.5 的复刻清单逐块替换，这一版先把视觉基线立住。
///
/// 现在有这几块内容：CAO session 与 terminal 列表、workflow 与运行、
/// memory 面板（看、搜、导出长期记忆）、系统页
/// （承载 CAO 命令行独有能力的那一页，靠起 cao 子进程跑），
/// machine 管理页（管理 herdr-core 记住的另一台机器），
/// 以及 fleet 页（CAO 多节点 worker 的概况与列表，票 #11）。
/// 以及执行与文件页（跑命令、读写文件，走 herdr-core 的 exec 与 file.*）。
struct WelcomeView: View {
    /// 工作区里的两块内容。
    enum WorkspaceTab: String, CaseIterable, Identifiable {
        /// CAO session 与 terminal 列表。
        case sessions
        /// workflow 与运行列表。
        case workflows
        /// herdr-core 的模板。
        case templates
        /// 系统页：CAO 命令行独有能力。
        case system
        /// machine 管理：添加、列出、连接、重命名、移除另一台机器。
        case machines
        /// profile 页：列出所有 profile，从模板安装或新建。
        case profiles
        /// 插件页：列出已装插件，校验插件来源，删除插件。
        case plugins
        /// 设置页：改 agent 目录、记忆目录、技能目录。
        case settings
        /// memory 页：看、搜、导出长期记忆。
        case memory
        /// fleet 页：多节点 worker 的概况与列表（票 #11）。
        case fleet
        /// flow 页：列出所有 flow（定时流程），能启用、停用、立即运行。
        case flows
        /// 执行与文件：跑命令、读写文件。
        case toolbox
        /// 分屏工作区：一个窗口里同时看多个 terminal（票 #15）。
        case workspace

        var id: String { self.rawValue }

        /// 标签上的中文名。
        var title: String {
            switch self {
            case .sessions: return L10n.s("Session")
            case .workflows: return "workflow"
            case .templates: return L10n.s("Template")
            case .system: return L10n.s("System")
            case .machines: return "machine"
            case .profiles: return "Profile"
            case .plugins: return L10n.s("Plugins")
            case .settings: return L10n.s("Settings")
            case .memory: return L10n.s("Memory")
            case .fleet: return "fleet"
            case .flows: return "flow"
            case .toolbox: return L10n.s("Execution and files")
            case .workspace: return L10n.s("Split view")
            }
        }
    }

    @ObservedObject var daemonModel: DaemonStatusModel
    @StateObject private var sessionListModel = SessionListModel()
    @StateObject private var workflowListModel = WorkflowListModel()
    @StateObject private var workflowEditorModel = WorkflowEditorModel()
    @StateObject private var systemPageModel = SystemPageModel()
    @StateObject private var systemSettingsModel = SystemSettingsModel()
    @StateObject private var templatesModel = TemplatesModel()
    @StateObject private var systemOpsModel = SystemOpsModel()
    @StateObject private var fleetWorkerModel = FleetWorkerModel()
    @StateObject private var shellOrchestrationModel = ShellOrchestrationModel()
    @StateObject private var machineListModel = MachineListModel()
    @StateObject private var profileListModel = ProfileListModel()
    @StateObject private var pluginListModel = PluginListModel()
    @StateObject private var settingsModel = SettingsModel()
    @StateObject private var memoryPanelModel = MemoryPanelModel()
    @StateObject private var fleetModel = FleetModel()
    @StateObject private var flowListModel = FlowListModel()
    @StateObject private var toolboxModel = ToolboxModel()
    /// 分屏工作区的数据源（票 #15）。
    @StateObject private var splitWorkspaceModel = SplitWorkspaceModel()
    @State private var tab: WorkspaceTab = .sessions
    /// 当前打开的详情面板。终端画面与运行详情共用一个 sheet。
    @State private var openedSheet: DetailSheet?
    /// 最近打开过的 CAO session（App 状态里的，下次打开还在）。
    @State private var recentSessionName: String?
    /// 最近打开过的 terminal 已经自动打开过了没：只自动开一次。
    @State private var didRestoreRecentTerminal = false
    /// 正在编辑的 workflow 名（空就是不在编辑器里）。
    @State private var editingWorkflow: String?
    /// App 状态存储：窗口布局、页签、最近会话都走它。
    private let stateStore = AppStateStore()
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

            Text(L10n.s("Drive CAO multi-agent orchestration from the native interface"))
                .font(.system(size: 14))
                .foregroundColor(palette.color(for: .muted))

            DaemonStatusView(model: daemonModel, palette: palette)

            // 内置终端：直接跑 CAO 自带的终端界面（cao tui）。
            CAOTUIEntryView(palette: palette)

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
                    onOpenTerminal: { openTerminal($0) },
                    recentSessionName: recentSessionName,
                    onSelectSession: { recordRecentSession($0) },
                    palette: palette
                )
            } else if tab == .profiles {
                ProfileListView(model: profileListModel, palette: palette)
            } else if tab == .memory {
                // 长期记忆：看、搜、导出。
                MemoryPanelView(model: memoryPanelModel, palette: palette)
            } else if tab == .workspace {
                // 分屏工作区：一个窗口里同时看多个 terminal（票 #15）。
                SplitWorkspaceView(model: splitWorkspaceModel, palette: palette)
            } else if tab == .workflows {
                // workflow 与运行：能看有哪些 workflow、能启动一次运行、能删运行与脚本。
                if let editingWorkflow {
                    // 编辑器：改步骤、看 spec、校验、保存（票 #34）。
                    WorkflowEditorView(
                        model: workflowEditorModel,
                        onClose: { self.editingWorkflow = nil }
                    )
                    .id(editingWorkflow)
                } else {
                    WorkflowListView(
                        model: workflowListModel,
                        onOpenRun: { openedSheet = .run($0) },
                        onEditWorkflow: { name in
                            self.editingWorkflow = name
                            workflowEditorModel.load(name: name)
                        },
                        onCreateWorkflow: {
                            self.editingWorkflow = "__new__"
                            workflowEditorModel.loadNew()
                        },
                        palette: palette
                    )
                }
            } else if tab == .fleet {
                // fleet：多节点 worker 的概况与列表（票 #11）。
                FleetView(model: fleetModel, palette: palette)
            } else if tab == .templates {
                // 模板：herdr-core 的模板清单、按模板起 terminal、给 terminal 开保活。
                TemplatesView(model: templatesModel, palette: palette)
            } else if tab == .machines {
                // machine 管理：另一台 core（herdr-core 记住的机器）。
                MachineListView(model: machineListModel, palette: palette)
            } else if tab == .flows {
                // flow 列表：能看有哪些 flow、能启用、能停用、能立即运行一次。
                FlowListView(model: flowListModel, palette: palette)
            } else if tab == .toolbox {
                // 执行与文件：跑命令、读写文件（走 herdr-core 的 exec 与 file.*）。
                ToolboxView(model: toolboxModel, palette: palette)
            } else if tab == .plugins {
                // 插件管理：已装插件、校验插件来源、删除插件。
                PluginListView(model: pluginListModel, palette: palette)
            } else if tab == .settings {
                SettingsView(model: settingsModel, palette: palette)
            } else {
                SystemPageView(
                    model: systemPageModel,
                    settingsModel: systemSettingsModel,
                    opsModel: systemOpsModel,
                    fleetModel: fleetWorkerModel,
                    orchestrationModel: shellOrchestrationModel,
                    palette: palette
                )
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
            // memory 页的数据源：进页面时读一次。
            memoryPanelModel.refresh()
            // 恢复上次的页签与最近会话（App 状态）。
            restoreAppState()
            // 同时读一遍 machine 列表（herdr-core 记住的那些机器）。
            machineListModel.refresh()
            // 同时读一遍 flow 列表（定时流程）。
            flowListModel.refresh()
            // flow 的新建表单要用 profile 与 provider 清单（下拉里的选项）。
            flowListModel.refreshCatalog()
            // 同时读一遍已装插件列表。
            pluginListModel.refresh()
            // 设置页的数据源：进页面时读一次三类目录的真实配置。
            settingsModel.load()
            // 分屏工作区也要知道有哪些 terminal 可以打开（票 #15）。
            splitWorkspaceModel.updateTerminals(sessionListModel.displayTerminals.map { $0.caoTerminal })
        }
        .onDisappear {
            sessionListModel.stop()
            workflowListModel.stop()
        }
        .onChange(of: tab) { newTab in
            // 页签写回 App 状态：下次打开还在这一页。
            stateStore.update { state in
                state.selectedTab = newTab.rawValue
            }
        }
        .onChange(of: sessionListModel.snapshot) { _ in
            // 列表读回来之后，把上次的 terminal 自动打开，画面就看回来了。
            restoreRecentTerminal()
            // 从通知跳回来的 terminal：把它的画面也打开（票 #22）。
            openPendingTerminal()
            // 分屏工作区也要知道有哪些 terminal 可以打开（票 #15）。
            splitWorkspaceModel.updateTerminals(sessionListModel.displayTerminals.map { $0.caoTerminal })
            // 最近会话可能被菜单栏改过：跟着 App 状态刷新一次。
            recentSessionName = stateStore.load().recentSessionName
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

    // MARK: - App 状态（票 #21）

    /// 恢复上次的页签与最近会话。
    private func restoreAppState() {
        let state = stateStore.load()
        if let raw = state.selectedTab, let restored = WorkspaceTab(rawValue: raw) {
            tab = restored
        }
        recentSessionName = state.recentSessionName
    }

    /// 打开一个 terminal 的画面，并把它记成最近的。
    private func openTerminal(_ terminal: CAOTerminalSummary) {
        openedSheet = .terminal(terminal)
        recordRecentSession(terminal.sessionName)
        stateStore.recordRecentTerminal(
            RecentTerminalRef(
                id: terminal.id,
                sessionName: terminal.sessionName,
                profile: terminal.agentProfile,
                provider: terminal.provider
            )
        )
    }

    /// 记住最近打开过的 CAO session。
    private func recordRecentSession(_ name: String) {
        recentSessionName = name
        stateStore.recordRecentSession(name)
    }

    /// 从通知跳回来的 terminal：打开它的画面（票 #22）。
    ///
    /// 通知带回来的 terminal 标识写在 App 状态里；列表里认出来就打开，
    /// 认不出来（terminal 已经结束）就留着不动，不乱跳。
    private func openPendingTerminal() {
        guard let terminalID = stateStore.load().pendingTerminalID, !terminalID.isEmpty else { return }
        guard let terminal = sessionListModel.displayTerminals
            .first(where: { $0.caoTerminalID == terminalID })?
            .caoTerminal else { return }
        stateStore.update { state in
            state.pendingTerminalID = nil
        }
        openedSheet = .terminal(terminal)
        recordRecentSession(terminal.sessionName)
        Logger.shared.log(
            .info,
            "app.notification.terminal_opened",
            L10n.s("Opened terminal from the notification ") + String(terminal.id.prefix(8)),
            fields: ["subject": "museloop-app", "terminal": String(terminal.id.prefix(8))]
        )
    }

    /// 上次打开过的 terminal：这次自动打开，画面直接看回来。
    private func restoreRecentTerminal() {
        guard !didRestoreRecentTerminal else { return }
        guard let ref = stateStore.load().recentTerminal else { return }
        guard let terminal = sessionListModel.displayTerminals
            .first(where: { $0.caoTerminalID == ref.id })?
            .caoTerminal else { return }
        didRestoreRecentTerminal = true
        openedSheet = .terminal(terminal)
        Logger.shared.log(
            .info,
            "app.recent_terminal.restored",
            L10n.s("Reopen the last terminal and bring the screen back"),
            fields: ["subject": "museloop-app", "terminal": String(ref.id.prefix(8))]
        )
    }
}
