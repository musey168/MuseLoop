import SwiftUI
import AppKit
import MuseLoopKit

/// 五个页签（单层）。每个都能用一句话说清职责。
enum MainTab: String, CaseIterable, Identifiable, Hashable {
    case workbench = "工作台"
    case inbox = "收件箱"
    case orchestrate = "编排"
    case assets = "资产"
    case settings = "设置"

    var id: String { rawValue }

    /// SF Symbol（优先 filled）。
    var symbol: String {
        switch self {
        case .workbench: return "square.grid.2x2.fill"
        case .inbox: return "tray.fill"
        case .orchestrate: return "flowchart.fill"
        case .assets: return "shippingbox.fill"
        case .settings: return "gearshape.fill"
        }
    }

    /// 一句话职责（工具栏副标题）。
    var duty: String {
        switch self {
        case .workbench: return "现在需要你什么、谁在跑"
        case .inbox: return "所有环境发回来的回执"
        case .orchestrate: return "workflow 运行、计划与 flow"
        case .assets: return "Profile、插件与记忆"
        case .settings: return "主题、机器、模板与体检"
        }
    }
}

/// 资产页里的段控（≤2 次点击可达）。
enum AssetSegment: String, CaseIterable, Identifiable, Hashable {
    case profiles = "Profile"
    case plugins = "插件"
    case memory = "记忆"
    var id: String { rawValue }
}

/// 编排页里的段控。
enum OrchestrateSegment: String, CaseIterable, Identifiable, Hashable {
    case workflows = "Workflow"
    case flows = "Flow"
    var id: String { rawValue }
}

/// 工作台的视图模式。
enum WorkbenchMode: String, CaseIterable, Identifiable, Hashable {
    case list = "列表"
    case split = "分屏"
    var id: String { rawValue }
}

