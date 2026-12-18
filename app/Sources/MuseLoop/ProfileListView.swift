import SwiftUI
import AppKit
import MuseLoopKit

/// profile 列表：能看到所有 profile 及其来源，能从模板安装，能新建，能克隆/导出/导入/删除。
///
/// 结构照 CAO Web UI 的 profile 面板（列表按来源分组，每行给出名字、说明与来源），
/// 外观按 macOS 的规矩：表面分四层、颜色只落在状态点与徽章上、一屏只有一个彩色主操作。
/// 数据流一行没改：过滤在前端做（票 #52 的 B11），列表取全一次，筛选只切本地数据。
struct ProfileListView: View {
    @ObservedObject var model: ProfileListModel
    /// 旧调用方还传品牌配色；新版面板走 RaceTheme，这里只留一个兼容位。
    private let palette: BrandPalette
    @Environment(\.colorScheme) private var scheme

    @StateObject private var installModel = ProfileTemplateInstallModel()
    @StateObject private var createModel = ProfileCreateModel()
    @StateObject private var actionsModel = ProfileActionsModel()
    @State private var isInstalling = false
    @State private var isCreating = false
    /// 正在编辑的 profile（只有本地 store 里的能编辑）。
    @State private var editingProfile: CAOAgentProfile?
    /// 正在克隆的 profile（等用户起新名字）。
    @State private var cloningProfile: CAOAgentProfile?
    /// 克隆时填的新名字。
    @State private var cloneName: String = ""
    /// 验收截图用：启动时打开的删除确认只开一次。
    @State private var didOpenStartSheet = false

