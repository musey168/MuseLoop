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
            "删除这条记忆？",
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
                Text("取消")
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
        return "删除 " + entry.key + "（不可恢复）"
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
        return "要删的是「" + entry.key + "」（" + scope + "）。删掉就找不回来了，服务端不做备份。"
            + "服务端这条路由要管理员权限（cao:admin），权限不够会回 403。"
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("长期记忆")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            TextField("搜关键词", text: $model.searchText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .frame(width: 180)
                .onSubmit { model.search() }
            Button("搜索") {
                model.search()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
            Button("刷新") {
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
            Text("全部作用域").tag("")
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
            Text("全部类型").tag("")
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
            Toggle("脱敏", isOn: $model.redactEnabled)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .help("服务端 GET /memory/export 收 redact 参数：开着时敏感内容被换成 [REDACTED:…]；关着时带敏感内容的话题整个不导出")
            Button(model.isExporting ? "导出中…" : "导出") {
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
            Text("还没读记忆")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读 CAO 的记忆…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(model.isSearchMode ? "没搜到记忆" : "还没有记忆")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(model.isSearchMode
                     ? "换个关键词再搜一次。搜索按键名过滤，口径与 CAO 的记忆列表一致。"
                     : "cao-server 起来了，但当前过滤条件下没有记忆。先清掉过滤条件，或让 agent 记一条。")
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到 CAO 的记忆")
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
        case .loaded:
            VStack(alignment: .leading, spacing: 6) {
                if model.isSearchMode {
                    Text("搜索结果（" + String(model.searchHits.count) + "）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    ForEach(model.searchHits) { hit in
                        searchRow(hit)
                    }
                } else {
                    Text("记忆（" + String(model.entries.count) + "）")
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
        Button("删除") {
            model.requestDeletion(of: entry)
        }
        .font(.system(size: 11))
        .buttonStyle(.borderless)
        .disabled(model.isDeleting)
        .help("删除这条记忆（不可恢复，会先让你确认；服务端这条路由要管理员权限 cao:admin）")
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
