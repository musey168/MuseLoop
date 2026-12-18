import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

// MARK: - 编排页（Workflow + Flow）

/// 编排页：分段切「工作流 / Flow」，右边是对应的面板。
///
/// 只改视图层：模型、CAO 客户端、协议与数据流一行不改。
/// 功能与旧的 WorkflowListView / FlowListView 一一对应：
/// 新建 / 运行 / 带输入运行 / 删除二次确认 / 取消 / 恢复 / 运行详情 /
/// 事件时间线 / 步骤终端 / flow 的 cron 预设与表达式校验 / 过滤。
struct RaceOrchestratePanel: View {
    @ObservedObject var workflowModel: WorkflowListModel
    @ObservedObject var flowModel: FlowListModel
    let theme: RaceTheme

    @State private var segment: OrchestrateSegment = {
        // 验收截图用：MUSELOOP_ORCHESTRATE_SEGMENT=flows 直接落在 Flow 面板。
        let raw = ProcessInfo.processInfo.environment["MUSELOOP_ORCHESTRATE_SEGMENT"] ?? ""
        return raw == "flows" ? .flows : .workflows
    }()
    /// 打开的运行详情。nil 就是没打开。
    @State private var openedRun: CAOWorkflowRun?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(theme.border)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(theme.background)
        .environment(\.designTokens, RaceOrchestratePanel.designTokens(for: theme))
        .sheet(item: $openedRun) { run in
            RaceRunDetailSheet(run: run, theme: theme)
                .environment(\.designTokens, RaceOrchestratePanel.designTokens(for: theme))
                .frame(minWidth: 720, minHeight: 520)
        }
    }

    /// 顶栏：分段切换 + 刷新。
    private var header: some View {
        HStack(spacing: RaceTheme.Space.s3) {
            Picker("", selection: $segment) {
                ForEach(OrchestrateSegment.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Spacer(minLength: 0)

            switch segment {
            case .workflows:
                RaceGhostIconButton(symbol: "arrow.clockwise", title: "刷新", theme: theme) {
                    workflowModel.refresh()
                }
                .disabled(workflowModel.isLoading)
            case .flows:
                RaceGhostIconButton(symbol: "arrow.clockwise", title: "刷新", theme: theme) {
                    flowModel.refresh()
                }
                .disabled(flowModel.isLoading)
            }
        }
        .padding(.horizontal, RaceTheme.Space.s4)
        .padding(.vertical, RaceTheme.Space.s2)
    }

    @ViewBuilder
    private var content: some View {
        switch segment {
        case .workflows:
            RaceWorkflowPanel(model: workflowModel, theme: theme) { run in
                openedRun = run
            }
            .task {
                workflowModel.refresh()
                // 验收截图用：MUSELOOP_RUN_DETAIL=<run id> 直接打开运行详情。
                let wanted = ProcessInfo.processInfo.environment["MUSELOOP_RUN_DETAIL"] ?? ""
                if !wanted.isEmpty {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if let run = workflowModel.runs.first(where: { $0.runID == wanted }) {
                            openedRun = run
                        }
                    }
                }
            }
        case .flows:
            RaceFlowPanel(model: flowModel, theme: theme)
            .task { flowModel.refresh() }
        }
    }

    /// 把 Race 主题派生成底座共享组件用的 token。
    ///
    /// 共享组件（卡片、按钮、空态）只认 designTokens 环境值，
    /// 所以这里用同一个调色板（primary 对齐强调色）派生一份，
    /// 面板里的底座组件与外壳看起来是一套颜色。
    static func designTokens(for theme: RaceTheme) -> ThemeTokens {
        let mode: AppearanceMode = theme.mode == .dark ? .dark : .light
        let definition = ThemeCatalog.themes.first { $0.id == theme.themeID }
        let source = definition?.palette(for: mode) ?? ThemeCatalog.themes[0].palette(for: mode)
        let tuned = ThemePalette(
            bg: source.bg,
            sidebar: source.sidebar,
            panel: source.panel,
            element: source.element,
            text: source.text,
            muted: source.muted,
            accent: source.accent,
            // 主按钮底色对齐外壳的强调色：整屏只留一个彩色主操作。
            primary: source.accent,
            red: source.red,
            orange: source.orange,
            yellow: source.yellow,
            green: source.green,
            blue: source.blue,
            purple: source.purple,
            cyan: source.cyan
        )
        return ThemeTokens.derive(palette: tuned, mode: mode, themeID: theme.themeID)
    }
}

