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
            Text("workflow 与运行")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            if let onCreateWorkflow {
                Button("新建") {
                    onCreateWorkflow()
                }
                .font(.system(size: 12))
            }
            Button("刷新") {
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
                Text("这个计划要人批准才能运行：" + pending.workflowName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text("计划标识：" + pending.planID)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
                Text(pending.message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                if !pending.inputs.isEmpty {
                    Text("这次批准覆盖的入参：" + CAOWorkflowInputForm.summary(of: pending.inputs))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    Button(model.runningWorkflowName != nil ? "处理中…" : "批准并运行") {
                        model.approvePendingApproval()
                    }
                    .font(.system(size: 11))
                    .disabled(model.runningWorkflowName != nil)
                    Button("拒绝") {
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
                Text("审批记录（" + String(model.approvalDecisions.count) + "）")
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
                    Text("启动 " + workflowName + " 的入参")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Spacer()
                    Button("关闭") {
                        model.closeInputForm()
                    }
                    .font(.system(size: 11))
                }
                if model.inputRows.isEmpty {
                    Text("这个 workflow 没有声明输入；要临时加参数就在下面加一行。")
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                ForEach(model.inputRows) { row in
                    inputRow(row)
                }
                HStack(spacing: 6) {
                    Button("加一行输入") {
                        model.addInputRow()
                    }
                    .font(.system(size: 11))
                    Button(model.runningWorkflowName != nil ? "启动中…" : "带这些入参运行") {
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
            TextField("输入名", text: Binding(
                get: { row.key },
                set: { model.updateInputRow(id: row.id, key: $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11, design: .monospaced))
            .frame(width: 110)
            TextField(
                row.required ? "值（必填" + (row.type.isEmpty ? "" : "，" + row.typeDisplayName) + "）" : "值",
                text: Binding(
                    get: { row.value },
                    set: { model.updateInputRow(id: row.id, value: $0) }
                )
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11))
            Text(row.required ? row.typeDisplayName + " · 必填" : row.typeDisplayName)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            Button("删") {
                model.removeInputRow(id: row.id)
            }
            .font(.system(size: 10))
        }
    }
    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text("还没读列表")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读 CAO 的 workflow 与运行…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text("还没有 workflow")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text("cao-server 起来了，但索引里一个 workflow 都没有。装一个 workflow 后点刷新。")
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到 CAO 的 workflow 列表")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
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
            Text("workflow（" + String(snapshot.workflows.count) + "）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if snapshot.workflows.isEmpty {
                Text("索引里没有 workflow")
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
            Text(workflow.isScript ? "脚本" : "声明式")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if let steps = workflow.stepCount {
                Text(String(steps) + " 步")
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
                Button("编辑") {
                    onEditWorkflow(workflow.name)
                }
                .font(.system(size: 11))
            }
            Button(model.runningWorkflowName == workflow.name ? "启动中…" : "运行") {
                model.run(workflowName: workflow.name)
            }
            .font(.system(size: 11))
            .disabled(model.runningWorkflowName != nil)
            Button("带输入运行…") {
                model.openInputForm(workflowName: workflow.name)
            }
            .font(.system(size: 11))
            .disabled(model.runningWorkflowName != nil)
            deleteButton(
                identifier: workflow.name,
                label: "删除脚本",
                confirmLabel: "确认删除",
                isDeleting: model.deletingIdentifier == workflow.name
            ) {
                model.deleteWorkflow(name: workflow.name)
            }
        }
    }

    private func runSection(snapshot: CAOWorkflowSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("运行（" + String(snapshot.runs.count) + "）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if snapshot.runs.isEmpty {
                Text("还没有运行记录")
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
            Text(run.stateDisplayName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: run.isFinished ? .muted : .brandBlue))
            if let step = run.currentStepID {
                Text(step)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button("详情") {
                onOpenRun?(run)
            }
            .font(.system(size: 11))
            deleteButton(
                identifier: run.runID,
                label: "删除运行",
                confirmLabel: "确认删除",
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
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
