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
    /// 外观：跟随系统 / 浅色 / 深色。选过就记住。
    @AppStorage("museloop.appearance") private var appearanceRaw: String = AppearanceChoice.system.rawValue
    /// AI 命令行引导表：点侧栏底部按钮打开；第一次进「智能体」页且一个都没装时自动弹一次。
    @State private var showProviders = false
    @AppStorage("museloop.providerSheetShown") private var providerSheetShown = false
    /// 自带后端就绪后的地址（引导表要用）。
    @State private var readyBase: URL?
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
    /// 界面迟迟没载入完（上游卡住）时不再一直盖着加载态：最多等 8 秒。
    @State private var loadTimedOut = false

    private let symbols: [String] = [
        "house.fill", "shippingbox.fill", "cpu.fill", "clock.fill",
        "gearshape.fill", "brain.head.profile", "flowchart.fill", "puzzlepiece.fill", "rectangle.split.2x1"
    ]

    private var language: AppLanguage {
        AppLanguage(rawValue: languageRaw) ?? .zhHans
    }

    /// 验收用：MUSELOOP_APPEARANCE=dark|light 强制整套外观，不去改用户的系统外观设置。
    private static let envScheme: ColorScheme? = {
        switch ProcessInfo.processInfo.environment["MUSELOOP_APPEARANCE"] {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }()

    /// 整套外观（原生外壳与 Web 一起）：环境变量优先，其次用户的选择，最后跟随系统。
    private var forcedScheme: ColorScheme? {
        if let env = Self.envScheme { return env }
        switch AppearanceChoice(rawValue: appearanceRaw) ?? .system {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// Web 界面用哪一套主题层：强制优先，否则跟随系统。
    private var prefersLight: Bool {
        if let forced = forcedScheme { return forced == .light }
        return colorScheme == .light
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
        .preferredColorScheme(forcedScheme)
        .onChange(of: selectedIndex) { newValue in
            guideIfNeeded()
        }
        .onChange(of: readyBase) { base in
            guideIfNeeded()
            // 验收用：MUSELOOP_SHOW_PROVIDERS=1 直接打开引导表（截图走查用）。
            if base != nil, ProcessInfo.processInfo.environment["MUSELOOP_SHOW_PROVIDERS"] == "1" {
                showProviders = true
            }
        }
        .sheet(isPresented: $showProviders) {
            if let base = readyBase {
                ProviderSetupSheet(base: base, language: language)
            }
        }
    }

    /// 一个 AI 命令行都没装才弹；查不到就什么都不做（不弹也不记「已弹过」）。
    @MainActor
    private func maybeShowProviderSheet(base: URL) async {
        guard let providers = try? await ProviderCatalog.fetch(base: base) else { return }
        guard !providers.contains(where: { $0.installed }) else { return }
        providerSheetShown = true
        showProviders = true
    }

    /// 「需要的那一刻」给引导：人在智能体页、且一个 AI 命令行都没装时弹一次。
    /// 不在启动时静默检测；侧栏底部随时能自己打开。
    private func guideIfNeeded() {
        guard !providerSheetShown, let base = readyBase else { return }
        let label = tabLabels[min(selectedIndex, tabLabels.count - 1)]
        guard label == "智能体" || label == "Agents" else { return }
        Task { await maybeShowProviderSheet(base: base) }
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
            Picker(language == .zhHans ? "外观" : "Appearance", selection: $appearanceRaw) {
                ForEach(AppearanceChoice.allCases) { item in
                    Text(item.displayName(language: language)).tag(item.rawValue)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            Button {
                showProviders = true
            } label: {
                Label(language == .zhHans ? "AI 命令行" : "AI command line", systemImage: "terminal")
                    .font(.system(size: 12))
            }
            .buttonStyle(.borderless)
            .disabled(readyBase == nil)
            .help(language == .zhHans ? "查看已安装的 AI 命令行与安装方式" : "See installed AI command lines and how to install them")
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
                prefersLight: prefersLight
            )
            .onAppear { readyBase = base }
            .overlay {
                if let failure = loadError {
                    failureView(failure, retry: { loadError = nil; reloadToken += 1 })
                } else if !hasLoaded && !loadTimedOut {
                    startingView(language == .zhHans ? "正在载入界面" : "Loading the interface")
                        .background(Color(nsColor: .windowBackgroundColor))
                }
            }
            .task(id: hasLoaded) {
                guard !hasLoaded else { return }
                loadTimedOut = false
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                loadTimedOut = true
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
