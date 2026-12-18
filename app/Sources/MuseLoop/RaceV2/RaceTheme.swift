import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// 主题模式：暗色或亮色。
public enum RaceThemeMode: String, Equatable, Sendable {
    case dark
    case light
}

/// 由旧 MuseLoop 调色板派生的界面 token。
///
/// 派生规则照 `docs/DESIGN.md` 第 2.3 节：混色在 OKLab 空间做线性插值，
/// 边框用文字色的 alpha，状态色用调色板的语义色相。界面里不出现调色板之外的颜色。
public struct RaceTheme: Equatable, Sendable {
    /// 命名主题 id（例如 `orchestrate`）。
    public let themeID: String
    /// 模式。
    public let mode: RaceThemeMode
    /// 调色板原始值。
    public let palette: RacePaletteMode

    // —— 表面阶梯（第 5 节 L0–L4）——
    /// L0 画布。
    public let background: Color
    /// L1 侧栏。
    public let sidebar: Color
    /// L2 容器。
    public let card: Color
    /// L3 内嵌（行 hover、输入框底）。
    public let element: Color
    /// L4 浮层底。
    public let popover: Color
    /// 主文字。
    public let foreground: Color
    /// 次要文字。
    public let mutedForeground: Color
    /// 更弱的文字（`--color-text-passive`）。
    public let passive: Color
    /// 强调色 / 焦点环。
    public let accent: Color
    /// 主按钮底（调色板没给 `primary` 时等于 `accent`）。
    public let primary: Color
    /// 主按钮上的文字色。
    public let primaryForeground: Color
    /// 1px 细线边框。
    public let border: Color
    /// 浮层压暗（命令面板背后的遮罩）。
    public let scrim: Color

    // —— 状态色（第 2.4 节 + 赛马状态词表）——
    /// 等你处理（蓝）。
    public let needsYou: Color
    /// 待你看（绿）。
    public let review: Color
    /// 失败（红）。
    /// 运行中（橙）。
    public let running: Color
    /// 后台（紫）。
    public let backgrounded: Color
    /// 空闲（灰）。
    public let idle: Color
    /// 失败（红）。
    public let failure: Color

    // —— 尺寸 token（第 4 节）——
    /// 4px 基数间距，界面里不写散数。
    public enum Space {
        public static let s1: CGFloat = 4
        public static let s2: CGFloat = 8
        public static let s3: CGFloat = 12
        public static let s4: CGFloat = 16
        public static let s5: CGFloat = 20
        public static let s6: CGFloat = 24
        public static let s8: CGFloat = 32
    }

    /// 圆角 token（第 4.2 节）。
    /// 圆角只有三档（补充规则 5.5.3）：卡片 12 / 控件 6 / 胶囊 9999，徽章 4。
    public enum Radius {
        public static let card: CGFloat = 12
        public static let control: CGFloat = 6
        public static let badge: CGFloat = 4
        public static let pill: CGFloat = 9999
    }

    /// 字号 token（第 3.2 节）。
    public enum TypeScale {
        public static let display = SwiftUI.Font.system(size: 28, weight: .semibold)
        public static let titleLg = SwiftUI.Font.system(size: 20, weight: .semibold)
        public static let title = SwiftUI.Font.system(size: 16, weight: .semibold)
        public static let body = SwiftUI.Font.system(size: 14)
        public static let bodySm = SwiftUI.Font.system(size: 13)
        public static let caption = SwiftUI.Font.system(size: 12)
        public static let micro = SwiftUI.Font.system(size: 11, weight: .medium)
        public static let button = SwiftUI.Font.system(size: 13, weight: .medium)
        public static let mono = SwiftUI.Font.system(size: 13, design: .monospaced)
        public static let monoSm = SwiftUI.Font.system(size: 12, design: .monospaced)
    }

    /// 造一个主题：给定命名主题 id 与模式，派生全部 token。
    public init(themeID: String = "orchestrate", mode: RaceThemeMode = .dark) {
        let palette = RacePaletteCatalog.palette(id: themeID)
        self.themeID = palette.id
        self.mode = mode
        let source = mode == .dark ? palette.dark : palette.light
        self.palette = source

        // 表面阶梯：直接取角色值，浮层按第 2.3 节的混色式派生。
        background = Color(hex: source.bg)
        sidebar = Color(hex: source.sidebar)
        card = Color(hex: source.panel)
        element = Color(hex: source.element)
        popover = mode == .dark
            ? Color(hex: RaceColorMath.mix(source.panel, source.element, 0.6))
            : Color(hex: RaceColorMath.mix(source.panel, "#ffffff", 0.6))
        foreground = Color(hex: source.text)
        mutedForeground = Color(hex: source.muted)
        passive = Color(hex: RaceColorMath.mix(source.bg, source.text, 0.62))
        accent = Color(hex: source.accent)
        primary = accent
        primaryForeground = Color(hex: RaceColorMath.onFill(source.accent))
        border = Color(hex: source.text).opacity(mode == .dark ? 0.09 : 0.11)
        // 遮罩：暗色模式压得更黑一点才看得出浮层，亮色模式压浅一点不刺眼。
        scrim = Color.black.opacity(mode == .dark ? 0.55 : 0.25)

        // 状态色：取调色板的语义色相（语义色只用于状态点与状态文案）。
        needsYou = Color(hex: source.blue)
        // 「待你看」这类状态文案是正文级文字：亮色下原绿只有 3.30:1，达不到 4.5:1。
        // 按调色板规则把绿色朝黑压 18%（#0E7C37）：卡片上 5.31:1、画布上 5.09:1、
        // 徽章所在的 element 面上 4.66:1 —— 三个面都过 4.5:1（压 15% 时 element 面只有 4.32:1）。
        review = Color(hex: mode == .dark
                       ? source.green
                       : RaceColorMath.mix(source.green, "#000000", 0.18))
        failure = Color(hex: source.red)
        running = Color(hex: source.orange)
        backgrounded = Color(hex: source.purple)
        idle = Color(hex: source.muted)
    }

