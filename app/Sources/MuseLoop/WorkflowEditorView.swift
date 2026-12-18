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
            Text(model.isNew ? "新建 workflow" : "编辑 workflow " + model.workflowName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            Button(model.isValidating ? "校验中…" : "校验") {
                model.validate()
            }
            .font(.system(size: 12))
            .disabled(!model.isEditable || model.isValidating)
            Button(model.isSaving ? "保存中…" : "保存") {
                model.save()
            }
            .font(.system(size: 12))
            .disabled(!model.isEditable || model.isSaving)
            if let onClose {
                Button("关闭") {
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
            Text("还没有打开 workflow")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读 spec…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到这个 workflow 的 spec")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .blocked(let blocking):
            VStack(alignment: .leading, spacing: 6) {
                Text("这个 workflow 编辑器改不了")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text("编辑会重新生成整份文件，下面这些字段会丢掉，所以只读打开：")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                ForEach(blocking, id: \.self) { item in
                    Text("· " + item)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
                flowSection(graph: specGraph, note: "图上画的是文件里已经有的步骤（只读）。")
                specPreview(readOnly: true)
            }
        case .ready:
            VStack(alignment: .leading, spacing: 10) {
                flowSection(graph: draftGraph, note: "图上画的是当前草稿：改了步骤这里立刻跟着变，保存后与服务端的 spec 一致。")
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
                Text("名字")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                TextField("workflow 名", text: draftText(\.name))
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
                Text("说明")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                TextField("一句话说明", text: draftText(\.description))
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
            Text("输入（" + String(model.draft.inputs.count) + "）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            ForEach(Array(model.draft.inputs.enumerated()), id: \.offset) { index, _ in
                HStack(spacing: 6) {
                    TextField("输入名", text: inputText(index, \.name))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                    Picker("", selection: inputText(index, \.type)) {
                        ForEach(WorkflowDraft.inputTypes, id: \.self) { type in
                            Text(type).tag(type)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 90)
                    Toggle("必填", isOn: inputBool(index, \.required))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    TextField("默认值", text: inputOptionalText(index, \.defaultValue))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 90)
                    Button("删除") {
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
            Button("加一个输入") {
                model.addInput()
            }
            .font(.system(size: 11))
        }
    }

    /// 步骤卡片。
    private var stepSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("步骤（" + String(model.draft.steps.count) + "）")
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
            Button("加一个步骤") {
                model.addStep()
            }
            .font(.system(size: 11))
        }
    }

    private func stepCard(index: Int) -> some View {
        let at = "steps." + String(index)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("第 " + String(index + 1) + " 步")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .muted))
                TextField("步骤标识", text: stepText(index, \.id))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 130)
                Button("上移") {
                    model.moveStep(at: index, offset: -1)
                }
                .font(.system(size: 11))
                Button("下移") {
                    model.moveStep(at: index, offset: 1)
                }
                .font(.system(size: 11))
                Button("删除") {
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
                TextField("重试次数", text: stepText(index, \.retries))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 70)
                Picker("", selection: stepText(index, \.onFailure)) {
                    Text("不设").tag("")
                    ForEach(WorkflowDraft.onFailureTypes, id: \.self) { value in
                        Text(value).tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 100)
            }
            TextField("给这个 profile 的指令", text: stepText(index, \.prompt), axis: .vertical)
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
                    TextField("参数名", text: paramText(index: index, paramIndex: paramIndex, keyPath: \.key))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 140)
                    TextField("参数值", text: paramText(index: index, paramIndex: paramIndex, keyPath: \.value))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 200)
                    Button("删除") {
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
            Button("加一个参数") {
                model.updateStep(index) { $0.params.append(WorkflowDraftParam()) }
            }
            .font(.system(size: 11))
        }
    }

    /// 校验结果：本地错与服务端结论都在这里。
    private var validationSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("校验")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let validation = model.validation {
                Text("服务端结论：" + validation.statusDisplayName)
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
                Text("还没校验")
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
            Text(readOnly ? "文件原文（只读）" : "保存后会写成这样")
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
