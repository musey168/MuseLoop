import SwiftUI
import MuseLoopKit

/// 插件管理：能看到装了哪些插件，能校验一个插件来源，能删掉插件。
///
/// 结构照 CAO Web UI 2.5.5 的插件面板：先一块「校验来源」，再一块「已装插件」。
/// 删除是二次确认的动作：先把还在用这个插件技能的 terminal 显示出来，用户确认后才真删。
struct PluginListView: View {
    @ObservedObject var model: PluginListModel
    private let palette: BrandPalette

    init(model: PluginListModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            warningBanner
            actionBanner
            validateSection
            content
            deleteConfirmation
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Plugins"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text(L10n.s("Updated  #2") + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button(L10n.s("Refresh")) {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// CAO 随响应带回来的不可信内容警告：原文显示，不改写。
    @ViewBuilder
    private var warningBanner: some View {
        if !model.untrustedContentWarning.isEmpty {
            Text(model.untrustedContentWarning)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.color(for: .white))
        }
    }

    /// 动作结果与失败原因：失败时必须看得到原因。
    @ViewBuilder
    private var actionBanner: some View {
        if let message = model.actionMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
        }
        if let error = model.actionErrorMessage {
            Text(error)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 校验一个插件来源：填目录或仓库地址，出一份结论。
    private var validateSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Validate plugin source"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            HStack(spacing: 6) {
                TextField(L10n.s("Plugin directory or repository URL"), text: $model.sourceText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                Button(model.isValidating ? L10n.s("Validating…") : L10n.s("Validate")) {
                    model.validate()
                }
                .font(.system(size: 11))
                .disabled(model.isValidating || model.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let report = model.validationReport {
                validationReport(report)
            }
        }
    }

    private func validationReport(_ report: CAOPluginValidationReport) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text((report.name ?? report.root) + L10n.s(": ") + report.summaryText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if !report.skillNames.isEmpty {
                Text(L10n.s("Skill: ") + report.skillNames.joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(report.findings) { finding in
                Text(finding.severityDisplayName + L10n.s(" | ") + finding.message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("List not loaded yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading CAO's plugin list…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("No plugin installed yet"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("The cao-server is up but no plugin is installed."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read CAO's plugin list"))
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
        case .loaded(let listing):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(listing.plugins) { plugin in
                    pluginRow(plugin)
                }
            }
        }
    }

    private func pluginRow(_ plugin: CAOInstalledPlugin) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(plugin.name)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                if let version = plugin.version {
                    Text("v" + version)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                Text(plugin.projectedSkillNames.isEmpty
                    ? L10n.s("Provides no skills")
                    : L10n.s("Skill: ") + plugin.projectedSkillNames.joined(separator: ", "))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                Spacer()
                Button(model.deletingName == plugin.name ? L10n.s("Deleting…") : L10n.s("Delete…")) {
                    model.requestDelete(name: plugin.name)
                }
                .font(.system(size: 11))
                .disabled(model.deletingName != nil)
            }
            Text(plugin.source.kindDisplayName + L10n.s(": ") + plugin.source.location)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            if !plugin.unprojectedSkillNames.isEmpty {
                Text(L10n.s("Not projected: ") + plugin.unprojectedSkillNames.joined(separator: ", "))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(plugin.findings) { finding in
                Text(finding.severityDisplayName + L10n.s(" | ") + finding.message)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.color(for: .white))
    }

    /// 删除确认：先把还在用这个插件的 terminal 摆出来，用户确认后才真删。
    @ViewBuilder
    private var deleteConfirmation: some View {
        if let plugin = model.pendingDeletePlugin {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Deleted plugin ") + plugin.name + L10n.s("?"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if plugin.affectedSessions.isEmpty {
                    Text(L10n.s("No running terminal uses the skills it provides."))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                } else {
                    Text(plugin.affectedSessions.count.formatted(.number) + L10n.s(" running terminals use the skills it provides: "))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                    ForEach(plugin.affectedSessions) { session in
                        Text(affectedSessionText(session))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                    }
                }
                Toggle(L10n.s("Delete its data directory as well"), isOn: $model.purgeData)
                    .font(.system(size: 11))
                HStack(spacing: 6) {
                    Button(L10n.s("Cancel")) {
                        model.cancelDelete()
                    }
                    .font(.system(size: 11))
                    Button(L10n.s("Confirm Delete")) {
                        model.confirmDelete()
                    }
                    .font(.system(size: 11))
                    .disabled(model.deletingName != nil)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.color(for: .white))
        }
    }

    /// 时间只显示到分秒。
    static func timeText(_ date: Date) -> String {
        // 时间按系统区域格式化，不写死 HH:mm:ss。
        date.formatted(date: .omitted, time: .standard)
    }

    /// 一个受影响 terminal 的一行文字。
    private func affectedSessionText(_ session: CAOPluginAffectedSession) -> String {
        let parts = [session.sessionName, session.terminalID, session.profileName]
        return parts.joined(separator: "·") + "·" + session.skillNames.joined(separator: ", ")
    }
}
