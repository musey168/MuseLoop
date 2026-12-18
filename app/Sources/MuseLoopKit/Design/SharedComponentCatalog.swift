import SwiftUI

/// 15 个共享组件的清单。
///
/// 面板不得自己造同类组件：卡片、胶囊、按钮、列表行、空态、错误态、载入态、
/// 对话框、snackbar、徽章、tooltip、分区标题都只有这里这一处实现。
public enum SharedComponentCatalog {
    /// 组件名（对应类型名）。
    public static let components: [String] = [
        "Card",
        "StatusPill",
        "PrimaryButton",
        "SecondaryButton",
        "DangerButton",
        "GhostButton",
        "ListRow",
        "EmptyState",
        "ErrorState",
        "LoadingState",
        "Dialog",
        "Snackbar",
        "Badge",
        "Tooltip",
        "SectionHeader",
    ]

    /// 组件数量（检查用：恰好 15 个）。
    public static var count: Int { components.count }
}

/// 离屏渲染用的一张图。
public struct DesignShot {
    /// 文件名（不含扩展名）。
    public let fileName: String
    /// 这是什么（人话）。
    public let title: String
    /// 是哪个共享组件。
    public let componentName: String
    /// 深色还是浅色。
    public let mode: AppearanceMode
    /// 关键元素应该出现的颜色（检查用；nil 表示不校验颜色）。
    public let keyColorHex: String?
    /// 要渲染的界面本体。
    public let view: AnyView

    public init(
        fileName: String,
        title: String,
        componentName: String,
        mode: AppearanceMode,
        keyColorHex: String? = nil,
        view: AnyView
    ) {
        self.fileName = fileName
        self.title = title
        self.componentName = componentName
        self.mode = mode
        self.keyColorHex = keyColorHex
        self.view = view
    }
}
