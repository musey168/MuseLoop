import SwiftUI
import MuseLoopKit

/// 运行详情里一个步骤的终端画面（票 #29）。
///
/// 画面用票 #12 的终端视图渲染（TerminalSurface）：同样的字体、同样的配色、
/// 同样的滚动方式，所以与主终端显示一致。
/// 这一步的终端由 workflow 引擎驱动，这里只看不写：不发输入帧，也不改终端尺寸。
struct StepTerminalView: View {
    /// 这一步的终端数据源。
    @ObservedObject var model: StepTerminalModel
    private let palette: BrandPalette

    init(model: StepTerminalModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            content
        }
        .padding(8)
        .background(palette.color(for: .white))
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(L10n.s("Terminal"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let terminalID = model.terminalID, !terminalID.isEmpty {
                Text(terminalID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            Text(model.statusText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: statusColor))
            Spacer()
            if model.hasLiveBytes {
                Text(model.byteCount.formatted(.number) + L10n.s(" bytes"))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let label = model.recordLabel, !label.isEmpty {
                Text(label)
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    /// 状态对应的颜色：还在动的是品牌蓝，结束与出错用别的色。
    private var statusColor: BrandColorRole {
        switch model.status {
        case .live: return .brandBlue
        case .failed: return .ink
        case .ended: return .muted
        default: return .muted
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.hasLiveBytes {
            // 实时画面：与主终端同一个渲染器（票 #12 的终端视图）。
            TerminalSurface(output: model.output, onInput: nil, onSizeChange: nil)
                .frame(minWidth: 460, minHeight: 200)
        } else if let text = model.recordText, !text.isEmpty {
            // 只有纯文本记录（服务端抓的屏幕或存档）。
            ScrollView {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 460, minHeight: 160)
        } else {
            Text(placeholder)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)
        }
        // 有实时画面时，把结束的记录也摆出来（服务端存的最后那段输出）。
        if model.hasLiveBytes, let text = model.recordText, !text.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.s("End record"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(palette.color(for: .muted))
                ScrollView {
                    Text(text)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
            }
        }
    }

    /// 没有画面时说明白在等什么。
    private var placeholder: String {
        switch model.status {
        case .idle: return L10n.s("This step has not started yet.")
        case .waitingForTerminal: return L10n.s("The step is running but the terminal is not up yet.")
        case .connecting: return L10n.s("Connecting to the terminal live stream…")
        case .live: return L10n.s("The live stream is connected but the frames have not arrived yet.")
        case .reconnecting: return L10n.s("The connection dropped and is reconnecting.")
        case .watching: return L10n.s("The live stream cannot be reached, so the screen is polled read-only.")
        case .ended: return L10n.s("The step finished without leaving a screen.")
        case .failed(let reason): return L10n.s("Cannot connect: ") + reason
        }
    }
}
