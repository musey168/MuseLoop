import SwiftUI
import MuseLoopKit

/// profile 列表：能看到所有 profile 及其来源，能从模板安装，能新建。
///
/// 结构照 CAO Web UI 2.5.5 的 profile 面板：列表按来源分组，每行给出名字、说明与来源；
/// 装模板与新建各自是一个弹窗。空态与错误态都是明确的一态。
struct ProfileListView: View {
    @ObservedObject var model: ProfileListModel
    private let palette: BrandPalette

    @StateObject private var installModel = ProfileTemplateInstallModel()
    @StateObject private var createModel = ProfileCreateModel()
    @State private var isInstalling = false
    @State private var isCreating = false
    /// 正在编辑的 profile（只有本地 store 里的能编辑）。
    @State private var editingProfile: CAOAgentProfile?

    init(model: ProfileListModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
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
            Button("从模板安装") {
                installModel.reset()
                isInstalling = true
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
            if profile.source == "local" {
                Button("编辑") {
                    editingProfile = profile
                }
                .font(.system(size: 11))
            }
            Spacer()
        }
    }
}
