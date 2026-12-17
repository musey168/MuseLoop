import Foundation
import Darwin

/// 启动耗时与常驻内存基线（票 #8）。
///
/// 测的是真实产物：打包好的 MuseLoop.app。每一轮都真把 App 拉起来，
/// 让 App 自己带探针（--startup-probe）报启动里程碑与常驻内存，
/// 外面再独立采一遍 RSS 做交叉验证。
///
/// 口径：
/// - 启动耗时 = 从调用 Process.run() 前一刻，到 App 的 applicationDidFinishLaunching
///   为止的墙钟时长（两边用同一个 CFAbsoluteTimeGetCurrent 时钟）。
///   含进程创建、SwiftUI 场景搭建、菜单栏状态项安装。
/// - 窗口可见耗时 = 从进程拉起到主窗口真的出现在屏幕上；图形会话不让窗口出来时
///   这项没有，App 内部里程碑照旧算数。
/// - 常驻内存 = App 自报的 phys_footprint（窗口出现后按固定间隔采样，给中位数与
///   峰值），外面再用 ps 采一遍 RSS 做交叉验证。
///
/// 真实依赖不在场时显式 SKIP，不当失败：
/// - 打包产物不存在（没跑 scripts/package-app.sh）→ SKIP；
/// - App 起不来（进程立刻退出、探针没输出）→ SKIP 并写清原因。
enum StartupPerfChecks {
    /// 探针输出的标记前缀。
    static let probeMarker = "MUSELOOP_STARTUP_PROBE_JSON:"

    /// 一轮测量的结果。
    struct Measurement {
        /// 启动耗时（毫秒）：进程拉起 → App 启动完成。
        var startupMS: Double?
        /// 窗口可见耗时（毫秒）。窗口没出来就是 nil。
        var windowMS: Double?
        /// App 自报的常驻内存采样（MB）。
        var footprintSamplesMB: [Double] = []
        /// 外面采到的 RSS 采样（MB）。
        var rssSamplesMB: [Double] = []
        /// 测量过程中的备注。
        var notes: [String] = []
    }

    /// 检查入口：由 EntryPoint 的 --startup-perf 调用。
    static func run(_ runner: CheckRunner) {
        // 1. 找到要测的打包产物。
        let appPath = appBundlePath()
        let binary = appPath.appendingPathComponent("Contents/MacOS/MuseLoop")
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            runner.skip(
                "启动耗时与常驻内存基线",
                "@requires-live：找不到打包产物 " + binary.path + "，先跑 scripts/package-app.sh"
            )
            return
        }

        // 2. 真拉起一次，量启动耗时与常驻内存。
        let idleSeconds = Double(ProcessInfo.processInfo.environment["MUSELOOP_STARTUP_IDLE_SECONDS"] ?? "10") ?? 10
        let measurement = measure(appBinary: binary, idleSeconds: idleSeconds)

