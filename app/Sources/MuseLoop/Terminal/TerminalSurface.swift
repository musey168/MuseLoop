import SwiftUI
import AppKit
import SwiftTerm
import MuseLoopKit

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
        let view = TerminalView(frame: .zero, font: TerminalTheme.font)
        view.fallbackFonts = [TerminalTheme.fallbackFont]
        TerminalTheme.apply(to: view)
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
}
