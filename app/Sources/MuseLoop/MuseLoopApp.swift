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
        if CommandLine.arguments.contains("--session-list-check") {
            // 无界面跑一遍列表：真读 cao-server 的 session 与 terminal，打印真实状态后退出。
            do {
                let snapshot = try CAOSessionListClient().fetchSnapshot()
                print(SelfCheckReport.sessionListJSON(snapshot))
                exit(snapshot.sessions.isEmpty ? 1 : 0)
            } catch {
                print(SelfCheckReport.sessionListErrorJSON(error))
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--session-list-ui-check") {
            // 真跑界面上的那个数据源：等它读完，把界面状态与每一行打印出来。
            let model = SessionListModel()
            model.refresh()
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline, model.isLoading {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            print(SelfCheckReport.sessionListUIJSON(model))
            exit(model.errorMessage == nil ? 0 : 1)
        }
        if CommandLine.arguments.contains("--terminal-check") {
            // 无界面跑一遍终端实时画面：真连 cao-server 的终端 WebSocket，收真字节，渲染成画面后打印。
            let wanted = SelfCheckReport.terminalIDArgument()
            // AppKit 的视图要在主线程上建，所以先在主线程把应用对象准备好。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let box = CollectedBox()
            let done = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                Task {
                    box.store(await TerminalSelfCheck.collect(terminalID: wanted))
                    done.signal()
                }
            }
            done.wait()
            let collected = box.value ?? TerminalSelfCheck.Collected()
            let screen = TerminalScreen(cols: 100, rows: 30)
            screen.feed(collected.bytes)
            let rendered = TerminalSelfCheck.renderWithAppKitView(bytes: collected.bytes)
            let wideChar = TerminalSelfCheck.verifyWideCharInAppKitView()
            // 用界面上真正的数据源（TerminalDetailModel）再跑一遍，看它是否连上并在收流。
            let model = TerminalSelfCheck.runModelCheck(terminalID: collected.terminalID, seconds: 4)
            let result = TerminalSelfCheck.report(
                collected: collected,
                screen: screen,
                viewRows: rendered.rows,
                viewWidths: rendered.widths,
                viewError: rendered.error,
                wideChar: wideChar,
                model: model
            )
            print(result.json)
            exit(result.ok ? 0 : 1)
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
    /// session 与 terminal 列表自检信息：只报真实读到的值。
    static func sessionListJSON(_ snapshot: CAOSessionListSnapshot) -> String {
        let sessions = snapshot.sessions.map { session -> [String: Any] in
            [
                "name": session.name,
                "status": session.status,
                "terminalCount": snapshot.terminals(inSession: session.name).count
            ]
        }
        let terminals = snapshot.terminals.map { terminal -> [String: Any] in
            [
                "id": terminal.id,
                "session": terminal.sessionName,
                "profile": terminal.agentProfile,
                "provider": terminal.provider,
                "status": terminal.status.rawValue,
                "statusLabel": terminal.status.displayName,
                "description": terminal.description ?? ""
            ]
        }
        return jsonText(["sessions": sessions, "terminals": terminals])
    }

    /// 读列表失败时的自检信息。
    static func sessionListErrorJSON(_ error: Error) -> String {
        let message: String
        if let caoError = error as? CAOError {
            message = caoError.description
        } else if let operationError = error as? OperationError {
            message = operationError.description
        } else {
            message = String(describing: error)
        }
        return jsonText(["error": message])
    }

    /// 界面数据源的自检信息：界面状态 + 每一行会显示的内容。
    @MainActor
    static func sessionListUIJSON(_ model: SessionListModel) -> String {
        var state = "idle"
        var message = ""
        var rows: [[String: Any]] = []
        switch model.state {
        case .idle:
            state = "idle"
        case .loading:
            state = "loading"
        case .empty:
            state = "empty"
        case .failed(let text):
            state = "failed"
            message = text
        case .loaded(let snapshot):
            state = "loaded"
            rows = snapshot.terminals.map { terminal -> [String: Any] in
                [
                    "session": terminal.sessionName,
                    "profile": terminal.agentProfile,
                    "id": String(terminal.id.prefix(8)),
                    "statusLabel": terminal.status.displayName,
                    "provider": terminal.provider
                ]
            }
        }
        return jsonText(["state": state, "message": message, "rows": rows])
    }

    /// 窗口自检信息：报真实存在的窗口数量与标题。
    static func windowJSON() -> String {
        let windows = NSApp.windows
        let titles = windows.map { $0.title }
        let payload: [String: Any] = [
            "windowCount": windows.count,
            "windowTitles": titles
        ]
        return jsonText(payload)
    }

    /// 终端实时画面自检：把要测的 terminal id 从命令行参数里取出来（可选）。
    static func terminalIDArgument() -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--terminal-check"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    /// 终端自检的 JSON 输出。
    static func terminalJSON(_ payload: [String: Any]) -> String {
        jsonText(payload)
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
        return jsonText(payload)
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