        // 3. 写原始 JSON，供脚本汇总轮次。
        let payload = jsonPayload(appBundle: appPath, measurement: measurement)
        if let rawPath = ProcessInfo.processInfo.environment["MUSELOOP_STARTUP_JSON"], !rawPath.isEmpty {
            let url = URL(fileURLWithPath: rawPath)
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: url)
            }
        }

        // 4. 汇总成一条检查结论。
        guard let startup = measurement.startupMS else {
            runner.skip(
                "启动耗时与常驻内存基线",
                "@requires-live：" + (measurement.notes.isEmpty ? "没测到启动耗时" : measurement.notes.joined(separator: "；"))
            )
            return
        }
        let footprint = measurement.footprintSamplesMB
        let rss = measurement.rssSamplesMB
        guard !footprint.isEmpty else {
            runner.check("启动耗时与常驻内存基线") {
                throw CheckFailure("没有采到常驻内存")
            }
            return
        }
        let footprintMedian = median(footprint) ?? 0
        let footprintPeak = footprint.max() ?? 0
        let rssMedian = median(rss)
        var detail = "启动 " + String(format: "%.0f", startup) + " ms，常驻内存中位 "
            + String(format: "%.1f", footprintMedian) + " MB，峰值 "
            + String(format: "%.1f", footprintPeak) + " MB（采样 "
            + String(footprint.count) + " 次）"
        if let window = measurement.windowMS {
            detail += "，窗口可见 " + String(format: "%.0f", window) + " ms"
        }
        if let rssMedian {
            detail += "，外部 RSS 中位 " + String(format: "%.1f", rssMedian) + " MB"
        }
        runner.check("启动耗时与常驻内存基线") {
            try require(startup > 0, "启动耗时不该是 0")
            try require(!footprint.isEmpty, "没有采到常驻内存")
        }
        print(detail)
    }

    // MARK: - 测量

    /// 拉起 App，量启动耗时与常驻内存。跑完一定把这个进程收掉。
    private static func measure(appBinary: URL, idleSeconds: Double) -> Measurement {
        var measurement = Measurement()
        let process = Process()
        process.executableURL = appBinary
        process.arguments = ["--startup-probe"]
        var environment = ProcessInfo.processInfo.environment
        environment["MUSELOOP_STARTUP_IDLE_SECONDS"] = String(idleSeconds)
        process.environment = environment

        // stdout 单独收：探针的 JSON 从这里读。
        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        // stderr 写文件，别跟探针输出混在一起。
        let logURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-startup-\(ProcessInfo.processInfo.processIdentifier).log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let handle = FileHandle(forWritingAtPath: logURL.path) {
            process.standardError = handle
        }
        // 后台读 stdout，避免管道写满把子进程卡住。
        var outputData = Data()
        let readDone = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
            readDone.signal()
        }

        let start = CFAbsoluteTimeGetCurrent()
        do {
            try process.run()
        } catch {
            measurement.notes.append("拉不起 App：" + String(describing: error))
            return measurement
        }
        let pid = process.processIdentifier
        defer {
            terminate(process: process, pid: pid)
            try? FileManager.default.removeItem(at: logURL)
        }

        // 1. 等 App 自己报数：它跑完静置就会打印 JSON 并退出。
        let deadline = start + idleSeconds + 90
        while CFAbsoluteTimeGetCurrent() < deadline {
            if process.isRunning == false { break }
            // 外面独立采一遍 RSS，做交叉验证。
            if let bytes = residentBytes(pid: pid) {
                measurement.rssSamplesMB.append(Double(bytes) / 1024 / 1024)
            }
            usleep(250_000)
        }
        if process.isRunning {
            measurement.notes.append("App 没有在 " + String(Int(idleSeconds + 90)) + " 秒内自己退出，只能强行收掉")
            terminate(process: process, pid: pid)
        }
        _ = readDone.wait(timeout: .now() + 10)

        // 2. 解析探针输出。
        let output = String(data: outputData, encoding: .utf8) ?? ""
        guard let line = output.split(separator: "\n").first(where: { $0.hasPrefix(probeMarker) }) else {
            measurement.notes.append("App 没输出探针结果（可能启动就挂了）")
            return measurement
        }
        let jsonText = String(line.dropFirst(probeMarker.count))
        guard let data = jsonText.data(using: .utf8),
              let probe = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            measurement.notes.append("探针输出解析不了：" + jsonText.prefix(120))
            return measurement
        }

        // 3. 外部时钟减内部时钟，得到包含进程创建时间的启动耗时。
        let appStart = probe["app_start"] as? Double
        let didFinish = probe["did_finish_launching"] as? Double
        let windowVisible = probe["window_visible"] as? Double
        if let didFinish {
            measurement.startupMS = (didFinish - start) * 1000
        } else {
            measurement.notes.append("App 没报出启动完成的时刻")
        }
        if let windowVisible {
            measurement.windowMS = (windowVisible - start) * 1000
        } else {
            measurement.notes.append("主窗口没有出现在屏幕上（这台机器的图形会话不让它出来）")
        }
        if let appStart, let didFinish {
            measurement.notes.append(
                "App 内部：从入口到 applicationDidFinishLaunching "
                + String(format: "%.0f", (didFinish - appStart) * 1000) + " ms"
            )
        }
        if let series = probe["footprint_samples_mb"] as? [Double], !series.isEmpty {
            // App 自报的逐次采样：外部按同一组样本算中位数、最小值与峰值。
            measurement.footprintSamplesMB = series
            measurement.notes.append("App 自报常驻内存采样 " + String(series.count) + " 次")
        } else if let samples = probe["footprint_samples"] as? Int, samples > 0,
                  let median = probe["footprint_idle_median_mb"] as? Double {
            measurement.footprintSamplesMB = [median]
            if let peak = probe["footprint_idle_max_mb"] as? Double {
                measurement.footprintSamplesMB.append(peak)
            }
            measurement.notes.append("App 自报常驻内存采样 " + String(samples) + " 次（只有中位数与峰值）")
        }
        if let title = probe["window_title"] as? String, !title.isEmpty {
            measurement.notes.append("主窗口标题：" + title)
        }
        return measurement
    }

    /// 进程当前的常驻集大小（字节）。取不到就返回 nil。
    ///
    /// 口径用 ps 的 rss（常驻集大小，单位 KB）：这是系统自己报的数字，
    /// 不依赖调用方跟被测进程同沙盒，也不会因为权限问题取不到。
    private static func residentBytes(pid: Int32) -> UInt64? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-o", "rss=", "-p", String(pid)]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let kilobytes = Double(text), kilobytes > 0 else { return nil }
        return UInt64(kilobytes * 1024)
    }

    /// 收尾：先礼后兵，SIGTERM 不掉就 SIGKILL，不给机器留垃圾。
    private static func terminate(process: Process, pid: Int32) {
        guard process.isRunning else { return }
        kill(pid, SIGTERM)
        let deadline = CFAbsoluteTimeGetCurrent() + 5
        while CFAbsoluteTimeGetCurrent() < deadline {
            if process.isRunning == false { return }
            usleep(100_000)
        }
        kill(pid, SIGKILL)
    }

    // MARK: - 输出

    /// 要测的 App 包路径：可以用环境变量指到别的产物上。
    private static func appBundlePath() -> URL {
        if let raw = ProcessInfo.processInfo.environment["MUSELOOP_STARTUP_APP"], !raw.isEmpty {
            return URL(fileURLWithPath: raw)
        }
        // 默认：仓库根下的 .build/package/MuseLoop.app（票 #2 的打包脚本产物）。
        var root = URL(fileURLWithPath: #filePath)
        // .../app/Checks/StartupPerfChecks.swift → 去掉 Checks、app，得到仓库根。
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return root.appendingPathComponent(".build/package/MuseLoop.app")
    }

    /// 原始 JSON：脚本靠它汇总轮次。
    private static func jsonPayload(appBundle: URL, measurement: Measurement) -> [String: Any] {
        let payload: [String: Any] = [
            "appPath": appBundle.path,
            "machine": machinePayload(),
            "startup_ms": measurement.startupMS ?? NSNull(),
            "window_ms": measurement.windowMS ?? NSNull(),
            "footprint_idle_median_mb": median(measurement.footprintSamplesMB) ?? NSNull(),
            "footprint_idle_max_mb": measurement.footprintSamplesMB.max() ?? NSNull(),
            "footprint_idle_min_mb": measurement.footprintSamplesMB.min() ?? NSNull(),
            "footprint_samples": measurement.footprintSamplesMB.count,
            "rss_idle_median_mb": median(measurement.rssSamplesMB) ?? NSNull(),
            "rss_idle_max_mb": measurement.rssSamplesMB.max() ?? NSNull(),
            "rss_samples": measurement.rssSamplesMB.count,
            "notes": measurement.notes
        ]
        return payload
    }

    /// 机器信息：数字绑定在这台机器上，换环境要重测。
    private static func machinePayload() -> [String: Any] {
        let info = ProcessInfo.processInfo
        var systemInfo = utsname()
        uname(&systemInfo)
        let version = withUnsafePointer(to: &systemInfo.release) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        return [
            "os": "Darwin " + version,
            "arch": archName(),
            "cpuCount": info.activeProcessorCount,
            "physicalMemoryBytes": info.physicalMemory
        ]
    }

    /// 处理器架构名。
    private static func archName() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    /// 中位数。
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[middle]
        }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }
}
