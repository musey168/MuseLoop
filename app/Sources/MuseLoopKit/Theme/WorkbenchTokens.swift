
import Foundation
import SwiftUI
import AppKit

/// 界面用的 token：颜色、间距、圆角、字号。
///
/// 颜色全部由 WorkbenchPalette（旧 MuseLoop 调色板）派生，规则照
/// docs/DESIGN.md 第 2.3 节：
/// - 表面阶梯：bg（画布）→ sidebar（侧栏）→ panel（容器）→ element（内嵌）；
/// - 边框：文字色加 alpha（暗色 9%、亮色 11%）；
/// - 状态色：取调色板里的语义色相，不另造颜色。
///
/// 语义色相按赛马规则（DIRECTIONS.md 第二节）固定六态：
/// 等你=蓝、待你看=绿、失败=红、运行中=橙、后台=紫、空闲=灰。
public struct WorkbenchTokens: Equatable {
    public let canvas: Color
    public let sidebar: Color
    public let panel: Color
    public let element: Color
    public let text: Color
    public let muted: Color
    public let accent: Color
    public let primary: Color
    public let onPrimary: Color
    public let border: Color
    public let needsYou: Color
    public let toReview: Color
    public let failed: Color
    public let working: Color
    public let background: Color
    public let idle: Color
    public let isDark: Bool

    /// 由调色板 + 明暗模式派生出一套 token。
    public init(palette: WorkbenchPalette, isDark: Bool) {
        let text = Color(hex: palette.text)
        self.isDark = isDark
        self.canvas = Color(hex: palette.bg)
        self.sidebar = Color(hex: palette.sidebar)
        self.panel = Color(hex: palette.panel)
        self.element = Color(hex: palette.element)
        self.text = text
        self.muted = Color(hex: palette.muted)
        self.accent = Color(hex: palette.accent)
        let primaryColor = Color(hex: palette.primary)
        self.primary = primaryColor
        self.onPrimary = WorkbenchTokens.foregroundOn(primaryColor)
        self.border = text.opacity(isDark ? 0.09 : 0.11)
        self.needsYou = Color(hex: palette.blue)
        self.toReview = Color(hex: palette.green)
        self.failed = Color(hex: palette.red)
        self.working = Color(hex: palette.orange)
        self.background = Color(hex: palette.purple)
        self.idle = Color(hex: palette.muted)
    }

    /// 填充色上该用黑字还是白字：按 WCAG 相对亮度取阈值分界。
    private static func foregroundOn(_ color: Color) -> Color {
        let threshold = 0.179
        return relativeLuminance(color) > threshold ? .black : .white
    }

    /// sRGB 相对亮度（WCAG 定义）。
    private static func relativeLuminance(_ color: Color) -> Double {
        let comps = color.srgbComponents
        func lin(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(comps.r) + 0.7152 * lin(comps.g) + 0.0722 * lin(comps.b)
    }
}

public extension Color {
    /// sRGB 分量（0…1）。
    var srgbComponents: (r: Double, g: Double, b: Double) {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        return (Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent))
    }
}

/// 间距 token（docs/DESIGN.md 第 4.1 节，4px 基数）。
public enum WorkbenchSpace {
    public static let s1: CGFloat = 4
    public static let s2: CGFloat = 8
    public static let s3: CGFloat = 12
    public static let s4: CGFloat = 16
    public static let s5: CGFloat = 20
    public static let s6: CGFloat = 24
    public static let s8: CGFloat = 32
}

/// 圆角 token（docs/DESIGN.md 第 4.2 节）。
public enum WorkbenchRadius {
    public static let row: CGFloat = 8
    public static let control: CGFloat = 10
    public static let card: CGFloat = 10
    public static let dialog: CGFloat = 14
}

/// 字阶 token（docs/DESIGN.md 第 3.2 节）。
public enum WorkbenchFont {
    public static let display = Font.system(size: 28, weight: .semibold)
    public static let titleLg = Font.system(size: 20, weight: .semibold)
    public static let title = Font.system(size: 16, weight: .semibold)
    public static let body = Font.system(size: 14)
    public static let bodySm = Font.system(size: 13)
    public static let caption = Font.system(size: 12)
    public static let micro = Font.system(size: 11, weight: .medium)
    public static let button = Font.system(size: 13, weight: .medium)
    public static let mono = Font.system(size: 13, design: .monospaced)
    public static let monoSm = Font.system(size: 12, design: .monospaced)
}
