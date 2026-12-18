import SwiftUI

/// v5 三栏 SOLO 用的主题 token。
///
/// 值全部来自旧 MuseLoop 主题系统（`docs/DESIGN.md` 第 2 节的 Orchestrate 调色板，
/// 暗色与亮色各一套），界面里不写第二个颜色来源。
/// 派生 token（border / primary / muted 等）按 DESIGN.md 第 2.3 节的规则算：
/// border = 文字色加 alpha（暗 0.09 / 亮 0.11），primary 没有单独角色时取 accent。
struct RaceV5Theme {
    /// 是不是暗色那套。
    let isDark: Bool
    /// 主题名（界面右上角显示，便于验收时看清渲染的是哪一套）。
    let name: String

    // 14 个角色里界面用到的部分。
    let bg: Color
    let sidebar: Color
    let panel: Color
    let element: Color
    let text: Color
    let muted: Color
    let accent: Color
    let red: Color
    let orange: Color
    let yellow: Color
    let green: Color
    let blue: Color
    let purple: Color
    let cyan: Color

    /// 1px 发丝线（暗色是文字色 9% alpha，亮色 11%）。
    var border: Color { text.opacity(isDark ? 0.09 : 0.11) }
    /// 占位符文字（`--color-text-passive`）。
    var passive: Color { text.opacity(0.62) }
    /// 主按钮底（调色板没有 primary 角色时取 accent）。
    var primary: Color { accent }
    /// 主按钮上的文字（`on(primary)`：底色够亮就用黑，否则用白）。
    var primaryForeground: Color { isDark ? Color.black : Color.white }
    /// 危险色（固定值，不随主题变）。
    var destructive: Color { Color(hex: "#fb4934") }

    /// 暗色那套（Orchestrate 暗色）。
    static let dark = RaceV5Theme(
        isDark: true,
        name: "Orchestrate · 暗色",
        bg: Color(hex: "#1c1b1a"),
        sidebar: Color(hex: "#151413"),
        panel: Color(hex: "#252423"),
        element: Color(hex: "#2f2e2d"),
        text: Color(hex: "#f6f5f4"),
        muted: Color(hex: "#a9a7a6"),
        accent: Color(hex: "#338ad3"),
        red: Color(hex: "#ff6467"),
        orange: Color(hex: "#f06445"),
        yellow: Color(hex: "#facc15"),
        green: Color(hex: "#4ade80"),
        blue: Color(hex: "#60a5fa"),
        purple: Color(hex: "#c084fc"),
        cyan: Color(hex: "#56b6c2")
    )

    /// 亮色那套（Orchestrate 亮色）。
    static let light = RaceV5Theme(
        isDark: false,
        name: "Orchestrate · 浅色",
        bg: Color(hex: "#fbfaf9"),
        sidebar: Color(hex: "#f5f4f3"),
        panel: Color(hex: "#ffffff"),
        element: Color(hex: "#f1f0ef"),
        text: Color(hex: "#121111"),
        muted: Color(hex: "#5f5d5c"),
        accent: Color(hex: "#338ad3"),
        red: Color(hex: "#e7000b"),
        orange: Color(hex: "#c2412d"),
        yellow: Color(hex: "#ca8a04"),
        green: Color(hex: "#16a34a"),
        blue: Color(hex: "#2563eb"),
        purple: Color(hex: "#9333ea"),
        cyan: Color(hex: "#3d7a7a")
    )
}

/// 六态词表（赛马规则固定版）：颜色只在状态点上，文字必须带。
enum RaceV5Status: String, CaseIterable, Identifiable {
    case needsYou = "等你"
    case toReview = "待你看"
    case running = "运行中"
    case background = "后台"
    case failed = "失败"
    case idle = "空闲"

    var id: String { rawValue }

    /// 状态点的颜色（赛马规则：等你蓝 / 待你看绿 / 运行中橙 / 后台紫 / 失败红 / 空闲灰）。
    func color(_ theme: RaceV5Theme) -> Color {
        switch self {
        case .needsYou: return theme.blue
        case .toReview: return theme.green
        case .running: return theme.orange
        case .background: return theme.purple
        case .failed: return theme.red
        case .idle: return theme.muted
        }
    }

    /// 分组顺序：置顶 → 等你处理 → 待你看 → 运行中 → 已完成/空闲。
    var groupIndex: Int {
        switch self {
        case .needsYou: return 1
        case .toReview: return 2
        case .running: return 3
        case .background: return 3
        case .failed: return 4
        case .idle: return 4
        }
    }
}

extension Color {
    /// `#RRGGBB` 构造颜色。
    init(hex: String) {
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}
