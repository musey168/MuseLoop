import Foundation

/// 分屏的格数：一个窗口里同时看几个 terminal。
///
/// 取值与 CAO Web UI 2.5.5 的 workspace 一致（1 / 2 / 4）：
/// 2 是左右并排，4 是 2×2。
public enum PaneCount: Int, CaseIterable, Sendable {
    /// 单屏。
    case one = 1
    /// 左右并排两格。
    case two = 2
    /// 2×2 四格。
    case four = 4

    /// 界面上写的中文名。
    public var title: String {
        switch self {
        case .one: return "1 格"
        case .two: return "2 格"
        case .four: return "4 格"
        }
    }
}

/// 分屏工作区的布局：哪几格分别显示哪个 terminal，以及哪一格是当前焦点。
///
/// 纯值类型（不含界面与连接状态），规则照 CAO Web UI 2.5.5 的
/// web/src/workspace/layout.ts 1:1 复刻：
/// - 缩小时优先保留正在用的那一格；
/// - 分屏打开时先找空格，没空格就扩到 4 格；
/// - 关掉一格后如果只剩一格有内容，就收拢一级。
public struct SplitLayout: Equatable, Sendable {
    /// 当前格数。
    public var count: PaneCount
    /// 每格显示的 terminal 标识；nil 表示这一格是空的。长度恒等于 count。
    public var panes: [String?]
    /// 焦点在第几格。
    public var focused: Int

    /// 建一个布局。
    public init(count: PaneCount, panes: [String?], focused: Int) {
        self.count = count
        self.panes = Self.resize(panes, count)
        self.focused = focused
    }

    /// 空布局：一格，什么都没显示。
    public static let empty = SplitLayout(count: .one, panes: [nil], focused: 0)

    /// 把格子数量改成 count（截断多余的、补齐空位）。
    private static func resize(_ panes: [String?], _ count: PaneCount) -> [String?] {
        var out = Array(panes.prefix(count.rawValue))
        while out.count < count.rawValue { out.append(nil) }
        return out
    }

    /// 换格数。
    ///
    /// 缩小时保留放得下的 terminal，优先保留焦点那一格（正在干活的那个不能被挤掉）。
    public static func setPaneCount(_ layout: SplitLayout, _ count: PaneCount) -> SplitLayout {
        if count == layout.count { return layout }
        if count.rawValue > layout.count.rawValue {
            return SplitLayout(count: count, panes: layout.panes, focused: layout.focused)
        }
        let focusedID = layout.focused < layout.panes.count ? layout.panes[layout.focused] : nil
        let others = layout.panes.enumerated().compactMap { index, id -> String? in
            guard let id, index != layout.focused else { return nil }
            return id
        }
        var keep: [String?] = []
        if let focusedID { keep.append(focusedID) }
        keep.append(contentsOf: others)
        return SplitLayout(count: count, panes: Array(keep.prefix(count.rawValue)), focused: 0)
    }

    /// 在当前焦点格显示这个 terminal。已经显示在别处，就把焦点挪过去。
    public static func openInFocused(_ layout: SplitLayout, _ terminalID: String) -> SplitLayout {
        if let at = layout.panes.firstIndex(of: terminalID) {
            return at == layout.focused ? layout : withFocus(layout, at)
        }
        var panes = layout.panes
        guard layout.focused < panes.count else { return layout }
        panes[layout.focused] = terminalID
        return SplitLayout(count: layout.count, panes: panes, focused: layout.focused)
    }

    /// 分屏显示这个 terminal：先找空格，没空格就扩到 4 格，再不行就替换焦点后面那一格。
    public static func openInSplit(_ layout: SplitLayout, _ terminalID: String) -> SplitLayout {
        if let at = layout.panes.firstIndex(of: terminalID) {
            return withFocus(layout, at)
        }
        var next = layout
        if let target = next.panes.firstIndex(where: { $0 == nil }) {
            var panes = next.panes
            panes[target] = terminalID
            return SplitLayout(count: next.count, panes: panes, focused: target)
        }
        if next.count != .four {
            next = setPaneCount(next, next.count == .one ? .two : .four)
            if let target = next.panes.firstIndex(where: { $0 == nil }) {
                var panes = next.panes
                panes[target] = terminalID
                return SplitLayout(count: next.count, panes: panes, focused: target)
            }
        }
        // 4 格都满了：替换焦点后面那一格。
        let target = (next.focused + 1) % Int(next.count.rawValue)
        var panes = next.panes
        panes[target] = terminalID
        return SplitLayout(count: next.count, panes: panes, focused: target)
    }

    /// 关掉一格。内容只剩一格时收拢成单屏。
    public static func closePane(_ layout: SplitLayout, _ index: Int) -> SplitLayout {
        guard index >= 0, index < layout.panes.count else { return layout }
        var panes = layout.panes
        panes[index] = nil
        let filled = panes.compactMap { $0 }.count
        let collapsed: PaneCount = filled <= 1 ? .one : (filled <= 2 ? .two : layout.count)
        if collapsed.rawValue < layout.count.rawValue {
            let kept = panes.compactMap { $0 }
            return SplitLayout(count: collapsed, panes: kept, focused: 0)
        }
        return SplitLayout(count: layout.count, panes: panes, focused: index)
    }

    /// 把焦点挪到第 index 格。
    public static func focusPane(_ layout: SplitLayout, _ index: Int) -> SplitLayout {
        guard index >= 0, index < layout.panes.count, index != layout.focused else { return layout }
        return withFocus(layout, index)
    }

    /// 清掉已经不在的 terminal 所在的格子。
    public static func retainTerminals(_ layout: SplitLayout, _ live: Set<String>) -> SplitLayout {
        if layout.panes.allSatisfy({ id in id == nil || live.contains(id!) }) { return layout }
        let panes = layout.panes.map { id -> String? in
            guard let id else { return nil }
            return live.contains(id) ? id : nil
        }
        return SplitLayout(count: layout.count, panes: panes, focused: layout.focused)
    }

    /// 当前屏幕上显示着的 terminal 标识（按格子顺序）。
    public static func visibleTerminals(_ layout: SplitLayout) -> [String] {
        layout.panes.compactMap { $0 }
    }

    /// 换个焦点，返回新布局。
    private static func withFocus(_ layout: SplitLayout, _ index: Int) -> SplitLayout {
        var copy = layout
        copy.focused = index
        return copy
    }
}
