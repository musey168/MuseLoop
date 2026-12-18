import SwiftUI
import AppKit
import MuseLoopKit

/// App 级崩溃兜底（票 #52 B7）。
///
/// 整个窗口的内容都包在这个边界里：
/// - 出了事（`CrashGuard` 记下了崩溃），界面换成提示页，写清「发生了什么」与「下一步」；
/// - 进程不静默退出：崩溃记录已经落盘，下次启动还会提示上一次崩了什么；
/// - 提示页上可以「知道了」关掉，也可以直接打开崩溃日志目录。
///
/// 组件级错误边界不做（清单 C 段已经说明）：这里只兜 App 级。
struct CrashBoundaryView<Content: View>: View {
    @ObservedObject private var crashGuard = CrashGuard.shared
    private let content: () -> Content
    private let palette: BrandPalette

    init(
        palette: BrandPalette? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.content = content
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        if let notice = crashGuard.notice {
            CrashNoticeView(notice: notice, palette: palette) {
                crashGuard.dismiss()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.color(for: .canvas))
        } else {
            content()
        }
    }
}

/// 崩溃提示页：说清「发生了什么」与「下一步」，不留空白页。
struct CrashNoticeView: View {
    /// 崩溃记录。
    let notice: CrashNotice
    /// 品牌配色。
    let palette: BrandPalette
    /// 「知道了」的动作：认领这条记录，下次启动不再提示。
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(palette.color(for: .ink))
                    // 图标是形状提示，朗读通道另有整句。
                    .accessibilityHidden(true)
                Text("MuseLoop 崩了")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
            }
            field("发生了什么", notice.summary)
            field("细节", notice.detail)
            field("下一步", notice.nextStep)
            field("哪一块", notice.context)
            field("崩溃日志", notice.logPath)
            HStack(spacing: 8) {
                Button("打开日志目录") {
                    openLogDirectory()
                }
                .font(.system(size: 12))
                Button("知道了") {
                    onDismiss()
                }
                .font(.system(size: 12))
            }
        }
        .padding(16)
        .frame(maxWidth: 520, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// 一条「标题 + 正文」。
    private func field(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 打开崩溃日志所在的目录（在 Finder 里）。
    private func openLogDirectory() {
        let directory = URL(fileURLWithPath: notice.logPath).deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        NSWorkspace.shared.open(directory)
    }
}
