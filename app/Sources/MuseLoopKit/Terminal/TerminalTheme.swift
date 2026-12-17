import AppKit
import SwiftTerm

/// 终端画面的主题：字体、配色、背景色。
///
/// 取值照 CAO Web UI 2.5.5 的 xterm.js 主题（GitHub Dark）。
/// 单屏终端视图（票 #12）与分屏工作区的画面宿主都用这一份，
/// 保证两处看起来一样。
public enum TerminalTheme {
    /// 主字体：Menlo（xterm.js 也回退到 Menlo）。
    public static let font = NSFont(name: "Menlo", size: 13) ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    /// 中日韩字形兜底。
    public static let fallbackFont = NSFont(name: "PingFang SC", size: 13) ?? NSFont.systemFont(ofSize: 13)

    /// 把主题套到终端视图上。
    public static func apply(to view: TerminalView) {
        view.nativeBackgroundColor = NSColor(hex: 0x0d1117)
        view.nativeForegroundColor = NSColor(hex: 0xc9d1d9)
        view.caretColor = NSColor(hex: 0x58a6ff)
        view.selectedTextBackgroundColor = NSColor(hex: 0x264f78)
        // SwiftTerm 的 installColors 要正好 16 个颜色：前 8 个是基本色，后 8 个是亮色版本。
        view.installColors(palette)
    }

    /// 16 色调色板，顺序与 xterm.js 的 ANSI 顺序一致。
    public static let palette: [SwiftTerm.Color] = [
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
        SwiftTerm.Color(red8: 0xf0, green8: 0xf6, blue8: 0xfc), // bright white
    ]
}

/// 十六进制颜色（0xRRGGBB）转 NSColor。
public extension NSColor {
    /// 用 0xRRGGBB 建一个 sRGB 颜色。
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xff) / 255.0,
            green: CGFloat((hex >> 8) & 0xff) / 255.0,
            blue: CGFloat(hex & 0xff) / 255.0,
            alpha: 1.0
        )
    }
}
