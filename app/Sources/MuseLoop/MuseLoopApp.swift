import SwiftUI
import AppKit
import MuseLoopKit

/// MuseLoop 桌面 App。
///
/// 支持 --self-check：打印一份 JSON 自检信息后退出，供打包检查读取真实运行结果。
@main
struct MuseLoopApp: App {
    init() {
        // 启动就记一条：发生了什么、影响谁、从哪查，都在这一条里。
        let launch = Logger.shared.beginRequest(
            "app.launch",
            "MuseLoop 启动",
            fields: ["subject": "museloop-app", "pid": String(ProcessInfo.processInfo.processIdentifier)]
        )
        if CommandLine.arguments.contains("--self-check") {
            launch.log(.info, "app.self_check", "跑自检后退出", fields: ["subject": "museloop-app"])
            print(SelfCheckReport.json())
            exit(0)
        }
        if CommandLine.arguments.contains("--window-check") {
            // 跑起来等窗口真的出现，再报窗口信息，供检查读取真实结果
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                launch.log(.info, "app.window_check", "窗口自检完成", fields: ["subject": "museloop-app"])
                print(SelfCheckReport.windowJSON())
                exit(0)
            }
        }
    }

    var body: some Scene {
        WindowGroup("MuseLoop") {
            WelcomeView()
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

/// 窗口自检信息：报真实存在的窗口数量与标题。
extension SelfCheckReport {
    static func windowJSON() -> String {
        let windows = NSApp.windows
        let titles = windows.map { $0.title }
        let payload: [String: Any] = [
            "windowCount": windows.count,
            "windowTitles": titles
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

/// 自检信息：只报真实读到的值，不写死。
enum SelfCheckReport {
    static func json() -> String {
        let metadata = AppMetadata.current()
        let palette = (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        var colors: [String: String] = [:]
        for role in BrandColorRole.allCases {
            colors[role.rawValue] = palette.hex(for: role)
        }
        let payload: [String: Any] = [
            "bundleIdentifier": metadata.bundleIdentifier,
            "shortVersion": metadata.shortVersion,
            "minimumSystemVersion": metadata.minimumSystemVersion,
            "brandColors": colors
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
