import SwiftUI
import AppKit
import MuseLoopKit

/// 赛马 v4 的界面 token。
///
/// 取值只有一个来源：旧 MuseLoop 的主题系统
/// （`packages/shared/theme/palettes.ts` 的 `orchestrate` 深浅两套），
/// 派生规则照 `docs/DESIGN.md` 第 2 节：状态色从调色板色相派生，
/// 边框是文字色的 9%（暗）/ 11%（亮）alpha，间距与圆角走第 4 节的 token。
/// 不自造任何颜色。
struct RaceTheme {
    /// 明暗。
    enum Appearance: String {
        case dark
        case light
    }

    let appearance: Appearance
    /// 主题名（旧 MuseLoop 的主题 id）。
    let themeName: String

    // —— 调色板 14 个角色（orchestrate）——
    let bg: Color
    let sidebar: Color
    let panel: Color
    let element: Color
    let text: Color
    let muted: Color
    let accent: Color
    let primary: Color
    let red: Color
    let orange: Color
    let yellow: Color
    let green: Color
    let blue: Color
    let purple: Color
    let cyan: Color

    init(appearance: Appearance) {
        self.appearance = appearance
        self.themeName = "Orchestrate"
        switch appearance {
        case .dark:
            bg = Color(hex: "#1c1b1a")
            sidebar = Color(hex: "#151413")
            panel = Color(hex: "#252423")
            element = Color(hex: "#2f2e2d")
            text = Color(hex: "#f6f5f4")
            muted = Color(hex: "#a9a7a6")
            accent = Color(hex: "#338ad3")
            primary = Color(hex: "#e0dfde")
            red = Color(hex: "#ff6467")
            orange = Color(hex: "#f06445")
            yellow = Color(hex: "#facc15")
            green = Color(hex: "#4ade80")
            blue = Color(hex: "#60a5fa")
            purple = Color(hex: "#c084fc")
            cyan = Color(hex: "#56b6c2")
        case .light:
            bg = Color(hex: "#fbfaf9")
            sidebar = Color(hex: "#f5f4f3")
            panel = Color(hex: "#ffffff")
            element = Color(hex: "#f1f0ef")
            text = Color(hex: "#121111")
            muted = Color(hex: "#5f5d5c")
            accent = Color(hex: "#338ad3")
            primary = Color(hex: "#201f1e")
            red = Color(hex: "#e7000b")
            orange = Color(hex: "#c2412d")
            yellow = Color(hex: "#ca8a04")
            green = Color(hex: "#16a34a")
            blue = Color(hex: "#2563eb")
            purple = Color(hex: "#9333ea")
            cyan = Color(hex: "#3d7a7a")
        }
    }

    /// 1px 细线：暗色是文字色 9% alpha，亮色是 11%（DESIGN.md 第 5 节）。
    var border: Color {
        text.opacity(appearance == .dark ? 0.09 : 0.11)
    }

    /// 焦点环（2px 强调色）。
    var ring: Color { accent }

    /// L4 浮层表面：暗色 mix(panel, element, 0.6)，亮色 mix(panel, #ffffff, 0.6)。
    /// 层次靠表面亮度台阶 + 发丝线，浮层不用阴影。
    var popover: Color {
        appearance == .dark
            ? raceMix(panel, element, 0.6)
            : raceMix(panel, Color(hex: "#ffffff"), 0.6)
    }

    // —— 间距 token（4px 基数，DESIGN.md 4.1）——
    enum Space {
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 12
        static let s4: CGFloat = 16
        static let s5: CGFloat = 20
        static let s6: CGFloat = 24
        static let s8: CGFloat = 32
    }

    // —— 圆角 token（只有三档，lead-5：卡片 12 / 控件 6 / 胶囊 9999，徽章 4）——
    enum Radius {
        /// 卡片与大容器。
        static let card: CGFloat = 12
        /// 按钮、输入框、chip 等控件。
        static let control: CGFloat = 6
        /// 胶囊（状态点、圆角标签）。
        static let capsule: CGFloat = 9999
        /// 徽章。
        static let badge: CGFloat = 4
    }

    /// 控件高度 token（DESIGN.md 4.3）。
    enum Size {
        static let control: CGFloat = 28
        static let form: CGFloat = 32
    }
}

/// 界面上的六态（DIRECTIONS.md 的固定词表）：
/// 等你（蓝）、待你看（绿）、失败（红）、运行中（橙）、后台（紫）、空闲（灰）。
/// 颜色只用调色板里的色相，不自造。
enum RaceState: String, CaseIterable {
    case pinned = "置顶"
    case needsYou = "等你处理"
    case toReview = "待你看"
    case running = "运行中"
    case background = "后台"
    case idle = "空闲"

    /// 这个态在调色板里的颜色。
    func color(_ theme: RaceTheme) -> Color {
        switch self {
        case .needsYou: return theme.blue
        case .toReview: return theme.green
        case .running: return theme.orange
        case .background: return theme.purple
        case .pinned, .idle: return theme.muted
        }
    }

    /// 失败不是分组，是单独一种态（颜色红、文案「失败」）。
    static let failed = "失败"
}

/// 失败态的颜色（红），单独放一个函数避免枚举里混进「失败」这个非分组态。
extension RaceState {
    static func failedColor(_ theme: RaceTheme) -> Color { theme.red }
}

/// 状态色派生：DESIGN.md 2.4 说状态色从调色板色相派生。
/// `in-review` = mix(orange, yellow, 0.5)，这里按 OKLab 混色（与旧 MuseLoop 的 theme-color.ts 一致）。
func raceMix(_ a: Color, _ b: Color, _ amount: Double) -> Color {
    let (r1, g1, b1) = raceSRGB(a)
    let (r2, g2, b2) = raceSRGB(b)
    let l1 = raceToLab(r1, g1, b1)
    let l2 = raceToLab(r2, g2, b2)
    let t = max(0, min(1, amount))
    let mixed = (
        l1.0 + (l2.0 - l1.0) * t,
        l1.1 + (l2.1 - l1.1) * t,
        l1.2 + (l2.2 - l1.2) * t
    )
    let (r, g, b) = raceFromLab(mixed.0, mixed.1, mixed.2)
    return Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
}

/// 把 SwiftUI 颜色拆成 sRGB 分量。
private func raceSRGB(_ color: Color) -> (Double, Double, Double) {
    let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    return (Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent))
}

/// sRGB → OKLab。
private func raceToLab(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
    func linear(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    let lr = linear(r), lg = linear(g), lb = linear(b)
    let l = pow(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb, 1.0 / 3.0)
    let m = pow(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb, 1.0 / 3.0)
    let s = pow(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb, 1.0 / 3.0)
    return (
        0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    )
}

/// OKLab → sRGB。
private func raceFromLab(_ l: Double, _ a: Double, _ b: Double) -> (Double, Double, Double) {
    let l_ = l + 0.3963377774 * a + 0.2158037573 * b
    let m_ = l - 0.1055613458 * a - 0.0638541728 * b
    let s_ = l - 0.0894841775 * a - 1.2914855480 * b
    let l3 = l_ * l_ * l_, m3 = m_ * m_ * m_, s3 = s_ * s_ * s_
    let lr = 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
    let lg = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
    let lb = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
    func gamma(_ c: Double) -> Double {
        let v = max(0, min(1, c))
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055
    }
    return (gamma(lr), gamma(lg), gamma(lb))
}
