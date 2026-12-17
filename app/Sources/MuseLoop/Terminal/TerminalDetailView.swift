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

    init(model: TerminalDetailModel, terminal: CAOTerminalSummary, palette: BrandPalette? = nil) {
        self.model = model
        self.output = model.output
        self.terminal = terminal
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if case .failed(let message) = model.state {
                Text(message)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            TerminalSurface(output: model.output)
                .frame(minWidth: 520, minHeight: 320)
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .onAppear { model.start() }
        .onDisappear { model.stop() }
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
            Text(String(output.totalBytes) + " 字节")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    private var statusText: String {
        switch model.state {
        case .connecting: return "正在连接…"
        case .streaming: return "实时输出中"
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
}
