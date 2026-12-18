import SwiftUI
import AppKit
import MuseLoopKit

/// 插件管理：能看到装了哪些插件，能校验一个插件来源，能删掉插件。
///
/// 结构照 CAO Web UI 的插件面板：先一块「校验来源」，再一块「已装插件」。
/// 删除是二次确认的动作：先把还在用这个插件技能的 terminal 显示出来，用户确认后才真删。
/// 外观按 macOS 的规矩：颜色只落在状态点与徽章上，一屏只有一个彩色主操作。
struct PluginListView: View {
    @ObservedObject var model: PluginListModel
    /// 旧调用方还传品牌配色；新版面板走 RaceTheme，这里只留一个兼容位。
    private let palette: BrandPalette
    @Environment(\.colorScheme) private var scheme

    init(model: PluginListModel, palette: BrandPalette? = nil) {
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
                ScrollView {
                    VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
                        warningBanner
                        validateSection
                        content
                        actionNotice
                    }
                    .padding(RaceTheme.Space.s4)
                }
            }
            .background(theme.background)
            .sheet(item: deleteTargetBinding) { plugin in
                deleteSheet(plugin)
            }
        }
    }

    /// 等确认删除的那个插件（sheet 的绑定：弹窗关掉就等于取消删除）。
    private var deleteTargetBinding: Binding<CAOInstalledPlugin?> {
        Binding(
            get: { model.pendingDeletePlugin },
            set: { newValue in
                if newValue == nil { model.cancelDelete() }
            }
        )
    }

    // MARK: - 头

    private var header: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            Text("插件")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Badge(count: model.plugins.count)
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + Self.timeText(lastUpdated))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            Spacer(minLength: 0)
            MuseLoopKit.GhostButton("", icon: "arrow.clockwise") { model.refresh() }
                .disabled(model.isLoading)
                .help("重新读一遍已装插件")
                .accessibilityLabel("刷新插件列表")
        }
        .padding(.horizontal, RaceTheme.Space.s4)
        .padding(.vertical, RaceTheme.Space.s3)
    }

    /// CAO 随响应带回来的不可信内容警告：原文显示，不改写。
    @ViewBuilder
    private var warningBanner: some View {
        if !model.untrustedContentWarning.isEmpty {
            HStack(alignment: .top, spacing: RaceTheme.Space.s2) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 15))
                    .foregroundColor(theme.running)
                Text(model.untrustedContentWarning)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(RaceTheme.Space.s3)
            .background(theme.card)
            .overlay(
                RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous)
                    .strokeBorder(theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous))
        }
    }

    /// 校验一个插件来源：填目录或仓库地址，出一份结论。
    private var validateSection: some View {
        Card(title: "校验插件来源", icon: "checkmark.shield") {
            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                HStack(spacing: RaceTheme.Space.s2) {
                    TextField("插件目录或仓库地址", text: $model.sourceText)
                        .textFieldStyle(.roundedBorder)
                        .font(RaceTheme.TypeScale.bodySm)
                    MuseLoopKit.SecondaryButton(model.isValidating ? "校验中…" : "校验") {
                        model.validate()
                    }
                    .disabled(model.isValidating
                        || model.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let report = model.validationReport {
                    validationReport(report)
                } else {
                    Text("填一个本机目录或 git 仓库地址，先看它能不能装、有哪些技能，再决定要不要装。")
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func validationReport(_ report: CAOPluginValidationReport) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
            Text((report.name ?? report.root) + "：" + report.summaryText)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.foreground)
            if !report.skillNames.isEmpty {
                Text("技能：" + report.skillNames.joined(separator: "、"))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(report.findings) { finding in
                HStack(alignment: .top, spacing: RaceTheme.Space.s2) {
                    Badge(text: finding.severityDisplayName)
                    Text(finding.message)
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - 列表（四态）

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            VStack(spacing: RaceTheme.Space.s2) {
                LoadingState(rowCount: 3)
                Text("准备读取 CAO 的插件列表…")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            .padding(RaceTheme.Space.s4)
            .frame(maxWidth: .infinity, alignment: .top)
        case .loading:
            LoadingState(rowCount: 3)
                .padding(RaceTheme.Space.s4)
                .frame(maxWidth: .infinity, alignment: .top)
        case .empty:
            EmptyState(
                icon: "puzzlepiece.extension",
                title: "还没有装插件",
                message: "cao-server 在跑，但一个插件都没装。下一步：先在上面校验一个插件来源，确认没问题再装。"
            )
            .frame(maxWidth: .infinity)
            .padding(.top, RaceTheme.Space.s4)
        case .failed(let message):
            ErrorState(
                title: "读不到插件列表",
                message: "cao-server 没回插件列表。下一步：确认 cao-server 在跑，再点重试。",
                statusCode: message,
                onRetry: { model.refresh() }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        case .loaded(let listing):
            VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
                SectionHeader(title: "已装插件", count: listing.plugins.count)
                if listing.plugins.isEmpty {
                    Text("这个插件列表是空的。")
                        .font(RaceTheme.TypeScale.bodySm)
                        .foregroundColor(theme.mutedForeground)
                }
                ForEach(listing.plugins) { plugin in
                    pluginRow(plugin)
                    Divider().overlay(theme.border)
                }
            }
        }
    }

    /// 一行插件：状态点 + 名字 + 版本 + 来源 + 技能，末尾是删除。
    private func pluginRow(_ plugin: CAOInstalledPlugin) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
            HStack(spacing: RaceTheme.Space.s2) {
                ListRow(
                    state: plugin.findings.contains { $0.severity == "fatal" } ? .failed : .idle,
                    title: plugin.name,
                    profile: (plugin.version.map { "v" + $0 + " · " } ?? "")
                        + plugin.source.kindDisplayName,
                    activity: plugin.projectedSkillNames.isEmpty
                        ? "不提供技能"
                        : "技能：" + plugin.projectedSkillNames.joined(separator: "、"),
                    artifact: nil
                )
                .help(plugin.source.location)
                MuseLoopKit.GhostButton("", icon: "trash") {
                    model.requestDelete(name: plugin.name)
                }
                .disabled(model.deletingName != nil)
                .help("删除插件 " + plugin.name)
                .accessibilityLabel("删除插件 " + plugin.name)
            }
            Text(plugin.source.location)
                .font(RaceTheme.TypeScale.monoSm)
                .foregroundColor(theme.passive)
                .lineLimit(1)
                .truncationMode(.middle)
            if !plugin.unprojectedSkillNames.isEmpty {
                Text("没投影出去：" + plugin.unprojectedSkillNames.joined(separator: "、"))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                    .lineLimit(2)
            }
            ForEach(plugin.findings) { finding in
                HStack(alignment: .top, spacing: RaceTheme.Space.s2) {
                    Badge(text: finding.severityDisplayName)
                    Text(finding.message)
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.vertical, RaceTheme.Space.s2)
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
        .background(theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous)
                .strokeBorder(theme.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.card, style: .continuous))
    }

    // MARK: - 删除确认

    /// 删除确认：先把还在用这个插件的 terminal 摆出来，用户确认后才真删。
    private func deleteSheet(_ plugin: CAOInstalledPlugin) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            Text("删除插件 " + plugin.name + "？")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text("删掉之后它提供的技能就没了，正在用这些技能的 agent 会拿到一个找不到的技能。操作不可撤销。")
                .font(RaceTheme.TypeScale.body)
                .foregroundColor(theme.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
            if plugin.affectedSessions.isEmpty {
                Text("没有还在跑的 terminal 用到它提供的技能，删掉不会打断谁。")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            } else {
                Text(String(plugin.affectedSessions.count) + " 个还在跑的 terminal 用到它提供的技能：")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.foreground)
                ForEach(plugin.affectedSessions) { session in
                    Text(affectedSessionText(session))
                        .font(RaceTheme.TypeScale.monoSm)
                        .foregroundColor(theme.mutedForeground)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Toggle("连它的数据目录一起删", isOn: $model.purgeData)
                .font(RaceTheme.TypeScale.bodySm)
            HStack(spacing: RaceTheme.Space.s2) {
                Spacer(minLength: 0)
                MuseLoopKit.SecondaryButton("取消") { model.cancelDelete() }
                MuseLoopKit.DangerButton(
                    model.deletingName != nil ? "正在删…" : "删除插件",
                    icon: "trash"
                ) {
                    model.confirmDelete()
                }
                .disabled(model.deletingName != nil)
            }
        }
        .padding(RaceTheme.Space.s5)
        .frame(width: 520)
        .background(theme.popover)
    }

    /// 时间只显示到分秒。
    static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    /// 一个受影响 terminal 的一行文字。
    private func affectedSessionText(_ session: CAOPluginAffectedSession) -> String {
        let parts = [session.sessionName, session.terminalID, session.profileName]
        return parts.joined(separator: " · ") + " · " + session.skillNames.joined(separator: ", ")
    }
}
