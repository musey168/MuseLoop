import SwiftUI
import MuseLoopKit

/// 终端实时画面（只读）：一个 terminal 的实时输出。
///
/// 结构：上面一行是这个 terminal 的身份与连接状态，中间是实时画面，
/// 出问题时在画面上方说清楚为什么连不上。
struct TerminalDetailView: View {
    /// 数据源。
    @ObservedObject var model: TerminalDetailModel
    /// 字节缓冲区（收到新字节时会刷新界面）。
    @ObservedObject var output: TerminalOutput
    /// 要看的 terminal。
    let terminal: CAOTerminalSummary
    private let palette: BrandPalette
    /// 输入框里的内容。
    @State private var draft: String = ""
    /// 输出查看器（票 #16）是否打开。
    @State private var showsOutputViewer: Bool = false

    init(model: TerminalDetailModel, terminal: CAOTerminalSummary, palette: BrandPalette? = nil) {
        self.model = model
        self.output = model.output
        self.terminal = terminal
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let warning = model.healthWarnings.first {
                Text(warning)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            // 票 #51 第 2 条：输入里有字节没原样送到时，界面上必须说清楚（含下一步）。
            if let notice = model.inputNotice {
                Text(notice)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case .failed(let message) = model.state {
                Text(message)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") { model.retry() }
                    .font(.system(size: 12, weight: .semibold))
            }
            if case .reconnecting = model.state {
                Text("断线了，正在自动重连。这期间打的字会排队，连上以后补发。")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            TerminalSurface(
                output: model.output,
                onInput: { bytes in model.sendInput(bytes: bytes) },
                onSizeChange: { rows, cols in model.sendResize(rows: rows, cols: cols) }
            )
                .frame(minWidth: 520, minHeight: 320)
            inputBar
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .sheet(isPresented: $showsOutputViewer) {
            OutputViewerView(
                model: OutputViewerModel(terminalID: terminal.id),
                palette: palette
            )
            .frame(minWidth: 720, minHeight: 520)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(terminal.agentProfile)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(String(terminal.id.prefix(8)))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            Text(statusText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            // 画面从哪儿来的：回看（hc 屏幕 / CAO 文字记录）还是实时流。
            if let restoredFrom = model.restoredFrom, !restoredFrom.isEmpty, restoredFrom != "none" {
                Text("画面来自" + Self.sourceLabel(restoredFrom))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            // 保活：让这个 terminal 在丢失之后原地恢复（herdr-core 的 keep）。
            KeepSwitch(target: .caoTerminalID(terminal.id), palette: palette)
            // 输出查看器（票 #16）：看原始输出与指定范围的历史。
            Button("查看输出") { showsOutputViewer = true }
                .font(.system(size: 11, weight: .semibold))
            Text(String(output.totalBytes) + " 字节")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    private var statusText: String {
        switch model.state {
        case .connecting: return "正在连接…"
        case .streaming: return "实时输出中"
        case .reconnecting(let attempt, let delay):
            return "重连中（第 " + String(attempt) + " 次，"
                + String(format: "%.1f", delay) + " 秒后）"
        case .failed: return "已断开"
        }
    }

    /// 回看来源的中文说法。
    static func sourceLabel(_ source: String) -> String {
        switch source {
        case "hc-screen": return "herdr-core 屏幕回看"
        case "cao-transcript": return "CAO 文字记录"
        default: return source
        }
    }

    /// 输入栏：既能打字直接送进 agent，也能点终端画面用键盘敲。
    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("在这里打字，回车送进 agent", text: $draft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(sendDraft)
            Button("发送", action: sendDraft)
                .font(.system(size: 12, weight: .semibold))
                .disabled(draft.isEmpty)
            if let size = model.sentSize {
                Text(size.displayText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            if model.queuedInputCount > 0 {
                Text("排队 " + String(model.queuedInputCount) + " 帧")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    /// 把输入框里的内容送出去（末尾补一个回车，agent 才会当成一条消息）。
    private func sendDraft() {
        let text = draft
        draft = ""
        model.sendText(text)
    }
}
