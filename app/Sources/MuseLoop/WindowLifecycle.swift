import AppKit
import SwiftUI
import MuseLoopKit

/// 主窗口的固定信息。
///
/// 窗口标题只有一个出处：这里。界面标题栏、菜单栏里显示的应用名、
/// 窗口菜单里显示的窗口名，全部跟着它走（票 #8 的可见缺陷就是这里跑偏了）。
enum MainWindow {
    /// 主窗口标题。
    static let title = "MuseLoop"
    /// 主窗口在 AppKit 里的标识：SwiftUI 用场景 id 命名窗口，主窗口的 id 是 "main"。
    static let identifier = NSUserInterfaceItemIdentifier("main")

    /// 按标识找主窗口。
    ///
    /// 不能按标题找：菜单栏状态项的窗口现在也叫 MuseLoop，按标题找会找错。
    static func find() -> NSWindow? {
        NSApp.windows.first { $0.identifier == identifier }
    }
}

/// 主窗口的窗口布局：位置与大小记在 App 状态里，下次打开恢复。
///
/// 只管窗口自己的位置，不碰别的：终端归 CAO 与 herdr-core。
final class WindowLayoutController {
    /// App 状态存储。
    private let store: AppStateStore
    /// 当前观察的窗口。
    private weak var window: NSWindow?
    /// 通知观察者，deinit 时要摘掉。
    private var observers: [NSObjectProtocol] = []
    /// 启动时恢复出来的布局（自检要报它）。
    private(set) var restoredFrame: WindowFrame?

    init(store: AppStateStore = AppStateStore()) {
        self.store = store
    }

    /// 接管一个窗口：恢复布局，并开始记录移动与缩放。
    func attach(to window: NSWindow) {
        self.window = window
        restore(into: window)
        observe(window)
    }

    /// 恢复上次的布局。
    ///
    /// 屏幕上看不见的位置不恢复（比如换了显示器），免得窗口开在看不见的地方。
    func restore(into window: NSWindow) {
        guard AppLifecyclePolicy.restoresWindowFrame else { return }
        guard let frame = store.load().windowFrame else { return }
        let rect = NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        guard rect.width > 0, rect.height > 0 else { return }
        let visible = NSScreen.screens.contains { screen in
            !screen.visibleFrame.intersection(rect).isEmpty
        }
        guard visible else {
            Logger.shared.log(
                .info,
                "app.window.restore_skipped",
                "上次的位置在当前屏幕上看不见，不恢复",
                fields: ["subject": "museloop-app"]
            )
            return
        }
        window.setFrame(rect, display: true)
        restoredFrame = frame
        Logger.shared.log(
            .info,
            "app.window.restored",
            "恢复上次的窗口布局",
            fields: [
                "subject": "museloop-app",
                "width": String(Int(frame.width)),
                "height": String(Int(frame.height))
            ]
        )
    }

    /// 记下当前窗口的位置与大小。
    func persist() {
        guard let window else { return }
        let rect = window.frame
        store.update { state in
            state.windowFrame = WindowFrame(
                x: rect.origin.x,
                y: rect.origin.y,
                width: rect.size.width,
                height: rect.size.height
            )
        }
    }

    /// 听窗口的移动、缩放与关闭。
    private func observe(_ window: NSWindow) {
        let center = NotificationCenter.default
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.willCloseNotification] {
            let observer = center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                self?.persist()
            }
            observers.append(observer)
        }
    }

    deinit {
        let center = NotificationCenter.default
        for observer in observers {
            center.removeObserver(observer)
        }
    }
}

/// 从 SwiftUI 里拿到底下的 NSWindow：放一个不可见的视图进窗口层级即可。
struct WindowAccessor: NSViewRepresentable {
    /// 拿到窗口时调用一次。
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        // 等窗口真正挂上来再给回调：第一帧时 view.window 可能还是 nil。
        DispatchQueue.main.async {
            if let window = view.window {
                // 标题在这里定死：SwiftUI 场景名不一定落到窗口标题栏上，
                // 落到这里才是唯一可靠的出处（窗口标题、窗口菜单、菜单栏应用名）。
                window.title = MainWindow.title
                window.titleVisibility = .visible
                onResolve(window)
                // 验收用：MUSELOOP_WINDOW_SIZE=1100x760 时把窗口固定成这个尺寸，
                // 这样窄窗口的截图与走查可以复现（外部改窗口大小需要辅助功能权限）。
                if let raw = ProcessInfo.processInfo.environment["MUSELOOP_WINDOW_SIZE"] {
                    let parts = raw.split(separator: "x")
                    if parts.count == 2, let width = Double(parts[0]), let height = Double(parts[1]) {
                        var frame = window.frame
                        frame.size = NSSize(width: width, height: height)
                        window.setFrame(frame, display: true)
                    }
                }

            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
