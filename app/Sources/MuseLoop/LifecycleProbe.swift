import AppKit
import MuseLoopKit

/// 窗口生命周期的真跑探针（--lifecycle-check）。
///
/// 它做的事全部是真的：
/// - 打开主窗口；
/// - 把窗口改成一个好认的尺寸并存进 App 状态；
/// - 关掉窗口；
/// - 看 App 还活着吗、菜单栏还在吗、探针 terminal 还活着吗；
/// - 打印一份 JSON，然后退出。
///
/// 探针 terminal 由环境变量 MUSELOOP_PROBE_TERMINAL 给 herdr-core 的地址。
enum LifecycleProbe {
    /// 是否开了探针。
    static var isEnabled: Bool {
        CommandLine.arguments.contains("--lifecycle-check")
    }

    /// 探针要盯的 terminal 地址（可选）。
    static var probeTerminalAddress: String? {
        let raw = ProcessInfo.processInfo.environment["MUSELOOP_PROBE_TERMINAL"]
        return (raw?.isEmpty == false) ? raw : nil
    }

    /// 探针用的窗口尺寸：故意取一个不常见的数，回执里一眼看得出是恢复出来的。
    static let probeWindowSize = CGSize(width: 863, height: 657)

    /// 跑探针。打印 JSON 后退出进程。
    static func run(window: NSWindow?, layout: WindowLayoutController, delegate: AppDelegate?) {
        var payload: [String: Any] = [
            "probe": "lifecycle",
            "policy": [
                "terminatesAfterLastWindowClosed": AppLifecyclePolicy.terminatesAfterLastWindowClosed,
                "killsTerminalsOnExit": AppLifecyclePolicy.killsTerminalsOnExit
            ],
            "statusItemInstalled": delegate?.statusItemInstalled ?? false
        ]

        // 1. 记一个显眼的位置与尺寸，然后存进 App 状态。
        let visibleBefore = NSApp.windows.filter { $0.isVisible }.count
        if let window {
            var rect = window.frame
            rect.size = probeWindowSize
            window.setFrame(rect, display: true)
            layout.persist()
            payload["windowFound"] = true
        } else {
            payload["windowFound"] = false
        }
        payload["visibleWindowsBefore"] = visibleBefore

        // 2. 关掉窗口。挑主窗口（标题是 MuseLoop），别把终端画面的弹窗当成主窗口。
        //    弹窗（sheet）挡着的时候主窗口关不掉，先把弹窗收掉。
        for other in NSApp.windows where other.isVisible && other.title != "MuseLoop" {
            other.close()
        }
        let mainWindow = NSApp.windows.first(where: { $0.isVisible && $0.title == "MuseLoop" })
            ?? NSApp.windows.first(where: { $0.isVisible })
        mainWindow?.performClose(nil)

        // 3. 等一下，看 App 还在不在。
        let deadline = Date().addingTimeInterval(1.0)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        payload["appAliveAfterWindowClose"] = NSApp.isRunning
        payload["windowCountAfterClose"] = NSApp.windows.count
        payload["visibleWindowsAfterClose"] = NSApp.windows.filter { $0.isVisible }.count
        let mainStillVisible = NSApp.windows.first(where: { $0.title == "MuseLoop" })?.isVisible ?? false
        payload["mainWindowVisibleAfterClose"] = mainStillVisible
        payload["windowClosed"] = !mainStillVisible

        // 4. 存下来的布局与启动时恢复的布局。
        let state = AppStateStore().load()
        payload["savedWindowFrame"] = framePayload(state.windowFrame)
        payload["restoredWindowFrame"] = framePayload(layout.restoredFrame)
        payload["recentSessionName"] = state.recentSessionName ?? ""
        payload["recentTerminalID"] = state.recentTerminal?.id ?? ""

        // 5. 模拟一次「打开 terminal」的动作：用的是界面上同一套记录接口。
        //    下一次启动时这两个值要还在（本次跑完就能在下一跑的输出里看到）。
        if let terminal = Self.firstLiveTerminal() {
            AppStateStore().recordRecentTerminal(
                RecentTerminalRef(
                    id: terminal.id,
                    sessionName: terminal.sessionName,
                    profile: terminal.agentProfile,
                    provider: terminal.provider
                )
            )
            payload["recordedRecentSession"] = terminal.sessionName
            payload["recordedRecentTerminal"] = terminal.id
            // 重开 App 时画面就是靠它看回来的：这里真去取一次。
            let snapshot = TerminalSnapshotRestorer().restore(terminalID: terminal.id)
            payload["recentTerminalSnapshot"] = [
                "chars": snapshot.text.count,
                "source": snapshot.source,
                "hasContent": !snapshot.isEmpty
            ]
        }

        // 6. 探针 terminal 还在不在（worker 继续跑的证据）。
        if let address = probeTerminalAddress {
            payload["probeTerminal"] = probeTerminalPayload(address: address)
        }

        Logger.shared.log(
            .info,
            "app.lifecycle.probe",
            "窗口生命周期探针跑完",
            fields: ["subject": "museloop-app"]
        )
        print(Self.jsonText(payload))
        exit(0)
    }

    /// 真实 CAO 列表里的第一个 terminal（真读 cao-server）。
    private static func firstLiveTerminal() -> CAOTerminalSummary? {
        let snapshot = try? CAOSessionListClient().fetchSnapshot()
        return snapshot?.terminals.first
    }

    /// 探针 terminal 的当前状态（真连 herdr-core 读）。
    private static func probeTerminalPayload(address: String) -> [String: Any] {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        do {
            let terminal = try client.terminalGet(address)
            return [
                "address": address,
                "name": terminal.name,
                "state": terminal.state,
                "live": terminal.state == "live"
            ]
        } catch {
            return [
                "address": address,
                "state": "unreachable",
                "live": false,
                "error": String(describing: error)
            ]
        }
    }

    /// 窗口布局的 JSON 表示。
    private static func framePayload(_ frame: WindowFrame?) -> [String: Any] {
        guard let frame else { return [:] }
        return [
            "x": frame.x,
            "y": frame.y,
            "width": frame.width,
            "height": frame.height
        ]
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
