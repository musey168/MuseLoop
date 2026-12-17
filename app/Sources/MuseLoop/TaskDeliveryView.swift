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
        .onAppear { model.load() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("给 conductor 发任务")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Spacer()
            Button("关闭") {
                onClose?()
            }
            .font(.system(size: 12))
        }
    }

    /// 目标选择：所有 terminal 都列出来（默认挑 conductor 那个，用户可以改）。
    private var targetPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("发给哪个 terminal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Picker("发给哪个 terminal", selection: $model.selectedTerminalID) {
                ForEach(model.terminals) { terminal in
                    Text(label(for: terminal)).tag(terminal.id)
                }
            }
            .labelsHidden()
            .disabled(model.terminals.isEmpty)
            if model.terminals.isEmpty {
                Text(model.isLoading ? "正在读 terminal 列表…" : "CAO 上一个 terminal 都没有，先建一个 session")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    /// 任务文字。
    private var taskEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("任务")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            TextEditor(text: $model.taskText)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 140)
                .border(palette.color(for: .muted))
            HStack {
                Text("文字与回车分两帧送，中间等 2 秒（实测约束，合成一帧 agent 不提交）")
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                Spacer()
                Button(model.isSending ? "发送中…" : "发送") {
                    model.send()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canSend)
            }
        }
    }

    /// 结果：成功、失败、派出来的 worker，都明说。
    @ViewBuilder
    private var resultArea: some View {
        if let result = model.result {
            VStack(alignment: .leading, spacing: 4) {
                if let reason = result.failureReason {
                    Text("发送失败：" + reason)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text("任务没有送达 conductor。可以换个目标再试，或先看 cao-server 是否正常。")
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("已送达 conductor（terminal " + String(result.terminalID.prefix(8)) + "）")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(result.submittedEvidence)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
        }
        if model.isWatching {
            Text("正在等 conductor 派活…")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        }
        if !model.spawnedWorkers.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("conductor 派出来的 worker")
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
