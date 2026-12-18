import SwiftUI
import MuseLoopKit

/// workflow 与运行列表：能看到有哪些 workflow，能启动一次运行，能删运行与脚本。
///
/// 结构照 CAO Web UI 2.5.5 的 workflow 页：定义一行、运行一行。
/// 空态、错误态、动作失败都是明确的一态，失败原因原样显示。
struct WorkflowListView: View {
    @ObservedObject var model: WorkflowListModel
    /// 点某个运行的「详情」时回调（票 #28：运行详情）。
    var onOpenRun: ((CAOWorkflowRun) -> Void)?
    /// 正在等第二次确认的删除对象（workflow 名或运行 id）。
    @State private var pendingDelete: String?
    /// 点「编辑」时把 workflow 名报给外面（外面切到编辑器）。
    var onEditWorkflow: ((String) -> Void)?
    /// 点「新建」时外面切到新建态的编辑器。
    var onCreateWorkflow: (() -> Void)?
    private let palette: BrandPalette

    init(
        model: WorkflowListModel,
        onOpenRun: ((CAOWorkflowRun) -> Void)? = nil,
        onEditWorkflow: ((String) -> Void)? = nil,
        onCreateWorkflow: (() -> Void)? = nil,
        palette: BrandPalette? = nil
    ) {
        self.model = model
        self.onOpenRun = onOpenRun
        self.onEditWorkflow = onEditWorkflow
        self.onCreateWorkflow = onCreateWorkflow
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            actionBanner
            approvalPanel
            inputFormPanel
            content
            approvalDecisionSection
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Workflows and runs"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text(L10n.s("Updated  #2") + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            if let onCreateWorkflow {
                Button(L10n.s("New")) {
                    onCreateWorkflow()
                }
                .font(.system(size: 12))
            }
            Button(L10n.s("Refresh")) {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// 动作结果与失败原因：失败时必须看得到原因。
    @ViewBuilder
    private var actionBanner: some View {
        if let message = model.actionMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
        }
        if let error = model.actionErrorMessage {
            Text(error)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }


    /// 等批准的计划：显示计划标识，给「批准并运行」与「拒绝」两个动作。
    @ViewBuilder
    private var approvalPanel: some View {
        if let pending = model.pendingApproval {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("This plan needs human approval before it can run: ") + pending.workflowName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("Plan identifier: ") + pending.planID)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
                Text(pending.message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                if !pending.inputs.isEmpty {
                    Text(L10n.s("Input arguments covered by this approval: ") + CAOWorkflowInputForm.summary(of: pending.inputs))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    Button(model.runningWorkflowName != nil ? L10n.s("Working…") : L10n.s("Approve and run")) {
                        model.approvePendingApproval()
                    }
                    .font(.system(size: 11))
                    .disabled(model.runningWorkflowName != nil)
                    Button(L10n.s("Reject")) {
                        model.rejectPendingApproval()
                    }
                    .font(.system(size: 11))
                }
            }
            .padding(8)
        }
    }

