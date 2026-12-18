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
    @Environment(\.colorScheme) private var scheme

    /// 面板主题（与外壳同源）。
    private var theme: RaceTheme { RacePanelTokens.race(mode: scheme == .dark ? .dark : .light) }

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
        .background(theme.background)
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
            Text("编辑 profile")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text(model.profileName)
                .font(RaceTheme.TypeScale.mono)
                .foregroundColor(theme.foreground)
            Spacer()
            if model.isValidating {
                Text("正在校验…")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            }
        }
    }

    // MARK: - 职责说明

    private var descriptionSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("职责说明")
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .foregroundColor(theme.foreground)
            TextField("这个 profile 干什么", text: $model.description, axis: .vertical)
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
                Text("参数")
                    .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                    .foregroundColor(theme.foreground)
                Spacer()
                Button("加一个参数") {
                    model.rows.append(CAOProfileParamRow())
                }
                .font(RaceTheme.TypeScale.caption)
                .disabled(model.paramsMode != .editable)
            }

            switch model.paramsMode {
            case .reading:
                Text("正在读参数…")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            case .editable:
                Text("改这里的参数会改写原文里的 params 块，块外的字节不动。")
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.mutedForeground)
                if model.rows.isEmpty {
                    Text("这个 profile 没有声明参数。")
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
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
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
            }
        }
    }

    /// 一个参数行。
    private func paramRow(_ index: Int) -> some View {
        let errors = CAOProfileParams.rowErrors(model.rows)[index]
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                TextField("参数名", text: $model.rows[index].name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Picker("", selection: $model.rows[index].type) {
                    ForEach(CAOProfileParams.ParamType.allCases, id: \.rawValue) { type in
                        Text(type.rawValue).tag(type.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 80)
                Toggle("必填", isOn: $model.rows[index].required)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                TextField("默认值", text: $model.rows[index].defaultValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 95)
                TextField("允许取值（逗号分隔）", text: $model.rows[index].allowedText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                TextField("说明", text: $model.rows[index].description)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Button("删") {
                    model.rows.remove(at: index)
                }
                .font(RaceTheme.TypeScale.caption)
            }
            rowError(errors.name, label: "参数名")
            rowError(errors.defaultValue, label: "默认值")
            rowError(errors.allowed, label: "允许取值")
            rowError(errors.description, label: "说明")
        }
        .padding(6)
        .background(theme.card)
    }

    /// 一行字段的错误说明。
    @ViewBuilder
    private func rowError(_ message: String?, label: String) -> some View {
        if let message {
            Text(label + "：" + message)
                .font(RaceTheme.TypeScale.micro)
                .foregroundColor(theme.failure)
        }
    }

    // MARK: - 原始文档

    private var documentSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("原始文档（要存回 CAO 的就是它）")
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .foregroundColor(theme.foreground)
            TextEditor(text: textBinding)
                .font(RaceTheme.TypeScale.monoSm)
                .frame(height: 200)
                .background(theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(
                            model.hasBlockingErrors
                                ? theme.failure
                                : theme.mutedForeground,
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
            Text("校验")
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .foregroundColor(theme.foreground)
            if model.findings.isEmpty {
                Text("没有校验结果。")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            }
            ForEach(model.findings) { finding in
                HStack(alignment: .top, spacing: 6) {
                    Text(finding.isError ? "错误" : "提醒")
                        .font(RaceTheme.TypeScale.caption.weight(.semibold))
                        .foregroundColor(theme.failure)
                    if let path = finding.path, !path.isEmpty {
                        Text(path)
                            .font(RaceTheme.TypeScale.monoSm)
                            .foregroundColor(theme.foreground)
                    }
                    Text(finding.message)
                        .font(RaceTheme.TypeScale.caption)
                        .foregroundColor(theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(model.warnings, id: \.self) { warning in
                Text("提醒：" + warning)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            }
        }
    }

    // MARK: - 底部

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error = model.errorMessage {
                Text(error)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let saved = model.savedMessage {
                Text(saved)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
            }
            HStack {
                Button("取消") {
                    dismiss()
                }
                .font(RaceTheme.TypeScale.bodySm)
                Spacer()
                Button(model.isSaving ? "正在存…" : "保存") {
                    model.save()
                }
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .disabled(!model.canSave)
            }
        }
    }
}
