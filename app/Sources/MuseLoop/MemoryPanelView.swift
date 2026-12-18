import SwiftUI
import AppKit
import MuseLoopKit

/// memory 面板：看长期记忆、搜、导出。
///
/// 结构照 CAO Web UI 2.5.5 的 MemoryPanel：作用域与类型过滤、搜索框、列表。
/// 空态、错误态、动作失败都是明确的一态，失败原因原样显示。
struct MemoryPanelView: View {
    @ObservedObject var model: MemoryPanelModel
    /// 导出时选的作用域与归属（同一个 (scope, scope_id) 组合）。
    @State private var exportTargetIndex: Int = 0
    /// 视图模式：列表还是关系图（对应 CAO Web UI 的 List / Graph 切换）。
    @State private var viewMode: MemoryViewMode
    /// 关系图的数据源。
    @StateObject private var graphModel: MemoryGraphModel
    private let palette: BrandPalette

    /// - Parameters:
    ///   - model: 记忆面板的数据源（票 #25 的模型）。
    ///   - palette: 品牌配色。
    ///   - initialViewMode: 初始显示哪一页（渲染自检要直接看关系图那一页）。
    ///   - graphModel: 关系图的数据源（渲染自检要注入已经读好的那个）。
    init(
        model: MemoryPanelModel,
        palette: BrandPalette? = nil,
        initialViewMode: MemoryViewMode = .list,
        graphModel: MemoryGraphModel? = nil
    ) {
        self.model = model
        _viewMode = State(initialValue: initialViewMode)
        _graphModel = StateObject(wrappedValue: graphModel ?? MemoryGraphModel())
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            filters
            actionBanner
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .onChange(of: model.scopeFilter) { _ in
            model.refresh()
        }
        .onChange(of: model.typeFilter) { _ in
            model.refresh()
        }
        // 删除是不可逆的：必须二次确认，确认框里写清删的是哪一条。
        //
        // 这里为什么绕着写：
        // - 文案与按钮标题抽成静态函数（deletionNotice / deletionButtonTitle），
        //   里面是普通的字符串拼接，不在字面量里；
        // - 显示一律用 Text(verbatim:)，不走字面量重载。
        // 原因：字面量里再套拼接与可选值的 ??，SwiftUI 的类型检查器会在
        // LocalizedStringKey 与 String 两个重载之间反复试，复杂一点直接超时
        // （2026-12-18 实测：unable to type-check this expression in reasonable time）。
        .confirmationDialog(
            L10n.s("Delete this memory?"),
            isPresented: deletionDialogBinding,
            presenting: model.pendingDeletion
        ) { entry in
            Button(role: .destructive) {
                model.confirmDeletion()
            } label: {
                Text(verbatim: Self.deletionButtonTitle(entry))
            }
            Button(role: .cancel) {
                model.cancelDeletion()
            } label: {
                Text(L10n.s("Cancel"))
            }
        } message: { entry in
            Text(verbatim: Self.deletionNotice(entry))
        }
    }