    /// 某个状态色在背景上的 18% 弱底（第 6.3 节状态胶囊的底色）。
    public func weakBackground(for color: Color) -> Color {
        Color(hex: RaceColorMath.mix(palette.bg, RaceColorMath.hexOf(color), 0.18))
    }

    /// 颜色的十六进制字面量（弱底混色要用）。
    public func hex(of color: Color) -> String { RaceColorMath.hexOf(color) }
}

/// 颜色计算：OKLab 混色、alpha 追加、前景色选取。
///
/// 规则照 `docs/DESIGN.md` 第 2.3 节；这里只做颜色空间的搬运，不引入任何新色值。
public enum RaceColorMath {
    /// 在 OKLab 空间从 `a` 往 `b` 走 `t`（`t` 是 `b` 的占比，0–1）。
    public static func mix(_ a: String, _ b: String, _ t: CGFloat) -> String {
        let labA = oklab(a)
        let labB = oklab(b)
        let l = labA.l + (labB.l - labA.l) * t
        let g = labA.g + (labB.g - labA.g) * t
        let bb = labA.b + (labB.b - labA.b) * t
        return fromOklab(l, g, bb)
    }

    /// 追加 alpha：`#rrggbb` + 两位十六进制 alpha。
    public static func alpha(_ hex: String, _ a: CGFloat) -> String {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")).uppercased()
        let value = max(0, min(255, Int((a * 255).rounded())))
        let hexValue = String(value, radix: 16)
        return "#" + clean + hexValue
    }

    /// 填充色上的文字色：按相对亮度选黑或白（第 2.3 节 `on(fill)`）。
    public static func onFill(_ hex: String) -> String {
        luminance(hex) > 0.179 ? "#000000" : "#ffffff"
    }

    /// 颜色的十六进制字面量（弱底混色要用）。
    public static func hexOf(_ color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.white
        let r = Int((ns.redComponent * 255).rounded())
        let g = Int((ns.greenComponent * 255).rounded())
        let b = Int((ns.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }

    // MARK: - 颜色空间

    private struct Lab { let l: CGFloat; let g: CGFloat; let b: CGFloat }

    private static func oklab(_ hex: String) -> Lab {
        let (r, g, b) = rgb(hex)
        let lr = linearize(r), lg = linearize(g), lb = linearize(b)
        let l = 0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb
        let m = 0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb
        let s = 0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb
        let l_ = cbrt(l), m_ = cbrt(m), s_ = cbrt(s)
        return Lab(
            l: 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
            g: 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
            b: 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
        )
    }

    private static func fromOklab(_ l: CGFloat, _ g: CGFloat, _ b: CGFloat) -> String {
        let l_ = l + 0.3963377774 * g + 0.2158037573 * b
        let m_ = l - 0.1055613458 * g - 0.0638541728 * b
        let s_ = l - 0.0894841775 * g - 1.2914855480 * b
        let lr = l_ * l_ * l_, mg = m_ * m_ * m_, sb = s_ * s_ * s_
        let r = 4.0767416621 * lr - 3.3077115913 * mg + 0.2309699292 * sb
        let gg = -1.2684380046 * lr + 2.6097574011 * mg - 0.3413193965 * sb
        let bb = -0.0041960863 * lr - 0.7034186147 * mg + 1.7076147010 * sb
        return hex(delinearize(r), delinearize(gg), delinearize(bb))
    }

    private static func rgb(_ hex: String) -> (CGFloat, CGFloat, CGFloat) {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt64(clean, radix: 16) ?? 0
        return (
            CGFloat((value >> 16) & 0xFF) / 255,
            CGFloat((value >> 8) & 0xFF) / 255,
            CGFloat(value & 0xFF) / 255
        )
    }

    private static func linearize(_ c: CGFloat) -> CGFloat {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func delinearize(_ c: CGFloat) -> CGFloat {
        let v = c <= 0.0031308 ? c * 12.92 : 1.055 * pow(max(c, 0), 1 / 2.4) - 0.055
        return max(0, min(1, v))
    }

    private static func hex(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> String {
        String(format: "#%02X%02X%02X", Int(r * 255 + 0.5), Int(g * 255 + 0.5), Int(b * 255 + 0.5))
    }

    /// WCAG 相对亮度。
    private static func luminance(_ hex: String) -> CGFloat {
        let (r, g, b) = rgb(hex)
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    private static func cbrt(_ x: CGFloat) -> CGFloat { pow(max(x, 0), 1.0 / 3.0) }
}