/// 版本 A 的真窗口外壳：侧栏 5 项（单层）+ 内容 + 右侧检视器。
struct RaceFiveTabShell: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme

    @State private var tab: MainTab? = {
        // 验收截图用：MUSELOOP_START_TAB=inbox|orchestrate|assets|settings 直接落在那个页签。
        let raw = ProcessInfo.processInfo.environment["MUSELOOP_START_TAB"] ?? ""
        switch raw {
        case "inbox": return .inbox
        case "orchestrate": return .orchestrate
        case "assets": return .assets
        case "settings": return .settings
        default: return .workbench
        }
    }()
    @State private var showsNewSession = false
    /// 窗口窄到放不下三栏时收成两栏（侧栏 + 内容），检视器收起。
    @State private var isNarrow = false
    @StateObject private var newSessionModel = NewSessionModel()
    @State private var inspectorTab: RaceInspectorView.RaceInspectorTab = .overview
    // 验收截图用：MUSELOOP_START_ASSET_SEGMENT=profiles|plugins|memory 直接落在那一段。
    @State private var assetSegment: AssetSegment = {
        let raw = ProcessInfo.processInfo.environment["MUSELOOP_START_ASSET_SEGMENT"] ?? ""
        switch raw {
        case "plugins": return .plugins
        case "memory": return .memory
        default: return .profiles
        }
    }()
    @State private var orchestrateSegment: OrchestrateSegment = .workflows

    @StateObject private var workflowModel = WorkflowListModel()
    @StateObject private var flowModel = FlowListModel()
    @StateObject private var profileModel = ProfileListModel()
    @StateObject private var pluginModel = PluginListModel()
    @StateObject private var memoryModel = MemoryPanelModel()
    @StateObject private var settingsModel = SettingsModel()
    /// 工作台的两种视图：列表（默认）/ 分屏（CAO 的 Workspace，多个 terminal 同屏）。
    @State private var workbenchMode: WorkbenchMode = {
        // 验收用：MUSELOOP_WORKBENCH_MODE=split 直接落在分屏视图。
        ProcessInfo.processInfo.environment["MUSELOOP_WORKBENCH_MODE"] == "split" ? .split : .list
    }()
    @StateObject private var splitModel = SplitWorkspaceModel()

    private var current: MainTab { tab ?? .workbench }

    var body: some View {
        shellContent
            .navigationTitle(current.rawValue)
            .navigationSubtitle(current.duty)
            .background { widthWatcher }
            .background { shortcutButtons }
            .environment(\.colorScheme, theme.mode == .dark ? .dark : .light)
            .sheet(isPresented: $showsNewSession) {
                NewSessionView(model: newSessionModel) { _ in
                    showsNewSession = false
                    Task { await model.refreshAsync() }
                }
                .frame(minWidth: 520, minHeight: 360)
            }
    }

    /// 宽窗口三栏、窄窗口两栏（拆成两个独立表达式，避免类型检查超时）。
    @ViewBuilder
    private var shellContent: some View {
        if isNarrow {
            narrowShell
        } else {
            wideShell
        }
    }

    private var narrowShell: some View {
        // 两栏版用 detail: 标签（NavigationSplitView 的两栏初始化器）。
        NavigationSplitView {
            sidebarList
        } detail: {
            contentColumn
        }
    }

    private var wideShell: some View {
        NavigationSplitView {
            sidebarList
        } content: {
            contentColumn
        } detail: {
            inspectorColumn
        }
    }

    /// 监听窗口宽度：< 1200 就收成两栏。
    private var widthWatcher: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { applyWidth(proxy.size.width) }
                .onChange(of: proxy.size.width) { width in applyWidth(width) }
        }
    }

    /// 键盘可达：⌘1…⌘5 切页签，⌘N 新建会话，⌘R 刷新。
    private var shortcutButtons: some View {
        Group {
            ForEach(Array(MainTab.allCases.enumerated()), id: \.element.id) { index, item in
                Button("") { tab = item }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
            Button("") { showsNewSession = true }
                .keyboardShortcut("n", modifiers: .command)
            Button("") { Task { await model.refreshAsync() } }
                .keyboardShortcut("r", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    /// 侧栏：五个页签，单层。
    private var sidebarList: some View {
        List(MainTab.allCases, selection: $tab) { item in
            HStack(spacing: 8) {
                Image(systemName: item.symbol)
                    .foregroundColor(theme.accent)
                Text(item.rawValue)
                    .foregroundColor(theme.foreground)
                Spacer(minLength: 0)
                if item == .workbench, model.attentionCount > 0 {
                    Text(String(model.attentionCount))
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(theme.accent.opacity(0.18)))
                        .foregroundColor(theme.accent)
                        .accessibilityLabel("需要你处理 \(model.attentionCount) 条")
                }
            }
            .tag(item)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 204, max: 240)
    }

    /// 内容列：工具条 + 当前页签的内容（标题挂在最外层，避免被窗口标题盖掉）。
    private var contentColumn: some View {
        content
            .toolbar { toolbarContent }
    }

    /// 检视器列：peek / 回执 / 审批。
    private var inspectorColumn: some View {
        RaceInspectorView(model: model, theme: theme, tab: $inspectorTab)
            .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 380)
    }

    /// 宽度变化时决定收不收检视器。
    private func applyWidth(_ width: CGFloat) {
        let narrow = width < 1200
        if isNarrow != narrow {
            isNarrow = narrow
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showsNewSession = true
            } label: {
                Label("新建会话", systemImage: "plus")
            }
            .help("新建一个 CAO session")

            Button {
                tab = .inbox
            } label: {
                Label("收回执", systemImage: "tray.and.arrow.down")
            }
            .help("去收件箱看所有回执")

            Button {
                tab = .workbench
                workbenchMode = workbenchMode == .list ? .split : .list
            } label: {
                Label(
                    workbenchMode == .list ? "分屏" : "列表",
                    systemImage: workbenchMode == .list ? "rectangle.split.2x1" : "list.bullet"
                )
            }
            .help("工作台在「列表」与「分屏」之间切换（分屏就是 CAO 的 Workspace）")

            Button {
                Task { await model.refreshAsync() }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("重新读一次 cao-server")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch current {
        case .workbench:
            if workbenchMode == .split {
                // CAO 的 Workspace：多 terminal 同屏。
                SplitWorkspaceView(model: splitModel)
                    .navigationTitle(current.rawValue)
                    .navigationSubtitle(current.duty)
                    .task { splitModel.updateTerminals(model.terminals) }
                    .onChange(of: model.terminals.count) { _ in
                        splitModel.updateTerminals(model.terminals)
                    }
            } else {
                RaceAttentionView(model: model, theme: theme, showsToolbar: false)
            }
        case .inbox:
            RaceInboxStreamView(model: model, theme: theme)
        case .orchestrate:
            orchestrateContent
        case .assets:
            assetsContent
        case .settings:
            SettingsView(model: settingsModel)
                .task { settingsModel.load() }
        }
    }

    @ViewBuilder
    private var orchestrateContent: some View {
        VStack(spacing: 0) {
            Picker("", selection: $orchestrateSegment) {
                ForEach(OrchestrateSegment.allCases) { segment in
                    Text(segment.rawValue).tag(segment)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider().overlay(theme.border)

            switch orchestrateSegment {
            case .workflows:
                WorkflowListView(model: workflowModel)
                    .task { workflowModel.refresh() }
            case .flows:
                FlowListView(model: flowModel)
                    .task { flowModel.refresh() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var assetsContent: some View {
        VStack(spacing: 0) {
            Picker("", selection: $assetSegment) {
                ForEach(AssetSegment.allCases) { segment in
                    Text(segment.rawValue).tag(segment)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider().overlay(theme.border)

            switch assetSegment {
            case .profiles:
                ProfileListView(model: profileModel)
                    .task { profileModel.refresh() }
            case .plugins:
                PluginListView(model: pluginModel)
                    .task { pluginModel.refresh() }
            case .memory:
                MemoryPanelView(model: memoryModel)
                    .task { memoryModel.refresh() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// 收件箱页：所有环境的回执。完成的默认折叠成一行摘要；四种状态都有设计。
struct RaceInboxStreamView: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme

    @State private var expandedTerminalID: String?

    private var rows: [RaceWorkItem] {
        model.items.filter { $0.pendingInbox > 0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(theme.border)
            if model.isLoading {
                stateBlock(symbol: "hourglass", title: "正在读回执", detail: "从本机 cao-server 读所有环境的收件箱。")
            } else if let error = model.errorMessage {
                stateBlock(
                    symbol: "exclamationmark.triangle",
                    title: "读不到 cao-server",
                    detail: error,
                    actionTitle: "重试",
                    action: { Task { await model.refreshAsync() } }
                )
            } else if rows.isEmpty {
                stateBlock(
                    symbol: "tray",
                    title: "没有待看的回执",
                    detail: "所有环境都没有未读回执。有新回执时这里会自己出现。",
                    actionTitle: "刷新",
                    action: { Task { await model.refreshAsync() } }
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(rows) { row in
                            rowView(row)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack {
            Text("待你看 \(rows.count) 个环境")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func rowView(_ row: RaceWorkItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RaceStatusDot(state: row.state, theme: theme)
                Text(row.profile)
                    .font(RaceTheme.TypeScale.body).fontWeight(.semibold)
                    .foregroundColor(theme.foreground)
                Text(row.id)
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(theme.passive)
                Spacer(minLength: 0)
                Text("回执 \(row.pendingInbox)")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            Text(row.summary)
                .font(RaceTheme.TypeScale.body)
                .foregroundColor(theme.mutedForeground)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if expandedTerminalID == row.id {
                if let error = model.inboxErrorMessage {
                    Text("读回执失败：" + error)
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.failure)
                        .lineLimit(3)
                } else if model.inboxMessages.isEmpty {
                    Text("这个环境现在没有回执。")
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.passive)
                } else {
                    ForEach(model.inboxMessages.prefix(5), id: \.id) { message in
                        Text(message.message.isEmpty ? "（空消息）" : message.message)
                            .font(RaceTheme.TypeScale.body)
                            .foregroundColor(theme.foreground)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 2)
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous)
                .fill(theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if expandedTerminalID == row.id {
                expandedTerminalID = nil
            } else {
                expandedTerminalID = row.id
                model.select(row.id)
            }
        }
    }

    @ViewBuilder
    private func stateBlock(
        symbol: String,
        title: String,
        detail: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 28))
                .foregroundColor(theme.passive)
            Text(title)
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text(detail)
                .font(RaceTheme.TypeScale.body)
                .foregroundColor(theme.mutedForeground)
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