    init(model: ProfileListModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    private var mode: RaceThemeMode { scheme == .dark ? .dark : .light }
    private var theme: RaceTheme { RacePanelTokens.race(mode: mode) }

    var body: some View {
        RacePanelChrome {
            VStack(spacing: 0) {
                header
                Divider().overlay(theme.border)
                filterBar
                Divider().overlay(theme.border)
                content
            }
            .background(theme.background)
            .sheet(isPresented: $isInstalling) {
                ProfileTemplateInstallView(model: installModel, palette: palette) { _ in
                    // 装完刷新同一份列表，不另起一套。
                    model.refresh()
                } onSiteInstalled: { _ in
                    // 站点一键装完也刷新同一份列表（弹窗留着，可以连着点几个）。
                    model.refresh()
                }
            }
            .sheet(isPresented: $isCreating) {
                ProfileCreateView(model: createModel, palette: palette) { _ in
                    model.refresh()
                }
            }
            .sheet(item: $editingProfile) { profile in
                ProfileEditorView(
                    model: ProfileEditorModel(profileName: profile.name),
                    palette: palette
                ) { _ in
                    // 存完刷新同一份列表，不另起一套。
                    model.refresh()
                }
            }
            .sheet(item: $cloningProfile) { profile in
                cloneSheet(profile)
            }
            .sheet(item: deleteTargetBinding) { profile in
                deleteSheet(profile)
            }
            .onAppear {
                // 删完真删掉了：刷新同一份列表，不另起一套。
                actionsModel.onChanged = { model.refresh() }
                // 验收截图用：MUSELOOP_START_PROFILE_SHEET=create 直接打开新建表单。
                if ProcessInfo.processInfo.environment["MUSELOOP_START_PROFILE_SHEET"] == "create" {
                    createModel.reset()
                    isCreating = true
                }
            }
            .onChange(of: model.profiles.count) { _ in
                // 验收截图用：MUSELOOP_START_PROFILE_SHEET=delete 直接打开删除确认。
                guard !didOpenStartSheet,
                      ProcessInfo.processInfo.environment["MUSELOOP_START_PROFILE_SHEET"] == "delete",
                      let first = model.profiles.first(where: { $0.source == "local" }) else { return }
                didOpenStartSheet = true
                actionsModel.requestDelete(name: first.name, isLocal: true)
            }
        }
    }

    /// 等确认删除的那个 profile（只有本地 store 里的能删）。
    /// sheet 的绑定：弹窗关掉就等于取消删除。
    private var deleteTargetBinding: Binding<CAOAgentProfile?> {
        Binding(
            get: {
                guard let name = actionsModel.pendingDeleteName else { return nil }
                return model.profiles.first { $0.name == name }
            },
            set: { newValue in
                if newValue == nil { actionsModel.cancelDelete() }
            }
        )
    }

    // MARK: - 头

    private var header: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            Text("Profile")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Badge(count: model.profiles.count)
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + SessionListView.timeText(lastUpdated))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            Spacer(minLength: 0)
            MuseLoopKit.GhostButton("", icon: "arrow.clockwise") { model.refresh() }
                .disabled(model.isLoading)
                .help("重新读一遍 CAO 的 Profile 列表")
                .accessibilityLabel("刷新 Profile 列表")
            MuseLoopKit.SecondaryButton("导入", icon: "square.and.arrow.down") { presentImportPanel() }
                .help("从 .md 文件导入一个 Profile")
            MuseLoopKit.SecondaryButton("从模板安装", icon: "shippingbox") {
                installModel.reset()
                isInstalling = true
            }
            .help("从模板或站点预设装一个 Profile")
            MuseLoopKit.PrimaryButton("新建 Profile", icon: "plus") {
                createModel.reset()
                isCreating = true
            }
            .help("按服务端 schema 新建一个 Profile")
        }
        .padding(.horizontal, RaceTheme.Space.s4)
        .padding(.vertical, RaceTheme.Space.s3)
    }

    /// 过滤条：按 provider、按来源。筛选在前端做，不再问服务端。
    private var filterBar: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            Text("筛选")
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
            Picker("来源", selection: $model.sourceFilter) {
                Text("全部来源").tag("")
                ForEach(model.availableSources, id: \.self) { source in
                    Text(source).tag(source)
                }
            }
            .labelsHidden()
            .frame(width: 150)
            Picker("Provider", selection: $model.providerFilter) {
                Text("全部 Provider").tag("")
                ForEach(model.availableProviders, id: \.self) { provider in
                    Text(ProfileListModel.providerDisplayName(provider)).tag(provider)
                }
            }
            .labelsHidden()
            .frame(width: 170)
            if model.isLoadingProviders {
                Text("正在补读 Provider…")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            if let problem = model.providerErrorMessage {
                Text(problem)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Text("显示 " + String(model.filteredProfiles.count) + " / " + String(model.profiles.count))
                .font(RaceTheme.TypeScale.monoSm)
                .foregroundColor(theme.passive)
        }
        .padding(.horizontal, RaceTheme.Space.s4)
        .padding(.vertical, RaceTheme.Space.s2)
    }

    // MARK: - 内容（四态）

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            VStack(spacing: RaceTheme.Space.s2) {
                LoadingState(rowCount: 3)
                    .padding(RaceTheme.Space.s4)
                Text("准备读取 CAO 的 Profile 列表…")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        case .loading:
            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                LoadingState(rowCount: 4)
            }
            .padding(RaceTheme.Space.s4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        case .empty:
            EmptyState(
                icon: "person.crop.rectangle.stack",
                title: "还没有 Profile",
                message: "cao-server 在跑，但一个 Profile 都没有。下一步：从模板装一个，或直接新建一个。",
                action: AnyView(
                    MuseLoopKit.PrimaryButton("新建 Profile", icon: "plus") {
                        createModel.reset()
                        isCreating = true
                    }
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
                ErrorState(
                    title: "读不到 Profile 列表",
                    message: "cao-server 没回 Profile 列表。下一步：确认 cao-server 在跑，再点重试。",
                    statusCode: message,
                    onRetry: { model.refresh() }
                )
            }
            .padding(RaceTheme.Space.s4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        case .loaded:
            loadedContent
        }
    }

    @ViewBuilder
    private var loadedContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
                if model.filteredProfiles.isEmpty {
                    EmptyState(
                        icon: "line.3.horizontal.decrease.circle",
                        title: "没有符合筛选条件的 Profile",
                        message: "把「来源」或「Provider」筛选清掉就能看到全部 "
                            + String(model.profiles.count) + " 个。"
                    )
                    .padding(.top, RaceTheme.Space.s4)
                }
                ForEach(model.groupedProfiles, id: \.source) { group in
                    VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
                        SectionHeader(title: Self.sourceLabel(group.source))
                            .padding(.horizontal, RaceTheme.Space.s4)
                        ForEach(group.profiles) { profile in
                            row(profile)
                            Divider().overlay(theme.border).padding(.leading, RaceTheme.Space.s4)
                        }
                    }
                }
                if let message = actionsModel.message {
                    notice(text: message, isFailure: false)
                }
                if let error = actionsModel.errorMessage {
                    notice(text: error, isFailure: true)
                }
            }
            .padding(.vertical, RaceTheme.Space.s2)
            .padding(.bottom, RaceTheme.Space.s4)
        }
    }

    /// 动作结果：成功是提示，失败要写清出了什么问题。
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

    /// 一行 profile：状态点 + 名字 + 来源 + 说明，末尾是动作。
    private func row(_ profile: CAOAgentProfile) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            ListRow(
                state: profile.loadable ? .readyToReview : .failed,
                title: profile.name,
                profile: Self.sourceLabel(profile.source) + " · "
                    + ProfileListModel.providerDisplayName(model.providerByName[profile.name] ?? ""),
                activity: profile.description.isEmpty ? nil : profile.description,
                artifact: profile.role.isEmpty ? nil : profile.role
            )
            .help(profile.description)
            if !profile.loadable {
                Badge(text: "装不上")
            }
            rowActions(profile)
        }
        .padding(.horizontal, RaceTheme.Space.s2)
    }

    /// 行尾动作：图标按钮，鼠标停上去有说明。
    @ViewBuilder
    private func rowActions(_ profile: CAOAgentProfile) -> some View {
        HStack(spacing: RaceTheme.Space.s1) {
            if profile.source == "local" {
                MuseLoopKit.GhostButton("", icon: "pencil") { editingProfile = profile }
                    .help("编辑 " + profile.name)
                    .accessibilityLabel("编辑 " + profile.name)
            }
            MuseLoopKit.GhostButton("", icon: "doc.on.doc") {
                cloneName = profile.name + "-copy"
                cloningProfile = profile
            }
            .help("克隆 " + profile.name)
            .accessibilityLabel("克隆 " + profile.name)
            MuseLoopKit.GhostButton("", icon: "square.and.arrow.up") {
                presentExportPanel(for: profile)
            }
            .help("导出 " + profile.name)
            .accessibilityLabel("导出 " + profile.name)
            if profile.source == "local" {
                // 内置的 profile 服务端不认删除，所以不给入口；这里只给本地 store 的。
                MuseLoopKit.GhostButton("", icon: "trash") {
                    actionsModel.requestDelete(name: profile.name, isLocal: true)
                }
                .help("删除 " + profile.name)
                .accessibilityLabel("删除 " + profile.name)
            }
        }
    }

    /// 来源的中文说法（分组标题与副标题共用）。
    static func sourceLabel(_ source: String) -> String {
        switch source {
        case "local": return "本地"
        case "built-in": return "内置"
        case "custom": return "自定义"
        case "": return "来源未知"
        default: return source
        }
    }

    // MARK: - 删除确认

    /// 删除的二次确认：写清后果，并列出引用着它的 workflow 与 flow。
    private func deleteSheet(_ profile: CAOAgentProfile) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            Text("删除 Profile " + profile.name + "？")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text("这一下会移除本地 store 里的这份文档：界面上找不回来，也不能再编辑它。已经跑着的 agent 不受影响，操作不可撤销。")
                .font(RaceTheme.TypeScale.body)
                .foregroundColor(theme.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)

            if actionsModel.isCheckingReferences {
                Text("正在查哪些 workflow 与 flow 用着它…")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            } else if actionsModel.referencedWorkflows.isEmpty && actionsModel.referencedFlows.isEmpty {
                Text("没有 workflow 或 flow 用着它，删掉不会弄坏别的东西。")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            } else {
                if !actionsModel.referencedWorkflows.isEmpty {
                    Text("这些 workflow 的步骤用着它，删掉之后它们会跑不起来：")
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.foreground)
                    ForEach(actionsModel.referencedWorkflows, id: \.self) { name in
                        Text(name)
                            .font(RaceTheme.TypeScale.monoSm)
                            .foregroundColor(theme.mutedForeground)
                            .lineLimit(1)
                    }
                }
                if !actionsModel.referencedFlows.isEmpty {
                    Text("这些 flow 的定时任务用着它，删掉之后它们会跑不起来：")
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.foreground)
                    ForEach(actionsModel.referencedFlows, id: \.self) { name in
                        Text(name)
                            .font(RaceTheme.TypeScale.monoSm)
                            .foregroundColor(theme.mutedForeground)
                            .lineLimit(1)
                    }
                }
            }

            Text("键入 " + profile.name + " 以确认删除：")
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
            TextField("输入 Profile 名", text: $actionsModel.deleteConfirmationInput)
                .textFieldStyle(.roundedBorder)
                .font(RaceTheme.TypeScale.monoSm)
                .frame(maxWidth: 320)
            if let error = actionsModel.errorMessage {
                Text(error)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: RaceTheme.Space.s2) {
                Spacer(minLength: 0)
                MuseLoopKit.SecondaryButton("算了") { actionsModel.cancelDelete() }
                MuseLoopKit.DangerButton(
                    actionsModel.busyAction == "delete" ? "正在删…" : "删除 " + profile.name,
                    icon: "trash"
                ) {
                    actionsModel.confirmDelete(name: profile.name)
                }
                .disabled(
                    actionsModel.busyAction == "delete"
                        || actionsModel.isCheckingReferences
                        || !actionsModel.canConfirmDelete(name: profile.name)
                )
            }
        }
        .padding(RaceTheme.Space.s5)
        .frame(width: 520)
        .background(theme.popover)
    }

    // MARK: - 克隆

    /// 克隆弹窗：起个新名字就复制一份。
    private func cloneSheet(_ profile: CAOAgentProfile) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            Text("克隆 Profile")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text("把 " + profile.name + " 复制成一份自己的：frontmatter 里的 name 会改成新名字。")
                .font(RaceTheme.TypeScale.body)
                .foregroundColor(theme.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
            TextField("新 Profile 名", text: $cloneName)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
            if !cloneName.trimmingCharacters(in: .whitespaces).isEmpty
                && !CAOProfileDocument.isValidName(cloneName.trimmingCharacters(in: .whitespaces)) {
                Text("这个名字 CAO 不认：只能用字母、数字、下划线与短横线，最长 64 个字符。")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = actionsModel.errorMessage {
                Text(error)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: RaceTheme.Space.s2) {
                Spacer(minLength: 0)
                MuseLoopKit.SecondaryButton("取消") { cloningProfile = nil }
                MuseLoopKit.PrimaryButton(
                    actionsModel.busyAction == "clone" ? "正在克隆…" : "克隆",
                    icon: "doc.on.doc"
                ) {
                    let source = profile.name
                    let target = cloneName.trimmingCharacters(in: .whitespaces)
                    cloningProfile = nil
                    actionsModel.clone(sourceName: source, newName: target)
                }
                .disabled(actionsModel.busyAction == "clone"
                    || !CAOProfileDocument.isValidName(cloneName.trimmingCharacters(in: .whitespaces)))
            }
        }
        .padding(RaceTheme.Space.s5)
        .frame(width: 520)
        .background(theme.popover)
    }

    // MARK: - 导出与导入

    /// 导出：先选保存位置，再让模型去写盘。
    private func presentExportPanel(for profile: CAOAgentProfile) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = profile.name + ".md"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                actionsModel.export(name: profile.name, to: url)
                model.refresh()
            }
        }
    }

    /// 导入：选一个 .md 文件，读进来建一个新 profile。
    private func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                actionsModel.importProfile(from: url)
                model.refresh()
            }
        }
    }
}
