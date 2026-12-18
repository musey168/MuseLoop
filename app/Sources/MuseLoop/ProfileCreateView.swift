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
    @Environment(\.colorScheme) private var scheme

    /// 面板主题（与外壳同源）。
    private var theme: RaceTheme { RacePanelTokens.race(mode: scheme == .dark ? .dark : .light) }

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
        RacePanelChrome {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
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
        .padding(RaceTheme.Space.s4)
        .frame(width: 640, height: 620)
        .background(theme.background)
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
            Text("新建 profile")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Spacer()
            if model.isLoadingSchema {
                Text("正在读 schema…")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            } else if model.schema != nil {
                Text("字段来自服务端 schema")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            }
        }
    }

    /// schema 读不到时的说明：说清为什么退回最小表单。
    private func schemaFallback(reason: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("读不到服务端 schema，退回最小表单")
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .foregroundColor(theme.foreground)
            Text(reason)
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
            Text("最小表单只有名字与说明；schema 恢复后这里会显示全部字段。")
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
        }
        .padding(6)
        .background(theme.card)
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
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(theme.foreground)
                if field.required {
                    Text("必填")
                        .font(RaceTheme.TypeScale.micro.weight(.semibold))
                        .foregroundColor(theme.failure)
                }
                Spacer()
                if field.hasChoices {
                    Picker("", selection: valueBinding(field)) {
                        Text("（不填）").tag("")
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
                    TextField("逗号分隔", text: valueBinding(field))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                } else if field.isObject {
                    TextField("JSON 对象", text: valueBinding(field), axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(2...4)
                        .frame(width: 220)
                } else if field.isNumeric {
                    TextField("数字", text: valueBinding(field))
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
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.mutedForeground)
            }
            if let problem = model.fieldErrors[field.name] {
                Text(field.name + "：" + problem)
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 输入框的提示语。
    private func hint(for field: CAOProfileSchemaField) -> String {
        if field.required { return "必填" }
        if let pattern = field.pattern { return "要符合 " + pattern }
        return "可留空"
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
                Text("参数（用这个 profile 的 workflow 步骤要填的值）")
                    .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                    .foregroundColor(theme.foreground)
                Spacer()
                Button("加一个参数") {
                    model.params.append(CAOProfileParamRow())
                }
                .font(RaceTheme.TypeScale.caption)
            }
            if model.params.isEmpty {
                Text("这个 profile 不声明参数。")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
            }
            if !model.paramSuggestions.names.isEmpty {
                Text("正文里用到这些占位符，要不要加成参数？")
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.mutedForeground)
                HStack(spacing: 6) {
                    ForEach(model.paramSuggestions.names, id: \.self) { name in
                        Button("+" + name) {
                            model.addSuggestedParam(name)
                        }
                        .font(RaceTheme.TypeScale.micro)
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
                TextField("参数名", text: $model.params[index].name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Picker("", selection: $model.params[index].type) {
                    ForEach(CAOProfileParams.ParamType.allCases, id: \.rawValue) { type in
                        Text(type.rawValue).tag(type.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 80)
                Toggle("必填", isOn: $model.params[index].required)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                TextField("默认值", text: $model.params[index].defaultValue)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 95)
                TextField("允许取值（逗号分隔）", text: $model.params[index].allowedText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                TextField("说明", text: $model.params[index].description)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Button("删") {
                    model.params.remove(at: index)
                }
                .font(RaceTheme.TypeScale.caption)
            }
            if let problem = errors.name {
                Text("参数名：" + problem)
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.failure)
            }
            if let problem = errors.defaultValue {
                Text("默认值：" + problem)
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.failure)
            }
            if let problem = errors.allowed {
                Text("允许取值：" + problem)
                    .font(RaceTheme.TypeScale.micro)
                    .foregroundColor(theme.failure)
            }
        }
        .padding(6)
        .background(theme.card)
    }

    // MARK: - 正文与高级区

    private var bodySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("正文（系统提示词）")
                .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
                .foregroundColor(theme.foreground)
            TextField("系统提示词", text: $model.body, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...8)
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(model.isAdvancedExpanded ? "收起高级字段" : "高级字段（" + String(model.advancedSchemaFields.count) + "）") {
                model.isAdvancedExpanded.toggle()
            }
            .font(RaceTheme.TypeScale.bodySm.weight(.semibold))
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
            Text("实时预览（要写进 CAO 的文档）")
                .font(RaceTheme.TypeScale.caption.weight(.semibold))
                .foregroundColor(theme.mutedForeground)
            ScrollView {
                Text(model.document ?? "（还拼不出来，看下面标红的字段）")
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(theme.foreground)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 130)
            .background(theme.card)
        }
    }

    private var findingsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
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
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error = model.errorMessage {
                Text(error)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.failure)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let created = model.createdName {
                Text("建好了：" + created)
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.review)
            }
            HStack(spacing: RaceTheme.Space.s2) {
                Spacer(minLength: 0)
                MuseLoopKit.SecondaryButton("取消") { dismiss() }
                MuseLoopKit.PrimaryButton(model.isCreating ? "正在建…" : "建这个 Profile", icon: "plus") {
                    model.create()
                }
                .disabled(!model.canCreate)
            }
        }
    }
}