    /// 审批记录：批准与拒绝都留着，最新的在上面。
    @ViewBuilder
    private var approvalDecisionSection: some View {
        if !model.approvalDecisions.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Approval record (") + String(model.approvalDecisions.count) + L10n.s(") #2"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                ForEach(Array(model.approvalDecisions.reversed().prefix(5))) { decision in
                    HStack(spacing: 6) {
                        Text(decision.decisionDisplayName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(palette.color(for: .muted))
                        Text(decision.workflowName)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                        Text(decision.planID)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                            .lineLimit(1)
                        Spacer()
                        Text(decision.decidedAt)
                            .font(.system(size: 10))
                            .foregroundColor(palette.color(for: .muted))
                    }
                }
            }
        }
    }

    /// 输入表单：按 workflow 声明的 inputs 生成可编辑的键值行（票 #52 的 B10）。
    @ViewBuilder
    private var inputFormPanel: some View {
        if let workflowName = model.formWorkflowName {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(L10n.s("Started ") + workflowName + L10n.s(" input arguments"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Spacer()
                    Button(L10n.s("Close")) {
                        model.closeInputForm()
                    }
                    .font(.system(size: 11))
                }
                if model.inputRows.isEmpty {
                    Text(L10n.s("This workflow declares no inputs; add a row below for a temporary parameter."))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                ForEach(model.inputRows) { row in
                    inputRow(row)
                }
                HStack(spacing: 6) {
                    Button(L10n.s("Add an input row")) {
                        model.addInputRow()
                    }
                    .font(.system(size: 11))
                    Button(model.runningWorkflowName != nil ? L10n.s("Starting…") : L10n.s("Run with these inputs")) {
                        model.runWithInputs(workflowName: workflowName)
                    }
                    .font(.system(size: 11))
                    .disabled(model.runningWorkflowName != nil)
                }
                if let error = model.inputFormError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(8)
        }
    }

    /// 一行输入：名字、值、类型说明、删掉这一行。
    private func inputRow(_ row: CAOWorkflowInputRow) -> some View {
        HStack(spacing: 6) {
            TextField(L10n.s("Input name"), text: Binding(
                get: { row.key },
                set: { model.updateInputRow(id: row.id, key: $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11, design: .monospaced))
            .frame(width: 110)
            TextField(
                row.required ? L10n.s("value (required") + (row.type.isEmpty ? "" : L10n.s(",  #2") + row.typeDisplayName) + L10n.s(") #2") : L10n.s("Value"),
                text: Binding(
                    get: { row.value },
                    set: { model.updateInputRow(id: row.id, value: $0) }
                )
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11))
            Text(row.required ? row.typeDisplayName + L10n.s(" · required") : row.typeDisplayName)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            Button(L10n.s("Remove")) {
                model.removeInputRow(id: row.id)
            }
            .font(.system(size: 10))
        }
    }
    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("List not loaded yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading CAO's workflows and runs…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("No workflow yet"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("The cao-server is up but the index has no workflow at all. Install a workflow, then press Refresh."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read CAO's workflow list"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.s("Retry")) {
                    model.refresh()
                }
                .font(.system(size: 12))
            }
        case .loaded(let snapshot):
            VStack(alignment: .leading, spacing: 10) {
                workflowSection(snapshot: snapshot)
                runSection(snapshot: snapshot)
            }
        }
    }

    private func workflowSection(snapshot: CAOWorkflowSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("workflow (") + String(snapshot.workflows.count) + L10n.s(") #2"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if snapshot.workflows.isEmpty {
                Text(L10n.s("The index has no workflow"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(snapshot.workflows) { workflow in
                workflowRow(workflow)
            }
        }
    }

    private func workflowRow(_ workflow: CAOWorkflowDefinition) -> some View {
        HStack(spacing: 6) {
            Text(workflow.name)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Text(workflow.isScript ? L10n.s("Script") : L10n.s("Declarative"))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if let steps = workflow.stepCount {
                Text(L10n.plural(steps, "%d step", "%d steps"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if !workflow.description.isEmpty {
                Text(workflow.description)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
            }
            Spacer()
            if let onEditWorkflow {
                Button(L10n.s("Edit")) {
                    onEditWorkflow(workflow.name)
                }
                .font(.system(size: 11))
            }
            Button(model.runningWorkflowName == workflow.name ? L10n.s("Starting…") : L10n.s("Run #2")) {
                model.run(workflowName: workflow.name)
            }
            .font(.system(size: 11))
            .disabled(model.runningWorkflowName != nil)
            Button(L10n.s("Running with inputs…")) {
                model.openInputForm(workflowName: workflow.name)
            }
            .font(.system(size: 11))
            .disabled(model.runningWorkflowName != nil)
            deleteButton(
                identifier: workflow.name,
                label: L10n.s("Delete script"),
                confirmLabel: L10n.s("Confirm Delete"),
                isDeleting: model.deletingIdentifier == workflow.name
            ) {
                model.deleteWorkflow(name: workflow.name)
            }
        }
    }

    private func runSection(snapshot: CAOWorkflowSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Run (") + String(snapshot.runs.count) + L10n.s(") #2"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if snapshot.runs.isEmpty {
                Text(L10n.s("No run record yet"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(snapshot.runs) { run in
                runRow(run)
            }
        }
    }

    private func runRow(_ run: CAOWorkflowRun) -> some View {
        HStack(spacing: 6) {
            Text(run.runID)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Text(run.workflowName)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            // 状态三通道（票 #52 B6）：图标 + 文案 + 朗读短语，共用组件。
            StateCueView(cue: StateCueFactory.run(run), palette: palette)
            if let step = run.currentStepID {
                Text(step)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button(L10n.s("Details #2")) {
                onOpenRun?(run)
            }
            .font(.system(size: 11))
            deleteButton(
                identifier: run.runID,
                label: L10n.s("Delete run"),
                confirmLabel: L10n.s("Confirm Delete"),
                isDeleting: model.deletingIdentifier == run.runID
            ) {
                model.deleteRun(runID: run.runID)
            }
        }
    }

    /// 删除按钮：第一次点是「删除…」，再点一次才真删（删脚本不可逆）。
    private func deleteButton(
        identifier: String,
        label: String,
        confirmLabel: String,
        isDeleting: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(pendingDelete == identifier ? confirmLabel : label) {
            if pendingDelete == identifier {
                pendingDelete = nil
                action()
            } else {
                pendingDelete = identifier
            }
        }
        .font(.system(size: 11))
        .disabled(isDeleting)
    }

    /// 时间只显示到分秒。
    static func timeText(_ date: Date) -> String {
        // 时间按系统区域格式化，不写死 HH:mm:ss。
        date.formatted(date: .omitted, time: .standard)
    }
}
