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
            Text("编辑 profile")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(model.profileName)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            if model.isValidating {
                Text("正在校验…")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    // MARK: - 职责说明

    private var descriptionSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("职责说明")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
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
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                Button("加一个参数") {
                    model.rows.append(CAOProfileParamRow())
                }
                .font(.system(size: 11))
                .disabled(model.paramsMode != .editable)
            }

            switch model.paramsMode {
            case .reading:
                Text("正在读参数…")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            case .editable:
                Text("改这里的参数会改写原文里的 params 块，块外的字节不动。")
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                if model.rows.isEmpty {
                    Text("这个 profile 没有声明参数。")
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
                TextField("参数名", text: $model.rows[index].name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                Picker("", selection: $model.rows[index].type) {
                    ForEach(CAOProfileParams.ParamType.allCases, id: \.rawValue) { type in
                        Text(type.rawValue).tag(type.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 90)
                Toggle("必填", isOn: $model.rows[index].required)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                TextField("默认值", text: $model.rows[index].defaultValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                TextField("允许取值（逗号分隔）", text: $model.rows[index].allowedText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                TextField("说明", text: $model.rows[index].description)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                Button("删") {
                    model.rows.remove(at: index)
                }
                .font(.system(size: 11))
            }
            rowError(errors.name, label: "参数名")
            rowError(errors.defaultValue, label: "默认值")
            rowError(errors.allowed, label: "允许取值")
            rowError(errors.description, label: "说明")
        }
        .padding(6)
        .background(palette.color(for: .white))
    }

    /// 一行字段的错误说明。
    @ViewBuilder
    private func rowError(_ message: String?, label: String) -> some View {
        if let message {
            Text(label + "：" + message)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .brandBlue))
        }
    }

    // MARK: - 原始文档

    private var documentSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("原始文档（要存回 CAO 的就是它）")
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
            Text("校验")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if model.findings.isEmpty {
                Text("没有校验结果。")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(model.findings) { finding in
                HStack(alignment: .top, spacing: 6) {
                    Text(finding.isError ? "错误" : "提醒")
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
                Text("提醒：" + warning)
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
                Button("取消") {
                    dismiss()
                }
                .font(.system(size: 12))
                Spacer()
                Button(model.isSaving ? "正在存…" : "保存") {
                    model.save()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canSave)
            }
        }
    }
}
