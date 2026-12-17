import AppKit
import SwiftUI

/// 主窗口标题自检（票 #8 的可见缺陷）。
///
/// 做的事只有一件：等主窗口真的出现，把它的真实标题读出来，
/// 断言等于 `MainWindow.title`（MuseLoop）。
///
/// 为什么不用 AppleScript 看标题栏：worker 终端起的 GUI 进程接不到窗口服务，
/// 读不到标题栏。App 自己读自己的 `NSWindow.title` 才是可靠的证据。
enum MainWindowSelfCheck {
    /// 自检结果：JSON 文本 + 是否通过。
    struct Summary {
        let json: String
        let succeeded: Bool
        /// 没有拿到主窗口（环境问题，不是标题缺陷）。
        let skipped: Bool
    }

    /// 等待主窗口出现的最长时间（秒）。窗口由 SwiftUI 在 App 启动后建，
    /// 这里给足时间，避免刚启动就判失败。
    static let defaultTimeout: TimeInterval = 20

    /// 开始自检：找到主窗口后回调一次结果。
    ///
    /// 用异步轮询而不是同步等待：App 的 `init` 还没结束，
    /// 同步等会让 App 永远走不到 `applicationDidFinishLaunching`，窗口也就永远建不出来。
    static func start(timeout: TimeInterval = defaultTimeout, onFinish: @escaping (Summary) -> Void) {
        let deadline = Date().addingTimeInterval(timeout)
        var lastObservedTitle: String?
        var windowFoundAt: Date?

        // 自检时把自己叫到前台：同一台机器上可能已经有另一个实例在跑，
        // 这时新实例不会成为 active app，SwiftUI 的 Window 场景也就不会开窗。
        // 叫到前台之后窗口才会真的建出来，标题才有得读。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            NSApp.activate(ignoringOtherApps: true)
        }

        func poll() {
            if let window = findMainWindow() {
                if windowFoundAt == nil { windowFoundAt = Date() }
                let title = window.title
                lastObservedTitle = title
                if title == MainWindow.title {
                    onFinish(summary(title: title, window: window))
                    return
                }
                // 标题可能晚一帧才落到窗口上：找到窗口后再给一点时间，
                // 这段时间内标题对了就算通过，一直不对就是真的退回 Item-0 了。
                if let foundAt = windowFoundAt, Date().timeIntervalSince(foundAt) > gracePeriod {
                    onFinish(summary(title: title, window: window))
                    return
                }
            }
            if Date() >= deadline {
                onFinish(failure(lastObservedTitle: lastObservedTitle))
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() }
    }

    /// 找到窗口之后，还给标题多久时间落位（秒）。
    private static let gracePeriod: TimeInterval = 2

    /// 找主窗口：先按 SwiftUI 场景 id（"main"）找，找不到再退到
    /// 「可见、且不是状态栏/表单附属窗口」的那个窗口。
    private static func findMainWindow() -> NSWindow? {
        let windows = NSApp.windows
        if let byIdentifier = windows.first(where: { $0.identifier == MainWindow.identifier }) {
            return byIdentifier
        }
        return windows.first { window in
            guard window.isVisible else { return false }
            let className = String(describing: type(of: window))
            return !className.contains("NSStatusBarWindow")
                && !className.contains("SheetPresentationWindow")
        }
    }

    /// 通过时的 JSON。
    private static func summary(title: String, window: NSWindow) -> Summary {
        let payload: [String: Any] = [
            "expectedTitle": MainWindow.title,
            "mainWindowTitle": title,
            "titleOk": title == MainWindow.title,
            "skipped": false,
            "windowIdentifier": window.identifier?.rawValue ?? "",
            "windowVisible": window.isVisible,
            "windowCount": NSApp.windows.count,
            "windowTitles": NSApp.windows.map { $0.title }
        ]
        return Summary(json: jsonText(payload), succeeded: title == MainWindow.title, skipped: false)
    }

    /// 跳过时的 JSON：等超时都没看到主窗口。
    ///
    /// 这是环境问题，不是标题缺陷：同一台机器上可能已经有同一个 bundle id 的实例在跑，
    /// macOS 不再给新实例开窗；也可能这个进程根本接不到窗口服务。
    /// 这种情况下标题无从断言，只能如实报「没验成」，不能当成通过。
    private static func failure(lastObservedTitle: String?) -> Summary {
        let payload: [String: Any] = [
            "expectedTitle": MainWindow.title,
            "mainWindowTitle": lastObservedTitle ?? "",
            "titleOk": false,
            "skipped": true,
            "reason": "等不到主窗口：同 bundle id 可能已有实例在跑，或进程接不到窗口服务",
            "windowCount": NSApp.windows.count,
            "windowTitles": NSApp.windows.map { $0.title }
        ]
        return Summary(json: jsonText(payload), succeeded: false, skipped: true)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