// MARK: - 工作流面板

/// 工作流面板：定义一行、运行一行，与 CAO Web UI 的 Workflows 页对齐。
struct RaceWorkflowPanel: View {
    @ObservedObject var model: WorkflowListModel
    let theme: RaceTheme
    /// 点「详情」时把这次运行报给外面（外面开详情浮层）。
    var onOpenRun: (CAOWorkflowRun) -> Void

    /// 正在等第二次确认的删除对象（workflow 名或运行 id）。
    @State private var pendingDelete: String?
    /// 正在编辑的 workflow 名。nil 就是编辑器没开。
    @State private var editingWorkflow: String?
    /// 编辑器（新建与编辑共用一个数据源）。
    @StateObject private var editorModel = WorkflowEditorModel()

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: RaceTheme.Space.s4) {
                    titleRow
                    if let pending = model.pendingApproval {
                        approvalCard(pending)
                    }
                    if let workflowName = model.formWorkflowName {
                        inputFormCard(workflowName: workflowName)
                    }
                    stateContent
                }
                .padding(RaceTheme.Space.s4)
            }
            snackbarLayer
        }
        .sheet(item: Binding(
            get: { editingWorkflow.map { EditorTarget(name: $0) } },
            set: { editingWorkflow = $0?.name }
        )) { target in
            WorkflowEditorView(model: editorModel, onClose: { editingWorkflow = nil })
                .frame(minWidth: 640, minHeight: 480)
        }
    }

    /// 标题行：一句话说清这里是什么，右边是唯一的主操作。
    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: RaceTheme.Space.s2) {
            Text("工作流与运行")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text("运行 CAO 里已注册的 workflow，或看它跑到哪一步了")
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if model.pendingApproval == nil && model.formWorkflowName == nil {
                MuseLoopKit.PrimaryButton("新建工作流", icon: "plus", isEnabled: !model.isLoading) {
                    // 新建走已有的编辑器（票 #34）：面板只管打开，数据流不动。
                    editorModel.loadNew()
                    editingWorkflow = "__new__"
                }
            }
        }
    }

    // MARK: - 四态

    @ViewBuilder
    private var stateContent: some View {
        switch model.state {
        case .idle:
            RaceQuietNotice(text: "还没读列表", theme: theme)
        case .loading:
            LoadingState(rowCount: 3)
        case .empty:
            EmptyState(
                icon: "flowchart",
                title: "还没有工作流",
                message: "CAO 起来了，但索引里一个 workflow 都没有。装一个之后点刷新。"
            )
        case .failed(let message):
            ErrorState(
                title: "读不到 CAO 的工作流列表",
                message: "没能从 cao-server 读到 workflow 与运行。点「重试」再试一次；还不行就去看 cao-server 的日志。",
                statusCode: message,
                onRetry: { model.refresh() }
            )
        case .loaded(let snapshot):
            workflowSection(snapshot: snapshot)
            runSection(snapshot: snapshot)
            approvalHistory
        }
    }

    private func workflowSection(snapshot: CAOWorkflowSnapshot) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
            SectionHeader(title: "工作流", count: snapshot.workflows.count)
            if snapshot.workflows.isEmpty {
                RaceQuietNotice(text: "索引里没有 workflow", theme: theme)
            }
            ForEach(snapshot.workflows) { workflow in
                workflowRow(workflow)
            }
        }
    }

    private func runSection(snapshot: CAOWorkflowSnapshot) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
            SectionHeader(title: "运行", count: snapshot.runs.count)
            if snapshot.runs.isEmpty {
                RaceQuietNotice(text: "还没有运行记录", theme: theme)
            }
            ForEach(snapshot.runs) { run in
                runRow(run)
            }
        }
    }

    /// 审批记录：批准与拒绝都留着，最新的在上面。
    @ViewBuilder
    private var approvalHistory: some View {
        if !model.approvalDecisions.isEmpty {
            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                SectionHeader(title: "审批记录", count: model.approvalDecisions.count)
                ForEach(Array(model.approvalDecisions.reversed().prefix(5))) { decision in
                    HStack(spacing: RaceTheme.Space.s2) {
                        Badge(text: decision.decisionDisplayName)
                        Text(decision.workflowName)
                            .font(RaceTheme.TypeScale.monoSm)
                            .foregroundColor(theme.mutedForeground)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                        Text(decision.decidedAt)
                            .font(RaceTheme.TypeScale.caption)
                            .foregroundColor(theme.passive)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - 行

    private func workflowRow(_ workflow: CAOWorkflowDefinition) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
            HStack(spacing: RaceTheme.Space.s2) {
                Text(workflow.name)
                    .font(RaceTheme.TypeScale.mono)
                    .foregroundColor(theme.foreground)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(workflow.name)
                Badge(text: workflow.isScript ? "脚本" : "声明式")
                if let steps = workflow.stepCount {
                    Badge(text: String(steps) + " 步")
                }
                Spacer(minLength: 0)
                actionButtons(workflow: workflow)
            }
            if !workflow.description.isEmpty {
                Text(workflow.description)
                    .font(RaceTheme.TypeScale.bodySm)
                    .foregroundColor(theme.mutedForeground)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(workflow.description)
            }
        }
        .padding(.vertical, RaceTheme.Space.s2)
        .padding(.horizontal, RaceTheme.Space.s3)
        .background(RaceRowBackground(theme: theme))
    }

    @ViewBuilder
    private func actionButtons(workflow: CAOWorkflowDefinition) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            SecondaryButton(
                model.runningWorkflowName == workflow.name ? "启动中…" : "运行",
                icon: "play.fill",
                isEnabled: model.runningWorkflowName == nil
            ) {
                model.run(workflowName: workflow.name)
            }
            GhostButton("带输入运行", icon: "text.badge.plus", isEnabled: model.runningWorkflowName == nil) {
                model.openInputForm(workflowName: workflow.name)
            }
            GhostButton("编辑", icon: "square.and.pencil") {
                editorModel.load(name: workflow.name)
                editingWorkflow = workflow.name
            }
            if pendingDelete == workflow.name {
                DangerButton("确认删除", icon: "trash", isEnabled: model.deletingIdentifier == nil) {
                    pendingDelete = nil
                    model.deleteWorkflow(name: workflow.name)
                }
            } else {
                GhostButton("删除", icon: "trash", isEnabled: model.deletingIdentifier == nil) {
                    pendingDelete = workflow.name
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func runRow(_ run: CAOWorkflowRun) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            RaceStatusDot(state: RaceWorkflowPanel.runState(run), theme: theme)
            Text(run.runID)
                .font(RaceTheme.TypeScale.monoSm)
                .foregroundColor(theme.foreground)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(run.runID)
            Badge(text: run.stateDisplayName)
            Text(run.workflowName)
                .font(RaceTheme.TypeScale.monoSm)
                .foregroundColor(theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.tail)
            if let step = run.currentStepID {
                Text(step)
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(theme.passive)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
            HStack(spacing: RaceTheme.Space.s2) {
                SecondaryButton("详情") {
                    onOpenRun(run)
                }
                if pendingDelete == run.runID {
                    DangerButton("确认删除", icon: "trash", isEnabled: model.deletingIdentifier == nil) {
                        pendingDelete = nil
                        model.deleteRun(runID: run.runID)
                    }
                } else {
                    GhostButton("删除", icon: "trash", isEnabled: model.deletingIdentifier == nil) {
                        pendingDelete = run.runID
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, RaceTheme.Space.s2)
        .padding(.horizontal, RaceTheme.Space.s3)
        .background(RaceRowBackground(theme: theme))
    }

    // MARK: - 待批准的计划

    private func approvalCard(_ pending: PendingWorkflowApproval) -> some View {
        Card(title: "这个计划要人批准才能运行", icon: "hand.raised.fill") {
            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                Text(pending.workflowName)
                    .font(RaceTheme.TypeScale.body)
                    .foregroundColor(theme.foreground)
                Text(pending.message)
                    .font(RaceTheme.TypeScale.bodySm)
                    .foregroundColor(theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                Text("计划标识 " + pending.planID)
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(theme.passive)
                    .textSelection(.enabled)
                if !pending.inputs.isEmpty {
                    Text("这次批准覆盖的入参：" + CAOWorkflowInputForm.summary(of: pending.inputs))
                        .font(RaceTheme.TypeScale.monoSm)
                        .foregroundColor(theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: RaceTheme.Space.s2) {
                    MuseLoopKit.PrimaryButton(
                        model.runningWorkflowName != nil ? "处理中…" : "批准并运行",
                        icon: "checkmark",
                        isEnabled: model.runningWorkflowName == nil
                    ) {
                        model.approvePendingApproval()
                    }
                    GhostButton("拒绝") {
                        model.rejectPendingApproval()
                    }
                }
            }
        }
    }

    // MARK: - 入参表单

    private func inputFormCard(workflowName: String) -> some View {
        Card(title: "启动 " + workflowName + " 的入参", icon: "text.badge.plus") {
            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                if model.inputRows.isEmpty {
                    Text("这个 workflow 没有声明输入。要临时加参数，就在下面加一行。")
                        .font(RaceTheme.TypeScale.bodySm)
                        .foregroundColor(theme.mutedForeground)
                }
                ForEach(model.inputRows) { row in
                    inputRow(row)
                }
                if let problem = model.inputFormError {
                    Text(problem)
                        .font(RaceTheme.TypeScale.bodySm)
                        .foregroundColor(theme.failure)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: RaceTheme.Space.s2) {
                    MuseLoopKit.PrimaryButton(
                        model.runningWorkflowName != nil ? "启动中…" : "带这些入参运行",
                        icon: "play.fill",
                        isEnabled: model.runningWorkflowName == nil
                    ) {
                        model.runWithInputs(workflowName: workflowName)
                    }
                    GhostButton("加一行输入", icon: "plus") {
                        model.addInputRow()
                    }
                    GhostButton("关闭") {
                        model.closeInputForm()
                    }
                }
            }
        }
    }

    private func inputRow(_ row: CAOWorkflowInputRow) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            TextField("输入名", text: Binding(
                get: { row.key },
                set: { model.updateInputRow(id: row.id, key: $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(RaceTheme.TypeScale.monoSm)
            .frame(width: 140)
            TextField(
                row.required ? "值（必填" + (row.type.isEmpty ? "" : "，" + row.typeDisplayName) + "）" : "值",
                text: Binding(
                    get: { row.value },
                    set: { model.updateInputRow(id: row.id, value: $0) }
                )
            )
            .textFieldStyle(.roundedBorder)
            .font(RaceTheme.TypeScale.bodySm)
            Text(row.required ? row.typeDisplayName + " · 必填" : row.typeDisplayName)
                .font(RaceTheme.TypeScale.caption)
                .foregroundColor(theme.mutedForeground)
            GhostButton("删掉", icon: "minus.circle") {
                model.removeInputRow(id: row.id)
            }
        }
    }

    // MARK: - 动作结果

    @ViewBuilder
    private var snackbarLayer: some View {
        if let message = model.actionErrorMessage {
            SnackbarHost {
                Snackbar("这次动作没成功：" + message + "。可以再试一次，或看 cao-server 的日志。", kind: .error)
            }
        } else if let message = model.actionMessage {
            SnackbarHost {
                Snackbar(message, kind: .success)
            }
        }
    }

    /// 运行状态映射到外壳的状态点。
    static func runState(_ run: CAOWorkflowRun) -> RaceRowState {
        switch run.state.lowercased() {
        case "running": return .running
        case "completed": return .done
        case "failed": return .failed
        case "cancelled", "canceled": return .idle
        case "pending": return .needsYou
        default: return .idle
        }
    }
}

// MARK: - Flow 面板

/// Flow 面板：定时流程的列表与新建表单。
struct RaceFlowPanel: View {
    @ObservedObject var model: FlowListModel
    let theme: RaceTheme

    /// 新建表单是不是开着。
    @State private var showsCreate = ProcessInfo.processInfo.environment["MUSELOOP_FLOW_CREATE"] == "1"
    /// 正在等第二次确认的 flow 名。
    @State private var pendingDelete: String?

    /// 自定义 cron 在下拉里的占位值（不是合法 cron，不会与预设撞上）。
    private let customCronTag = "__custom__"

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: RaceTheme.Space.s4) {
                    titleRow
                    if showsCreate {
                        createCard
                    }
                    filterRow
                    stateContent
                }
                .padding(RaceTheme.Space.s4)
            }
            snackbarLayer
        }
    }

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: RaceTheme.Space.s2) {
            Text("Flow 定时流程")
                .font(RaceTheme.TypeScale.title)
                .foregroundColor(theme.foreground)
            Text("按时间表自动起一次 agent 流程")
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if !showsCreate {
                MuseLoopKit.PrimaryButton("新建 flow", icon: "plus", isEnabled: !model.isLoading) {
                    // 打开表单前先读一遍 profile 与 provider 清单（下拉里的选项）。
                    model.refreshCatalog()
                    showsCreate = true
                }
            }
        }
    }

    private var filterRow: some View {
        HStack(spacing: RaceTheme.Space.s2) {
            Picker("provider", selection: $model.providerFilter) {
                Text("全部 provider").tag("")
                ForEach(model.availableProviders, id: \.self) { provider in
                    Text(provider).tag(provider)
                }
            }
            .labelsHidden()
            .fixedSize()
            Picker("来源", selection: $model.sourceFilter) {
                ForEach(CAOFlowSourceFilter.allCases, id: \.self) { source in
                    Text(source.displayName).tag(source)
                }
            }
            .labelsHidden()
            .fixedSize()
            if model.filter.isActive {
                Text("筛出 " + String(model.filteredFlows.count) + " / 共 " + String(model.flows.count) + " 个")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                GhostButton("清掉筛选") {
                    model.providerFilter = ""
                    model.sourceFilter = .all
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var stateContent: some View {
        switch model.state {
        case .idle:
            RaceQuietNotice(text: "还没读列表", theme: theme)
        case .loading:
            LoadingState(rowCount: 3)
        case .empty:
            EmptyState(
                icon: "clock.arrow.circlepath",
                title: "还没有 flow",
                message: "CAO 起来了，但它一个 flow 都没有。建一个之后点刷新。"
            )
        case .failed(let message):
            ErrorState(
                title: "读不到 CAO 的 flow 列表",
                message: "没能从 cao-server 读到 flow。点「重试」再试一次；还不行就去看 cao-server 的日志。",
                statusCode: message,
                onRetry: { model.refresh() }
            )
        case .loaded(let flows):
            VStack(alignment: .leading, spacing: RaceTheme.Space.s2) {
                SectionHeader(title: "flow", count: model.filter.isActive ? model.filteredFlows.count : flows.count)
                if model.filteredFlows.isEmpty {
                    RaceQuietNotice(text: "没有符合筛选条件的 flow", theme: theme)
                }
                ForEach(model.filteredFlows) { flow in
                    flowRow(flow)
                }
            }
        }
    }

    private func flowRow(_ flow: CAOFlow) -> some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s1) {
            HStack(spacing: RaceTheme.Space.s2) {
                RaceStatusDot(state: flow.enabled ? .review : .idle, theme: theme)
                Text(flow.name)
                    .font(RaceTheme.TypeScale.mono)
                    .foregroundColor(theme.foreground)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(flow.name)
                Badge(text: flow.enabled ? "已开启" : "已停用")
                Text(flow.schedule)
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(theme.mutedForeground)
                Text(flow.agentProfile + "/" + flow.provider)
                    .font(RaceTheme.TypeScale.monoSm)
                    .foregroundColor(theme.mutedForeground)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                actionButtons(flow)
            }
            HStack(spacing: RaceTheme.Space.s3) {
                Text("上次运行 " + (flow.lastRun ?? "—"))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
                Text("下次运行 " + (flow.nextRun ?? "—"))
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.passive)
            }
            if pendingDelete == flow.name {
                Text("删掉 " + flow.name + " 会停掉它的定时任务；定义文件还在磁盘上，需要的话可以手工改回来。")
                    .font(RaceTheme.TypeScale.caption)
                    .foregroundColor(theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, RaceTheme.Space.s2)
        .padding(.horizontal, RaceTheme.Space.s3)
        .background(RaceRowBackground(theme: theme))
    }

    @ViewBuilder
    private func actionButtons(_ flow: CAOFlow) -> some View {
        HStack(spacing: RaceTheme.Space.s2) {
            let busy = model.actingFlowName == flow.name
            SecondaryButton(flow.enabled ? "停用" : "启用", isEnabled: model.actingFlowName == nil && !busy) {
                if flow.enabled {
                    model.disable(flowName: flow.name)
                } else {
                    model.enable(flowName: flow.name)
                }
            }
            SecondaryButton(busy ? "运行中…" : "立即运行", icon: "play.fill", isEnabled: model.actingFlowName == nil && !busy) {
                model.runNow(flowName: flow.name)
            }
            if pendingDelete == flow.name {
                DangerButton("确认删除", icon: "trash", isEnabled: model.deletingFlowName == nil) {
                    pendingDelete = nil
                    model.deleteFlow(flowName: flow.name)
                }
            } else {
                GhostButton("删除", icon: "trash", isEnabled: model.deletingFlowName == nil) {
                    pendingDelete = flow.name
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - 新建表单

    private var createCard: some View {
        Card(title: "新建 flow", icon: "plus.circle") {
            VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
                field("名字") {
                    TextField("例如 daily-review", text: $model.createDraft.name)
                        .textFieldStyle(.roundedBorder)
                        .font(RaceTheme.TypeScale.bodySm)
                }
                field("时间表") {
                    HStack(spacing: RaceTheme.Space.s2) {
                        Picker("时间表", selection: $model.createDraft.selectedPresetCron) {
                            ForEach(CAOFlowSchedulePresets.all) { preset in
                                Text(preset.label).tag(preset.cron)
                            }
                            Text("自定义 cron").tag(customCronTag)
                        }
                        .labelsHidden()
                        .fixedSize()
                        .onChange(of: model.createDraft.selectedPresetCron) { newValue in
                            if newValue == customCronTag {
                                model.createDraft.selectCustom()
                            } else {
                                model.createDraft.select(preset: newValue)
                            }
                        }
                        if model.createDraft.isCustomSchedule {
                            TextField("*/30 * * * *", text: $model.createDraft.schedule)
                                .textFieldStyle(.roundedBorder)
                                .font(RaceTheme.TypeScale.monoSm)
                        } else {
                            Text(model.createDraft.effectiveSchedule)
                                .font(RaceTheme.TypeScale.monoSm)
                                .foregroundColor(theme.mutedForeground)
                        }
                    }
                }
                field("profile") {
                    if model.profileOptions.isEmpty {
                        TextField("例如 reviewer", text: $model.createDraft.agentProfile)
                            .textFieldStyle(.roundedBorder)
                            .font(RaceTheme.TypeScale.bodySm)
                    } else {
                        Picker("profile", selection: $model.createDraft.agentProfile) {
                            Text("选一个 profile").tag("")
                            ForEach(model.profileOptions, id: \.self) { profile in
                                Text(profile).tag(profile)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                field("provider") {
                    if model.providerOptions.isEmpty {
                        TextField("留空用服务端默认", text: $model.createDraft.provider)
                            .textFieldStyle(.roundedBorder)
                            .font(RaceTheme.TypeScale.bodySm)
                    } else {
                        Picker("provider", selection: $model.createDraft.provider) {
                            Text("服务端默认（不传 provider）").tag("")
                            ForEach(model.providerOptions, id: \.self) { provider in
                                Text(
                                    model.installedProviderOptions.contains(provider)
                                        ? provider
                                        : provider + "（未安装）"
                                )
                                .tag(provider)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .onChange(of: model.createDraft.provider) { _ in
                            model.createDraft.providerChosen = true
                        }
                    }
                }
                field("提示词") {
                    TextField("这个 flow 让 agent 做什么", text: $model.createDraft.promptTemplate)
                        .textFieldStyle(.roundedBorder)
                        .font(RaceTheme.TypeScale.bodySm)
                }
                if let problem = model.createDraft.validationMessage {
                    Text(problem)
                        .font(RaceTheme.TypeScale.bodySm)
                        .foregroundColor(theme.failure)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: RaceTheme.Space.s2) {
                    MuseLoopKit.PrimaryButton(model.isCreating ? "创建中…" : "创建 flow", icon: "plus", isEnabled: !model.isCreating) {
                        model.createFlow()
                    }
                    GhostButton("取消") {
                        model.createDraft = FlowCreateDraft()
                        showsCreate = false
                    }
                }
            }
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: RaceTheme.Space.s2) {
            Text(label)
                .font(RaceTheme.TypeScale.bodySm)
                .foregroundColor(theme.mutedForeground)
                .frame(width: 56, alignment: .leading)
            content()
        }
    }

    @ViewBuilder
    private var snackbarLayer: some View {
        if let message = model.actionErrorMessage {
            SnackbarHost {
                Snackbar("这次动作没成功：" + message + "。可以再试一次，或看 cao-server 的日志。", kind: .error)
            }
        } else if let message = model.actionMessage {
            SnackbarHost {
                Snackbar(message, kind: .success)
            }
        }
    }
}

// MARK: - 运行详情

/// 运行详情浮层。
///
/// 详情本身（步骤、事件时间线、回放、步骤终端、取消与恢复）用的是已有的
/// WorkflowRunDetailView：数据流与功能不动，这一票只给外面套一层外壳样式。
struct RaceRunDetailSheet: View {
    let run: CAOWorkflowRun
    let theme: RaceTheme

    @StateObject private var model: WorkflowRunDetailModel

    init(run: CAOWorkflowRun, theme: RaceTheme) {
        self.run = run
        self.theme = theme
        _model = StateObject(wrappedValue: WorkflowRunDetailModel(runID: run.runID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RaceTheme.Space.s3) {
            HStack(spacing: RaceTheme.Space.s2) {
                Image(systemName: "point.3.filled.connected.trianglepath.dotted")
                    .foregroundColor(theme.accent)
                Text(run.workflowName)
                    .font(RaceTheme.TypeScale.title)
                    .foregroundColor(theme.foreground)
                Badge(text: run.stateDisplayName)
                Spacer(minLength: 0)
            }
            Divider().overlay(theme.border)
            WorkflowRunDetailView(model: model)
        }
        .padding(RaceTheme.Space.s4)
        .background(theme.background)
    }
}

// MARK: - 小组件

/// 行底色：行与行之间用容器级分隔线，不给每行画框。
struct RaceRowBackground: View {
    let theme: RaceTheme

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.border)
                    .frame(height: 1)
            }
    }
}

/// 一句安静的话：状态提示、计数说明都用它。
struct RaceQuietNotice: View {
    let text: String
    let theme: RaceTheme

    var body: some View {
        Text(text)
            .font(RaceTheme.TypeScale.bodySm)
            .foregroundColor(theme.mutedForeground)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, RaceTheme.Space.s2)
    }
}

/// 只带图标的幽灵按钮（刷新）。
struct RaceGhostIconButton: View {
    let symbol: String
    let title: String
    let theme: RaceTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(theme.foreground)
                .frame(width: 28, height: 28)
                .background(theme.element)
                .clipShape(RoundedRectangle(cornerRadius: RaceTheme.Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// 编辑器目标：workflow 名（新建时是 "__new__"）。
struct EditorTarget: Identifiable {
    let name: String
    var id: String { name }
}
