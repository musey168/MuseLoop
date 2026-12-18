import AppKit
import SwiftUI
import MuseLoopKit

/// App 的生命周期与菜单栏（票 #21）。
///
/// 三件事：
/// 1. 菜单栏常驻：NSStatusItem 一直显示状态，点它能开回主窗口；
/// 2. 关窗口不退出：关掉最后一个窗口后 App 还在跑，worker 继续跑；
/// 3. 不动 terminal：App 退出时不杀终端，终端归 CAO 与 herdr-core。
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 当前进程里的 delegate（自检与探针要用）。
    static var shared: AppDelegate?

    /// 打开主窗口。由 SwiftUI 视图注入（SwiftUI 的 openWindow 只能在视图里用）。
    var openMainWindow: (() -> Void)?
    /// 打开某个 CAO session（从菜单栏的「最近会话」进，或从通知跳回来）。
    ///
    /// 用计算属性包一层：赋值时如果正好有通知等着跳回来，立刻补跳一次
    /// （App 冷启动时，通知先到、界面后接上，顺序不固定）。
    var openSession: ((String) -> Void)? {
        get { openSessionHandler }
        set {
            openSessionHandler = newValue
            flushPendingRoute()
        }
    }

    /// 真正存的处理器。
    private var openSessionHandler: ((String) -> Void)?
    /// 通知点了但界面还没准备好时，先把跳转目标存这儿。
    private var pendingRoute: (sessionName: String, terminalID: String?)?

    /// 菜单栏上的状态项。
    private(set) var statusItem: NSStatusItem?
    /// 定时刷新状态用的计时器。
    private var timer: Timer?
    /// 最近一次读到的状态摘要。
    private(set) var status = MenuBarStatus(
        totalTerminals: 0,
        workingTerminals: 0,
        waitingTerminals: 0,
        idleTerminals: 0
    )
    /// 最近一次读到的 CAO session 列表。
    private(set) var sessions: [CAOSessionSummary] = []
    /// App 状态（最近会话从这里来）。
    private let stateStore = AppStateStore()
    /// 读列表的数据源。
    private let listClient: CAOSessionListClient
    /// 盯着 terminal 的原生状态，把变化变成通知事件（票 #22）。
    private var statusWatcher = TerminalStatusWatcher()
    /// 把事件派发成系统通知（票 #22）。
    private let notificationDispatcher = NotificationDispatcher()

    init(listClient: CAOSessionListClient = CAOSessionListClient()) {
        self.listClient = listClient
        super.init()
        AppDelegate.shared = self
    }

    /// SwiftUI 的 AppDelegate 适配器要求有一个无参 init。
    override init() {
        self.listClient = CAOSessionListClient()
        super.init()
        AppDelegate.shared = self
    }

    // MARK: - 生命周期

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 自动更新（票 #82）：Sparkle 控制器必须在主线程、App 启动完成后建。
        AppUpdater.shared.start()
        installStatusItem()
        installNotifications()
        startStatusRefresh()
        Logger.shared.log(
            .info,
            "app.launch",
            "App 启动：菜单栏常驻，关窗口不退出",
            fields: [
                "subject": "museloop-app",
                "status_item": AppLifecyclePolicy.keepsStatusItem ? "on" : "off"
            ]
        )
    }

    /// 关掉最后一个窗口不退出 App：菜单栏要留着，App 还得能开回主窗口。
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppLifecyclePolicy.terminatesAfterLastWindowClosed
    }

    /// 退出时只收自己的界面状态，不动 terminal。
    func applicationWillTerminate(_ notification: Notification) {
        stopStatusRefresh()
        Logger.shared.log(
            .info,
            "app.terminate",
            "App 退出：terminal 交给 CAO 与 herdr-core，App 不杀",
            fields: ["subject": "museloop-app", "kills_terminals": "no"]
        )
    }

    // MARK: - 菜单栏

    /// 装上菜单栏状态项。
    private func installStatusItem() {
        guard AppLifecyclePolicy.keepsStatusItem else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = status.title
        // 状态栏窗口默认叫「Item-0」。它一旦成为 key window，
        // 菜单栏里的应用名与窗口菜单里显示的就是这个名字，所以这里改成 MuseLoop。
        item.button?.window?.title = MainWindow.title
        item.menu = buildMenu()
        statusItem = item
    }

    /// 菜单栏状态项是否真的装上了（自检要看这个）。
    var statusItemInstalled: Bool {
        statusItem != nil
    }

    /// 造菜单：打开主窗口、最近会话、状态说明、退出。
    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let open = NSMenuItem(title: "打开主窗口", action: #selector(openMainWindowAction), keyEquivalent: "")
        open.target = self
        menu.addItem(open)

        let recent = NSMenuItem(title: "最近会话", action: nil, keyEquivalent: "")
        let recentMenu = NSMenu()
        let recentName = recentSessionName
        if sessions.isEmpty {
            let empty = NSMenuItem(title: "还没有 CAO session", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recentMenu.addItem(empty)
        } else {
            for session in sessions.prefix(8) {
                let item = NSMenuItem(
                    title: session.name + "（" + session.status + "）",
                    action: #selector(openSessionAction(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = session.name
                item.state = (session.name == recentName) ? .on : .off
                recentMenu.addItem(item)
            }
        }
        recent.submenu = recentMenu
        menu.addItem(recent)

        let detail = NSMenuItem(title: status.detail, action: nil, keyEquivalent: "")
        detail.isEnabled = false
        menu.addItem(detail)

        // 自动更新（票 #82）：点一下就走 Sparkle 的标准流程。
        let update = NSMenuItem(title: "检查更新…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        update.target = self
        menu.addItem(update)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 MuseLoop", action: #selector(quitAction), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    /// 菜单栏点了「打开主窗口」。
    @objc private func openMainWindowAction() {
        Logger.shared.log(.info, "app.menubar.open", "菜单栏点开主窗口", fields: ["subject": "museloop-app"])
        openMainWindow?()
    }

    /// 菜单栏点了「检查更新」。
    @objc private func checkForUpdatesAction() {
        Logger.shared.log(
            .info,
            "app.menubar.check_updates",
            "菜单栏点检查更新",
            fields: ["subject": "museloop-app"]
        )
        // Sparkle 的控制器是主线程对象，这里保证在主线程上调。
        MainActor.assumeIsolated {
            AppUpdater.shared.checkForUpdates()
        }
    }

    /// 菜单栏点了「退出」。
    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    /// 菜单栏点了某个 CAO session：开回主窗口并定位到这个 session。
    @objc private func openSessionAction(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        Logger.shared.log(
            .info,
            "app.menubar.open_session",
            "菜单栏打开 CAO session " + name,
            fields: ["subject": "cao-server", "session": name]
        )
        openSession?(name)
    }

    // MARK: - 通知（票 #22）

    /// 装上系统通知的接线：申请权限 + 接住「用户点了通知」。
    func installNotifications() {
        let bridge = NotificationCenterBridge.shared
        bridge.onOpenSession = { [weak self] sessionName, terminalID in
            self?.handleNotificationOpen(sessionName: sessionName, terminalID: terminalID)
        }
        bridge.install()
    }

    /// 通知点回来了：把窗口叫到前面，定位到那个 CAO session。
    ///
    /// 界面还没接上（冷启动）时先记着，等界面准备好了再补跳（见 `flushPendingRoute`）。
    func handleNotificationOpen(sessionName: String, terminalID: String?) {
        Logger.shared.log(
            .info,
            "app.notification.open_session",
            "从通知回到 CAO session " + sessionName,
            fields: [
                "subject": "museloop-app",
                "session": sessionName,
                "terminal": terminalID ?? ""
            ]
        )
        // 记成最近会话：界面上会标出来。
        stateStore.recordRecentSession(sessionName)
        // 有 terminal 的话，顺手把它的画面打开。
        if let terminalID, !terminalID.isEmpty {
            stateStore.update { state in
                state.pendingTerminalID = terminalID
            }
        }
        guard openSessionHandler != nil else {
            pendingRoute = (sessionName, terminalID)
            return
        }
        openMainWindow?()
        openSessionHandler?(sessionName)
    }

    /// 界面刚接上时，把等着的跳转补上。
    private func flushPendingRoute() {
        guard let route = pendingRoute else { return }
        pendingRoute = nil
        handleNotificationOpen(sessionName: route.sessionName, terminalID: route.terminalID)
    }

    // MARK: - 状态刷新

    /// 每隔几秒读一次 CAO 的 terminal 列表，更新菜单栏上的状态。
    private func startStatusRefresh() {
        stopStatusRefresh()
        refreshStatus()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// 停掉定时刷新。
    private func stopStatusRefresh() {
        timer?.invalidate()
        timer = nil
    }

    /// 读一次真实列表，更新状态与菜单。
    private func refreshStatus() {
        let client = listClient
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                let snapshot = try client.fetchSnapshot()
                DispatchQueue.main.async {
                    self?.apply(snapshot: snapshot)
                }
            } catch {
                DispatchQueue.main.async {
                    Logger.shared.log(
                        .warn,
                        "app.menubar.status_failed",
                        "读 CAO 列表失败，菜单栏状态保持上一次的值：" + String(describing: error),
                        fields: ["subject": "cao-server"]
                    )
                }
            }
        }
    }

    /// 把新读到的状态贴到菜单栏上。
    private func apply(snapshot: CAOSessionListSnapshot) {
        // 状态变化触发通知（票 #22）：同一事件不会通知两次。
        let events = statusWatcher.process(terminals: snapshot.terminals)
        if !events.isEmpty {
            notificationDispatcher.dispatch(events)
        }
        status = MenuBarStatus.resolve(terminals: snapshot.terminals)
        sessions = snapshot.sessions
        statusItem?.button?.title = status.title
        // 菜单只在会话列表真的变了时才重建：菜单正开着的时候重建会把用户的操作打断。
        let signature = (stateStore.load().recentSessionName ?? "")
            + "|" + snapshot.sessions.map { $0.name + ":" + $0.status }.joined(separator: "|")
        guard signature != menuSignature else { return }
        menuSignature = signature
        statusItem?.menu = buildMenu()
    }

    /// 上一次建菜单时的会话列表签名（用来判断要不要重建菜单）。
    private var menuSignature = ""

    /// App 状态里的最近会话名（菜单里给它打个勾）。
    private var recentSessionName: String? {
        stateStore.load().recentSessionName
    }
}
