import SwiftUI
import AppKit

/// 一个 AI 命令行（CAO 叫 provider）。
struct AgentProvider: Decodable, Identifiable, Equatable {
    let name: String
    let binary: String
    let installed: Bool

    var id: String { name }
}

/// 官方安装方式。只收录核实过的（2026-12-18 查的官方文档），没核实的只显示命令名。
struct ProviderInstallHint {
    let commands: [String]
    let docs: URL
}

enum ProviderHints {
    static let byProvider: [String: ProviderInstallHint] = [
        "codex": ProviderInstallHint(
            commands: [
                "curl -fsSL https://chatgpt.com/codex/install.sh | sh",
                "npm install -g @openai/codex"
            ],
            docs: URL(string: "https://developers.openai.com/codex/cli")!
        ),
        "claude_code": ProviderInstallHint(
            commands: [
                "curl -fsSL https://claude.ai/install.sh | bash",
                "npm install -g @anthropic-ai/claude-code"
            ],
            docs: URL(string: "https://docs.anthropic.com/en/docs/claude-code/setup")!
        ),
        "kiro_cli": ProviderInstallHint(
            commands: [
                "curl -fsSL https://cli.kiro.dev/install | bash",
                "brew install kiro-cli"
            ],
            docs: URL(string: "https://kiro.dev/docs/cli/")!
        )
    ]

    /// 给人看的名字；没有映射就原样显示。
    static func displayName(for provider: AgentProvider) -> String {
        switch provider.name {
        case "codex": return "Codex"
        case "claude_code": return "Claude Code"
        case "kiro_cli": return "Kiro CLI"
        case "kimi_cli": return "Kimi CLI"
        case "qwen_cli": return "Qwen Code"
        case "copilot_cli": return "GitHub Copilot CLI"
        case "opencode_cli": return "OpenCode"
        case "cursor_cli": return "Cursor Agent"
        case "antigravity_cli": return "Antigravity"
        case "grok_cli": return "Grok CLI"
        case "mcode": return "MiniMax Code"
        case "omp": return "OMP"
        case "hermes": return "Hermes"
        default: return provider.name
        }
    }
}

/// 读自带后端的 provider 列表。只在用户打开这张表时才查，不在启动时静默检测。
@MainActor
final class ProviderCatalog: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded([AgentProvider])
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    /// 查一次列表；失败抛错，调用方自己决定要不要提示。
    static func fetch(base: URL) async throws -> [AgentProvider] {
        var request = URLRequest(url: base.appendingPathComponent("agents/providers"))
        request.timeoutInterval = 8
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode([AgentProvider].self, from: data)
    }

    func refresh(base: URL) async {
        state = .loading
        do {
            let providers = try await Self.fetch(base: base)
            state = .loaded(providers.sorted { $0.installed && !$1.installed })
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// 有没有装好至少一个。
    var hasInstalled: Bool {
        if case .loaded(let providers) = state { return providers.contains { $0.installed } }
        return false
    }
}

/// AI 命令行引导：MuseLoop 要跑智能体，必须有一个用户自己装的 AI 命令行
/// （它绑的是用户自己的账号与授权，App 不能替他装）。
struct ProviderSetupSheet: View {
    let base: URL
    let language: AppLanguage
    @StateObject private var catalog = ProviderCatalog()
    @Environment(\.dismiss) private var dismiss

    private func t(_ zh: String, _ en: String) -> String { language == .zhHans ? zh : en }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(t("AI 命令行", "AI command line"))
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Button(t("关闭", "Close")) { dismiss() }
            }

            Text(t(
                "MuseLoop 需要一个 AI 命令行才能启动智能体。它绑的是你自己的账号与授权，App 不能替你安装。装好任意一个并登录，回来点「重新检测」。",
                "MuseLoop needs an AI command line to start agents. It is tied to your own account, so the app cannot install it for you. Install any one of them, sign in, then press “Check again”."
            ))
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            content

            HStack {
                Button {
                    Task { await catalog.refresh(base: base) }
                } label: {
                    Label(t("重新检测", "Check again"), systemImage: "arrow.clockwise")
                }
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 620, height: 460)
        .task { await catalog.refresh(base: base) }
    }

    @ViewBuilder
    private var content: some View {
        switch catalog.state {
        case .idle, .loading:
            HStack(spacing: 10) {
                ProgressView()
                Text(t("正在读取…", "Loading…"))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .failed(let reason):
            Text(t("读不到列表：", "Cannot read the list: ") + reason)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .loaded(let providers):
            List(providers) { provider in
                ProviderRow(provider: provider, language: language)
            }
            .listStyle(.inset)
        }
    }
}

private struct ProviderRow: View {
    let provider: AgentProvider
    let language: AppLanguage

    private func t(_ zh: String, _ en: String) -> String { language == .zhHans ? zh : en }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: provider.installed ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(provider.installed ? Color.green : Color.secondary)
                Text(ProviderHints.displayName(for: provider))
                    .font(.system(size: 14, weight: .medium))
                Text(provider.binary)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(provider.installed ? t("已安装", "Installed") : t("未安装", "Not installed"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            if !provider.installed, let hint = ProviderHints.byProvider[provider.name] {
                ForEach(hint.commands, id: \.self) { command in
                    HStack(spacing: 8) {
                        Text(command)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .help(t("复制", "Copy"))
                    }
                }
                Link(t("官方文档", "Official docs"), destination: hint.docs)
                    .font(.system(size: 12))
            }
        }
        .padding(.vertical, 4)
    }
}
