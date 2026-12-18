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
                Button(L10n.s("Retry")) { model.retry() }
                    .font(.system(size: 12, weight: .semibold))
            }
            if case .reconnecting = model.state {
                Text(L10n.s("The connection dropped and is reconnecting automatically. What you type meanwhile is queued and sent once it is back."))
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
                Text(L10n.s("Screen from") + Self.sourceLabel(restoredFrom))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            // 保活：让这个 terminal 在丢失之后原地恢复（herdr-core 的 keep）。
            KeepSwitch(target: .caoTerminalID(terminal.id), palette: palette)
            // 输出查看器（票 #16）：看原始输出与指定范围的历史。
            Button(L10n.s("View output")) { showsOutputViewer = true }
                .font(.system(size: 11, weight: .semibold))
            Text(output.totalBytes.formatted(.number) + L10n.s(" bytes"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    private var statusText: String {
        switch model.state {
        case .connecting: return L10n.s("Connecting…")
        case .streaming: return L10n.s("Live output")
        case .reconnecting(let attempt, let delay):
            return L10n.s("Reconnecting (attempt ") + String(attempt) + L10n.s(" times, ")
                + String(format: "%.1f", delay) + L10n.s(" seconds later)")
        case .failed: return L10n.s("Disconnected")
        }
    }

    /// 回看来源的中文说法。
    static func sourceLabel(_ source: String) -> String {
        switch source {
        case "hc-screen": return L10n.s("herdr-core screen review")
        case "cao-transcript": return L10n.s("CAO text log")
        default: return source
        }
    }

    /// 输入栏：既能打字直接送进 agent，也能点终端画面用键盘敲。
    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField(L10n.s("Type here; press Return to send it to the agent"), text: $draft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(sendDraft)
            Button(L10n.s("Send"), action: sendDraft)
                .font(.system(size: 12, weight: .semibold))
                .disabled(draft.isEmpty)
            if let size = model.sentSize {
                Text(size.displayText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            if model.queuedInputCount > 0 {
                Text(L10n.s("Queued ") + String(model.queuedInputCount) + L10n.s(" frames"))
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
