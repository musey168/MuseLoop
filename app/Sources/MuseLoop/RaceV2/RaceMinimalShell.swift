import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

// MARK: - 版本 C 的导航结构

/// 版本 C 的一级页签：只有 3 个，单层。
///
/// 版本 A 有 5 个页签（工作台 / 收件箱 / 编排 / 资产 / 设置）。版本 C 把
/// 收件箱与资产收进「工作台」里的段控，一级只留工作台 / 编排 / 设置。
enum RaceMinimalTab: String, CaseIterable, Identifiable, Hashable {
    case workbench = "工作台"
    case orchestrate = "编排"
    case settings = "设置"

    var id: String { rawValue }

    /// SF Symbol（优先 filled）。
    var symbol: String {
        switch self {
        case .workbench: return "square.grid.2x2.fill"
        case .orchestrate: return "flowchart.fill"
        case .settings: return "gearshape.fill"
        }
    }

    /// 一句话职责（窗口副标题）。
    var duty: String {
        switch self {
        case .workbench: return "会话、回执与资产"
        case .orchestrate: return "workflow 运行与 flow"
        case .settings: return "主题、机器、模板与体检"
        }
    }
}

/// 工作台里的段控：会话 / 收件箱 / 资产（一次点击就到，仍是 ≤2 次点击可达）。
enum RaceWorkbenchSegment: String, CaseIterable, Identifiable, Hashable {
    case sessions = "会话"
    case inbox = "收件箱"
    case assets = "资产"

    var id: String { rawValue }
}

/// 资产段控（工作台 → 资产 → 这里，第 2 次点击）。
enum RaceAssetSegment: String, CaseIterable, Identifiable, Hashable {
    case profiles = "Profile"
    case plugins = "插件"
    case memory = "记忆"

    var id: String { rawValue }
}

/// 编排段控。
enum RaceOrchestrateSegment: String, CaseIterable, Identifiable, Hashable {
    case workflows = "Workflow"
    case flows = "Flow"

    var id: String { rawValue }
}

/// 工作台的视图模式：列表（默认）/ 分屏（CAO 的 Workspace，多个 terminal 同屏）。
enum WorkbenchMode: String, CaseIterable, Identifiable, Hashable {
    case list = "列表"
    case split = "分屏"

    var id: String { rawValue }
}

// MARK: - 命令面板

/// ⌘K 命令面板里的一条命令。
struct RaceCommand: Identifiable {
    let id: String
    let symbol: String
    /// 命令名（用户语言）。
    let title: String
    /// 副标题：点下去会发生什么。
    let hint: String
    /// 键位提示（没有就 nil）。
    let shortcut: String?
    let run: () -> Void
}

// MARK: - 外壳

/// 版本 C 的真窗口外壳：3 个页签（单层）+ 内容 + 右侧检视器 + ⌘K 命令面板。
///
/// 功能点与版本 A 完全一致：工作台（需要你处理 + 分组列表）、收件箱流、
/// 编排（Workflow / Flow）、资产（Profile / 插件 / 记忆）、设置、右侧检视器
/// （概览 / 回执 / 审批 + 回一句 + 接管成完整终端）、工具条的新建会话与刷新。
/// 差异只在表达：页签从 5 个收到 3 个，收件箱与资产变成工作台里的段控，
/// 其余入口收进 ⌘K 命令面板。
struct RaceMinimalShell: View {
    @ObservedObject var model: RaceWorkbenchModel
    let theme: RaceTheme

