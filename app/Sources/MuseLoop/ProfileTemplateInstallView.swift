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
    @Environment(\.colorScheme) private var scheme

    /// 面板主题（与外壳同源）。
    private var theme: RaceTheme { RacePanelTokens.race(mode: scheme == .dark ? .dark : .light) }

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
            Text("从模板安装 profile")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)

            siteInstallRow

            pickerRow(title: "模板") {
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
                        fieldRow(title: field.name + (field.required ? "（必填）" : "")) {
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
                            Text(field.name + "：" + reason)
                                .font(RaceTheme.TypeScale.caption)
                                .foregroundColor(theme.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !model.missingRequiredFields.isEmpty {
                    Text("还没填：" + model.missingRequiredFields.joined(separator: "、"))
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                }
                if !model.unresolvedFieldNames.isEmpty {
                    Text("自动配置不替你编，要你自己的真实值：" + model.unresolvedFieldNames.joined(separator: "、"))
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            fieldRow(title: "profile 名") {
                TextField("装进 CAO 时用的名字", text: $model.profileName)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 8) {
                Button("看渲染结果") {
                    model.preview()
                }
                .font(RaceTheme.TypeScale.bodySm)
                .disabled(!model.canPreview)
                if let preview = model.previewContent {
                    Text("已渲染 " + String(preview.count) + " 字符")
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                }
            }

            if let preview = model.previewContent {
                ScrollView {
                    Text(preview)
                        .font(RaceTheme.TypeScale.monoSm)
                        .foregroundColor(theme.foreground)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 150)
                .background(theme.card)
            }

            if let error = model.errorMessage {
                VStack(alignment: .leading, spacing: 2) {
                    Text("没装成")
                        .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                        .foregroundColor(theme.foreground)
                    Text(error)
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let result = model.installResult {
                Text("装好了：" + result.message)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
            }

            Spacer()

            HStack {
                Button("取消") {
                    dismiss()
                }
                .font(RaceTheme.TypeScale.bodySm)
                Spacer()
                Button(model.isBusy ? "正在装…" : "装进 CAO") {
                    model.install()
                }
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .disabled(!model.canInstall)
            }
        }
        .padding(14)
        .frame(width: 520)
        .background(theme.background)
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
                    Text("站点一键安装")
                        .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                        .foregroundColor(theme.failure)
                    Text("部署方提供")
                        .font(RaceTheme.TypeScale.micro)
                        .foregroundColor(theme.mutedForeground)
                }
                Text("点 chip 会真的装（写 CAO 的本地 profile store），装之前会再确认一次。")
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.mutedForeground)
                HStack(spacing: 6) {
                    ForEach(model.siteInstalls) { preset in
                        Button {
                            // 写操作：先记下要装什么，等用户确认。
                            model.requestSiteInstall(preset)
                        } label: {
                            Text(preset.label)
                                .font(RaceTheme.TypeScale.caption)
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
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 站点一键安装的确认框：装的是什么、从哪装、后果是什么，都写清。
    private func siteInstallConfirmBox(_ preset: CAOUIInstallPreset) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("确认安装 profile（写操作）")
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .foregroundColor(theme.foreground)
            confirmRow("装的是什么", preset.label)
            confirmRow("从哪装", preset.source)
            confirmRow("provider", preset.provider ?? "按 profile 自己的 frontmatter")
            Text("装上以后会往 CAO 的本地 profile store 里写文件；同名文件会被覆盖。")
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.foreground)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("确认安装") {
                    model.confirmSiteInstall()
                }
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                Button("取消") {
                    model.cancelSiteInstall()
                }
                .font(RaceTheme.TypeScale.bodySm)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(theme.card)
    }

    /// 确认框里的一行「标签: 值」。
    private func confirmRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(RaceTheme.TypeScale.caption.weight(.semibold))
                .foregroundColor(theme.foreground)
                .frame(width: 90, alignment: .leading)
            Text(value)
                .font(RaceTheme.TypeScale.monoSm)
                .foregroundColor(theme.mutedForeground)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 一行带标题的选择控件。
    private func pickerRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.mutedForeground)
                .frame(width: 130, alignment: .leading)
            content()
        }
    }

    /// 一行带标题的输入框。
    private func fieldRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.mutedForeground)
                .frame(width: 130, alignment: .leading)
            content()
        }
    }
}
