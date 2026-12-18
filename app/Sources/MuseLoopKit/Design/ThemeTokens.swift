import Foundation

/// 从调色板派生出来的界面 token。
///
/// 派生规则照搬旧 MuseLoop `frontend/src/renderer/lib/theme-tokens.ts`：
/// shadcn 基座 + 侧栏 + 图表 + 品牌标 + 状态色 + 终端 ANSI 槽，
/// 混色一律在 OKLab 空间做（见 `ThemeColor`）。
public struct ThemeTokens: Equatable, Sendable {
    // shadcn 基座
    public let background: String
    public let foreground: String
    public let card: String
    public let cardForeground: String
    public let popover: String
    public let popoverForeground: String
    public let primary: String
    public let primaryForeground: String
    public let secondary: String
    public let secondaryForeground: String
    public let muted: String
    public let mutedForeground: String
    public let accent: String
    public let accentForeground: String
    public let destructive: String
    public let destructiveForeground: String
    public let border: String
    public let input: String
    public let ring: String
    // 图表
    public let chart1: String
    public let chart2: String
    public let chart3: String
    public let chart4: String
    public let chart5: String
    // 侧栏
    public let sidebar: String
    public let sidebarForeground: String
    public let sidebarPrimary: String
    public let sidebarPrimaryForeground: String
    public let sidebarAccent: String
    public let sidebarAccentForeground: String
    public let sidebarRing: String
    // 品牌与文字
    public let textPassive: String
    public let brandLogo: String
    public let brandLogoBright: String
    public let brandLogoForeground: String
    public let markdownLink: String
    public let markdownLinkHover: String
    // 状态色
    public let statusWorking: String
    public let statusNeedsYou: String
    public let statusValidating: String
    public let statusInReview: String
    public let statusReady: String
    public let statusMerged: String
    // 终端 ANSI
    public let termBlack: String
    public let termRed: String
    public let termGreen: String
    public let termYellow: String
    public let termBlue: String
    public let termMagenta: String
    public let termCyan: String
    public let termWhite: String
    public let termBrightBlack: String
    public let termBrightRed: String
    public let termBrightGreen: String
    public let termBrightYellow: String
    public let termBrightBlue: String
    public let termBrightMagenta: String
    public let termBrightCyan: String
    public let termBrightWhite: String
    public let termSelectionDark: String
    public let termSelectionLight: String
    public let termSelectionInactive: String
    public let termSelectionInactiveLight: String
    // 交互层与危险/警告弱底
    public let interactiveHover: String
    public let interactiveActive: String
    public let dangerSurface: String
    public let warningSurface: String

    /// 主题 id。
    public let themeID: String
    /// 解析后的明暗（只有 dark / light）。
    public let mode: AppearanceMode

    /// 全部 token 的原始字典，键名与旧版 CSS 变量同名（带两个连字符前缀）。
    public let all: [String: String]

