import SwiftUI
import MuseLoopKit

/// 输出查看器（票 #16）：看某个 terminal 的原始输出与指定范围的历史。
///
/// 布局（对应复刻基准里的 Terminal Output 弹窗）：
/// - 顶栏：终端 id、模式切换（原始输出 / 最近回复）、刷新、复制；
/// - 范围栏：起始偏移与长度，读一段指定范围；
/// - 中间：输出正文（只显示尾部窗口，前面被省掉多少会写明）；
/// - 底栏：状态与字节数。
struct OutputViewerView: View {
    /// 数据源。
    @ObservedObject var model: OutputViewerModel
    private let palette: BrandPalette
    /// 关掉弹窗。
    let onClose: () -> Void

    init(model: OutputViewerModel, palette: BrandPalette? = nil, onClose: @escaping () -> Void = {}) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            rangeBar
            outputArea
            footer
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .onAppear {
            if case .idle = model.state {
                model.load()
            }
        }
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Terminal output"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(String(model.terminalID.prefix(8)))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            Picker("", selection: modeBinding) {
                ForEach(CAOTerminalOutputMode.allCases, id: \.rawValue) { mode in
                    Text(mode.displayText).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 180)
            Toggle(L10n.s("Strip control codes"), isOn: $model.stripsANSI)
                .font(.system(size: 11))
                .toggleStyle(.checkbox)
            Spacer()
            Button(L10n.s("Refresh"), action: { model.load() })
                .font(.system(size: 12, weight: .semibold))
                .disabled(isLoading)
            Button(L10n.s("Copy"), action: { model.copyToPasteboard() })
                .font(.system(size: 12, weight: .semibold))
                .disabled(model.rawText.isEmpty)
            Button(L10n.s("Close"), action: onClose)
                .font(.system(size: 12, weight: .semibold))
        }
    }

    // MARK: - 范围栏

    private var rangeBar: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Scope"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            TextField(L10n.s("Start offset"), value: $model.rangeOffset, format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 100)
            TextField(L10n.s("Length"), value: $model.rangeLength, format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .frame(width: 100)
            Button(L10n.s("Read range"), action: { model.loadRange() })
                .font(.system(size: 12, weight: .semibold))
            if !model.rangeSource.isEmpty {
                Text(model.rangeSource)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = model.rangeError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 正文

    @ViewBuilder
    private var outputArea: some View {
        if !model.rangeText.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Scope content"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .muted))
                OutputTextView(
                    text: model.rangeText,
                    textColor: NSColor.labelColor,
                    backgroundColor: NSColor.textBackgroundColor
                )
                .frame(minHeight: 120, maxHeight: 220)
            }
        }
        OutputTextView(
            text: model.displayText,
            textColor: NSColor.labelColor,
            backgroundColor: NSColor.textBackgroundColor
        )
        .frame(minWidth: 520, minHeight: 260)
    }

    // MARK: - 底栏

    private var footer: some View {
        HStack(spacing: 8) {
            Text(statusText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
            Text(model.windowSummary)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    private var statusText: String {
        switch model.state {
        case .idle: return L10n.s("Not read yet")
        case .loading: return L10n.s("Loading…")
        case .loaded: return L10n.s("Read #2")
        case .failed(let reason): return L10n.s("The read failed: ") + reason
        }
    }

    private var isLoading: Bool {
        model.state == .loading
    }

    private var modeBinding: Binding<CAOTerminalOutputMode> {
        Binding(
            get: { model.mode },
            set: { newValue in model.load(mode: newValue) }
        )
    }
}
