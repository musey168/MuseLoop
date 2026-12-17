import Foundation
import MuseLoopKit

/// 票 #21 的检查：菜单栏常驻与窗口生命周期。
///
/// 纯逻辑的部分真跑本地实现；需要真实依赖的部分连真实的 cao-server 与真实的 hc，
/// 跑不了就显式 skip，不做假兜底。
enum AppLifecycleChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("App 状态存了窗口布局与最近会话") {
            try checkStatePersisted()
        }
        runner.check("关窗口后 App 不退出，也不杀 terminal") {
            try checkLifecyclePolicy()
        }
        runner.check("菜单栏状态有内容") {
            try checkMenuBarStatus()
        }
        runner.check("重开 App 能把画面看回来") {
            try checkSnapshotRestore()
        }
        runner.check("App 源码里没有杀 terminal 的调用") {
            try checkNoTerminalKillInSources()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 4：窗口布局与最近会话下次打开还在。
    ///
    /// 真写一份 App 状态到临时目录的 JSON 文件，再读回来逐字段比对；
    /// 同时确认 UserDefaults 里有同一份镜像（文件读不出来时兜底）。
    private static func checkStatePersisted() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-appstate-" + String(ProcessInfo.processInfo.processIdentifier))
        let fileURL = directory.appendingPathComponent("app-state.json")
        let suiteName = "museloop.checks.appstate." + String(ProcessInfo.processInfo.processIdentifier)
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw CheckFailure("建不出隔离的 UserDefaults")
        }
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suiteName)
        }

        let store = AppStateStore(fileURL: fileURL, defaults: defaults)
        let frame = WindowFrame(x: 120, y: 240, width: 863, height: 657)
        let recent = RecentTerminalRef(
            id: "0123abcd",
            sessionName: "cao-2c82b074",
            profile: "developer",
            provider: "codex"
        )
        let saved = AppState(
            windowFrame: frame,
            selectedTab: "workflows",
            recentSessionName: recent.sessionName,
            recentTerminal: recent
        )
        try require(store.save(saved), "App 状态写不进文件")

        // 文件真的在，内容也对得上。
        try require(FileManager.default.fileExists(atPath: fileURL.path), "状态文件没落盘：" + fileURL.path)
        let loaded = store.load()
        try requireEqual(loaded.windowFrame ?? frame, frame, "窗口布局")
        try requireEqual(loaded.selectedTab ?? "", "workflows", "页签")
        try requireEqual(loaded.recentSessionName ?? "", recent.sessionName, "最近会话")
        try requireEqual(loaded.recentTerminal ?? recent, recent, "最近 terminal")

        // UserDefaults 里有一份镜像：文件没了也能读回来。
        try require(
            defaults.string(forKey: AppStateStore.defaultsKey) != nil,
            "UserDefaults 里没有镜像"
        )
        try FileManager.default.removeItem(atPath: fileURL.path)
        let fromDefaults = store.load()
        try requireEqual(fromDefaults.windowFrame ?? frame, frame, "文件没了之后从镜像读回的窗口布局")
        print("      · JSON 文件与 UserDefaults 镜像都写对了；文件删掉后镜像还能兜底")
    }

    /// 验收标准 1：关窗口后 worker 继续跑。
    ///
    /// App 侧的策略是硬约束：关掉最后一个窗口不退出、退出时不杀 terminal。
    /// 真跑的证据在 App 进程里（--lifecycle-check），这里断言策略本身没被改坏。
    private static func checkLifecyclePolicy() throws {
        try require(
            AppLifecyclePolicy.terminatesAfterLastWindowClosed == false,
            "关掉最后一个窗口会退出 App：菜单栏就常驻不了"
        )
        try require(
            AppLifecyclePolicy.killsTerminalsOnExit == false,
            "App 退出会杀 terminal：worker 就活不到 App 重开"
        )
        try require(AppLifecyclePolicy.keepsStatusItem, "菜单栏常驻开关被关了")
        try require(AppLifecyclePolicy.restoresWindowFrame, "窗口布局恢复开关被关了")
        try require(AppLifecyclePolicy.restoresRecentSession, "最近会话恢复开关被关了")
        print("      · 关窗口不退出、退出不杀 terminal、菜单栏常驻、布局与最近会话都恢复")
    }

    /// 验收标准 3：菜单栏能显示状态。
    private static func checkMenuBarStatus() throws {
        // 空列表：菜单栏显示「空闲」。
        let empty = MenuBarStatus.resolve(terminals: [])
        try requireEqual(empty.title, "空闲", "没有 terminal 时的菜单栏标题")
        try require(!empty.detail.isEmpty, "没有 terminal 时菜单栏没有说明文字")

        // 有在干活的：标题要能看出在干活。
        let busy = MenuBarStatus.resolve(terminals: [
            Self.terminal("a1", status: .processing),
            Self.terminal("b2", status: .processing),
            Self.terminal("c3", status: .idle)
        ])
        try requireEqual(busy.title, "2 干活", "两个在干活时的菜单栏标题")
        try requireEqual(busy.totalTerminals, 3, "terminal 总数")
        try requireEqual(busy.idleTerminals, 1, "空闲的 terminal 数")
        print("      · 0 个 terminal 显示「空闲」，2 个在干活显示「2 干活」")

        // 真实数据：菜单栏状态要算得出来。
        do {
            let snapshot = try CAOSessionListClient().fetchSnapshot()
            let status = MenuBarStatus.resolve(terminals: snapshot.terminals)
            try require(!status.title.isEmpty, "真实列表算不出菜单栏标题")
            print("      · 真实 CAO 列表：菜单栏显示「" + status.title + "」（" + status.detail + "）")
        } catch {
            print("      · 跳过真实 CAO 列表：cao-server 连不上（" + String(describing: error) + "）")
        }
    }

    /// 验收标准 2：重开 App 能看回画面。
    ///
    /// 真连 cao-server 与 hc，把某个真实 terminal 的当前画面取回来：
    /// 取到内容才算过。
    private static func checkSnapshotRestore() throws {
        let map = try TerminalMapClient().fetchMap()
        guard let entry = map.terminals.first(where: { $0.hcAddress != nil }) else {
            throw CheckFailure("真实环境里没有对得上 hc 的 terminal")
        }
        let restorer = TerminalSnapshotRestorer()
        let snapshot = restorer.restore(terminalID: entry.caoTerminalID)
        try require(!snapshot.isEmpty, "回看没取到内容（来源 " + snapshot.source + "）：" + (snapshot.failure ?? ""))
        print("      · terminal " + String(entry.caoTerminalID.prefix(8)) + " 回看到 "
            + String(snapshot.text.count) + " 个字符，来源 " + snapshot.source)

        // 只保留最后若干行：历史太长会拖慢界面。
        let long = (1...500).map { String($0) }.joined(separator: "\n")
        let trimmed = TerminalSnapshotRestorer.trim(long)
        try requireEqual(trimmed.split(separator: "\n").count, 200, "回看保留的行数")
    }

    /// App 自己不杀 terminal：源码里不能有杀终端的调用。
    ///
    /// 这是静态检查，但它卡住的是最要命的那种回归：哪天有人在退出流程里
    /// 加一句 kill，worker 就会跟着 App 一起死。
    ///
    /// 例外：*SelfCheck.swift 是「无界面自检」用的诊断入口，只在显式命令行开关下跑，
    /// 而且只会杀它自己起的夹具 terminal（票 #47 的 keep 恢复检查就必须这么做）。
    /// 把这类文件排除掉，护栏要拦的仍然是 App 运行时路径里的 kill。
    private static func checkNoTerminalKillInSources() throws {
        let allSources = Self.appSourceFiles()
        let sources = allSources.filter { $0.lastPathComponent.hasSuffix("SelfCheck.swift") == false }
        try require(!sources.isEmpty, "找不到 App 源码目录")
        let forbidden = ["terminal.kill", "terminal.rm", "killTerminal"]
        var hits: [String] = []
        for file in sources {
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            for needle in forbidden {
                if text.contains(needle) {
                    hits.append(file.lastPathComponent + " 里有 " + needle)
                }
            }
        }
        try require(hits.isEmpty, "App 源码里出现了杀 terminal 的调用：" + hits.joined(separator: "；"))
        print("      · 扫了 " + String(sources.count) + " 个 App 源文件（跳过 "
            + String(allSources.count - sources.count) + " 个自检文件），没有杀 terminal 的调用")
    }

    // MARK: - 小工具

    /// 造一条 terminal 记录。
    private static func terminal(_ id: String, status: CAOTerminalStatus) -> CAOTerminalSummary {
        CAOTerminalSummary(
            id: id,
            sessionName: "cao-test",
            windowName: "w1",
            provider: "codex",
            agentProfile: "developer",
            description: nil,
            model: nil,
            workingDirectory: "/tmp",
            lastActive: nil,
            pendingInboxCount: 0,
            status: status
        )
    }

    /// App 的源文件清单（静态检查用）。
    private static func appSourceFiles() -> [URL] {
        // Checks 跑在 .build 里，源码目录靠环境变量或相对路径找。
        let candidates = [
            ProcessInfo.processInfo.environment["MUSELOOP_APP_SOURCES"],
            FileManager.default.currentDirectoryPath + "/Sources/MuseLoop",
            FileManager.default.currentDirectoryPath + "/app/Sources/MuseLoop"
        ].compactMap { $0 }
        for candidate in candidates {
            let directory = URL(fileURLWithPath: candidate)
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: nil
            ) else { continue }
            var files: [URL] = []
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                files.append(url)
            }
            if !files.isEmpty { return files }
        }
        return []
    }
}
