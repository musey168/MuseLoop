import SwiftUI
import AppKit
import MuseLoopKit

/// MuseLoop 桌面 App。
///
/// 界面只有一层：原生左侧导航 + WKWebView 承载 CAO 的全部页面；
/// 后端是 App 自带的（见 CaoRuntimeController），不假设用户机器上装过任何东西。
@main
struct MuseLoopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // 崩溃兜底：真崩了不会一声不响地没了，记录落盘，界面给提示页。
        CrashGuard.shared.install()
        // 验收入口：无界面把自带后端真拉起来一次，打印真实结果后退出。
        if CommandLine.arguments.contains("--runtime-selfcheck") {
            RuntimeSelfCheck.runAndExit()
        }
    }

    var body: some Scene {
        // 单窗口：关掉窗口就是退出，退出时自带后端一起收干净。
        Window("MuseLoop", id: "main") {
            CrashBoundaryView {
                CaoWebShell()
            }
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

/// 生命周期：窗口关掉就退出（后端由 CaoRuntimeController 在退出通知里收）。
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 单实例：已经有一个 MuseLoop 在跑就把它叫到前台，自己退出。
    /// 两个实例会抢同一个数据目录（CAO 的 server.lock 只允许一个后端），所以不做多开。
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !CommandLine.arguments.contains("--runtime-selfcheck") else { return }
        guard let identifier = Bundle.main.bundleIdentifier, !identifier.isEmpty else { return }
        let mine = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { $0.processIdentifier != mine }
        if let existing = others.first {
            existing.activate(options: [.activateIgnoringOtherApps])
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// 无界面验收：真拉起自带后端，探活，打印 JSON，退出码 0 = 起来了。
enum RuntimeSelfCheck {
    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            let controller = CaoRuntimeController()
            let phase = await controller.startAndWait()
            var payload: [String: Any] = ["entry": "runtime-selfcheck"]
            switch phase {
            case .ready(let base):
                payload["status"] = "ready"
                payload["baseURL"] = base.absoluteString
                payload["healthOK"] = await CaoRuntimeController.isCaoHealthy(base: base)
            case .failed(let reason):
                payload["status"] = "failed"
                payload["reason"] = reason
            case .idle, .starting:
                payload["status"] = "timeout"
            }
            payload["logPath"] = controller.logURL?.path ?? ""
            await controller.stop()
            let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])) ?? Data()
            print(String(data: data, encoding: .utf8) ?? "{}")
            exit(payload["status"] as? String == "ready" ? 0 : 1)
        }
        RunLoop.main.run()
        exit(2)
    }
}
