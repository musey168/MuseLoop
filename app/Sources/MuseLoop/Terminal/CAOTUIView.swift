import SwiftUI
import MuseLoopKit

/// 内置终端里的 CAO 终端界面（`cao tui`）。
///
/// 结构与票 #12 的终端画面一致：一行身份与状态，中间是实时画面，
/// 下面一行提示怎么操作。画面本身是票 #12 的 TerminalSurface，
/// 按键与尺寸走票 #13 的两条回调。
struct CAOTUIView: View {
    /// 数据源。
    @ObservedObject var model: CAOTUIModel
    /// 终端界面退出后回到 App 主界面。
    var onFinished: () -> Void
    private let palette: BrandPalette

    init(model: CAOTUIModel, onFinished: @escaping () -> Void, palette: BrandPalette? = nil) {
        self.model = model
        self.onFinished = onFinished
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
            TerminalSurface(
                output: model.output,
                onInput: { bytes in model.sendInput(bytes: bytes) },
                onSizeChange: { rows, cols in model.sendResize(rows: rows, cols: cols) }
            )
            .frame(minWidth: 520, minHeight: 320)
            footer
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .onChange(of: model.state) { newState in
            // 终端界面自己退了（按 q 或 ctrl+c）：回到 App 主界面。
            if case .exited = newState {
                onFinished()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("CAO terminal UI"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("cao tui")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            Text(statusText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
            if let size = model.sentSize {
                Text(size.displayText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            Text(model.output.totalBytes.formatted(.number) + L10n.s(" bytes"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    private var statusText: String {
        switch model.state {
        case .starting: return L10n.s("Starting… #2")
        case .running: return L10n.s("Running — operate it directly with the keyboard")
        case .exited(let code): return L10n.s("Exited (exit code ") + String(code) + L10n.s(") #2")
        case .failed: return L10n.s("Does not start")
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Operate it directly with the keyboard on screen; press q to leave the terminal UI and return to the app."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
            if case .exited(let code) = model.state {
                Text(L10n.s("Exit code ") + String(code))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }
}

/// 承载 CAO 终端界面的弹层：自己管数据源，退出时通知外面回到主界面。
struct CAOTUISheet: View {
    /// 终端界面退出后回到 App 主界面。
    var onFinished: () -> Void
    @StateObject private var model = CAOTUIModel()
    private let palette: BrandPalette

    init(onFinished: @escaping () -> Void, palette: BrandPalette? = nil) {
        self.onFinished = onFinished
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        CAOTUIView(model: model, onFinished: onFinished, palette: palette)
            .frame(minWidth: 640, minHeight: 460)
            .onAppear { model.start() }
            .onDisappear { model.stop() }
    }
}

/// 主界面上的入口：点一下在内置终端里打开 CAO 终端界面（`cao tui`）。
///
/// 单独做成一个视图：它自己管弹层，主界面不用再挂一个 sheet
/// （同一个视图上挂两个 sheet，SwiftUI 只会认最后一个）。
struct CAOTUIEntryView: View {
    private let palette: BrandPalette
    /// 终端界面开着没。
    @State private var isShowing = false

    init(palette: BrandPalette? = nil) {
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(L10n.s("CAO terminal UI (cao tui)")) {
                isShowing = true
            }
            .font(.system(size: 12, weight: .semibold))
            Text(L10n.s("Open and drive CAO's own terminal UI in the built-in terminal; leaving it returns to the main interface."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
        }
        .sheet(isPresented: $isShowing) {
            // 终端界面退出后回到 App 主界面。
            CAOTUISheet {
                isShowing = false
            }
        }
    }
}
