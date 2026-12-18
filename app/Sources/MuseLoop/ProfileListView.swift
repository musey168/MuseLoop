import SwiftUI
import AppKit
import MuseLoopKit

/// profile 列表：能看到所有 profile 及其来源，能从模板安装，能新建，能克隆/导出/导入/删除。
///
/// 结构照 CAO Web UI 2.5.5 的 profile 面板：列表按来源分组，每行给出名字、说明与来源；
/// 装模板与新建各自是一个弹窗。空态与错误态都是明确的一态。
/// 过滤在前端做（票 #52 的 B11）：列表取全一次，筛选下拉只切本地数据。
struct ProfileListView: View {
    @ObservedObject var model: ProfileListModel
    private let palette: BrandPalette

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

    init(model: ProfileListModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            filterBar
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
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
        .onAppear {
            // 删完真删掉了：刷新同一份列表，不另起一套。
            actionsModel.onChanged = { model.refresh() }
        }
        .overlay(alignment: .top) {
            if let pending = actionsModel.pendingDeleteName {
                deleteConfirmation(pending)
            }
        }
    }

    /// 删除的二次确认：写清后果，并列出引用着它的 workflow。
    private func deleteConfirmation(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("删掉 profile " + name + "？")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("这一下会移除本地 store 里的这份文档：界面上找不回来，也不能再编辑它，已经跑的 agent 不受影响。不可撤销。")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
            if actionsModel.isCheckingReferences {
                Text("正在查哪些 workflow 与 flow 用着它…")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                if actionsModel.referencedWorkflows.isEmpty && actionsModel.referencedFlows.isEmpty {
                    Text("没有 workflow 或 flow 用着它。")
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                if !actionsModel.referencedWorkflows.isEmpty {
                    Text("这些 workflow 的步骤用着它，删掉之后它们会跑不起来：")
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .brandBlue))
                    Text(actionsModel.referencedWorkflows.joined(separator: "、"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                }
                if !actionsModel.referencedFlows.isEmpty {
                    Text("这些 flow 的定时任务用着它，删掉之后它们会跑不起来：")
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .brandBlue))
                    Text(actionsModel.referencedFlows.joined(separator: "、"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                }
            }
            // CAO 的 ConfirmModal 口径：键入 profile 名才放行删除。
            Text("键入 " + name + " 以确认删除：")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            TextField("输入 profile 名", text: $actionsModel.deleteConfirmationInput)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            if let error = actionsModel.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("算了") {
                    actionsModel.cancelDelete()
                }
                .font(.system(size: 12))
                Spacer()
                Button(actionsModel.busyAction == "delete" ? "正在删…" : "确认删除") {
                    actionsModel.confirmDelete(name: name)
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(
                    actionsModel.busyAction == "delete"
                        || actionsModel.isCheckingReferences
                        || !actionsModel.canConfirmDelete(name: name)
                )
            }
        }
        .padding(12)
        .frame(width: 460)
        .background(palette.color(for: .white))
        .shadow(radius: 4)
        .padding(12)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Profile")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + SessionListView.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            if let message = actionsModel.message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            if let error = actionsModel.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("从模板安装") {
                installModel.reset()
                isInstalling = true
            }
            .font(.system(size: 12))
            Button("导入") {
                presentImportPanel()
            }
            .font(.system(size: 12))
            Button("新建 profile") {
                createModel.reset()
                isCreating = true
            }
            .font(.system(size: 12))
            Button("刷新") {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// 过滤条：按 provider、按来源。筛选在前端做，不再问服务端。
    private var filterBar: some View {
        HStack(spacing: 8) {
            Text("筛选")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Picker("provider", selection: $model.providerFilter) {
                Text("全部 provider").tag("")
                ForEach(model.availableProviders, id: \.self) { provider in
                    Text(ProfileListModel.providerDisplayName(provider)).tag(provider)
                }
            }
            .labelsHidden()
            .frame(width: 180)
            Picker("来源", selection: $model.sourceFilter) {
                Text("全部来源").tag("")
                ForEach(model.availableSources, id: \.self) { source in
                    Text(source).tag(source)
                }
            }
            .labelsHidden()
            .frame(width: 140)
            Text("筛选在前端做：列表取全一次，切筛选不再问服务端")
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            if model.isLoadingProviders {
                Text("正在补读 provider…")
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let problem = model.providerErrorMessage {
                Text(problem)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            Spacer()
            Text("显示 " + String(model.filteredProfiles.count) + " / " + String(model.profiles.count))
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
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
            Text("正在读 CAO 的 profile…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text("还没有 profile")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text("cao-server 起来了，但一个 profile 都没有。从模板装一个，或直接新建一个。")
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到 CAO 的 profile 列表")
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
            VStack(alignment: .leading, spacing: 10) {
                if model.filteredProfiles.isEmpty {
                    Text("没有符合筛选条件的 profile。")
                        .font(.system(size: 12))
                        .foregroundColor(palette.color(for: .muted))
                }
                ForEach(model.groupedProfiles, id: \.source) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("来源：" + group.source)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(palette.color(for: .muted))
                        ForEach(group.profiles) { profile in
                            row(profile)
                        }
                    }
                }
            }
        }
    }

    private func row(_ profile: CAOAgentProfile) -> some View {
        HStack(spacing: 6) {
            Text(profile.name)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Text(profile.source.isEmpty ? "来源未知" : profile.source)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Text(ProfileListModel.providerDisplayName(model.providerByName[profile.name] ?? ""))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if !profile.role.isEmpty {
                Text(profile.role)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if !profile.loadable {
                Text("装不上")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            if !profile.description.isEmpty {
                Text(profile.description)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
            }
            Spacer()
            if profile.source == "local" {
                Button("编辑") {
                    editingProfile = profile
                }
                .font(.system(size: 11))
            }
            Button("克隆") {
                cloneName = profile.name + "-copy"
                cloningProfile = profile
            }
            .font(.system(size: 11))
            Button("导出") {
                presentExportPanel(for: profile)
            }
            .font(.system(size: 11))
            if profile.source == "local" {
                // 内置的 profile 服务端不认删除，所以不给入口；这里只给本地 store 的。
                Button("删除") {
                    actionsModel.requestDelete(name: profile.name, isLocal: true)
                }
                .font(.system(size: 11))
            }
        }
    }

    // MARK: - 克隆

    /// 克隆弹窗：起个新名字就复制一份。
    private func cloneSheet(_ profile: CAOAgentProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("克隆 profile")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("把 " + profile.name + " 复制成一份自己的：frontmatter 里的 name 会改成新名字。")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
            TextField("新 profile 名", text: $cloneName)
                .textFieldStyle(.roundedBorder)
            if !cloneName.trimmingCharacters(in: .whitespaces).isEmpty
                && !CAOProfileDocument.isValidName(cloneName.trimmingCharacters(in: .whitespaces)) {
                Text("这个名字 CAO 不认：只能用字母、数字、下划线与短横线，最长 64 个字符。")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let error = actionsModel.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("取消") {
                    cloningProfile = nil
                }
                .font(.system(size: 12))
                Spacer()
                Button(actionsModel.busyAction == "clone" ? "正在克隆…" : "克隆") {
                    let source = profile.name
                    let target = cloneName.trimmingCharacters(in: .whitespaces)
                    cloningProfile = nil
                    actionsModel.clone(sourceName: source, newName: target)
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(actionsModel.busyAction == "clone"
                    || !CAOProfileDocument.isValidName(cloneName.trimmingCharacters(in: .whitespaces)))
            }
        }
        .padding(14)
        .frame(width: 460)
        .background(palette.color(for: .canvas))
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
