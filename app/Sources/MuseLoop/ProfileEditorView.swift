import SwiftUI
import MuseLoopKit

/// 编辑 profile 的弹窗：改职责说明与参数，校验错误直接指到字段上。
///
/// 文档原文在下面：它才是要存回 CAO 的东西。上面的两个结构化区域
/// （职责说明、参数）都只是原文的投影，改动会被写回原文。
struct ProfileEditorView: View {
    @ObservedObject var model: ProfileEditorModel
    private let palette: BrandPalette
    /// 保存成功后的回调：外层据此刷新列表。
    var onSaved: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss

    init(
        model: ProfileEditorModel,
        palette: BrandPalette? = nil,
        onSaved: @escaping (String) -> Void = { _ in }
    ) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.onSaved = onSaved
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    descriptionSection
                    paramsSection
                    documentSection
                    findingsSection
                }
            }
            footer
        }
        .padding(14)
        .frame(width: 720, height: 640)
        .background(palette.color(for: .canvas))
        .onAppear {
            model.onSaved = { name in
                onSaved(name)
                dismiss()
            }
            model.load()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Edit profile"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(model.profileName)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            if model.isValidating {
                Text(L10n.s("Validating… #2"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    // MARK: - 职责说明

    private var descriptionSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Responsibility description"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            TextField(L10n.s("What this profile is for"), text: $model.description, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...4)
                .onChange(of: model.description) { _ in
                    model.applyDescription()
                }
        }
    }

    // MARK: - 参数

    private var paramsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.s("Parameters"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                Button(L10n.s("Add a parameter")) {
                    model.rows.append(CAOProfileParamRow())
                }
                .font(.system(size: 11))
                .disabled(model.paramsMode != .editable)
            }

            switch model.paramsMode {
            case .reading:
                Text(L10n.s("Reading the parameters…"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            case .editable:
                Text(L10n.s("Changing the parameters here rewrites the params block in the original text; the bytes outside the block stay untouched."))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                if model.rows.isEmpty {
                    Text(L10n.s("This profile declares no parameters. #2"))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                ForEach(Array(model.rows.indices), id: \.self) { index in
                    paramRow(index)
                }
                .onChange(of: model.rows) { _ in
                    // 参数表改了：写回原文里的 params 块。
                    model.applyRows()
                }
            case .textOnly(let reason):
                Text(reason)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
        }
    }

    /// 一个参数行。
    private func paramRow(_ index: Int) -> some View {
        let errors = CAOProfileParams.rowErrors(model.rows)[index]
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                TextField(L10n.s("Parameter name"), text: $model.rows[index].name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Picker("", selection: $model.rows[index].type) {
                    ForEach(CAOProfileParams.ParamType.allCases, id: \.rawValue) { type in
                        Text(type.rawValue).tag(type.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 80)
                Toggle(L10n.s("Required"), isOn: $model.rows[index].required)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                TextField(L10n.s("Default value"), text: $model.rows[index].defaultValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 95)
                TextField(L10n.s("Allowed values (comma-separated)"), text: $model.rows[index].allowedText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                TextField(L10n.s("Description"), text: $model.rows[index].description)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Button(L10n.s("Remove")) {
                    model.rows.remove(at: index)
                }
                .font(.system(size: 11))
            }
            rowError(errors.name, label: L10n.s("Parameter name"))
            rowError(errors.defaultValue, label: L10n.s("Default value"))
            rowError(errors.allowed, label: L10n.s("Allowed values"))
            rowError(errors.description, label: L10n.s("Description"))
        }
        .padding(6)
        .background(palette.color(for: .white))
    }

    /// 一行字段的错误说明。
    @ViewBuilder
    private func rowError(_ message: String?, label: String) -> some View {
        if let message {
            Text(label + L10n.s(": ") + message)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .brandBlue))
        }
    }

    // MARK: - 原始文档

    private var documentSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Original document (this is what gets stored back into CAO)"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            TextEditor(text: textBinding)
                .font(.system(size: 10, design: .monospaced))
                .frame(height: 200)
                .background(palette.color(for: .white))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(
                            model.hasBlockingErrors
                                ? palette.color(for: .brandBlue)
                                : palette.color(for: .muted),
                            lineWidth: model.hasBlockingErrors ? 2 : 1
                        )
                )
        }
    }

    /// 原文输入框的绑定：每次改动都告诉模型。
    private var textBinding: Binding<String> {
        Binding(
            get: { model.text },
            set: { model.applyText($0) }
        )
    }

    // MARK: - 校验结果

    private var findingsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Validate"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if model.findings.isEmpty {
                Text(L10n.s("No validation result."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(model.findings) { finding in
                HStack(alignment: .top, spacing: 6) {
                    Text(finding.isError ? L10n.s("Error") : L10n.s("Reminder"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: .brandBlue))
                    if let path = finding.path, !path.isEmpty {
                        Text(path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .ink))
                    }
                    Text(finding.message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(model.warnings, id: \.self) { warning in
                Text(L10n.s("Reminder: ") + warning)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    // MARK: - 底部

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let saved = model.savedMessage {
                Text(saved)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            HStack {
                Button(L10n.s("Cancel")) {
                    dismiss()
                }
                .font(.system(size: 12))
                Spacer()
                Button(model.isSaving ? L10n.s("Saving… #2") : L10n.s("Save")) {
                    model.save()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canSave)
            }
        }
    }
}
