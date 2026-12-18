import SwiftUI
import AppKit
import MuseLoopKit

/// 首次启动的根界面：按检测结果落到安装引导、登录引导、排查提示或主界面。
struct RootView: View {
    @ObservedObject var daemonModel: DaemonStatusModel
    @StateObject private var model = CodexOnboardingModel()
    /// 菜单栏与窗口生命周期的 delegate（票 #21）。
    var appDelegate: AppDelegate?
    /// 打开窗口的能力（SwiftUI 只在视图里给）。
    @Environment(\.openWindow) private var openWindow
    private let palette: BrandPalette

    init(
        daemonModel: DaemonStatusModel,
        appDelegate: AppDelegate? = nil,
        palette: BrandPalette? = nil
    ) {
        self.daemonModel = daemonModel
        self.appDelegate = appDelegate
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        Group {
            switch model.phase {
            case .checking:
                CheckingView(palette: palette)
            case .ready(let status):
                switch status.destination {
                case .mainInterface:
                    WelcomeView(daemonModel: daemonModel, palette: palette)
                case .installGuide:
                    CodexInstallGuideView(palette: palette) {
                        model.detect()
                    }
                case .loginGuide:
                    CodexLoginGuideView(palette: palette) {
                        model.detect()
                    }
                case .troubleshooting:
                    CodexTroubleshootView(palette: palette, status: status) {
                        model.detect()
                    }
                }
            }
        }
        .frame(minWidth: 520, minHeight: 420)
        .background(palette.color(for: .canvas))
        .task {
            model.detect()
            wireMenuBar()
        }
    }

    /// 把菜单栏的「打开主窗口」「打开某个 session」接到 SwiftUI 上。
    private func wireMenuBar() {
        guard let appDelegate else { return }
        appDelegate.openMainWindow = { [openWindow] in
            // 窗口还在就把它叫到前面；已经关了就重新开一个。
            if let existing = MainWindow.find(), existing.isVisible {
                existing.makeKeyAndOrderFront(nil)
            } else {
                openWindow(id: "main")
            }
            NSApp.activate(ignoringOtherApps: true)
        }
        appDelegate.openSession = { [openWindow] name in
            AppStateStore().update { state in
                state.recentSessionName = name
            }
            appDelegate.openMainWindow?()
        }
    }
}

/// 正在检测。
struct CheckingView: View {
    let palette: BrandPalette

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text(L10n.s("Detecting the codex CLI…"))
                .font(.system(size: 14))
                .foregroundColor(palette.color(for: .muted))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 未安装 codex：给安装引导。
struct CodexInstallGuideView: View {
    let palette: BrandPalette
    let onRetry: () -> Void

    /// 安装命令。两条都实测存在：Homebrew Cask codex 0.178.0、npm 包 @openai/codex 0.178.0。
    private let installCommands = [
        "brew install --cask codex",
        "npm install -g @openai/codex"
    ]

    var body: some View {
        GuideScaffold(
            palette: palette,
            title: L10n.s("Install the codex CLI first"),
            subtitle: L10n.s("MuseLoop drives workers through the codex CLI; without it no orchestration session can be started.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(installCommands, id: \.self) { command in
                    CommandRow(palette: palette, command: command)
                }
                Text(L10n.s("After installing press Re-check — MuseLoop continues from there."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
                PrimaryButton(palette: palette, title: L10n.s("Re-check"), action: onRetry)
            }
        }
    }
}

/// 已安装但未登录：给登录引导。
struct CodexLoginGuideView: View {
    let palette: BrandPalette
    let onRetry: () -> Void

    private let loginCommands = [
        "codex login",
        "codex login --device-auth"
    ]

    var body: some View {
        GuideScaffold(
            palette: palette,
            title: L10n.s("codex is not signed in yet"),
            subtitle: L10n.s("Run the command below in the terminal to sign in. MuseLoop neither reads nor writes any key files — you have to sign in yourself.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(loginCommands, id: \.self) { command in
                    CommandRow(palette: palette, command: command)
                }
                Text(L10n.s("After signing in press Re-check — MuseLoop then goes straight to the main interface."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
                PrimaryButton(palette: palette, title: L10n.s("Re-check"), action: onRetry)
            }
        }
    }
}

/// codex 存在但状态异常：给排查提示。
struct CodexTroubleshootView: View {
    let palette: BrandPalette
    let status: CodexStatus
    let onRetry: () -> Void

    var body: some View {
        GuideScaffold(
            palette: palette,
            title: L10n.s("codex is in an abnormal state"),
            subtitle: status.summary
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.s("Run codex login status in the terminal to read the raw output, follow the instructions, then press Re-check."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
                CommandRow(palette: palette, command: "codex login status")
                PrimaryButton(palette: palette, title: L10n.s("Re-check"), action: onRetry)
            }
        }
    }
}

/// 引导页的统一骨架。
struct GuideScaffold<Content: View>: View {
    let palette: BrandPalette
    let title: String
    let subtitle: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image("mascot-cutout", bundle: MuseLoopResources.bundle)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 140)

            Text(title)
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            Text(subtitle)
                .font(.system(size: 13))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)

            content()

            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 一条命令 + 复制按钮。
struct CommandRow: View {
    let palette: BrandPalette
    let command: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Text(command)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button(copied ? L10n.s("Copied") : L10n.s("Copy")) {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(command, forType: .string)
                copied = true
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(palette.color(for: .white))
    }
}

/// 主操作按钮。
struct PrimaryButton: View {
    let palette: BrandPalette
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(palette.color(for: .white))
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .background(palette.color(for: .brandBlue))
        .cornerRadius(6)
    }
}
