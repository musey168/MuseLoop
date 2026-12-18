import SwiftUI
import MuseLoopKit

/// workflow 编辑器：可视化改步骤、看 spec、校验、保存。
///
/// 结构照 CAO Web UI 2.5.5 的 workflow 编辑器：
/// 左边是表单（说明、输入、步骤卡片），右边是生成出来的 spec 与校验结果。
/// 标红的字段旁边直接写明原因；服务端校验的结论也整段列出来。
struct WorkflowEditorView: View {
    @ObservedObject var model: WorkflowEditorModel
    /// 关闭编辑器（回到列表）。
    var onClose: (() -> Void)?
    private let palette: BrandPalette

    init(model: WorkflowEditorModel, onClose: (() -> Void)? = nil, palette: BrandPalette? = nil) {
        self.model = model
        self.onClose = onClose
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            banner
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 8) {
            Text(model.isNew ? L10n.s("New workflow") : L10n.s("Edit workflow ") + model.workflowName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            Button(model.isValidating ? L10n.s("Validating…") : L10n.s("Validate")) {
                model.validate()
            }
            .font(.system(size: 12))
            .disabled(!model.isEditable || model.isValidating)
            Button(model.isSaving ? L10n.s("Saving…") : L10n.s("Save")) {
                model.save()
            }
            .font(.system(size: 12))
            .disabled(!model.isEditable || model.isSaving)
            if let onClose {
                Button(L10n.s("Close")) {
                    onClose()
                }
                .font(.system(size: 12))
            }
        }
    }

