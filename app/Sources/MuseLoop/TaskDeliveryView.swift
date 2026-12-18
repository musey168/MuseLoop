import SwiftUI
import MuseLoopKit

/// 「给 conductor 发任务」：挑一个 conductor 终端，写下任务，发送。
///
/// 界面上只做三件事：
/// - 选目标（conductor 终端）；
/// - 写任务；
/// - 看结果：送到了没有、conductor 派出来的 worker 起来没有。
///
/// 派活是 conductor 自己用 MCP 工具做的，App 不越过它去调 assign / handoff。
struct TaskDeliveryView: View {
    /// 数据源。
    @ObservedObject var model: TaskDeliveryModel
    /// 关掉这个界面时调用。
    var onClose: (() -> Void)?
    private let palette: BrandPalette
    /// 预设面板是不是展开着。
    @State private var showPresets = false
    /// 「存为预设」这一行是不是展开着。
    @State private var showSaveRow = false
    /// 新预设的名字。
    @State private var newPresetLabel = ""

    init(model: TaskDeliveryModel, onClose: (() -> Void)? = nil, palette: BrandPalette? = nil) {
        self.model = model
        self.onClose = onClose
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            targetPicker
            taskEditor
            resultArea
            Spacer()
        }
        .padding(12)
        .frame(width: 560, height: 460)
        .background(palette.color(for: .canvas))
        .onAppear {
            model.load()
            model.loadPresets()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Send a task to the conductor"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            Button(L10n.s("Close")) {
                onClose?()
            }
            .font(.system(size: 12))
        }
    }

    /// 目标选择：所有 terminal 都列出来（默认挑 conductor 那个，用户可以改）。
    private var targetPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Send to terminal"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Picker(L10n.s("Send to terminal"), selection: $model.selectedTerminalID) {
                ForEach(model.terminals) { terminal in
                    Text(label(for: terminal)).tag(terminal.id)
                }
            }
            .labelsHidden()
            .disabled(model.terminals.isEmpty)
            if model.terminals.isEmpty {
                Text(model.isLoading ? L10n.s("Reading the terminal list…") : L10n.s("CAO has no terminal at all — create a session first"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    /// 任务文字。
    private var taskEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Task"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            presetBar
            TextEditor(text: $model.taskText)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 140)
                .border(palette.color(for: .muted))
            HStack {
                Text(L10n.s("The text and the return key are sent in two frames with 2 seconds in between (measured constraint: a single combined frame is not submitted)"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                Spacer()
                Button(model.isSending ? L10n.s("Sending…") : L10n.s("Send")) {
                    model.send()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canSend)
            }
            if showSaveRow {
                savePresetRow
            }
            if showPresets {
                presetList
            }
        }
    }

    /// 预设这一排按钮。
    private var presetBar: some View {
        HStack(spacing: 8) {
            Button(L10n.s("Preset")) {
                showPresets.toggle()
            }
            .font(.system(size: 12))
            Button(L10n.s("Save as preset")) {
                showSaveRow.toggle()
                if showSaveRow {
                    newPresetLabel = ""
                    showPresets = false
                }
            }
            .font(.system(size: 12))
            .disabled(model.taskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Spacer()
            Text(presetCountText)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    /// 预设条数：本地与站点只读分开说。
    private var presetCountText: String {
        let local = model.presets.isEmpty ? L10n.s("No local preset yet") : L10n.s("Local ") + model.presets.count.formatted(.number) + L10n.s(" items")
        guard !model.sitePresets.isEmpty else { return local }
        return local + L10n.s(", site read-only ") + model.sitePresets.count.formatted(.number) + L10n.s(" items")
    }

    /// 存新预设的一行：名字 + 保存 / 取消。
    private var savePresetRow: some View {
        HStack(spacing: 6) {
            TextField(L10n.s("Preset name"), text: $newPresetLabel)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            Button(L10n.s("Save")) {
                if model.savePreset(label: newPresetLabel) != nil {
                    showSaveRow = false
                    newPresetLabel = ""
                    showPresets = true
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .disabled(newPresetLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(L10n.s("Cancel")) {
                showSaveRow = false
                newPresetLabel = ""
            }
            .font(.system(size: 12))
        }
    }

    /// 预设列表：点名字填进任务输入框，点「删」删掉这条。
    private var presetList: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !model.sitePresets.isEmpty {
                Text(L10n.s("Site read-only preset"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .brandBlue))
                ForEach(model.sitePresets) { preset in
                    HStack(spacing: 6) {
                        Button(action: { model.insertSitePreset(preset) }) {
                            Text(preset.label)
                                .font(.system(size: 11))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .help(preset.text)
                        Text(L10n.s("Read-only"))
                            .font(.system(size: 10))
                            .foregroundColor(palette.color(for: .muted))
                        Spacer()
                    }
                }
            }
            Text(L10n.s("Local preset"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            if model.presets.isEmpty {
                Text(L10n.s("No preset yet. Write the task text, then press Save as preset."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                ForEach(model.presets) { preset in
                    HStack(spacing: 6) {
                        Button(action: { model.insertPreset(preset) }) {
                            Text(preset.label)
                                .font(.system(size: 11))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .help(preset.text)
                        Spacer()
                        Button(L10n.s("Remove")) {
                            model.deletePreset(id: preset.id)
                        }
                        .font(.system(size: 11))
                    }
                }
            }
        }
        .frame(maxHeight: 110, alignment: .top)
    }

    /// 结果：成功、失败、派出来的 worker，都明说。
    @ViewBuilder
    private var resultArea: some View {
        if let result = model.result {
            VStack(alignment: .leading, spacing: 4) {
                if let reason = result.failureReason {
                    Text(L10n.s("Send failed: ") + reason)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(L10n.s("The task did not reach the conductor. Try another target, or check whether cao-server is healthy."))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(L10n.s("Delivered to the conductor (terminal ") + String(result.terminalID.prefix(8)) + L10n.s(") #2"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(result.submittedEvidence)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
        }
        if model.isWatching {
            Text(L10n.s("Waiting for the conductor to dispatch work…"))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        }
        if !model.spawnedWorkers.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.s("Workers dispatched by the conductor"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                ForEach(model.spawnedWorkers) { worker in
                    Text(worker.agentProfile + " " + String(worker.id.prefix(8)) + " · " + worker.status.displayName)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
        }
    }

    /// 一行目标的写法。
    private func label(for terminal: CAOTerminalSummary) -> String {
        let role = CAOTaskDelivery.looksLikeConductor(profile: terminal.agentProfile) ? "conductor" : "terminal"
        return terminal.sessionName + " / " + terminal.agentProfile + " (" + role + ") "
            + String(terminal.id.prefix(8)) + " · " + terminal.status.displayName
    }
}