    @State private var tab: RaceMinimalTab = {
        // 验收截图用：MUSELOOP_START_TAB=workbench|inbox|orchestrate|assets|settings。
        let raw = ProcessInfo.processInfo.environment["MUSELOOP_START_TAB"] ?? ""
        switch raw {
        case "orchestrate": return .orchestrate
        case "settings": return .settings
        default: return .workbench
        }
    }()
    @State private var workbenchSegment: RaceWorkbenchSegment = {
        let raw = ProcessInfo.processInfo.environment["MUSELOOP_START_TAB"] ?? ""
        let seg = ProcessInfo.processInfo.environment["MUSELOOP_START_SEGMENT"] ?? ""
        switch raw {
        case "inbox": return .inbox
        case "assets": return .assets
        default:
            switch seg {
            case "inbox": return .inbox
            case "assets": return .assets
            default: return .sessions
            }
        }
    }()
    @State private var assetSegment: RaceAssetSegment = {
        let seg = ProcessInfo.processInfo.environment["MUSELOOP_START_SEGMENT"] ?? ""
        switch seg {
        case "plugins": return .plugins
        case "memory": return .memory
        default: return .profiles
        }
    }()
    @State private var orchestrateSegment: RaceOrchestrateSegment = {
        let seg = ProcessInfo.processInfo.environment["MUSELOOP_START_SEGMENT"] ?? ""
        switch seg {
        case "flows": return .flows
        default: return .workflows
        }
    }()
    @State private var showsNewSession = false
    @State private var showsPalette = ProcessInfo.processInfo.environment["MUSELOOP_START_PALETTE"] == "1"
    /// 窗口窄到放不下三栏时收成两栏（侧栏 + 内容），检视器收起。
    @State private var isNarrow = false
    @StateObject private var newSessionModel = NewSessionModel()
    @State private var inspectorTab: RaceInspectorView.RaceInspectorTab = {
        // 验收开关：MUSELOOP_START_INSPECTOR=overview|receipt|approval。
        switch ProcessInfo.processInfo.environment["MUSELOOP_START_INSPECTOR"] ?? "" {
        case "receipt": return .receipt
        case "approval": return .approval
        default: return .overview
        }
    }()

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

    public init(model: RaceWorkbenchModel, theme: RaceTheme) {
        self.model = model
        self.theme = theme
    }

