import SwiftUI
import MuseLoopKit

/// 系统页：承载 CAO 命令行独有能力的那一页。
///
/// 这些能力在 cao-server 里没有 HTTP 路由，只能起 cao 子进程跑，
/// 所以本页只做框架：左边选命令，右边看输出。
/// 命令失败时退出码与 stderr 原文都摆在台面上，不做隐藏。
struct SystemPageView: View {
    @ObservedObject var model: SystemPageModel
    private let palette: BrandPalette

    init(model: SystemPageModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            HStack(alignment: .top, spacing: 12) {
                commandList
                outputPane
            }
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("系统页")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("CAO 命令行独有能力：服务端没有对应接口，这里起 cao 子进程跑，输出是纯文本。")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    private var commandList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.commands) { command in
                Button {
                    model.select(command)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(command.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(palette.color(for: .ink))
                        Text(command.displayCommand)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        model.selectedCommandID == command.id
                            ? palette.color(for: .brandBlue).opacity(0.12)
                            : palette.color(for: .white)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 220)
    }

    @ViewBuilder
    private var outputPane: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let command = model.selectedCommand {
                    Text(command.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                Spacer()
                Button(model.state == .running ? "跑着…" : "运行") {
                    model.runSelected()
                }
                .font(.system(size: 12))
                .disabled(model.state == .running)
            }

            if let message = model.state.failureMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text("命令失败")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(message)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(palette.color(for: .white))
            } else if model.state == .running {
                Text("正在跑 cao 子进程…")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else if let parsed = model.parsed {
                outputBody(parsed)
            } else {
                Text("还没跑过命令。")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func outputBody(_ parsed: CAOCLIOutputParser.Parsed) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let result = model.result {
                HStack(spacing: 10) {
                    Text("退出码 " + String(result.exitCode))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: result.succeeded ? .brandBlue : .ink))
                    Text(String(format: "%.0f ms", result.duration * 1000))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                    Text("解析形态：" + parsed.format.rawValue)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
            if let note = parsed.parseNote {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if parsed.isStructured {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(parsed.entries.enumerated()), id: \.offset) { pair in
                        HStack(alignment: .top, spacing: 8) {
                            Text(pair.element.key)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundColor(palette.color(for: .ink))
                            Text(pair.element.value)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .muted))
                                .textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !parsed.raw.isEmpty {
                Text(parsed.raw)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(palette.color(for: .white))
            }
        }
    }
}
