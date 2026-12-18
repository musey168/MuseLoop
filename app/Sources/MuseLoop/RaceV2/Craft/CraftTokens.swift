import SwiftUI
import AppKit

/// 组件工艺的 token：动效时长与曲线、控件度量、命中区。
///
/// 依据（调研 R3 / R4，2026-12-18）：
/// - 动效：按下 120ms、hover/焦点 150ms、popover/下拉 200ms、面板 250ms，全部 ≤300ms；
///   曲线统一 ease-out = cubic-bezier(0.23, 1, 0.32, 1)；位置/尺寸类过渡用弹簧（bounce 0）。
///   高频操作（⌘K、页签切换、列表选择）不做动画。
/// - 按钮三档 + 紧凑档（Notion 规格）：主按钮 radius 8 / padding 6×15 / 14px·500 / 强调色实心；
///   ghost 同尺寸淡底；text 透明底；compact radius 4 / padding 5×10。高度 28 / 32 / 36。
/// - 四态用语义色：hover 提亮 4%、active 压暗 4%、disabled 用禁用色，不用 opacity。
/// - 列表行：12px 内距 + 14–15px 文字（行高 36–40）；元数据等宽 12px 降一档灰；
///   分隔用行间 1px 发丝线；选中态 = 更亮一档表面 + 左侧 2px 强调条。
/// - 输入框：radius 6–8、padding 12×14、1px 边、聚焦提亮边框。
/// - 命中区：小图标按钮热区 ≥44×44（用 hit slop 扩）。
enum Craft {
    // MARK: - 动效

    /// 按下反馈。
    static let press = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
    /// hover / 焦点。
    static let hover = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.15)
    /// popover / 下拉。
    static let popover = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.20)
    /// 面板展开 / 收起（弹簧，临界阻尼）。
    static let panel = Animation.spring(duration: 0.25, bounce: 0)
    /// 位置 / 尺寸类过渡（可中断，保留速度）。
    static let spring = Animation.spring(duration: 0.35, bounce: 0)

    // MARK: - 度量

    enum Metric {
        /// 控件高度三档（人手的尺度，不是程序员的尺度）。
        static let controlSmall: CGFloat = 32
        static let controlMedium: CGFloat = 36
        static let controlLarge: CGFloat = 40
        /// 按钮圆角。
        static let buttonRadius: CGFloat = 9
        static let compactRadius: CGFloat = 5
        /// 列表行：48 高的行，人能一眼扫过去。
        static let rowHeight: CGFloat = 48
        static let rowPadding: CGFloat = 14
        /// 输入框。
        static let inputRadius: CGFloat = 8
        static let inputPaddingX: CGFloat = 14
        static let inputPaddingY: CGFloat = 9
        /// 最小命中区（点）。
        static let hitTarget: CGFloat = 44
        /// 图标尺寸。
        static let icon: CGFloat = 15
    }

    // MARK: - 字阶（组件内统一）

    enum Font {
        /// 页标题：一眼知道自己在哪。
        static let pageTitle = SwiftUI.Font.system(size: 24, weight: .semibold)
        /// 区块标题。
        static let sectionTitle = SwiftUI.Font.system(size: 17, weight: .semibold)
        /// 侧栏条目。
        static let sidebar = SwiftUI.Font.system(size: 15, weight: .medium)
        static let button = SwiftUI.Font.system(size: 15, weight: .medium)
        /// 行标题与正文：15pt 起步，之前 14pt 被判定「字太小」。
        static let rowTitle = SwiftUI.Font.system(size: 15, weight: .medium)
        static let rowBody = SwiftUI.Font.system(size: 15)
        /// 元数据（ID、时间、计数）：13pt 等宽。
        static let meta = SwiftUI.Font.system(size: 13, design: .monospaced)
        static let pill = SwiftUI.Font.system(size: 13, weight: .medium)
        /// 次要说明。
        static let caption = SwiftUI.Font.system(size: 13)
    }
}

/// 主题上的语义派生色：四态用语义 token，不用 opacity。
extension RaceTheme {
    /// hover：比基色提亮一档。
    func hover(_ color: Color) -> Color { lighten(color, by: 0.04) }
    /// active：比基色压暗一档。
    func active(_ color: Color) -> Color { darken(color, by: 0.04) }

    private func lighten(_ color: Color, by amount: CGFloat) -> Color {
        adjust(color, toward: .white, by: amount)
    }

    private func darken(_ color: Color, by amount: CGFloat) -> Color {
        adjust(color, toward: .black, by: amount)
    }

    private func adjust(_ color: Color, toward target: Color, by amount: CGFloat) -> Color {
        let base = NSColor(color).usingColorSpace(.sRGB) ?? .clear
        let goal = NSColor(target).usingColorSpace(.sRGB) ?? .clear
        let r = base.redComponent + (goal.redComponent - base.redComponent) * amount
        let g = base.greenComponent + (goal.greenComponent - base.greenComponent) * amount
        let b = base.blueComponent + (goal.blueComponent - base.blueComponent) * amount
        return Color(nsColor: NSColor(srgbRed: r, green: g, blue: b, alpha: base.alphaComponent))
    }
}
