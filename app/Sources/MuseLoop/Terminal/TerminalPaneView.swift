import SwiftUI
import AppKit
import MuseLoopKit

/// 分屏工作区里的一格：上面是身份与状态，中间是终端画面，下面是输入框。
///
/// 画面用的是票 #15 的画面宿主（TerminalHost）：
/// 宿主一直活着，切换布局时只是把它挂到别的格子上，历史内容（滚动回滚）不会丢。
struct TerminalPaneView: View {
    /// 工作区的数据源。
    @ObservedObject var workspace: SplitWorkspaceModel
    /// 这一格显示的 terminal。
    let terminal: CAOTerminalSummary
    /// 这一格的画面宿主。
    let host: TerminalHost
    /// 这一格是不是当前焦点格。
    let focused: Bool
    /// 点这一格就把它变成焦点格。
    var onFocus: (() -> Void)?
    /// 关掉这一格。
    var onClose: (() -> Void)?

    private let palette: BrandPalette
    /// 输入框里的内容。
    @State private var draft: String = ""

    init(
        workspace: SplitWorkspaceModel,
        terminal: CAOTerminalSummary,
        host: TerminalHost,
        focused: Bool,
        onFocus: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil,
        palette: BrandPalette? = nil
    ) {
        self.workspace = workspace
        self.terminal = terminal
        self.host = host
        self.focused = focused
        self.onFocus = onFocus
        self.onClose = onClose
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    /// 这一格对应的连接（没连上时是 nil）。
    private var session: TerminalDetailModel? {
        workspace.session(for: terminal.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            // 票 #51 第 2 条：这一格里的输入有字节没原样送到时，也要说清楚。
            // （提示挂在工作区上：格子随工作区一起刷新，不会显示成旧的那条。）
            if let notice = workspace.inputNotices[terminal.id] {
                Text(notice)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            TerminalHostView(host: host)
                .frame(minWidth: 240, minHeight: 160)
            inputBar
        }
        .padding(8)
        .background(palette.color(for: .canvas))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(focused ? palette.color(for: .brandBlue) : palette.color(for: .muted), lineWidth: focused ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { onFocus?() }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(terminal.agentProfile)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(String(terminal.id.prefix(8)))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
            Text(statusText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Spacer()
            if let size = session?.sentSize {
                Text(size.displayText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let onClose {
                Button(L10n.s("Turn off"), action: onClose)
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
    }

    private var statusText: String {
        guard let session else { return L10n.s("Not connected") }
        switch session.state {
        case .connecting: return L10n.s("Connecting…")
        case .streaming: return L10n.s("Live output")
        case .reconnecting(let attempt, _): return L10n.s("Reconnecting (attempt ") + String(attempt) + L10n.s(")")
        case .failed: return L10n.s("Disconnected")
        }
    }

    private var inputBar: some View {
        HStack(spacing: 6) {
            TextField(L10n.s("Type here; press Return to send it to the agent"), text: $draft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .onSubmit(send)
            Button(L10n.s("Send"), action: send)
                .font(.system(size: 11, weight: .semibold))
                .disabled(draft.isEmpty || session == nil)
        }
    }

    /// 把输入框里的内容送出去（末尾补一个回车，agent 才会当成一条消息）。
    private func send() {
        let text = draft
        draft = ""
        session?.sendText(text)
    }
}

/// 把画面宿主挂到 SwiftUI 里的一个容器视图。
///
/// 容器自己盯着布局变化：SwiftUI 改了格子大小以后，
/// 这里立刻让宿主重新核对尺寸（票 #13 的尺寸帧），
/// 服务端上的 PTY 尺寸就跟界面一致。
struct TerminalHostView: NSViewRepresentable {
    /// 要挂的画面宿主。
    let host: TerminalHost

    func makeNSView(context: Context) -> NSView {
        let container = TerminalHostContainerView()
        container.host = host
        host.attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        guard let view = container as? TerminalHostContainerView else { return }
        view.host = host
        host.attach(to: view)
        host.sync()
    }

    static func dismantleNSView(_ container: NSView, coordinator: ()) {
        // 从屏幕上摘下来，但画面与历史内容留着（换格子时还会挂回去）。
        (container as? TerminalHostContainerView)?.host?.detach()
    }
}

/// 装着一个画面宿主的容器视图。
///
/// 覆写 layout()：格子尺寸一变就通知宿主核对尺寸。
final class TerminalHostContainerView: NSView {
    /// 容器里挂着的画面宿主。
    var host: TerminalHost? {
        didSet { oldValue?.detach() }
    }

    override func layout() {
        super.layout()
        host?.sync()
    }
}
