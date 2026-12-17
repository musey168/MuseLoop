import Foundation
import SwiftTerm

/// 终端画面上一个格子的前景色。
public enum TerminalScreenColor: Equatable, Sendable {
    /// 256 色调色板里的一个颜色（ANSI 基本色与 256 色都在这一支里）。
    case ansi(UInt8)
    /// 24 位真彩色。
    case rgb(UInt8, UInt8, UInt8)
    /// 终端默认色。
    case defaultColor
}

/// 无界面的终端画面：把服务端推来的 PTY 字节渲染成「屏幕上现在是什么」。
///
/// 渲染用的是 SwiftTerm 的终端模拟器本体（SwiftTerm 1.99.6，票 #7 实测选定的版本）。
/// App 界面上显示的那块画面用的是同一套模拟器（AppKit 的 TerminalView），
/// 所以这里量到的文本、颜色、宽字符宽度，跟界面上画出来的是同一份逻辑。
///
/// 用途：
/// - 检查里对「渲染对不对」做断言（文本、颜色、宽字符、滚动回滚）；
/// - 无界面自检时，把真实终端流渲染成可打印的画面。
public final class TerminalScreen {
    /// 模拟器本体。
    private let terminal: Terminal
    /// 屏幕的列数与行数。
    public private(set) var columns: Int
    public private(set) var rows: Int

    /// 喂进来的字节总数（自检时用来证明「真的收到了流」）。
    public private(set) var byteCount: Int = 0

    public init(cols: Int = 80, rows: Int = 24, scrollback: Int = 10000) {
        self.columns = max(1, cols)
        self.rows = max(1, rows)
        var options = TerminalOptions.default
        // CAO Web UI 的 xterm.js 用 scrollback: 10000，这里对齐。
        options.scrollback = scrollback
        self.terminal = Terminal(delegate: TerminalScreenDelegate(), options: options)
        self.terminal.resize(cols: self.columns, rows: self.rows)
    }

    /// 把服务端推来的一帧字节喂进终端。
    ///
    /// 服务端推的是 PTY 原始字节，必须整段喂：按行拆会破坏光标定位与颜色转义。
    public func feed(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        byteCount += bytes.count
        terminal.feed(buffer: bytes[...])
    }

    /// 改屏幕尺寸（票 #13 会把它发给服务端）。
    public func resize(cols: Int, rows: Int) {
        let newCols = max(1, cols)
        let newRows = max(1, rows)
        guard newCols != columns || newRows != rows else { return }
        self.columns = newCols
        self.rows = newRows
        terminal.resize(cols: newCols, rows: newRows)
    }

    /// 可见区域的第 `row` 行文本（去掉行尾空白）。
    public func text(row: Int) -> String {
        guard row >= 0, row < rows else { return "" }
        guard let line = terminal.getLine(row: row) else { return "" }
        return trimTrailingSpaces(text(of: line))
    }

    /// 一行 BufferLine 的文本。
    ///
    /// 宽字符（汉字、全角符号）占两列：前导格带字符，续格宽度是 0。
    /// 续格必须跳过，否则宽字符会被撑成两倍宽。
    private func text(of line: BufferLine) -> String {
        var text = ""
        for column in 0..<columns {
            let cell = line[column]
            if cell.width == 0 { continue }
            // 空格子在 SwiftTerm 里是 NUL，按空白处理。
            let raw = cell.getText().replacingOccurrences(of: String(UnicodeScalar(0)), with: "")
            text += raw.isEmpty ? " " : raw
        }
        return text
    }

    /// 可见区域的所有行。
    public var visibleRows: [String] {
        (0..<rows).map { text(row: $0) }
    }

    /// 可见区域拼起来的一整块文本（行之间用换行）。
    public var visibleText: String {
        visibleRows.joined(separator: "\n")
    }

    /// 滚动回滚里的第 `row` 行文本（从回滚缓冲开头数）。
    ///
    /// 用来验证「往上滚还能看到之前的内容」——这是滚动回滚的验收点。
    public func scrollbackText(row: Int) -> String {
        guard let line = terminal.getScrollInvariantLine(row: row) else { return "" }
        return trimTrailingSpaces(text(of: line))
    }

    /// 某个格子的前景色。用来验证 ANSI 颜色转义确实被渲染器认了。
    public func foreground(row: Int, column: Int) -> TerminalScreenColor? {
        guard row >= 0, row < rows, column >= 0, column < columns,
              let line = terminal.getLine(row: row) else { return nil }
        switch line[column].attribute.fg {
        case .ansi256(let code):
            return .ansi(code)
        case .trueColor(let red, let green, let blue):
            return .rgb(red, green, blue)
        case .defaultColor, .defaultInvertedColor:
            return .defaultColor
        }
    }

    /// 某个格子占了几列（宽字符是 2，续格是 0，普通是 1）。
    public func cellWidth(row: Int, column: Int) -> Int? {
        guard row >= 0, row < rows, column >= 0, column < columns,
              let line = terminal.getLine(row: row) else { return nil }
        return Int(line[column].width)
    }

    /// 去掉行尾空白。
    private func trimTrailingSpaces(_ text: String) -> String {
        var result = text
        while result.hasSuffix(" ") {
            result.removeLast()
        }
        return result
    }
}

/// 无界面终端用的空委托：模拟器要一个「界面」，检查里不需要界面。
private final class TerminalScreenDelegate: TerminalDelegate {
    func showCursor(source: Terminal) {}
    func hideCursor(source: Terminal) {}
    func send(source: Terminal, data: ArraySlice<UInt8>) {}
}