    /// 二次确认弹窗的开关：弹窗关掉就等于「取消删除」。
    ///
    /// 单独拎出来写：写在修饰符里会让类型检查器在一个已经很长的表达式里
    /// 反复试各种重载（实测直接超时）。
    private var deletionDialogBinding: Binding<Bool> {
        Binding(
            get: { model.pendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    model.cancelDeletion()
                }
            }
        )
    }

    /// 确认框上那个危险按钮的标题：写清删的是哪一条、能不能恢复。
    static func deletionButtonTitle(_ entry: CAOMemorySummary) -> String {
        return L10n.s("Deleted  #2") + entry.key + L10n.s(" (cannot be recovered)")
    }

    /// 确认框里的话：删的是哪一条（键 + 作用域）、删掉能不能恢复。
    ///
    /// 写成普通函数返回 String：ViewBuilder 里直接拼字面量会让类型检查器超时
    /// （见上面 confirmationDialog 那段注释）。
    static func deletionNotice(_ entry: CAOMemorySummary) -> String {
        var scope = entry.scopeDisplayName
        if let scopeID = entry.scopeID, !scopeID.isEmpty {
            scope += " / " + scopeID
        }
        return L10n.s("What will be deleted is “") + entry.key + L10n.s("” (") + scope + L10n.s("). Once deleted it cannot be found again — the server keeps no backup.")
            + L10n.s("This server route requires the admin scope (cao:admin); without it the server answers 403.")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Long-term memory"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text(L10n.s("Updated  #2") + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            TextField(L10n.s("Search keyword"), text: $model.searchText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .frame(width: 180)
                .onSubmit { model.search() }
            Button(L10n.s("Search")) {
                model.search()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
            Button(L10n.s("Refresh")) {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// 作用域与类型过滤。
    private var filters: some View {
        HStack(spacing: 8) {
            viewModePicker
            scopeFilterPicker
            typeFilterPicker
            Spacer()
            exportButton
        }
    }

    /// 视图模式（列表 / 关系图）。
    private var viewModePicker: some View {
        Picker("", selection: $viewMode) {
            ForEach(MemoryViewMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 160)
    }

    /// 作用域过滤。
    ///
    /// 这个过滤同时决定关系图是按哪个作用域加载的：
    /// 导出到 Obsidian 时服务端按同一个作用域投影（不另设一套作用域选择）。
    private var scopeFilterPicker: some View {
        Picker("", selection: $model.scopeFilter) {
            Text(L10n.s("All scopes")).tag("")
            ForEach(model.availableScopes, id: \.self) { scope in
                Text(scope).tag(scope)
            }
        }
        .labelsHidden()
        .frame(width: 150)
    }

    /// 类型过滤。
    private var typeFilterPicker: some View {
        Picker("", selection: $model.typeFilter) {
            Text(L10n.s("All types")).tag("")
            ForEach(Self.memoryTypes, id: \.self) { type in
                Text(type).tag(type)
            }
        }
        .labelsHidden()
        .frame(width: 130)
    }

    /// 导出：先选作用域与归属，再选保存位置。
    private var exportButton: some View {
        HStack(spacing: 6) {
            if !model.exportTargets.isEmpty {
                Picker("", selection: $exportTargetIndex) {
                    ForEach(Array(model.exportTargets.enumerated()), id: \.offset) { index, target in
                        Text(Self.targetLabel(target)).tag(index)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
            }
            // redact 是服务端真支持的参数（GET /memory/export?redact=true）。
            Toggle(L10n.s("Redacted"), isOn: $model.redactEnabled)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .help(L10n.s("The server's GET /memory/export takes a redact parameter: when it is on, sensitive content is replaced with [REDACTED:…]; when it is off, topics with sensitive content are not exported at all"))
            Button(model.isExporting ? L10n.s("Exporting…") : L10n.s("Export")) {
                presentExportPanel()
            }
            .font(.system(size: 12))
            .disabled(model.isExporting || model.exportTargets.isEmpty)
        }
    }

    /// 动作结果与失败原因：失败时必须看得到原因。
    @ViewBuilder
    private var actionBanner: some View {
        if let message = model.actionMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
                .fixedSize(horizontal: false, vertical: true)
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
        switch model.state {
        case .idle:
            Text(L10n.s("The memory has not been read yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading CAO's memory…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(model.isSearchMode ? L10n.s("No memory was found") : L10n.s("No memory yet"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(model.isSearchMode
                     ? L10n.s("Search again with another keyword. Search filters by name, with the same scope as the CAO memory list.")
                     : L10n.s("The cao-server is up but no memory matches the current filter. Clear the filter, or let an agent record one."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read CAO's memory"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.s("Retry")) {
                    model.refresh()
                }
                .font(.system(size: 12))
            }
        case .loaded:
            VStack(alignment: .leading, spacing: 6) {
                if model.isSearchMode {
                    Text(L10n.s("Search results (") + String(model.searchHits.count) + L10n.s(") #2"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    ForEach(model.searchHits) { hit in
                        searchRow(hit)
                    }
                } else {
                    Text(L10n.s("Memory (") + String(model.entries.count) + L10n.s(") #2"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    ForEach(model.entries) { entry in
                        entryRow(entry)
                    }
                }
            }
        }
    }

    /// 列表里的一行。
    private func entryRow(_ entry: CAOMemorySummary) -> some View {
        HStack(spacing: 6) {
            Text(entry.key)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Text(entry.scopeDisplayName)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Text(entry.typeDisplayName)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if !entry.tags.isEmpty {
                Text(entry.tags.joined(separator: ","))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
            }
            Spacer()
            Text(Self.shortTime(entry.updatedAt))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            deleteButton(entry)
        }
    }

    /// 搜索结果里的一行：跟列表一样，只是标出命中的关键词。
    private func searchRow(_ entry: CAOMemorySummary) -> some View {
        HStack(spacing: 6) {
            Text(entry.key)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Text(entry.scopeDisplayName)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Text(entry.typeDisplayName)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if !entry.tags.isEmpty {
                Text(entry.tags.joined(separator: ","))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
            }
            Spacer()
            Text(Self.shortTime(entry.updatedAt))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            deleteButton(entry)
        }
    }

    /// 每一行末尾的删除按钮：点了只是「选中要删的那一条」，
    /// 真正删除要走二次确认（不可恢复的操作不一步到位）。
    private func deleteButton(_ entry: CAOMemorySummary) -> some View {
        Button(L10n.s("Delete #2")) {
            model.requestDeletion(of: entry)
        }
        .font(.system(size: 11))
        .buttonStyle(.borderless)
        .disabled(model.isDeleting)
        .help(L10n.s("Delete this memory (it cannot be recovered; you are asked to confirm first, and this server route needs the admin scope cao:admin)"))
    }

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
        // 时间按系统区域格式化，不写死 HH:mm:ss。
        date.formatted(date: .omitted, time: .standard)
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
        case .list: return L10n.s("List")
        case .graph: return L10n.s("Relation graph")
        }
    }
}
