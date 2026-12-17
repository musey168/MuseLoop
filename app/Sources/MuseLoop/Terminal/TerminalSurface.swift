import SwiftUI
import AppKit
import SwiftTerm

/// 终端画面：把 SwiftTerm 的 AppKit 终端视图包成 SwiftUI 能用的视图。
///
/// 渲染用的是 SwiftTerm 1.99.6（票 #7 实测选定）。服务端的 PTY 字节必须整段喂给
/// `feed(byteArray:)`：这个方法任意线程可调，所以收包线程直接喂即可。
struct TerminalSurface: NSViewRepresentable {
    /// 字节缓冲区：收包线程写，界面线程读。
    @ObservedObject var output: TerminalOutput
    /// 用户按键时回调（参数是终端按键的原始字节，中文就是 UTF-8 字节）。
    var onInput: (([UInt8]) -> Void)?
    /// 画面尺寸变了时回调（参数是新的行数与列数）。
    var onSizeChange: ((Int, Int) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero, font: Self.font)
        view.fallbackFonts = [Self.fallbackFont]
        Self.applyTheme(to: view)
        view.autoresizingMask = [.width, .height]
        // 委托负责把按键与尺寸变化交给上层（票 #13）。
        view.terminalDelegate = context.coordinator
        // 画面一出现就把键盘焦点给它：终端视图接受第一响应者，
        // 用户直接打字就能进 agent，不用先点一下。
        DispatchQueue.main.async {
            view.window?.makeFirstResponder(view)
        }
        return view
    }

    func updateNSView(_ view: TerminalView, context: Context) {
        let bytes = output.drain()
        if !bytes.isEmpty {
            view.feed(byteArray: bytes[...])
        }
        context.coordinator.onInput = onInput
        context.coordinator.onSizeChange = onSizeChange
    }

    /// 协调器：SwiftTerm 的 TerminalViewDelegate 实现，把按键与尺寸变化递给上层。
    final class Coordinator: NSObject, TerminalViewDelegate {
        /// 用户按键时回调（主线程）。
        var onInput: (([UInt8]) -> Void)?
        /// 画面尺寸变了时回调（主线程）。
        var onSizeChange: ((Int, Int) -> Void)?

        /// 用户敲了键：SwiftTerm 已经把按键编码成终端字节了，原样交给上层。
        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            onInput?(Array(data))
        }

        /// 画面尺寸变了：上层要把它同步给服务端（协议帧 type=resize）。
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            onSizeChange?(newRows, newCols)
        }

        func setTerminalTitle(source: TerminalView, title: String) {}

        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        func scrolled(source: TerminalView, position: Double) {}

        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }

    /// 主字体：用 Menlo（CAO Web UI 的 xterm.js 也回退到 Menlo）。
    static let font = NSFont(name: "Menlo", size: 13) ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    /// 中日韩字形兜底。
    static let fallbackFont = NSFont(name: "PingFang SC", size: 13) ?? NSFont.systemFont(ofSize: 13)

    /// 配色：对齐 CAO Web UI 的 xterm.js 主题（GitHub Dark）。
    private static func applyTheme(to view: TerminalView) {
        view.nativeBackgroundColor = NSColor(hex: 0x0d1117)
        view.nativeForegroundColor = NSColor(hex: 0xc9d1d9)
        view.caretColor = NSColor(hex: 0x58a6ff)
        view.selectedTextBackgroundColor = NSColor(hex: 0x264f78)
        // SwiftTerm 的 installColors 要正好 16 个颜色：前 8 个是基本色，后 8 个是亮色版本。
        view.installColors(Self.palette)
    }

    /// 16 色调色板，顺序与 xterm.js 的 ANSI 顺序一致。
    private static let palette: [SwiftTerm.Color] = [
        SwiftTerm.Color(red8: 0x0d, green8: 0x11, blue8: 0x17), // black
        SwiftTerm.Color(red8: 0xff, green8: 0x7b, blue8: 0x72), // red
        SwiftTerm.Color(red8: 0x3f, green8: 0xb9, blue8: 0x50), // green
        SwiftTerm.Color(red8: 0xd2, green8: 0x99, blue8: 0x22), // yellow
        SwiftTerm.Color(red8: 0x58, green8: 0xa6, blue8: 0xff), // blue
        SwiftTerm.Color(red8: 0xbc, green8: 0x8c, blue8: 0xff), // magenta
        SwiftTerm.Color(red8: 0x39, green8: 0xd3, blue8: 0x53), // cyan
        SwiftTerm.Color(red8: 0xc9, green8: 0xd1, blue8: 0xd9), // white
        SwiftTerm.Color(red8: 0x48, green8: 0x4f, blue8: 0x58), // bright black
        SwiftTerm.Color(red8: 0xff, green8: 0xa1, blue8: 0x98), // bright red
        SwiftTerm.Color(red8: 0x56, green8: 0xd3, blue8: 0x64), // bright green
        SwiftTerm.Color(red8: 0xe3, green8: 0xb3, blue8: 0x41), // bright yellow
        SwiftTerm.Color(red8: 0x79, green8: 0xc0, blue8: 0xff), // bright blue
        SwiftTerm.Color(red8: 0xd2, green8: 0xa8, blue8: 0xff), // bright magenta
        SwiftTerm.Color(red8: 0x56, green8: 0xd4, blue8: 0xdd), // bright cyan
        SwiftTerm.Color(red8: 0xf0, green8: 0xf6, blue8: 0xfc) // bright white
    ]
}

/// 十六进制颜色（0xRRGGBB）转 NSColor。
private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xff) / 255.0,
            green: CGFloat((hex >> 8) & 0xff) / 255.0,
            blue: CGFloat(hex & 0xff) / 255.0,
            alpha: 1.0
        )
    }
}
