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

    init(model: WorkflowRunDetailModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        _timelineModel = StateObject(wrappedValue: WorkflowEventTimelineModel(runID: model.runID))
        _playbackModel = StateObject(wrappedValue: WorkflowPlaybackModel(runID: model.runID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Picker("看哪一块", selection: $tab) {
                Text("步骤").tag(RunDetailTab.steps)
                Text("事件流").tag(RunDetailTab.timeline)
                Text("回放").tag(RunDetailTab.playback)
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
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(model.detail?.workflowName ?? "运行详情")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if let detail = model.detail {
                    Text(detail.stateDisplayName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: detail.isFailed ? .ink : (detail.isRunning ? .brandBlue : .muted)))
                    Text(detail.runID)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
                Spacer()
                Button("刷新") {
                    model.refresh()
                }
                .font(.system(size: 12))
                .disabled(model.isLoading)
            }
            if let detail = model.detail {
                HStack(spacing: 10) {
                    Text("层级 " + (detail.tier.isEmpty ? "未知" : detail.tier))
                    if !detail.startedAt.isEmpty {
                        Text("开始 " + detail.startedAt)
                    }
                    if let finishedAt = detail.finishedAt, !finishedAt.isEmpty {
                        Text("结束 " + finishedAt)
                    }
                }
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            }
        }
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
            Text("还没读运行详情")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读运行详情…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到运行详情")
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
        case .loaded(let detail):
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    runFailureSection(detail: detail)
                    stepSection(detail: detail)
                    // 票 #32：运行对比、产物与诊断包导出。
                    RunCompareSection(model: model.compareModel, palette: palette)
                    RunArtifactsSection(model: model.artifactsModel, palette: palette)
                    RunDiagnosticsSection(model: model.diagnosticsModel, palette: palette)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// 运行整体失败的原因（脚本型运行抛异常时，CAO 把调用栈放在这里）。
    @ViewBuilder
    private func runFailureSection(detail: CAOWorkflowRunDetail) -> some View {
        if let reason = detail.runFailureReason, !reason.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("失败原因")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if let kind = detail.runFailureKindDisplayName {
                    Text("种类：" + kind)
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
            Text("步骤（" + String(detail.steps.count) + "）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if detail.steps.isEmpty {
                Text("这次运行没有步骤记录（脚本型运行由脚本自己驱动步骤）")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(detail.steps) { step in
                stepView(step)
            }
        }
    }

    private func stepView(_ step: CAOWorkflowStepDetail) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(step.id)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                Text(step.stateDisplayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: step.isFailed ? .ink : (step.state == "running" ? .brandBlue : .muted)))
                Text("尝试 " + String(step.attempts) + " 次")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                Spacer()
            }
            // 失败原因：CAO 给了原文就原文显示，没给就说明没给，不猜。
            if step.isFailed {
                VStack(alignment: .leading, spacing: 2) {
                    Text("失败原因")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    if let kind = step.failureKindDisplayName {
                        Text("种类：" + kind)
                            .font(.system(size: 10))
                            .foregroundColor(palette.color(for: .muted))
                    }
                    Text(step.failureReason ?? "服务端没有记录这一步的失败原因")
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
                outputBlock(title: "输出", text: step.outputText)
            }
            if let result = step.result, !result.text.isEmpty {
                outputBlock(title: "回答", text: result.text + (result.truncated ? "\n（CAO 说这段被截断了）" : ""))
            }
        }
        .padding(6)
        .background(palette.color(for: .white))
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