    /// 从调色板派生 token。
    public static func derive(
        palette: ThemePalette,
        mode: AppearanceMode,
        themeID: String = ThemeCatalog.defaultThemeID
    ) -> ThemeTokens {
        let dark = mode != .light
        let primary = palette.primary ?? palette.accent
        let onPrimary = textOn(primary)
        let onAccent = textOn(palette.accent)
        let popover = dark
            ? ThemeColor.mix(palette.panel, palette.element, 0.6)
            : ThemeColor.mix(palette.panel, "#ffffff", 0.6)
        let fade: (Double) -> String = { ThemeColor.mix(palette.bg, palette.text, $0) }
        let bright: (String) -> String = { color in
            dark
                ? ThemeColor.mix(color, "#ffffff", 0.22)
                : ThemeColor.mix(color, palette.text, 0.22)
        }
        let inReview = ThemeColor.mix(palette.orange, palette.yellow, 0.5)
        let validating = ThemeColor.mix(palette.red, palette.purple, 0.5)
        let destructive = "#fb4934"

        var all: [String: String] = [:]
        all["--background"] = palette.bg
        all["--foreground"] = palette.text
        all["--card"] = palette.panel
        all["--card-foreground"] = palette.text
        all["--popover"] = popover
        all["--popover-foreground"] = palette.text
        all["--primary"] = primary
        all["--primary-foreground"] = onPrimary
        all["--secondary"] = palette.element
        all["--secondary-foreground"] = palette.text
        all["--muted"] = palette.element
        all["--muted-foreground"] = palette.muted
        all["--accent"] = palette.element
        all["--accent-foreground"] = palette.text
        all["--destructive"] = destructive
        all["--destructive-foreground"] = "#ffffff"
        all["--border"] = ThemeColor.withAlpha(palette.text, dark ? 0.09 : 0.11)
        all["--input"] = ThemeColor.withAlpha(palette.text, dark ? 0.06 : 0.07)
        all["--ring"] = palette.accent
        all["--chart-1"] = fade(0.85)
        all["--chart-2"] = fade(0.65)
        all["--chart-3"] = fade(0.5)
        all["--chart-4"] = fade(0.38)
        all["--chart-5"] = fade(0.22)
        all["--sidebar"] = palette.sidebar
        all["--sidebar-foreground"] = palette.text
        all["--sidebar-primary"] = primary
        all["--sidebar-primary-foreground"] = onPrimary
        all["--sidebar-accent"] = palette.element
        all["--sidebar-accent-foreground"] = palette.text
        all["--sidebar-ring"] = palette.accent
        all["--color-text-passive"] = fade(0.62)
        all["--color-brand-logo"] = palette.accent
        all["--color-brand-logo-bright"] = bright(palette.accent)
        all["--color-brand-logo-foreground"] = onAccent
        all["--color-brand-logo-text"] = palette.accent
        all["--color-text-markdown-code"] = palette.accent
        all["--color-text-markdown-link"] = palette.accent
        all["--color-text-markdown-link-hover"] = bright(palette.accent)
        all["--color-status-working"] = palette.blue
        all["--color-status-needs-you"] = palette.orange
        all["--color-status-validating"] = validating
        all["--color-status-in-review"] = inReview
        all["--color-status-ready"] = palette.green
        all["--color-status-merged"] = palette.purple
        all["--color-project-accent-violet"] = palette.purple
        all["--color-term-black"] = palette.bg
        all["--color-term-red"] = palette.red
        all["--color-term-green"] = palette.green
        all["--color-term-yellow"] = palette.yellow
        all["--color-term-blue"] = palette.blue
        all["--color-term-magenta"] = palette.purple
        all["--color-term-cyan"] = palette.cyan
        all["--color-term-white"] = palette.muted
        all["--color-term-bright-black"] = ThemeColor.mix(palette.muted, palette.bg, 0.25)
        all["--color-term-bright-red"] = bright(palette.red)
        all["--color-term-bright-green"] = bright(palette.green)
        all["--color-term-bright-yellow"] = bright(palette.yellow)
        all["--color-term-bright-blue"] = bright(palette.blue)
        all["--color-term-bright-magenta"] = bright(palette.purple)
        all["--color-term-bright-cyan"] = bright(palette.cyan)
        all["--color-term-bright-white"] = palette.text
        all["--color-term-selection-dark"] = ThemeColor.withAlpha(palette.accent, 0.30)
        all["--color-term-selection-light"] = ThemeColor.withAlpha(palette.accent, 0.25)
        all["--color-term-selection-inactive"] = ThemeColor.withAlpha(palette.muted, 0.20)
        all["--color-term-selection-inactive-light"] = ThemeColor.withAlpha(palette.muted, 0.15)
        all["--color-interactive-hover"] = ThemeColor.withAlpha(palette.text, 0.04)
        all["--color-interactive-active"] = ThemeColor.withAlpha(palette.text, 0.07)

        return ThemeTokens(
            background: palette.bg,
            foreground: palette.text,
            card: palette.panel,
            cardForeground: palette.text,
            popover: popover,
            popoverForeground: palette.text,
            primary: primary,
            primaryForeground: onPrimary,
            secondary: palette.element,
            secondaryForeground: palette.text,
            muted: palette.element,
            mutedForeground: palette.muted,
            accent: palette.element,
            accentForeground: palette.text,
            destructive: destructive,
            destructiveForeground: "#ffffff",
            border: all["--border"]!,
            input: all["--input"]!,
            ring: palette.accent,
            chart1: all["--chart-1"]!,
            chart2: all["--chart-2"]!,
            chart3: all["--chart-3"]!,
            chart4: all["--chart-4"]!,
            chart5: all["--chart-5"]!,
            sidebar: palette.sidebar,
            sidebarForeground: palette.text,
            sidebarPrimary: primary,
            sidebarPrimaryForeground: onPrimary,
            sidebarAccent: palette.element,
            sidebarAccentForeground: palette.text,
            sidebarRing: palette.accent,
            textPassive: all["--color-text-passive"]!,
            brandLogo: palette.accent,
            brandLogoBright: all["--color-brand-logo-bright"]!,
            brandLogoForeground: onAccent,
            markdownLink: palette.accent,
            markdownLinkHover: all["--color-text-markdown-link-hover"]!,
            statusWorking: palette.blue,
            statusNeedsYou: palette.orange,
            statusValidating: validating,
            statusInReview: inReview,
            statusReady: palette.green,
            statusMerged: palette.purple,
            termBlack: palette.bg,
            termRed: palette.red,
            termGreen: palette.green,
            termYellow: palette.yellow,
            termBlue: palette.blue,
            termMagenta: palette.purple,
            termCyan: palette.cyan,
            termWhite: palette.muted,
            termBrightBlack: all["--color-term-bright-black"]!,
            termBrightRed: all["--color-term-bright-red"]!,
            termBrightGreen: all["--color-term-bright-green"]!,
            termBrightYellow: all["--color-term-bright-yellow"]!,
            termBrightBlue: all["--color-term-bright-blue"]!,
            termBrightMagenta: all["--color-term-bright-magenta"]!,
            termBrightCyan: all["--color-term-bright-cyan"]!,
            termBrightWhite: palette.text,
            termSelectionDark: all["--color-term-selection-dark"]!,
            termSelectionLight: all["--color-term-selection-light"]!,
            termSelectionInactive: all["--color-term-selection-inactive"]!,
            termSelectionInactiveLight: all["--color-term-selection-inactive-light"]!,
            interactiveHover: all["--color-interactive-hover"]!,
            interactiveActive: all["--color-interactive-active"]!,
            dangerSurface: ThemeColor.mix(palette.bg, destructive, 0.18),
            warningSurface: ThemeColor.mix(palette.bg, inReview, 0.18),
            themeID: themeID,
            mode: mode,
            all: all
        )
    }

    /// 按填充色的 WCAG 相对亮度选黑白文字（旧版 `textOn`）。
    private static func textOn(_ fill: String) -> String {
        let automatic = sqrt(0.05 * 1.05) - 0.05
        let cutoff = automatic + (1 - automatic) * 0.22
        return ThemeColor.relativeLuminance(fill) < cutoff ? "#ffffff" : "#000000"
    }
}
