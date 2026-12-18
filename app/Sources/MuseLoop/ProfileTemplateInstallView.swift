import SwiftUI
import MuseLoopKit

/// 从模板安装 profile 的弹窗：选模板 → 填配置 → 看渲染结果 → 装进 CAO。
///
/// 字段来自模板自己的 JSON Schema（GET /agents/profiles/templates/{category}/{name}/schema），
/// 不是写死的表单。
struct ProfileTemplateInstallView: View {
    @ObservedObject var model: ProfileTemplateInstallModel
    private let palette: BrandPalette
    /// 装成功后的回调：外层据此刷新列表。
    var onInstalled: (CAOProfileInstallResult) -> Void = { _ in }
    /// 站点一键装成功后的回调：外层据此刷新列表（弹窗不收）。
    var onSiteInstalled: (CAOProfileInstallResult) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss

    init(
        model: ProfileTemplateInstallModel,
        palette: BrandPalette? = nil,
        onInstalled: @escaping (CAOProfileInstallResult) -> Void = { _ in },
        onSiteInstalled: @escaping (CAOProfileInstallResult) -> Void = { _ in }
    ) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.onInstalled = onInstalled
        self.onSiteInstalled = onSiteInstalled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.s("Install profile from template"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            siteInstallRow

            pickerRow(title: L10n.s("Template")) {
                Picker("", selection: Binding(
                    get: { model.selectedTemplateName },
                    set: { model.selectTemplate($0) }
                )) {
                    ForEach(model.templates) { template in
                        Text(template.name).tag(template.name)
                    }
                }
                .labelsHidden()
            }

            if let schema = model.schema {
                ForEach(schema.fields) { field in
                    VStack(alignment: .leading, spacing: 2) {
                        fieldRow(title: field.name + (field.required ? L10n.s(" (required)") : "")) {
                            TextField(
                                field.description.isEmpty ? field.name : field.description,
                                text: Binding(
                                    get: { model.configValues[field.name] ?? "" },
                                    set: { model.setValue(field.name, to: $0) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                        }
                        // 票 #51 第 1 条：自动配置不替用户编的字段，
                        // 要把**为什么**摆出来（逐字段说明，不是一句笼统的话）。
                        if let reason = model.fieldReasons[field.name] {
                            Text(field.name + L10n.s(": ") + reason)
                                .font(.system(size: 11))
                                .foregroundColor(palette.color(for: .muted))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !model.missingRequiredFields.isEmpty {
                    Text(L10n.s("Still empty: ") + model.missingRequiredFields.joined(separator: L10n.s(", ")))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                if !model.unresolvedFieldNames.isEmpty {
                    Text(L10n.s("Auto configuration does not invent values for you — it needs your real ones: ") + model.unresolvedFieldNames.joined(separator: L10n.s(", ")))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            fieldRow(title: L10n.s("Profile name")) {
                TextField(L10n.s("The name used when installing into CAO"), text: $model.profileName)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 8) {
                Button(L10n.s("View the rendering result")) {
                    model.preview()
                }
                .font(.system(size: 12))
                .disabled(!model.canPreview)
                if let preview = model.previewContent {
                    Text(L10n.s("Rendered ") + String(preview.count) + L10n.s(" characters"))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
            }

            if let preview = model.previewContent {
                ScrollView {
                    Text(preview)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 150)
                .background(palette.color(for: .white))
            }

            if let error = model.errorMessage {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.s("Install failed"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let result = model.installResult {
                Text(L10n.s("Installed: ") + result.message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }

            Spacer()

            HStack {
                Button(L10n.s("Cancel")) {
                    dismiss()
                }
                .font(.system(size: 12))
                Spacer()
                Button(model.isBusy ? L10n.s("Installing…") : L10n.s("Install into CAO")) {
                    model.install()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canInstall)
            }
        }
        .padding(14)
        .frame(width: 520)
        .background(palette.color(for: .canvas))
        .onAppear {
            // 装成功由模型回调：这时才收起弹窗并通知外层刷新列表。
            model.onInstalled = { result in
                onInstalled(result)
                dismiss()
            }
            // 站点一键装成功只刷新列表，弹窗留着（可以连着点几个）。
            model.onSiteInstalled = { result in
                onSiteInstalled(result)
            }
            model.loadTemplates()
        }
    }

    /// 站点提供的一键安装：一排 chip。
    ///
    /// chip 来自部署方给的 ui-presets.json，界面不能改它们；
    /// 但**点 chip 是写操作**（会往 CAO 的本地 profile store 里写文件），
    /// 所以点下去先出确认框，不标「只读」——这一栏会改机器上的东西。
    @ViewBuilder
    private var siteInstallRow: some View {
        if !model.siteInstalls.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(L10n.s("One-click site install"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .brandBlue))
                    Text(L10n.s("Provided by the deployer"))
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                }
                Text(L10n.s("Clicking a chip really installs it (it writes to CAO's local profile store) and asks for confirmation first."))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                HStack(spacing: 6) {
                    ForEach(model.siteInstalls) { preset in
                        Button {
                            // 写操作：先记下要装什么，等用户确认。
                            model.requestSiteInstall(preset)
                        } label: {
                            Text(preset.label)
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                        .help(preset.source)
                        .disabled(model.isBusy)
                    }
                }
                if let pending = model.pendingSiteInstall {
                    siteInstallConfirmBox(pending)
                }
                if let message = model.siteInstallMessage {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 站点一键安装的确认框：装的是什么、从哪装、后果是什么，都写清。
    private func siteInstallConfirmBox(_ preset: CAOUIInstallPreset) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Confirm profile installation (a write)"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            confirmRow(L10n.s("What is being installed"), preset.label)
            confirmRow(L10n.s("Where it is installed from"), preset.source)
            confirmRow("provider", preset.provider ?? L10n.s("By the profile's own frontmatter"))
            Text(L10n.s("Installing writes files into CAO's local profile store; files with the same name are overwritten."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(L10n.s("Confirm install")) {
                    model.confirmSiteInstall()
                }
                .font(.system(size: 12, weight: .semibold))
                Button(L10n.s("Cancel")) {
                    model.cancelSiteInstall()
                }
                .font(.system(size: 12))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(palette.color(for: .white))
    }

    /// 确认框里的一行「标签: 值」。
    private func confirmRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
                .frame(width: 90, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 一行带标题的选择控件。
    private func pickerRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
                .frame(width: 130, alignment: .leading)
            content()
        }
    }

    /// 一行带标题的输入框。
    private func fieldRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
                .frame(width: 130, alignment: .leading)
            content()
        }
    }
}