    public var body: some View {
        shellContent
            .navigationTitle(tab.rawValue)
            .navigationSubtitle(tab.duty)
            .background { widthWatcher }
            .background { shortcutButtons }
            .environment(\.colorScheme, theme.mode == .dark ? .dark : .light)
        .overlay {
            if showsPalette {
                RaceCommandPaletteOverlay(
                    theme: theme,
                    commands: commands,
                    onPick: { command in
                        showsPalette = false
                        command.run()
                    },
                    onDismiss: { showsPalette = false }
                )
            }
        }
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

    /// 窄窗口：侧栏 + 内容，检视器收起。
    private var narrowShell: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            contentColumn
        }
    }

    /// 宽窗口：侧栏 + 内容 + 检视器。
    private var wideShell: some View {
        NavigationSplitView {
            sidebar
        } content: {
            contentColumn
        } detail: {
            inspectorColumn
        }
    }

    /// 内容列：当前页签的内容 + 工具条。
    private var contentColumn: some View {
        content
            .toolbar { toolbarContent }
    }

    /// 检视器列：概览 / 回执 / 审批。
    private var inspectorColumn: some View {
        RaceInspectorView(model: model, theme: theme, tab: $inspectorTab)
            .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 380)
    }

    /// 监听窗口宽度：< 1200 就收成两栏。
    private var widthWatcher: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { applyWidth(proxy.size.width) }
                .onChange(of: proxy.size.width) { width in applyWidth(width) }
        }
    }

    /// 宽度变化时决定收不收检视器。
    private func applyWidth(_ width: CGFloat) {
        let narrow = width < 1200
        if isNarrow != narrow {
            isNarrow = narrow
        }
    }

    /// 键盘可达：⌘1…⌘3 切页签，⌘K 命令面板，⌘N 新建会话，⌘R 刷新。
    private var shortcutButtons: some View {
        Group {
            ForEach(Array(RaceMinimalTab.allCases.enumerated()), id: \.element.id) { index, item in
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

    // MARK: 侧栏

    private var sidebar: some View {
        List(RaceMinimalTab.allCases, selection: $tab) { item in
            HStack(spacing: RaceTheme.Space.s2) {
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
                        .foregroundColor(theme.foreground)
                        .accessibilityLabel("需要你处理 \(model.attentionCount) 条")
                }
            }
            .tag(item)
        }
        .navigationSplitViewColumnWidth(min: 160, ideal: 184, max: 220)
        .safeAreaInset(edge: .bottom) {
            // 连接状态只占一行：绿色=连上了，红色=连不上。
            HStack(spacing: 6) {
                Circle()
                    .fill(model.errorMessage == nil ? theme.review : theme.failure)
                    .frame(width: 6, height: 6)
                Text(model.errorMessage == nil
                     ? model.serverLabel + " · session " + String(model.sessions.count)
                     : "连不上 " + model.serverLabel)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(model.errorMessage == nil ? theme.mutedForeground : theme.failure)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.vertical, RaceTheme.Space.s2)
        }
    }

    // MARK: 工具条

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showsPalette = true
            } label: {
                Label("命令面板", systemImage: "command")
            }
            .keyboardShortcut("k", modifiers: .command)
            .help("打开命令面板（⌘K）")

            Button {
                showsNewSession = true
            } label: {
                Label("新建会话", systemImage: "plus")
            }
            .help("新建一个 CAO session")

            Button {
                tab = .workbench
                workbenchSegment = .sessions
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

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .workbench: workbenchContent
        case .orchestrate: orchestrateContent
        case .settings:
            SettingsView(model: settingsModel)
                .task { settingsModel.load() }
        }
    }

    /// 工作台：段控（会话 / 收件箱 / 资产）+ 段内内容。
    private var workbenchContent: some View {
        VStack(spacing: 0) {
            RaceSegmentBar(
                theme: theme,
                selection: $workbenchSegment,
                items: RaceWorkbenchSegment.allCases.map { ($0.rawValue, $0) }
            )
            Divider().overlay(theme.border)
            switch workbenchSegment {
            case .sessions: sessionsContent
            case .inbox:
                RaceInboxStreamView(model: model, theme: theme)
            case .assets: assetsContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// 会话列表：加载中自己画；空态与错误态交给 RaceAttentionView
    /// （那里已经接上旧 MuseLoop 吉祥物，错误态标题是「连不上 cao-server」）。
    @ViewBuilder
    private var sessionsContent: some View {
        if model.isLoading && model.terminals.isEmpty {
            RaceStateBlock(
                theme: theme,
                symbol: "arrow.triangle.2.circlepath",
                title: "正在读 cao-server",
                detail: "从 " + model.serverLabel + " 读 session 与 terminal。"
            )
        } else if workbenchMode == .split {
            // CAO 的 Workspace：多 terminal 同屏。
            SplitWorkspaceView(model: splitModel)
                .task { splitModel.updateTerminals(model.terminals) }
                .onChange(of: model.terminals.count) { _ in
                    splitModel.updateTerminals(model.terminals)
                }
        } else {
            RaceAttentionView(model: model, theme: theme, showsToolbar: false)
        }
    }

    /// 资产：第二层段控（Profile / 插件 / 记忆）。
    private var assetsContent: some View {
        VStack(spacing: 0) {
            RaceSegmentBar(
                theme: theme,
                selection: $assetSegment,
                items: RaceAssetSegment.allCases.map { ($0.rawValue, $0) }
            )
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

    /// 编排：Workflow / Flow。
    private var orchestrateContent: some View {
        VStack(spacing: 0) {
            RaceSegmentBar(
                theme: theme,
                selection: $orchestrateSegment,
                items: RaceOrchestrateSegment.allCases.map { ($0.rawValue, $0) }
            )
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

    // MARK: 命令面板的命令

    private var commands: [RaceCommand] {
        var list: [RaceCommand] = []
        list.append(RaceCommand(
            id: "new-session",
            symbol: "plus",
            title: "新建会话",
            hint: "开一个新的 CAO session",
            shortcut: nil,
            run: { showsNewSession = true }
        ))
        list.append(RaceCommand(
            id: "refresh",
            symbol: "arrow.clockwise",
            title: "刷新",
            hint: "重新读一次 cao-server",
            shortcut: nil,
            run: { Task { await model.refreshAsync() } }
        ))
        list.append(RaceCommand(
            id: "toggle-workbench-mode",
            symbol: workbenchMode == .list ? "rectangle.split.2x1" : "list.bullet",
            title: workbenchMode == .list ? "工作台切到分屏" : "工作台切回列表",
            hint: "分屏就是 CAO 的 Workspace，多个 terminal 同屏",
            shortcut: nil,
            run: {
                tab = .workbench
                workbenchSegment = .sessions
                workbenchMode = workbenchMode == .list ? .split : .list
            }
        ))
        list.append(RaceCommand(
            id: "go-inbox",
            symbol: "tray.fill",
            title: "打开收件箱",
            hint: "工作台 → 收件箱",
            shortcut: nil,
            run: { tab = .workbench; workbenchSegment = .inbox }
        ))
        list.append(RaceCommand(
            id: "go-workflow",
            symbol: "flowchart.fill",
            title: "打开 Workflow",
            hint: "编排 → Workflow",
            shortcut: nil,
            run: { tab = .orchestrate; orchestrateSegment = .workflows }
        ))
        list.append(RaceCommand(
            id: "go-flow",
            symbol: "arrow.triangle.branch",
            title: "打开 Flow",
            hint: "编排 → Flow",
            shortcut: nil,
            run: { tab = .orchestrate; orchestrateSegment = .flows }
        ))
        list.append(RaceCommand(
            id: "go-profile",
            symbol: "person.crop.rectangle.stack.fill",
            title: "打开 Profile",
            hint: "工作台 → 资产 → Profile",
            shortcut: nil,
            run: { tab = .workbench; workbenchSegment = .assets; assetSegment = .profiles }
        ))
        list.append(RaceCommand(
            id: "go-plugins",
            symbol: "puzzlepiece.extension.fill",
            title: "打开插件",
            hint: "工作台 → 资产 → 插件",
            shortcut: nil,
            run: { tab = .workbench; workbenchSegment = .assets; assetSegment = .plugins }
        ))
        list.append(RaceCommand(
            id: "go-memory",
            symbol: "circle.hexagongrid.fill",
            title: "打开记忆",
            hint: "工作台 → 资产 → 记忆",
            shortcut: nil,
            run: { tab = .workbench; workbenchSegment = .assets; assetSegment = .memory }
        ))
        list.append(RaceCommand(
            id: "go-settings",
            symbol: "gearshape.fill",
            title: "打开设置",
            hint: "主题、机器、模板与体检",
            shortcut: nil,
            run: { tab = .settings }
        ))
        list.append(RaceCommand(
            id: "inspector-overview",
            symbol: "sidebar.right",
            title: "检视器：概览",
            hint: "看它最近在说什么",
            shortcut: nil,
            run: { inspectorTab = .overview }
        ))
        list.append(RaceCommand(
            id: "inspector-receipt",
            symbol: "tray.full.fill",
            title: "检视器：回执",
            hint: "这个环境发回来的消息",
            shortcut: nil,
            run: { inspectorTab = .receipt }
        ))
        list.append(RaceCommand(
            id: "inspector-approval",
            symbol: "checklist",
            title: "检视器：审批",
            hint: "待批准的计划",
            shortcut: nil,
            run: { inspectorTab = .approval }
        ))
        return list
    }
}

// MARK: - 段控条

/// 段控条：系统标准分段控件，外面只加一条 1px 分隔线。
struct RaceSegmentBar<Selection: Hashable>: View {
    let theme: RaceTheme
    @Binding var selection: Selection
    let items: [(String, Selection)]

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(items, id: \.1) { item in
                Text(item.0).tag(item.1)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, RaceTheme.Space.s4)
        .padding(.vertical, RaceTheme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 状态块

/// 空 / 加载中 / 失败 共用的状态块：图标 + 一句话 + 下一步。
struct RaceStateBlock: View {
    let theme: RaceTheme
    let symbol: String
    let title: String
    let detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: RaceTheme.Space.s3) {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundColor(theme.mutedForeground)
            Text(title)
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text(detail)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.mutedForeground)
                .multilineTextAlignment(.center)
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 360)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(RaceTheme.Space.s8)
    }
}

// MARK: - 命令面板浮层

/// ⌘K 命令面板：搜索框 + 命令列表（Spotlight 的做法，但用系统控件）。
struct RaceCommandPaletteOverlay: View {
    let theme: RaceTheme
    let commands: [RaceCommand]
    let onPick: (RaceCommand) -> Void
    let onDismiss: () -> Void

    @State private var query: String = ""
    @FocusState private var fieldFocused: Bool

    private var filtered: [RaceCommand] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return commands }
        return commands.filter {
            $0.title.localizedCaseInsensitiveContains(key)
                || $0.hint.localizedCaseInsensitiveContains(key)
        }
    }

    var body: some View {
        ZStack {
            theme.scrim
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0) {
                HStack(spacing: RaceTheme.Space.s2) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(theme.mutedForeground)
                    TextField("搜索命令", text: $query)
                        .textFieldStyle(.plain)
                        .font(RaceTheme.TypeScale.body)
                        .foregroundColor(theme.foreground)
                        .focused($fieldFocused)
                        .onSubmit { if let first = filtered.first { onPick(first) } }
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(theme.passive)
                        }
                        .buttonStyle(.plain)
                        .help("清空")
                    }
                }
                .padding(.horizontal, RaceTheme.Space.s4)
                .frame(height: 40)

                Divider().overlay(theme.border)

                if filtered.isEmpty {
                    Text("没有叫「" + query + "」的命令。")
                        .font(RaceTheme.TypeScale.bodySm)
                        .foregroundColor(theme.mutedForeground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(RaceTheme.Space.s4)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(filtered) { command in
                                row(command)
                            }
                        }
                    }
                    .frame(maxHeight: 320)
                }
            }
            .frame(width: 520)
            .background(theme.popover)
            .overlay(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous))
            .onAppear { fieldFocused = true }
            .onExitCommand { onDismiss() }
        }
    }

    private func row(_ command: RaceCommand) -> some View {
        Button {
            onPick(command)
        } label: {
            HStack(spacing: RaceTheme.Space.s3) {
                Image(systemName: command.symbol)
                    .font(.system(size: 13))
                    .foregroundColor(theme.accent)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(command.title)
                        .font(RaceTheme.TypeScale.body)
                        .foregroundColor(theme.foreground)
                    Text(command.hint)
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                }
                Spacer(minLength: 0)
                if let shortcut = command.shortcut {
                    Text(shortcut)
                        .font(RaceTheme.TypeScale.monoSm)
                        .foregroundColor(theme.passive)
                }
            }
            .padding(.horizontal, RaceTheme.Space.s4)
            .padding(.vertical, RaceTheme.Space.s2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 收件箱流（从版本 A 搬过来，内容不变）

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
            if model.isLoading && rows.isEmpty {
                RaceStateBlock(
                    theme: theme,
                    symbol: "hourglass",
                    title: "正在读回执",
                    detail: "从本机 cao-server 读所有环境的收件箱。"
                )
            } else if let error = model.errorMessage {
                RaceStateBlock(
                    theme: theme,
                    symbol: "exclamationmark.triangle",
                    title: "读不到 cao-server",
                    detail: error + "\n\n下一步：确认 cao-server 在跑，然后点「重新连接」。",
                    actionTitle: "重新连接",
                    action: { Task { await model.refreshAsync() } }
                )
            } else if rows.isEmpty {
                RaceStateBlock(
                    theme: theme,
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
}
