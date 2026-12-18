import AppKit
import SwiftUI

/// 形状与排版的 token。值照旧 MuseLoop `frontend/src/styles/tokens.css`
/// 与 `docs/DESIGN.md` 第 3、4 节，不自造。
public enum DesignTokens {
    /// 圆角。旧版只有这六档。
    public enum Radius {
        /// 基础圆角 10px（容器与卡片）。
        public static let radius: CGFloat = 10
        /// 紧凑元素 8px。
        public static let radiusMd: CGFloat = 8
        /// 控件 10px。
        public static let radiusControl: CGFloat = 10
        /// 浮层行 8px。
        public static let radiusOverlayRow: CGFloat = 8
        /// 浮层容器 13px。
        public static let radiusOverlay: CGFloat = 13
        /// 对话框 14px。
        public static let radiusDialog: CGFloat = 14
        /// 全部圆角档（用于检查「圆角种类」不超过六档）。
        public static let all: [CGFloat] = [radius, radiusMd, radiusControl, radiusOverlayRow, radiusOverlay, radiusDialog]
    }

    /// 控件高度。
    public enum ControlSize {
        /// 行内控件 28px。
        public static let md: CGFloat = 28
        /// 表单控件 32px。
        public static let form: CGFloat = 32
    }

    /// 间距（4px 基数）。
    public enum Spacing {
        public static let s1: CGFloat = 4
        public static let s2: CGFloat = 8
        public static let s3: CGFloat = 12
        public static let s4: CGFloat = 16
        public static let s5: CGFloat = 20
        public static let s6: CGFloat = 24
        public static let s8: CGFloat = 32
        public static let s10: CGFloat = 40
        public static let s12: CGFloat = 48
    }

    /// 行高。
    public enum LineHeight {
        /// 列表行 40px。
        public static let listRow: CGFloat = 40
        /// 双行列表行 52px。
        public static let listRowDouble: CGFloat = 52
        /// 设置项 44px。
        public static let settingRow: CGFloat = 44
        /// 终端头 40px。
        public static let terminalHeader: CGFloat = 40
    }

    /// 字体与字距。
    public enum Typography {
        /// Geist Sans 缺失时回退系统 sans（旧版 tokens.css 的字体栈）。
        public static let sansStack = "Geist Sans"
        /// 等宽字体栈（旧版：`ui-monospace, monospace`）。
        public static let monoStack = "ui-monospace"
        /// 正文字距（旧版 body 的 -0.5px）。
        public static let bodyTracking: CGFloat = -0.5
        /// 大写分区标签的字距。
        public static let microTracking: CGFloat = 0.2

        /// 字阶。旧版一共十档，不许更多。
        public enum Style: String, CaseIterable {
            case display
            case titleLarge
            case title
            case body
            case bodySmall
            case caption
            case micro
            case button
            case mono
            case monoSmall

            /// 字号。
            public var size: CGFloat {
                switch self {
                case .display: return 28
                case .titleLarge: return 20
                case .title: return 16
                case .body: return 14
                case .bodySmall: return 13
                case .caption: return 12
                case .micro: return 11
                case .button: return 13
                case .mono: return 13
                case .monoSmall: return 12
                }
            }

            /// 字重。
            public var weight: Font.Weight {
                switch self {
                case .display, .titleLarge, .title: return .semibold
                case .button: return .medium
                case .micro: return .medium
                default: return .regular
                }
            }

            /// 是否等宽（旧版：代码、路径、命令、ID 才用等宽）。
            public var isMonospaced: Bool {
                self == .mono || self == .monoSmall
            }
        }

        /// 全部字号（用于检查「字号种类不超过十种」）。
        public static var allFontSizes: [CGFloat] {
            Style.allCases.map { $0.size }.sorted()
        }

        /// 正文（界面与界面文字）用的字体。Geist Sans 不可用时回退系统 sans。
        public static func font(_ style: Style) -> Font {
            if style.isMonospaced {
                return Font.system(size: style.size, weight: style.weight, design: .monospaced)
            }
            if GeistSansAvailable {
                return Font.custom(GeistSansPostScriptName, size: style.size).weight(style.weight)
            }
            return Font.system(size: style.size, weight: style.weight)
        }

        /// 字距：等宽与衬线回到 normal，正文 -0.5px，大写标签 +0.2px。
        public static func tracking(_ style: Style) -> CGFloat {
            if style.isMonospaced { return 0 }
            switch style {
            case .display: return -0.2
            case .titleLarge: return -0.1
            case .micro: return microTracking
            default: return bodyTracking
            }
        }
    }

    /// 阴影。只有浮层这一档。
    public enum Shadow {
        /// 浮层投影（等价 rgba(0,0,0,0.14)）。
        public static let popover = Color.black.opacity(0.14)
    }

    /// 焦点环：2px 强调色，偏移 2px。
    public enum FocusRing {
        public static let width: CGFloat = 2
        public static let offset: CGFloat = 2
    }

    /// Geist Sans 是否可用（不可用就回退系统 sans）。
    public static let GeistSansAvailable: Bool = {
        NSFont(name: "GeistSans-Regular", size: 12) != nil
            || NSFont(name: "Geist Sans", size: 12) != nil
    }()

    /// 字体族名（有 Geist 时用家族名，否则用系统 sans）。
    public static var sansFamilyName: String {
        GeistSansAvailable ? "Geist Sans" : ".AppleSystemUIFont"
    }

    /// Geist Sans 的 PostScript 名。
    public static let GeistSansPostScriptName = "GeistSans-Regular"
}
