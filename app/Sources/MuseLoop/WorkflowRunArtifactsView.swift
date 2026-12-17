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
                Text("产物")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Button(model.artifacts.isEmpty ? "读产物" : "刷新") {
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
                Text("这次运行没有可查看的产物")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }

            if !model.artifacts.isEmpty {
                HStack(spacing: 6) {
                    ForEach(model.artifacts) { artifact in
                        Button("查看 " + artifact.input) {
                            model.open(input: artifact.input)
                        }
                        .font(.system(size: 11))
                        .disabled(!artifact.available)
                        .help(artifact.available ? artifact.path : artifact.path + "（现在读不到）")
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
                        Button("关闭") {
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
                Text("诊断包")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Button(model.isExporting ? "正在导出…" : "导出诊断包") {
                    model.exportWithSavePanel()
                }
                .font(.system(size: 11))
                .disabled(model.isExporting)
                Spacer()
            }
            if let path = model.exportedPath {
                Text("已导出到 " + path)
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

