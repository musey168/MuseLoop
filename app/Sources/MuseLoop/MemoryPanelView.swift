import SwiftUI
import AppKit
import MuseLoopKit

/// memory 面板：看长期记忆、搜、导出、删除。
///
/// 结构照 CAO Web UI 的 MemoryPanel：作用域与类型过滤、搜索框、列表与关系图两种看法。
/// 空态、错误态、动作失败都是明确的一态，失败原因原样显示。
/// 外观按 macOS 的规矩：颜色只落在状态点与徽章上，一屏只有一个彩色主操作。
struct MemoryPanelView: View {
    @ObservedObject var model: MemoryPanelModel
    /// 导出时选的作用域与归属（同一个 (scope, scope_id) 组合）。
    @State private var exportTargetIndex: Int = 0
    /// 视图模式：列表还是关系图（对应 CAO Web UI 的 List / Graph 切换）。
    @State private var viewMode: MemoryViewMode
    /// 关系图的数据源。
    @StateObject private var graphModel: MemoryGraphModel
    /// 旧调用方还传品牌配色；新版面板走 RaceTheme，这里只留一个兼容位。
    private let palette: BrandPalette
    @Environment(\.colorScheme) private var scheme

    /// - Parameters:
    ///   - model: 记忆面板的数据源（票 #25 的模型）。
    ///   - palette: 旧的品牌配色（新面板走 RaceTheme）。
    ///   - initialViewMode: 初始显示哪一页（渲染自检要直接看关系图那一页）。
    ///   - graphModel: 关系图的数据源（渲染自检要注入已经读好的那个）。
    init(
        model: MemoryPanelModel,
        palette: BrandPalette? = nil,
        initialViewMode: MemoryViewMode = Self.initialMemoryViewMode(),
        graphModel: MemoryGraphModel? = nil
    ) {
        self.model = model
        _viewMode = State(initialValue: initialViewMode)
        _graphModel = StateObject(wrappedValue: graphModel ?? MemoryGraphModel())
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    /// 验收截图用：MUSELOOP_MEMORY_VIEW=graph 直接落在关系图那一页。
    static func initialMemoryViewMode() -> MemoryViewMode {
        ProcessInfo.processInfo.environment["MUSELOOP_MEMORY_VIEW"] == "graph" ? .graph : .list
    }

    private var mode: RaceThemeMode { scheme == .dark ? .dark : .light }
    private var theme: RaceTheme { RacePanelTokens.race(mode: mode) }

    var body: some View {
        RacePanelChrome {
            VStack(spacing: 0) {
                header
                Divider().overlay(theme.border)
                filters
                Divider().overlay(theme.border)
                content
            }
            .background(theme.background)
            .onChange(of: model.scopeFilter) { _ in
                model.refresh()
            }
            .onChange(of: model.typeFilter) { _ in
                model.refresh()
            }
            .sheet(item: deletionTargetBinding) { entry in
                deleteSheet(entry)
            }
            .onAppear {
                // 验收截图用：MUSELOOP_MEMORY_SEARCH 直接带着关键词进搜索态。
                if let keyword = ProcessInfo.processInfo.environment["MUSELOOP_MEMORY_SEARCH"],
                   !keyword.isEmpty,
                   model.searchText.isEmpty {
                    model.searchText = keyword
                    model.search()
                }
            }
        }
    }

    /// 等确认删除的那条记忆（sheet 的绑定：弹窗关掉就等于取消删除）。
    private var deletionTargetBinding: Binding<CAOMemorySummary?> {
        Binding(
            get: { model.pendingDeletion },
            set: { newValue in
                if newValue == nil { model.cancelDeletion() }
            }
        )
    }

    // MARK: - 头

    private var header: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            Text("记忆")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Badge(count: model.entries.count)
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + Self.timeText(lastUpdated))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            Spacer(minLength: 0)
            TextField("搜关键词", text: $model.searchText)
                .textFieldStyle(.roundedBorder)
                .font(RaceTheme.TypeScale.bodySm)
                .frame(width: 200)
                .onSubmit { model.search() }
            MuseLoopKit.SecondaryButton("搜索", icon: "magnifyingglass") { model.search() }
                .disabled(model.isLoading)
            MuseLoopKit.GhostButton("", icon: "arrow.clockwise") { model.refresh() }
                .disabled(model.isLoading)
                .help("重新读一遍记忆")
                .accessibilityLabel("刷新记忆列表")
        }
        .padding(.horizontal, RaceTheme.Space.s4)
        .padding(.vertical, RaceTheme.Space.s3)
    }

    /// 作用域与类型过滤 + 导出。
    private var filters: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            Picker("看法", selection: $viewMode) {
                ForEach(MemoryViewMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
            Picker("作用域", selection: $model.scopeFilter) {
                Text("全部作用域").tag("")
                ForEach(model.availableScopes, id: \.self) { scope in
                    Text(scope).tag(scope)
                }
            }
            .labelsHidden()
            .frame(width: 140)
            Picker("类型", selection: $model.typeFilter) {
                Text("全部类型").tag("")
                ForEach(Self.memoryTypes, id: \.self) { type in
                    Text(type).tag(type)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            Spacer(minLength: 0)
            exportControls
        }
        .padding(.horizontal, RaceTheme.Space.s4)
        .padding(.vertical, RaceTheme.Space.s2)
    }

    /// 导出：先选作用域与归属，再选保存位置。
    private var exportControls: some View {
        HStack(spacing: RaceTheme.Space.s2) {
            if !model.exportTargets.isEmpty {
                Picker("导出作用域", selection: $exportTargetIndex) {
                    ForEach(Array(model.exportTargets.enumerated()), id: \.offset) { index, target in
                        Text(Self.targetLabel(target)).tag(index)
                    }
                }
                .labelsHidden()
                .frame(width: 180)
            }
            // redact 是服务端真支持的参数（GET /memory/export?redact=true）。
            Toggle("脱敏", isOn: $model.redactEnabled)
                .toggleStyle(.checkbox)
                .font(RaceTheme.TypeScale.caption)
                .help("服务端 GET /memory/export 收 redact 参数：开着时敏感内容被换成 [REDACTED:…]；关着时带敏感内容的话题整个不导出")
            MuseLoopKit.SecondaryButton(model.isExporting ? "导出中…" : "导出到 Obsidian", icon: "square.and.arrow.up") {
                presentExportPanel()
            }
            .disabled(model.isExporting || model.exportTargets.isEmpty)
        }
    }

    // MARK: - 内容（四态）

    @ViewBuilder
    private var content: some View {
        if viewMode == .graph {
            graphContent
        } else {
            listContent
        }
    }

    /// 关系图那一页。
    @ViewBuilder
    private var graphContent: some View {
        MemoryGraphView(model: graphModel, palette: palette)
            .task(id: model.displayedEntries.map { $0.id }.joined(separator: "|")) {
                // 把加载这批条目时用的作用域一起给过去：
                // 导出到 Obsidian 时服务端按这个作用域投影，
                // 不能从图上第一个节点猜（列表混了多个作用域时会取错）。
                graphModel.reload(entries: model.displayedEntries, scope: model.scopeFilter)
            }
    }

    /// 列表那一页。
    @ViewBuilder
    private var listContent: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                    switch model.state {
                    case .idle:
                        LoadingState(rowCount: 3)
                            .padding(RaceTheme.Space.s4)
                    case .loading:
                        LoadingState(rowCount: 4)
                            .padding(RaceTheme.Space.s4)
                    case .empty:
                        EmptyState(
                            icon: model.isSearchMode ? "magnifyingglass" : "brain",
                            title: model.isSearchMode ? "没搜到记忆" : "还没有记忆",
                            message: model.isSearchMode
                                ? "换个关键词再搜一次。搜索按键名过滤，口径与 CAO 的记忆列表一致。"
                                : "cao-server 在跑，但当前过滤条件下没有记忆。下一步：清掉过滤条件，或让 agent 记一条。"
                        )
                        .padding(.top, RaceTheme.Space.s4)
                    case .failed(let message):
                        ErrorState(
                            title: "读不到记忆",
                            message: "cao-server 没回记忆列表。下一步：确认 cao-server 在跑，再点重试。",
                            statusCode: message,
                            onRetry: { model.refresh() }
                        )
                        .padding(RaceTheme.Space.s4)
                    case .loaded:
                        if model.isSearchMode {
                            SectionHeader(title: "搜索结果", count: model.searchHits.count)
                                .padding(.horizontal, RaceTheme.Space.s4)
                            ForEach(model.searchHits) { hit in
                                entryRow(hit)
                                Divider().overlay(theme.border).padding(.leading, RaceTheme.Space.s4)
                            }
                        } else {
                            SectionHeader(title: "记忆", count: model.entries.count)
                                .padding(.horizontal, RaceTheme.Space.s4)
                            ForEach(model.entries) { entry in
                                entryRow(entry)
                                Divider().overlay(theme.border).padding(.leading, RaceTheme.Space.s4)
                            }
                        }
                    }
                    actionNotice
                }
                .padding(.bottom, RaceTheme.Space.s4)
            }
        }
    }

    /// 列表里的一行：键 + 作用域 + 类型 + 标签 + 更新时间。
    private func entryRow(_ entry: CAOMemorySummary) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            ListRow(
                state: .idle,
                title: entry.key,
                profile: entry.scopeDisplayName,
                activity: entry.typeDisplayName
                    + (entry.tags.isEmpty ? "" : " · " + entry.tags.joined(separator: "、")),
                duration: Self.shortTime(entry.updatedAt)
            )
            MuseLoopKit.GhostButton("", icon: "trash") {
                model.requestDeletion(of: entry)
            }
            .disabled(model.isDeleting)
            .help("删除这条记忆（不可恢复，会先让你确认）")
            .accessibilityLabel("删除记忆 " + entry.key)
        }
        .padding(.horizontal, RaceTheme.Space.s2)
    }

    /// 动作结果与失败原因：失败时必须看得到原因。
    @ViewBuilder
    private var actionNotice: some View {
        if let message = model.actionMessage {
            notice(text: message, isFailure: false)
        }
        if let error = model.actionErrorMessage {
            notice(text: error, isFailure: true)
        }
    }

    private func notice(text: String, isFailure: Bool) -> some View {
        HStack(alignment: .top, spacing: RaceTheme.Space.s2) {
            Image(systemName: isFailure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundColor(isFailure ? theme.failure : theme.review)
            Text(text)
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.foreground)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(RaceTheme.Space.s3)
        .padding(.horizontal, RaceTheme.Space.s4)
    }

    // MARK: - 删除确认

    /// 二次确认：写清删的是哪一条、能不能恢复。
    private func deleteSheet(_ entry: CAOMemorySummary) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            Text("删除这条记忆？")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text(Self.deletionNotice(entry))
                .font(RaceTheme.TypeScale.body)
                .foregroundColor(theme.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
            if let error = model.actionErrorMessage {
                Text(error)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: RaceTheme.Space.s2) {
                Spacer(minLength: 0)
                MuseLoopKit.SecondaryButton("取消") { model.cancelDeletion() }
                MuseLoopKit.DangerButton(Self.deletionButtonTitle(entry), icon: "trash") {
                    model.confirmDeletion()
                }
                .disabled(model.isDeleting)
            }
        }
        .padding(RaceTheme.Space.s5)
        .frame(width: 520)
        .background(theme.popover)
    }

    /// 确认框上那个危险按钮的标题：写清删的是哪一条、能不能恢复。
    static func deletionButtonTitle(_ entry: CAOMemorySummary) -> String {
        return "删除 " + entry.key + "（不可恢复）"
    }

    /// 确认框里的话：删的是哪一条（键 + 作用域）、删掉能不能恢复。
    static func deletionNotice(_ entry: CAOMemorySummary) -> String {
        var scope = entry.scopeDisplayName
        if let scopeID = entry.scopeID, !scopeID.isEmpty {
            scope += " / " + scopeID
        }
        return "要删的是「" + entry.key + "」（" + scope + "）。删掉就找不回来了，服务端不做备份。"
            + "服务端这条路由要管理员权限（cao:admin），权限不够会回 403。"
    }

    // MARK: - 导出

    /// 导出：先选保存位置，再让模型去下载并写盘。
    private func presentExportPanel() {
        guard model.exportTargets.indices.contains(exportTargetIndex) else { return }
        let target = model.exportTargets[exportTargetIndex]
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "cao-memory-" + target.scope + ".tar.gz"
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                model.export(scope: target.scope, scopeID: target.scopeID, to: url)
            }
        }
    }

    /// 可选的记忆类型（与 CAO 的一致）。
    static let memoryTypes = ["user", "feedback", "project", "reference"]

    /// 导出目标的标签：作用域 + 归属。
    static func targetLabel(_ target: (scope: String, scopeID: String?)) -> String {
        if let scopeID = target.scopeID, !scopeID.isEmpty {
            return target.scope + " / " + scopeID
        }
        return target.scope
    }

    /// 时间只显示到分秒。
    static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    /// CAO 给的是 ISO-8601 原文，这里截到分钟显示。
    static func shortTime(_ iso: String) -> String {
        guard iso.count >= 16 else { return iso }
        return String(iso.prefix(16)).replacingOccurrences(of: "T", with: " ")
    }
}

/// memory 页的两个视图模式。
enum MemoryViewMode: String, CaseIterable, Identifiable {
    /// 列表。
    case list
    /// 关系图。
    case graph

    var id: String { rawValue }

    /// 标签上的中文名。
    var title: String {
        switch self {
        case .list: return "列表"
        case .graph: return "关系图"
        }
    }
}
