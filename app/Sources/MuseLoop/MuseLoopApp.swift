import SwiftUI
import AppKit
import MuseLoopKit

/// MuseLoop 桌面 App。
///
/// 支持 --self-check：打印一份 JSON 自检信息后退出，供打包检查读取真实运行结果。
/// 支持 --daemon-check：真拉起两个 daemon 并打印 JSON 状态后退出，供验收读取真实结果。
@main
struct MuseLoopApp: App {
    @StateObject private var daemonModel = DaemonStatusModel()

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
        if CommandLine.arguments.contains("--codex-status") {
            // 命令行跑一次真实检测并打印 JSON，供打包后的 App 自检与验收使用。
            let status = CodexDetector().detect()
            launch.log(.info, "codex.detect.cli", "命令行检测 codex 安装与登录状态", fields: ["subject": "codex"])
            print(SelfCheckReport.codexJSON(status))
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
        if CommandLine.arguments.contains("--daemon-probe") {
            // 只探活，不拉起：用来确认 App 看到的健康状态。
            let states = DaemonSupervisor(specs: MuseLoopDaemons.defaultSpecs()).refresh()
            print(SelfCheckReport.daemonJSON(states))
            exit(states.allSatisfy { $0.status == .healthy } ? 0 : 1)
        }
        if CommandLine.arguments.contains("--daemon-check") {
            // 无界面跑一遍：探活、缺则拉起、等健康，然后打印真实状态。
            let states = DaemonSupervisor(specs: MuseLoopDaemons.defaultSpecs()).ensureRunning()
            print(SelfCheckReport.daemonJSON(states))
            exit(states.allSatisfy { $0.status == .healthy } ? 0 : 1)
        }
    }

    var body: some Scene {
        WindowGroup("MuseLoop") {
            RootView(daemonModel: daemonModel)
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

    /// daemon 状态自检信息。
    static func daemonJSON(_ states: [DaemonState]) -> String {
        let payload: [String: Any] = [
            "daemons": states.map { state in
                [
                    "id": state.id.rawValue,
                    "health": state.status.rawValue,
                    "detail": state.detail,
                    "requestId": state.requestID.rawValue,
                    "managedByLaunchAgent": state.managedByLaunchAgent
                ] as [String: Any]
            }
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

/// codex 状态自检信息：只报真实检测到的值。
extension SelfCheckReport {
    static func codexJSON(_ status: CodexStatus) -> String {
        let report = status.report
        let payload: [String: Any] = [
            "executablePath": report.executablePath,
            "version": report.version,
            "loginState": report.loginState,
            "loginMethod": report.loginMethod ?? NSNull(),
            "detail": report.detail ?? NSNull(),
            "destination": report.destination,
            "summary": report.summary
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
