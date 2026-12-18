import AppKit
import Foundation
import MuseLoopKit

/// 启动探针（票 #8）：App 自己报启动耗时与常驻内存。
///
/// 用法：MuseLoop.app --startup-probe
///
/// 探针做的事：
///   - 记下进程里第一行用户代码的时间（App.init 入口）；
///   - 等 applicationDidFinishLaunching：App 启动完成（菜单栏状态项装好）；
///   - 轮询窗口系统，等主窗口真的出现在屏幕上；
///   - 静置期间按固定间隔采自己的 phys_footprint（常驻内存）；
///   - 打印一行 JSON（以 MUSELOOP_STARTUP_PROBE_JSON: 开头）后退出。
///
/// 之所以让 App 自己报，是因为「窗口出现在屏幕上」这种外部信号在某些图形会话下
/// 取不到（窗口被系统挡着、或没有可用的图形会话），这时候 App 内部的里程碑
/// 仍然是真的，数字不该丢。
enum StartupProbe {
    /// 探针是否开着。
    static let isEnabled: Bool = CommandLine.arguments.contains("--startup-probe")

    /// 进程里第一行用户代码的时间。静态属性在第一次被碰到时初始化，
    /// 所以 startIfEnabled() 里的第一次访问就是最早的锚点。
    private static let processStart = CFAbsoluteTimeGetCurrent()

    /// App 启动完成的时刻。
    private static var didFinishLaunchingTime: Double?
    /// 主窗口出现在屏幕上的时刻。
    private static var windowVisibleTime: Double?
    /// 主窗口标题。
    private static var windowTitle: String = ""
    /// 采样到的常驻内存（字节）。
    private static var memorySamples: [Int] = []
    /// 采样到的常驻内存峰值（字节）。
    private static var memoryPeak: Int?
    /// 探针过程中的备注。
    private static var notes: [String] = []
    /// 通知观察者。
    private static var launchObserver: NSObjectProtocol?
    /// 采样计时器。
    private static var sampleTimer: Timer?
    /// 收尾计时器。
    private static var finishTimer: Timer?
    /// 静置时长（秒）。
    private static var idleSeconds: Double = 10

    /// 在 App 启动路径上调用：探针开着就开跑。
    static func startIfEnabled() {
        guard isEnabled else { return }
        // 碰一下静态属性，把锚点定在最早的地方。
        _ = processStart
        idleSeconds = Double(ProcessInfo.processInfo.environment["MUSELOOP_STARTUP_IDLE_SECONDS"] ?? "10") ?? 10

        launchObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification,
            object: nil,
            queue: .main
        ) { _ in
            didFinishLaunchingTime = CFAbsoluteTimeGetCurrent()
        }

        sampleTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            sample()
        }
        finishTimer = Timer.scheduledTimer(withTimeInterval: idleSeconds, repeats: false) { _ in
            finish()
        }
    }

    /// 每 100 ms 采一次：窗口有没有出来、内存是多少。
    private static func sample() {
        if windowVisibleTime == nil {
            // 优先认主窗口（标识是 main）；主窗口还没出来时，任何可见窗口都算
            // 「用户看得见 App 了」，标题照实记下来。
            let named = MainWindow.find().flatMap { $0.isVisible ? $0 : nil }
            let any = NSApp.windows.first { $0.isVisible }
            if let window = named ?? any {
                windowVisibleTime = CFAbsoluteTimeGetCurrent()
                windowTitle = window.title
            }
        }
        if let bytes = ProcessFootprint.currentBytes() {
            memorySamples.append(bytes)
            memoryPeak = max(memoryPeak ?? 0, bytes)
        }
    }

    /// 收尾：打印 JSON 后退出。
    private static func finish() {
        sampleTimer?.invalidate()
        finishTimer?.invalidate()
        if let observer = launchObserver {
            NotificationCenter.default.removeObserver(observer)
            launchObserver = nil
        }
        let visibleWindows = NSApp.windows.filter { $0.isVisible }.count
        if windowVisibleTime == nil {
            notes.append(L10n.s("Idle ") + String(format: "%.1f", idleSeconds) + L10n.s(" the main window never appeared on screen"))
        }
        print("MUSELOOP_STARTUP_PROBE_JSON:" + json())
        exit(0)
    }

    /// 探针报的原始 JSON。
    private static func json() -> String {
        let sorted = memorySamples.sorted()
        let median: Double? = sorted.isEmpty ? nil : {
            let middle = sorted.count / 2
            if sorted.count % 2 == 1 {
                return Double(sorted[middle]) / 1024 / 1024
            }
            return Double(sorted[middle - 1] + sorted[middle]) / 2 / 1024 / 1024
        }()
        let payload: [String: Any] = [
            "probe": "startup",
            "app_start": processStart,
            "did_finish_launching": didFinishLaunchingTime ?? NSNull(),
            "launch_finished_ms": didFinishLaunchingTime.map { ($0 - processStart) * 1000 } ?? NSNull(),
            "window_visible": windowVisibleTime ?? NSNull(),
            "window_visible_ms": windowVisibleTime.map { ($0 - processStart) * 1000 } ?? NSNull(),
            "window_title": windowTitle,
            "visible_window_count": NSApp.windows.filter { $0.isVisible }.count,
            "window_count": NSApp.windows.count,
            "footprint_start_mb": memorySamples.first.map { Double($0) / 1024 / 1024 } ?? NSNull(),
            "footprint_idle_median_mb": median ?? NSNull(),
            "footprint_idle_max_mb": memoryPeak.map { Double($0) / 1024 / 1024 } ?? NSNull(),
            "footprint_samples": memorySamples.count,
            "footprint_samples_mb": memorySamples.map { Double($0) / 1024 / 1024 },
            "idle_seconds": idleSeconds,
            "notes": notes
        ]
        // 打成一行：外面按标记前缀取这一行就能解析。
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
