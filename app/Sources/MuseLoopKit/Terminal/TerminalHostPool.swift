import AppKit
import SwiftTerm

/// 一个 terminal 的画面宿主。
///
/// 宿主里装着 SwiftTerm 的终端视图（票 #12 选定的渲染器），
/// 它自己就是那个 terminal 的滚动回滚缓冲：
/// 只要宿主不被销毁，屏幕上的历史内容就一直在。
///
/// 为什么要单独一个池（照 CAO Web UI 2.5.5 的 web/src/workspace/terminalPool.ts）：
/// 切换布局时 SwiftUI 会把没在屏幕上的那一格拆掉，
/// 跟着拆掉的还有终端视图——历史内容就没了。
/// 把视图放进池里、切换时只是换个父容器重新挂上去，回滚内容就不丢。
@MainActor
public final class TerminalHost {
    /// 这个宿主对应哪个 terminal。
    public let terminalID: String
    /// 真正的终端视图（SwiftTerm）。
    public let view: TerminalView

    /// 字节来源：调用它取回「还没喂进画面」的字节（由界面层提供）。
    public var pendingBytes: (() -> [UInt8])?
    /// 用户按键时回调（终端按键的原始字节）。
    public var onInput: (([UInt8]) -> Void)?
    /// 画面尺寸变了时回调（参数是新的行数与列数）。
    public var onSizeChange: ((Int, Int) -> Void)?

    /// 最近一次报给上层的尺寸（列、行）。
    public private(set) var lastReportedSize: (cols: Int, rows: Int)?
    /// 宿主是否正挂在某个容器里。
    public private(set) var isAttached = false

    private let delegate = HostDelegate()

    /// 建一个宿主。
    public init(terminalID: String) {
        self.terminalID = terminalID
        let view = TerminalView(frame: .zero, font: TerminalTheme.font)
        view.fallbackFonts = [TerminalTheme.fallbackFont]
        TerminalTheme.apply(to: view)
        view.autoresizingMask = [.width, .height]
        self.view = view
        delegate.host = self
        view.terminalDelegate = delegate
    }

    /// 把画面挂到某个容器上（换格子、重建视图时都走这里）。
    public func attach(to container: NSView) {
        if view.superview !== container {
            view.removeFromSuperview()
            container.addSubview(view)
            view.frame = container.bounds
            view.autoresizingMask = [.width, .height]
        }
        isAttached = true
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        sync()
    }

    /// 从屏幕上取下来，但保留画面与历史内容（下次挂回去还是原来那一屏）。
    public func detach() {
        // 摘下来时不动它的尺寸：尺寸一变就会把 agent 的窗口按新尺寸重新 fit 一遍。
        view.removeFromSuperview()
        isAttached = false
    }

    /// 把还没喂的字节喂进画面，并核对尺寸。
    ///
    /// 界面每次刷新、每次布局变化后都要调一次。
    public func sync() {
        if let bytes = pendingBytes?(), !bytes.isEmpty {
            view.feed(byteArray: bytes[...])
        }
        reportSizeIfChanged()
    }

    /// 画面当前的尺寸（列、行）。
    public var screenSize: (cols: Int, rows: Int) {
        let dimensions = view.terminalDimensions
        return (dimensions.cols, dimensions.rows)
    }

    /// 屏幕上现在看得见的文本（一行一条）。
    public func visibleText() -> [String] {
        view.terminalStateSnapshot().visibleRows.map { $0.text }
    }

    /// 全部保留的内容（滚动回滚 + 当前屏幕），一行一条。
    ///
    /// 用来证明「切换布局之后历史内容还在」。
    public func retainedText() -> [String] {
        guard let snapshot = view.terminalContentSnapshot(region: .all) else { return [] }
        return snapshot.rows.map { row in
            row.cells.map { $0.text }.joined()
        }
    }

    /// 滚动回滚里的历史行（当前屏幕之前的那些行）。
    ///
    /// 这部分只会往后加，不会被改写：切换布局之后它还在，
    /// 就说明「回滚内容没丢」。
    public func historyText() -> [String] {
        guard let snapshot = view.terminalContentSnapshot(region: .all) else { return [] }
        return snapshot.rows
            .filter { $0.absoluteRow < snapshot.liveTopRow }
            .map { $0.text }
    }

    /// 尺寸变了就报给上层（上层负责发给服务端）。
    private func reportSizeIfChanged() {
        let (cols, rows) = screenSize
        // 视图还没量出尺寸时（太小）不报：报上去会把 agent 的窗口缩成一条缝。
        guard cols >= 8, rows >= 3 else { return }
        if let last = lastReportedSize, last.cols == cols, last.rows == rows { return }
        lastReportedSize = (cols, rows)
        onSizeChange?(rows, cols)
    }

    /// 转发 SwiftTerm 的回调。
    @MainActor
    private final class HostDelegate: NSObject, TerminalViewDelegate {
        var host: TerminalHost?

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            host?.onInput?(Array(data))
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            guard let host else { return }
            guard newCols >= 8, newRows >= 3 else { return }
            guard host.lastReportedSize?.cols != newCols || host.lastReportedSize?.rows != newRows else { return }
            host.lastReportedSize = (newCols, newRows)
            host.onSizeChange?(newRows, newCols)
        }

        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}

/// 终端画面的宿主池：按 terminal 标识保存画面宿主，超出上限时把最久没用的（且不在屏幕上的）丢掉。
///
/// 与 CAO Web UI 2.5.5 的 terminalPool 同样的思路：
/// 画面尽量留着，切换 agent 立刻可见，回滚内容不丢。
@MainActor
public final class TerminalHostPool {
    /// 默认最多保留几个画面。
    public nonisolated static let defaultMaxSessions = 6

    private var hosts: [String: TerminalHost] = [:]
    /// 最久没用的排在前面。
    private var order: [String] = []
    private let maxSessions: Int

    /// 建一个池。
    public init(maxSessions: Int = TerminalHostPool.defaultMaxSessions) {
        self.maxSessions = max(1, maxSessions)
    }

    /// 取（没有就建）某个 terminal 的画面宿主。
    public func host(for terminalID: String) -> TerminalHost {
        if let existing = hosts[terminalID] {
            touch(terminalID)
            return existing
        }
        let created = TerminalHost(terminalID: terminalID)
        hosts[terminalID] = created
        touch(terminalID)
        evictIfNeeded()
        return created
    }

    /// 已经在池里的宿主（没有就返回 nil）。
    public func existingHost(for terminalID: String) -> TerminalHost? {
        hosts[terminalID]
    }

    /// 清掉已经不存在的 terminal 的宿主。
    public func retain(_ live: Set<String>) {
        for id in hosts.keys where !live.contains(id) {
            hosts[id]?.detach()
            hosts.removeValue(forKey: id)
            order.removeAll { $0 == id }
        }
    }

    /// 池里现在有几个画面。
    public var count: Int { hosts.count }

    /// 全丢掉（App 退出时用）。
    public func disposeAll() {
        for host in hosts.values { host.detach() }
        hosts.removeAll()
        order.removeAll()
    }

    private func touch(_ id: String) {
        order.removeAll { $0 == id }
        order.append(id)
    }

    /// 超出上限时，丢掉最久没用的、且不在屏幕上的那些。
    private func evictIfNeeded() {
        while hosts.count > maxSessions {
            guard let victim = order.first(where: { hosts[$0]?.isAttached == false }) else { break }
            hosts[victim]?.detach()
            hosts.removeValue(forKey: victim)
            order.removeAll { $0 == victim }
        }
    }
}
