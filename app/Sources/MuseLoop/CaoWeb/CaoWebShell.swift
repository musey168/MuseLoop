import SwiftUI
import AppKit
import MuseLoopKit

/// 外壳：左侧原生导航（CAO 的页签，改到左边）+ 中间 WKWebView 承载 CAO 的页面。
///
/// CAO 的全部页面与功能由 **App 自带的后端** 提供（见 CaoRuntimeController）：
/// App 自己把它拉起来，不假设用户机器上装过任何东西。
struct CaoWebShell: View {
    @StateObject private var runtime = CaoRuntimeController()
    /// 界面语言：默认跟随系统，选过就记住。
    @AppStorage("museloop.language") private var languageRaw: String = AppLanguage.systemDefault.rawValue
    @Environment(\.colorScheme) private var colorScheme

    /// 侧栏条目：默认按 CAO 的页签顺序；Web 载入后会被真实标签覆盖。
    @State private var tabLabels: [String] = [
        "首页", "配置档案", "智能体", "流程", "设置", "记忆", "工作流", "插件", "工作区"
    ]
    @State private var selectedIndex: Int = {
        // 验收用：MUSELOOP_START_TAB_INDEX=3 直接落在第 4 个页签。
        Int(ProcessInfo.processInfo.environment["MUSELOOP_START_TAB_INDEX"] ?? "0") ?? 0
    }()
    @State private var reloadToken: Int = 0
    @State private var loadError: String?
    @State private var hasLoaded = false

    private let symbols: [String] = [
        "house.fill", "shippingbox.fill", "cpu.fill", "clock.fill",
        "gearshape.fill", "brain.head.profile", "flowchart.fill", "puzzlepiece.fill", "rectangle.split.2x1"
    ]

    private var language: AppLanguage {
        AppLanguage(rawValue: languageRaw) ?? .zhHans
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                brandHeader
                List(Array(tabLabels.enumerated()), id: \.offset) { index, label in
                    HStack(spacing: 10) {
                        Image(systemName: symbols[min(index, symbols.count - 1)])
                            .font(.system(size: 15, weight: .medium))
                            .frame(width: 22)
                        Text(label)
                            .font(.system(size: 15, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 40)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selectedIndex == index ? Color.primary.opacity(0.10) : .clear)
                    )
                    .overlay(alignment: .leading) {
                        if selectedIndex == index {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(Color.accentColor)
                                .frame(width: 3, height: 22)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selectedIndex = index }
                    .tag(index)
                }
                .listStyle(.sidebar)
                brandFooter
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 300)
        } detail: {
            detail
                .navigationTitle(tabLabels[min(selectedIndex, tabLabels.count - 1)])
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            reloadToken += 1
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        .help("重新载入界面")
                    }
                }
        }
        .task {
            runtime.start()
        }
    }

    // MARK: - 品牌

    /// 侧栏顶部的品牌区：吉祥物 + 产品名。
    private var brandHeader: some View {
        HStack(spacing: 10) {
            if let mascot = Self.mascotImage {
                mascot
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 28, height: 28)
            } else {
                Image(systemName: "circle.hexagongrid.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.accentColor)
            }
            Text("MuseLoop")
                .font(.system(size: 16, weight: .semibold))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    /// 侧栏底部：版本与版权。
    private var brandFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("语言", selection: $languageRaw) {
                ForEach(AppLanguage.allCases) { item in
                    Text(item.displayName).tag(item.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("版本 \(AppMetadata.current().shortVersion)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("© 2026 MuseLoop")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// 品牌吉祥物（随 App 资源打包）。
    static var mascotImage: Image? {
        let bundle = MuseLoopResources.bundle
        let url = bundle.url(forResource: "mascot-cutout", withExtension: "png", subdirectory: "Mascot")
            ?? bundle.url(forResource: "mascot-cutout", withExtension: "png")
        guard let url else {
            return nil
        }
        guard let data = try? Data(contentsOf: url), let image = NSImage(data: data) else { return nil }
        return Image(nsImage: image)
    }

    // MARK: - 主体

    @ViewBuilder
    private var detail: some View {
        switch runtime.phase {
        case .idle:
            startingView("正在准备")

        case .starting(let text):
            startingView(text)

        case .ready(let base):
            CaoWebView(
                selectedIndex: $selectedIndex,
                tabLabels: $tabLabels,
                baseURL: base,
                reloadToken: reloadToken,
                loadError: $loadError,
                hasLoaded: $hasLoaded,
                language: language,
                prefersLight: colorScheme == .light
            )
            .overlay {
                if let failure = loadError {
                    failureView(failure, retry: { loadError = nil; reloadToken += 1 })
                }
            }

        case .failed(let reason):
            failureView(reason, retry: { runtime.retry() })
        }
    }

    /// 启动中：一句人话 + 转圈，不给空白。
    private func startingView(_ text: String) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 失败页：发生了什么 + 下一步。不让用户去终端敲命令。
    private func failureView(_ reason: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(.secondary)
            Text("MuseLoop 的后端没起来")
                .font(.system(size: 18, weight: .semibold))
            ScrollView {
                Text(reason)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: 640, alignment: .leading)
            }
            .frame(maxHeight: 260)
            Button {
                retry()
            } label: {
                Label("重试", systemImage: "arrow.clockwise")
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
