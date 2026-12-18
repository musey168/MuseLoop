import SwiftUI
import MuseLoopKit

/// 新建 profile 的弹窗：字段按服务端的 schema 渲染，实时预览，Advanced 折叠区，参数区。
///
/// 结构照 CAO Web UI 2.5.5 的 ProfileCreateModal（From scratch 那一支）：
/// 一级字段直接摆出来，其余进 Advanced；params 有自己一节；下方是实时预览。
/// schema 读不到时退回最小表单（名字、说明、正文），并说清为什么。
struct ProfileCreateView: View {
    @ObservedObject var model: ProfileCreateModel
    private let palette: BrandPalette
    /// 建成功后的回调：外层据此刷新列表。
    var onCreated: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss

    init(
        model: ProfileCreateModel,
        palette: BrandPalette? = nil,
        onCreated: @escaping (String) -> Void = { _ in }
    ) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.onCreated = onCreated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let reason = model.schemaErrorMessage {
                        schemaFallback(reason: reason)
                    }
                    primarySection
                    if model.hasParamsSection {
                        paramsSection
                    }
                    bodySection
                    advancedSection
                    previewSection
                    findingsSection
                }
            }
            footer
        }
        .padding(14)
        .frame(width: 640, height: 620)
        .background(palette.color(for: .canvas))
        .onAppear {
            model.onCreated = { name in
                onCreated(name)
                dismiss()
            }
            model.loadSchema()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("New profile"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            if model.isLoadingSchema {
                Text(L10n.s("Reading the schema…"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else if model.schema != nil {
                Text(L10n.s("Fields come from the server schema"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    /// schema 读不到时的说明：说清为什么退回最小表单。
    private func schemaFallback(reason: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.s("Cannot read the server schema — falling back to the minimal form"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(reason)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n.s("The minimal form only has name and description; once the schema is back, all fields are shown here."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        }
        .padding(6)
        .background(palette.color(for: .white))
    }

    // MARK: - 一级字段

    private var primarySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(model.primarySchemaFields) { field in
                schemaField(field)
            }
        }
    }

    /// 一个 schema 字段的输入控件。
    @ViewBuilder
    private func schemaField(_ field: CAOProfileSchemaField) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(field.name)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                if field.required {
                    Text(L10n.s("Required"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(palette.color(for: .brandBlue))
                }
                Spacer()
                if field.hasChoices {
                    Picker("", selection: valueBinding(field)) {
                        Text(L10n.s(" (empty)")).tag("")
                        ForEach(field.enumValues, id: \.self) { value in
                            Text(value).tag(value)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                } else if field.isBoolean {
                    Toggle("", isOn: boolBinding(field))
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                } else if field.isArray {
                    TextField(L10n.s("Comma-separated"), text: valueBinding(field))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                } else if field.isObject {
                    TextField(L10n.s("JSON object"), text: valueBinding(field), axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...4)
                        .frame(width: 220)
                } else if field.isNumeric {
                    TextField(L10n.s("Number"), text: valueBinding(field))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                } else {
                    TextField(hint(for: field), text: valueBinding(field))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }
            }
            if !field.description.isEmpty {
                Text(field.description)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let problem = model.fieldErrors[field.name] {
                Text(field.name + L10n.s(": ") + problem)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .brandBlue))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 输入框的提示语。
    private func hint(for field: CAOProfileSchemaField) -> String {
        if field.required { return L10n.s("Required") }
        if let pattern = field.pattern { return L10n.s("must satisfy ") + pattern }
        return L10n.s("May be empty")
    }

    /// 字段值的绑定。
    private func valueBinding(_ field: CAOProfileSchemaField) -> Binding<String> {
        Binding(
            get: { model.values[field.name] ?? "" },
            set: { model.setValue(field.name, to: $0) }
        )
    }

    /// 布尔字段的绑定：文本里的 true/false 与开关互通。
    private func boolBinding(_ field: CAOProfileSchemaField) -> Binding<Bool> {
        Binding(
            get: { (model.values[field.name] ?? "").lowercased() == "true" },
            set: { model.setValue(field.name, to: $0 ? "true" : "false") }
        )
    }

    // MARK: - 参数区

    private var paramsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.s("Parameters (the values workflow steps of this profile have to fill in)"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                Button(L10n.s("Add a parameter")) {
                    model.params.append(CAOProfileParamRow())
                }
                .font(.system(size: 11))
            }
            if model.params.isEmpty {
                Text(L10n.s("This profile declares no parameters."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if !model.paramSuggestions.names.isEmpty {
                Text(L10n.s("The body text uses these placeholders — should they become parameters?"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                HStack(spacing: 6) {
                    ForEach(model.paramSuggestions.names, id: \.self) { name in
                        Button("+" + name) {
                            model.addSuggestedParam(name)
                        }
                        .font(.system(size: 10))
                    }
                }
            }
            ForEach(Array(model.params.indices), id: \.self) { index in
                paramRow(index)
            }
        }
    }

    /// 一个参数行。
    private func paramRow(_ index: Int) -> some View {
        let errors = CAOProfileParams.rowErrors(model.params)[index]
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                TextField(L10n.s("Parameter name"), text: $model.params[index].name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Picker("", selection: $model.params[index].type) {
                    ForEach(CAOProfileParams.ParamType.allCases, id: \.rawValue) { type in
                        Text(type.rawValue).tag(type.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 80)
                Toggle(L10n.s("Required"), isOn: $model.params[index].required)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                TextField(L10n.s("Default value"), text: $model.params[index].defaultValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 95)
                TextField(L10n.s("Allowed values (comma-separated)"), text: $model.params[index].allowedText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                TextField(L10n.s("Description"), text: $model.params[index].description)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Button(L10n.s("Remove")) {
                    model.params.remove(at: index)
                }
                .font(.system(size: 11))
            }
            if let problem = errors.name {
                Text(L10n.s("Parameter name: ") + problem)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            if let problem = errors.defaultValue {
                Text(L10n.s("Default value: ") + problem)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            if let problem = errors.allowed {
                Text(L10n.s("Allowed values: ") + problem)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
        }
        .padding(6)
        .background(palette.color(for: .white))
    }

    // MARK: - 正文与高级区

    private var bodySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Body text (system prompt)"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            TextField(L10n.s("System prompt"), text: $model.body, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...8)
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(model.isAdvancedExpanded ? L10n.s("Collapse advanced fields") : L10n.s("Advanced fields (") + String(model.advancedSchemaFields.count) + L10n.s(") #2")) {
                model.isAdvancedExpanded.toggle()
            }
            .font(.system(size: 12, weight: .semibold))
            if model.isAdvancedExpanded {
                ForEach(model.advancedSchemaFields) { field in
                    schemaField(field)
                }
            }
        }
    }

    // MARK: - 预览与校验

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Live preview (the text that goes into the CAO document)"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            ScrollView {
                Text(model.document ?? L10n.s(" (it cannot be assembled yet — see the highlighted fields below)"))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 130)
            .background(palette.color(for: .white))
        }
    }

    private var findingsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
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
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error = model.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let created = model.createdName {
                Text(L10n.s("Created: ") + created)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            HStack {
                Button(L10n.s("Cancel")) {
                    dismiss()
                }
                .font(.system(size: 12))
                Spacer()
                Button(model.isCreating ? L10n.s("Creating… #2") : L10n.s("Create #2")) {
                    model.create()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canCreate)
            }
        }
    }
}
