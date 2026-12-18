import SwiftUI
import MuseLoopKit

/// 一次运行的详情：每一步的状态、输出与失败原因。
///
/// 结构照 CAO Web UI 2.5.5 的运行详情页：上面是运行整体状态，下面是逐步展开。
/// 步骤终端画面是票 #29，事件流是票 #30，这里都不碰。
struct WorkflowRunDetailView: View {
    @ObservedObject var model: WorkflowRunDetailModel
    private let palette: BrandPalette

    /// 详情页看哪一块：步骤、事件流还是回放。
    private enum RunDetailTab: String, CaseIterable {
        case steps
        case timeline
        case playback
    }

    /// 当前看的块。
    @State private var tab: RunDetailTab = .steps
    /// 事件时间线的数据源（跟着这次运行走，不重写票 #28 的运行详情）。
    @StateObject private var timelineModel: WorkflowEventTimelineModel
    /// 回放与拖动条的数据源（票 #31：数据源就是上面那条事件时间线）。
    @StateObject private var playbackModel: WorkflowPlaybackModel
    /// B9：取消运行要二次确认（停任务不能一点就停）。
    @State private var isConfirmingCancel = false

    init(model: WorkflowRunDetailModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        _timelineModel = StateObject(wrappedValue: WorkflowEventTimelineModel(runID: model.runID))
        _playbackModel = StateObject(wrappedValue: WorkflowPlaybackModel(runID: model.runID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Picker(L10n.s("Which part to look at"), selection: $tab) {
                Text(L10n.s("Step")).tag(RunDetailTab.steps)
                Text(L10n.s("Event stream")).tag(RunDetailTab.timeline)
                Text(L10n.s("Replay")).tag(RunDetailTab.playback)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .task {
            model.start()
            // 票 #32：可对比的其它运行、这次的产物清单，都进界面时读一次。
            model.compareModel.loadCandidates()
            model.artifactsModel.load()
        }
        .onDisappear {
            model.stop()
        }
        .alert(L10n.s("Cancel this run?"), isPresented: $isConfirmingCancel) {
            Button(L10n.s("Cancel run"), role: .destructive) {
                model.cancelRun()
            }
            Button(L10n.s("Think again"), role: .cancel) { }
        } message: {
            Text(L10n.s("The step that is running finishes first; only then does the run become cancelled. That step cannot be undone."))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(model.detail?.workflowName ?? L10n.s("Run details"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if let detail = model.detail {
                    // 状态三通道（票 #52 B6）：图标 + 文案 + 朗读短语，共用组件。
                    StateCueView(cue: StateCueFactory.run(detail), palette: palette)
                    Text(detail.runID)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                    // 进度：已结束的步数 / 总步数。
                    if let progress = detail.stepProgress.displayText {
                        Text(L10n.s("Step ") + progress)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(palette.color(for: .muted))
                    }
                    // 时长：还在跑就每秒跳。
                    elapsedText(detail)
                }
                Spacer()
                Button(L10n.s("Refresh")) {
                    model.refresh()
                }
                .font(.system(size: 12))
                .disabled(model.isLoading)
            }
            if let detail = model.detail {
                HStack(spacing: 10) {
                    Text(L10n.s("Level ") + (detail.tier.isEmpty ? L10n.s("Unknown") : detail.tier))
                    if !detail.startedAt.isEmpty {
                        Text(L10n.s("Started  #2") + detail.startedAt)
                    }
                    if let finishedAt = detail.finishedAt, !finishedAt.isEmpty {
                        Text(L10n.s("Ended ") + finishedAt)
                    }
                }
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            }
            // B9：跟随开关 + 取消/恢复。
            HStack(spacing: 10) {
                Toggle(L10n.s("Follow the running step"), isOn: Binding(
                    get: { model.follow.isOn },
                    set: { model.setFollowRunningStep($0) }
                ))
                .toggleStyle(.switch)
                .font(.system(size: 11))
                if let detail = model.detail, detail.canCancel {
                    Button(model.isActing ? L10n.s("Working…") : L10n.s("Cancel run")) {
                        isConfirmingCancel = true
                    }
                    .font(.system(size: 11))
                    .disabled(model.isActing)
                }
                if let detail = model.detail, detail.canResume {
                    Button(model.isActing ? L10n.s("Working…") : L10n.s("Resume run")) {
                        model.resumeRun()
                    }
                    .font(.system(size: 11))
                    .disabled(model.isActing)
                }
                Spacer()
            }
            if let message = model.actionMessage, !message.isEmpty {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            } else if let message = model.actionErrorMessage, !message.isEmpty {
                Text(message)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 运行时长：跑完了显示固定时长，还在跑就每秒跳一次。
    @ViewBuilder
    private func elapsedText(_ detail: CAOWorkflowRunDetail) -> some View {
        if let seconds = detail.durationSeconds {
            Text(L10n.s("Took ") + Self.durationText(seconds))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        } else if let started = detail.startedAtDate {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(L10n.s("Ran ") + Self.durationText(Date().timeIntervalSince(started)))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    /// 时长文字（分:秒，超过一小时带小时）。
    static func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    @ViewBuilder
    private var content: some View {
        // 事件流与步骤详情是两块独立的东西：事件流自己读自己的数据源，
        // 运行详情读不到时也照样看得见事件流。
        if tab == .timeline {
            VStack(alignment: .leading, spacing: 8) {
                WorkflowEventTimelineView(
                    model: timelineModel,
                    palette: palette,
                    onSelectEvent: { event in
                        model.selectEvent(event)
                    },
                    selectedEventSeq: model.selectedEvent?.seq
                )
                // 票 B13：选中事件后，下方联动显示那一步的终端（只读）。
                SyncedTerminalPaneView(
                    event: model.selectedEvent,
                    terminal: model.selectedStepTerminal,
                    context: model.syncedPaneContext,
                    palette: palette
                )
            }
        } else if tab == .playback {
            // 回放用的是同一条事件时间线，只是换一种读法（按位置折叠）。
            WorkflowPlaybackView(model: playbackModel, palette: palette)
        } else {
            stepContent
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("The run details have not been read yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading the run details…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read the run details"))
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
        case .loaded(let detail):
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        // 流程图：每一步的状态就是服务端给的状态（图标 + 字形 + 文案）。
                        flowSection
                        runFailureSection(detail: detail)
                        // B9：运行结果面板（终态才有）。
                        resultSection
                        stepSection(detail: detail)
                        // 票 #32：运行对比、产物与诊断包导出。
                        RunCompareSection(model: model.compareModel, palette: palette)
                        RunArtifactsSection(model: model.artifactsModel, palette: palette)
                        RunDiagnosticsSection(model: model.diagnosticsModel, palette: palette)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // 跟随运行中的步骤：选中项变了就滚过去。
                .onChange(of: model.follow.selectedStepID) { newValue in
                    guard let newValue, model.follow.isOn else { return }
                    withAnimation {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
        }
    }

    /// B9：运行结果面板。
    ///
    /// 读的是 GET /workflows/runs/{run_id}/result —— 跑完留在 journal 里的那一份，
    /// 跟「还在变的运行详情」不是一回事：运行没结束时这里就是空的。
    @ViewBuilder
    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L10n.s("Run result"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if model.isLoadingResult {
                    Text(L10n.s("Loading…"))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                Spacer()
                Button(L10n.s("Read again")) {
                    model.loadResult(force: true)
                }
                .font(.system(size: 11))
                .disabled(model.isLoadingResult)
            }
            if let message = model.resultErrorMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            } else if let result = model.result {
                Text(L10n.s("Final state ") + result.stateDisplayName
                    + (result.kind.map { L10n.s("(") + $0 + L10n.s(") #2") } ?? ""))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                if let finishedAt = result.finishedAt, !finishedAt.isEmpty {
                    Text(L10n.s("Ended ") + finishedAt)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                // 报告路径：用户在意的交付物，排最前。
                ForEach(result.reportPaths, id: \.self) { path in
                    Text(L10n.s("Report ") + path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(result.warnings, id: \.self) { warning in
                    Text(warning)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let envelope = result.failureEnvelope {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.s("Error details"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(palette.color(for: .ink))
                        if let kind = envelope.errorKindDisplayName {
                            Text(L10n.s("Kind: ") + kind)
                                .font(.system(size: 10))
                                .foregroundColor(palette.color(for: .muted))
                        }
                        if let message = envelope.message, !message.isEmpty {
                            Text(message)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .ink))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !result.steps.isEmpty {
                    ForEach(result.steps) { step in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.id + " · " + step.stateDisplayName)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(palette.color(for: .ink))
                            if let output = step.output, !output.isEmpty {
                                Text(output)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(palette.color(for: .muted))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            } else {
                Text(L10n.s("This run has not finished yet — the result comes afterwards."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .padding(6)
        .background(palette.color(for: .white))
    }

    /// 流程图（与编辑器共用同一个组件）。
    private var flowSection: some View {
        WorkflowFlowView(graph: model.flowGraph, palette: palette, note: model.flowNote)
    }

    /// 运行整体失败的原因（脚本型运行抛异常时，CAO 把调用栈放在这里）。
    @ViewBuilder
    private func runFailureSection(detail: CAOWorkflowRunDetail) -> some View {
        if let reason = detail.runFailureReason, !reason.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Failure reason"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if let kind = detail.runFailureKindDisplayName {
                    Text(L10n.s("Kind: ") + kind)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                Text(reason)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func stepSection(detail: CAOWorkflowRunDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.s("Step (") + detail.steps.count.formatted(.number) + L10n.s(") #2"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if detail.steps.isEmpty {
                Text(L10n.s("This run has no step record (a script run drives its own steps)"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(detail.steps) { step in
                stepView(step)
                    .id(step.id)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.selectStep(id: step.id)
                    }
            }
        }
    }

    private func stepView(_ step: CAOWorkflowStepDetail) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(step.id)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                // 步骤状态也走同一个组件（票 #52 B6）。
                StateCueView(cue: StateCueFactory.step(step), palette: palette)
                Text(L10n.s("Tried ") + String(step.attempts) + L10n.s(" times"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                Spacer()
            }
            // 失败原因：CAO 给了原文就原文显示，没给就说明没给，不猜。
            if step.isFailed {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.s("Failure reason"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    if let kind = step.failureKindDisplayName {
                        Text(L10n.s("Kind: ") + kind)
                            .font(.system(size: 10))
                            .foregroundColor(palette.color(for: .muted))
                    }
                    Text(step.failureReason ?? L10n.s("The server recorded no failure reason for this step"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // 步骤终端：这一项跑在哪个 terminal 上都能看实时画面（票 #29）。
            if let terminal = model.stepTerminal(for: step) {
                StepTerminalView(model: terminal, palette: palette)
            }
            // 步骤输出：完整显示，不截断。
            if !step.outputText.isEmpty {
                outputBlock(title: L10n.s("Output"), text: step.outputText)
            }
            if let result = step.result, !result.text.isEmpty {
                outputBlock(title: L10n.s("Answer"), text: result.text + (result.truncated ? L10n.s("\\n(CAO says this part was truncated)") : ""))
            }
        }
        .padding(6)
        .background(palette.color(for: .white))
        .overlay(
            Rectangle()
                .stroke(
                    model.follow.selectedStepID == step.id
                        ? palette.color(for: .brandBlue)
                        : Color.clear,
                    lineWidth: 1
                )
        )
    }

    private func outputBlock(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
