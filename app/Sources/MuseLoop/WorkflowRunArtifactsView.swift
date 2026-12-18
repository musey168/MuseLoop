import SwiftUI
import MuseLoopKit

/// 「产物」这一段：列出这次运行产出的报告文件，按需打开看正文。
///
/// 服务器决定哪些输入算产物、能读哪些文件；这里只负责列出来与显示正文（纯文本，不当 HTML 渲染）。
struct RunArtifactsSection: View {
    @ObservedObject var model: WorkflowRunArtifactsModel
    private let palette: BrandPalette

    init(model: WorkflowRunArtifactsModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(L10n.s("Artifacts"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Button(model.artifacts.isEmpty ? L10n.s("Read artifacts") : L10n.s("Refresh")) {
                    model.load()
                }
                .font(.system(size: 11))
                .disabled(model.isLoading)
                Spacer()
            }

            if let message = model.errorMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if model.artifacts.isEmpty && !model.isLoading {
                Text(L10n.s("This run has no artifacts to view"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }

            if !model.artifacts.isEmpty {
                HStack(spacing: 6) {
                    ForEach(model.artifacts) { artifact in
                        Button(L10n.s("View ") + artifact.input) {
                            model.open(input: artifact.input)
                        }
                        .font(.system(size: 11))
                        .disabled(!artifact.available)
                        .help(artifact.available ? artifact.path : artifact.path + L10n.s(" (not readable right now)"))
                    }
                }
            }

            if let artifact = model.openArtifact {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(artifact.path)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(palette.color(for: .muted))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(L10n.s("Close")) {
                            model.close()
                        }
                        .font(.system(size: 10))
                    }
                    Text(artifact.content)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxHeight: 220)
                }
                .padding(6)
                .background(palette.color(for: .white))
            }
        }
    }
}

/// 「诊断包」这一段：把这次运行的诊断信息导出成 JSON 文件。
///
/// 服务端已经做过限长整理；App 原样落盘，不二次加工。
struct RunDiagnosticsSection: View {
    @ObservedObject var model: WorkflowRunDiagnosticsModel
    private let palette: BrandPalette

    init(model: WorkflowRunDiagnosticsModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(L10n.s("Diagnostics bundle"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Button(model.isExporting ? L10n.s("Exporting… #2") : L10n.s("Export diagnostics bundle")) {
                    model.exportWithSavePanel()
                }
                .font(.system(size: 11))
                .disabled(model.isExporting)
                Spacer()
            }
            if let path = model.exportedPath {
                Text(L10n.s("Exported to ") + path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let message = model.errorMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

