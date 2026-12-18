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

    @Environment(\.dismiss) private var dismiss

    init(
        model: ProfileTemplateInstallModel,
        palette: BrandPalette? = nil,
        onInstalled: @escaping (CAOProfileInstallResult) -> Void = { _ in }
    ) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.onInstalled = onInstalled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("从模板安装 profile")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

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
                                .font(.system(size: 11))
                                .foregroundColor(palette.color(for: .muted))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !model.missingRequiredFields.isEmpty {
                    Text("还没填：" + model.missingRequiredFields.joined(separator: "、"))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                if !model.unresolvedFieldNames.isEmpty {
                    Text("自动配置不替你编，要你自己的真实值：" + model.unresolvedFieldNames.joined(separator: "、"))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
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
                .font(.system(size: 12))
                .disabled(!model.canPreview)
                if let preview = model.previewContent {
                    Text("已渲染 " + String(preview.count) + " 字符")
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
                    Text("没装成")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let result = model.installResult {
                Text("装好了：" + result.message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }

            Spacer()

            HStack {
                Button("取消") {
                    dismiss()
                }
                .font(.system(size: 12))
                Spacer()
                Button(model.isBusy ? "正在装…" : "装进 CAO") {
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
            model.loadTemplates()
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