    /// 动作结果与失败原因。
    @ViewBuilder
    private var banner: some View {
        if let message = model.actionMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
        }
        if let message = model.actionErrorMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("No workflow opened yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading the spec…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read the spec of this workflow"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .blocked(let blocking):
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.s("This workflow cannot be edited"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("Editing regenerates the whole file and loses the fields below, so it opens read-only: "))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                ForEach(blocking, id: \.self) { item in
                    Text("· " + item)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
                flowSection(graph: specGraph, note: L10n.s("The graph shows the steps already in the file (read-only)."))
                specPreview(readOnly: true)
            }
        case .ready:
            VStack(alignment: .leading, spacing: 10) {
                flowSection(graph: draftGraph, note: L10n.s("The graph shows the current draft: it follows your step edits right away and matches the server spec after saving."))
                form
                specPreview(readOnly: false)
            }
        }
    }

    // MARK: - 流程图

    /// 当前草稿画出来的那张图。
    private var draftGraph: WorkflowFlowGraph {
        WorkflowFlowGraph.from(draft: model.draft)
    }

    /// 服务端文件里那份 spec 画出来的那张图（只读态用）。
    private var specGraph: WorkflowFlowGraph {
        guard let spec = model.spec else { return WorkflowFlowGraph.build(steps: []) }
        return WorkflowFlowGraph.from(spec: spec)
    }

    /// 流程图（编辑器与运行页共用同一个组件）。
    ///
    /// 编辑器里表单本来就长，流程图只给 240 点高，剩下的一眼能扫到步骤卡片。
    private func flowSection(graph: WorkflowFlowGraph, note: String?) -> some View {
        WorkflowFlowView(graph: graph, palette: palette, note: note, maxHeight: 240)
    }

    // MARK: - 表单

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(L10n.s("Name"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                TextField(L10n.s("Workflow name"), text: draftText(\.name))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .disabled(!model.isNew)
                if let message = model.fieldErrors["name"] {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                }
            }
            HStack(spacing: 6) {
                Text(L10n.s("Description"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                TextField(L10n.s("One-line description"), text: draftText(\.description))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }
            inputSection
            stepSection
            validationSection
        }
    }

    /// 输入声明。
    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Input (") + String(model.draft.inputs.count) + L10n.s(") #2"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            ForEach(Array(model.draft.inputs.enumerated()), id: \.offset) { index, _ in
                HStack(spacing: 6) {
                    TextField(L10n.s("Input name"), text: inputText(index, \.name))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                    Picker("", selection: inputText(index, \.type)) {
                        ForEach(WorkflowDraft.inputTypes, id: \.self) { type in
                            Text(type).tag(type)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 90)
                    Toggle(L10n.s("Required"), isOn: inputBool(index, \.required))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    TextField(L10n.s("Default value"), text: inputOptionalText(index, \.defaultValue))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 90)
                    Button(L10n.s("Delete #2")) {
                        model.removeInput(at: index)
                    }
                    .font(.system(size: 11))
                }
                if let message = model.fieldErrors["inputs." + String(index) + ".name"]
                    ?? model.fieldErrors["inputs." + String(index) + ".default"] {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                }
            }
            Button(L10n.s("Add an input")) {
                model.addInput()
            }
            .font(.system(size: 11))
        }
    }

    /// 步骤卡片。
    private var stepSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.s("Step (") + model.draft.steps.count.formatted(.number) + L10n.s(") #2"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let message = model.fieldErrors["steps"] {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
            }
            ForEach(Array(model.draft.steps.enumerated()), id: \.offset) { index, _ in
                stepCard(index: index)
            }
            Button(L10n.s("Add a step")) {
                model.addStep()
            }
            .font(.system(size: 11))
        }
    }

    private func stepCard(index: Int) -> some View {
        let at = "steps." + String(index)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L10n.f("Step %d", index + 1))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .muted))
                TextField(L10n.s("Step identifier"), text: stepText(index, \.id))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 130)
                Button(L10n.s("Move up")) {
                    model.moveStep(at: index, offset: -1)
                }
                .font(.system(size: 11))
                Button(L10n.s("Move down")) {
                    model.moveStep(at: index, offset: 1)
                }
                .font(.system(size: 11))
                Button(L10n.s("Delete #2")) {
                    model.removeStep(at: index)
                }
                .font(.system(size: 11))
            }
            HStack(spacing: 6) {
                TextField("provider", text: stepText(index, \.provider))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 90)
                TextField("profile", text: stepText(index, \.agent))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 110)
                Picker("", selection: stepText(index, \.call)) {
                    ForEach(WorkflowDraft.callTypes, id: \.self) { call in
                        Text(call).tag(call)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
                TextField(L10n.s("Retry count"), text: stepText(index, \.retries))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 70)
                Picker("", selection: stepText(index, \.onFailure)) {
                    Text(L10n.s("Not set")).tag("")
                    ForEach(WorkflowDraft.onFailureTypes, id: \.self) { value in
                        Text(value).tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 100)
            }
            TextField(L10n.s("Instructions for this profile"), text: stepText(index, \.prompt), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
                .lineLimit(2...5)
            paramRows(index: index, at: at)
            ForEach(["id", "provider", "agent", "prompt", "retries"], id: \.self) { field in
                if let message = model.fieldErrors[at + "." + field] {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                }
            }
        }
        .padding(6)
        .background(palette.color(for: .muted).opacity(0.08))
    }

    /// 步骤参数的行。
    private func paramRows(index: Int, at: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(model.draft.steps[index].params.enumerated()), id: \.offset) { paramIndex, _ in
                HStack(spacing: 6) {
                    TextField(L10n.s("Parameter name"), text: paramText(index: index, paramIndex: paramIndex, keyPath: \.key))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 140)
                    TextField(L10n.s("Parameter value"), text: paramText(index: index, paramIndex: paramIndex, keyPath: \.value))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 200)
                    Button(L10n.s("Delete #2")) {
                        model.updateStep(index) { $0.params.remove(at: paramIndex) }
                    }
                    .font(.system(size: 11))
                }
                if let message = model.fieldErrors[at + ".params." + String(paramIndex) + ".key"]
                    ?? model.fieldErrors[at + ".params." + String(paramIndex) + ".value"] {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                }
            }
            Button(L10n.s("Add a parameter")) {
                model.updateStep(index) { $0.params.append(WorkflowDraftParam()) }
            }
            .font(.system(size: 11))
        }
    }

    /// 校验结果：本地错与服务端结论都在这里。
    private var validationSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Validate"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let validation = model.validation {
                Text(L10n.s("Server conclusion: ") + validation.statusDisplayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                ForEach(validation.errors, id: \.self) { message in
                    Text("· " + message)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(validation.reservedNotes, id: \.self) { note in
                    Text("· " + note)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(L10n.s("Not validated yet"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    /// spec 预览：生成的 YAML（只读态显示文件原文）。
    private func specPreview(readOnly: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("spec")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(readOnly ? L10n.s("Original file text (read-only)") : L10n.s("This is what will be written after saving"))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            ScrollView {
                Text(readOnly ? (model.spec?.source ?? "") : model.generatedSource)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 160)
            .background(palette.color(for: .muted).opacity(0.06))
        }
    }

    // MARK: - 绑定

    /// 草稿字段的绑定：改了立刻重算本地错。
    private func draftText(_ keyPath: WritableKeyPath<WorkflowDraft, String>) -> Binding<String> {
        Binding(
            get: { model.draft[keyPath: keyPath] },
            set: { newValue in
                model.draft[keyPath: keyPath] = newValue
                model.draftChanged()
            }
        )
    }

    /// 第 index 个输入的某个文本字段。
    private func inputText(_ index: Int, _ keyPath: WritableKeyPath<WorkflowDraftInput, String>) -> Binding<String> {
        Binding(
            get: { model.draft.inputs.indices.contains(index) ? model.draft.inputs[index][keyPath: keyPath] : "" },
            set: { newValue in
                model.updateInput(index) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    /// 第 index 个输入的可选文本字段（没设时当空串，填了就设上）。
    private func inputOptionalText(
        _ index: Int,
        _ keyPath: WritableKeyPath<WorkflowDraftInput, String?>
    ) -> Binding<String> {
        Binding(
            get: { model.draft.inputs.indices.contains(index) ? (model.draft.inputs[index][keyPath: keyPath] ?? "") : "" },
            set: { newValue in
                model.updateInput(index) { input in
                    input[keyPath: keyPath] = newValue.isEmpty ? nil : newValue
                }
            }
        )
    }

    /// 第 index 个输入的必填开关。
    private func inputBool(_ index: Int, _ keyPath: WritableKeyPath<WorkflowDraftInput, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.draft.inputs.indices.contains(index) ? model.draft.inputs[index][keyPath: keyPath] : false },
            set: { newValue in
                model.updateInput(index) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    /// 第 index 个步骤的某个文本字段。
    private func stepText(_ index: Int, _ keyPath: WritableKeyPath<WorkflowDraftStep, String>) -> Binding<String> {
        Binding(
            get: { model.draft.steps.indices.contains(index) ? model.draft.steps[index][keyPath: keyPath] : "" },
            set: { newValue in
                model.updateStep(index) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    /// 第 index 个步骤的第 paramIndex 个参数。
    private func paramText(
        index: Int,
        paramIndex: Int,
        keyPath: WritableKeyPath<WorkflowDraftParam, String>
    ) -> Binding<String> {
        Binding(
            get: {
                guard model.draft.steps.indices.contains(index),
                      model.draft.steps[index].params.indices.contains(paramIndex) else { return "" }
                return model.draft.steps[index].params[paramIndex][keyPath: keyPath]
            },
            set: { newValue in
                model.updateStep(index) { step in
                    guard step.params.indices.contains(paramIndex) else { return }
                    step.params[paramIndex][keyPath: keyPath] = newValue
                }
            }
        )
    }
}
