import Foundation
import MuseLoopKit
import SwiftTerm

/// 票 #17：终端流的性能基线。
///
/// 测法（全真链路，不 mock）：
/// 1. 用真 cao-server 建一个真 CAO session（provider codex），拿到真 terminal；
/// 2. 连真 /terminals/{id}/ws（票 #12 那条路），收到的字节喂给真渲染器
///    （SwiftTerm 头less，与 App 同一条渲染路径）；
/// 3. 在真 terminal 里敲键，量三件事：帧率、输入到画面的延迟、内存；
/// 4. 大量输出场景：大块粘贴 + 连续敲键，记字节数、吞吐与内存峰值。
///
/// 真实依赖不在场时显式 skip，不记成失败（与仓库其它检查一致）。
struct TerminalPerfChecks {
    /// 测量参数。想复算就调这几个数，别改测量口径。
    struct Options {
        /// 空闲观察时长（秒）。
        var idleSeconds: Double = 3
        /// 逐键输入阶段敲多少键。
        var keyCount: Int = 120
        /// 逐键输入阶段两键之间的间隔（秒）。
        var keyInterval: Double = 0.02
        /// 输入到画面延迟的探针个数。
        var latencyProbes: Int = 10
        /// 单个探针等多久算超时（秒）。
        var latencyTimeout: Double = 5
        /// 大量输出场景 1：一次粘贴多少字节。
        var pasteBytes: Int = 64 * 1024
        /// 大量输出场景 1：把窗口改到多少列。
        var heavyCols: Int = 400
        /// 大量输出场景 1：把窗口改到多少行。
        var heavyRows: Int = 120
        /// 大量输出场景 2：连续敲多少键。
        var heavyKeyCount: Int = 100
        /// 大量输出场景 3：连续改多少次窗口尺寸。
        var resizeStormCount: Int = 20
        /// 大量输出场景 2：两键之间的间隔（秒）。
        var heavyKeyInterval: Double = 0.005
        /// 采样内存的间隔（秒）。
        var memorySampleInterval: Double = 0.1
        /// 可选的真 agent 大量输出场景，最多等多少秒。
        var agentHeavySeconds: Double = 90

        static var standard: Options { Options() }
    }

    /// 一次测量的全部数字。
    struct Report {
        var sessionName: String
        var terminalID: String
        /// 空闲时的流（终端没有新输出）。
        var idle: TerminalStreamMetrics
        /// 逐键输入时的流。
        var active: TerminalStreamMetrics
        /// 输入到「收到字节」的延迟（毫秒）。
        var streamLatency: TerminalLatencyStats
        /// 输入到「画面上出现」的延迟（毫秒）。
        var renderLatency: TerminalLatencyStats
        /// 大量输出场景 1：一次大画面重绘（改窗口尺寸）。
        var resize: TerminalStreamMetrics
        /// 大量输出场景 2：大画面下连续敲键。
        var heavyKeys: TerminalStreamMetrics
        /// 大量输出场景 3：连续改尺寸（每次都整屏重绘）。
        var resizeStorm: TerminalStreamMetrics
        /// 大量输出场景 4：整屏重绘（清屏 + 终端重置）。
        var repaint: TerminalStreamMetrics
        /// 大量输出场景 5：大块粘贴。
        var paste: TerminalStreamMetrics
        /// 可选场景：真 agent 大量输出（没开就是 nil）。
        var agentHeavy: TerminalStreamMetrics?

        /// 基准进程（客户端）内存：起始 / 峰值 / 结束（字节）。
        var memoryBaseline: Int?
        var memoryPeak: Int?
        var memoryEnd: Int?
        /// 生产端（codex terminal 进程）内存：起始 / 峰值（KB，来自 ps 的 RSS）。
        var producerBaselineKB: Int?
        var producerPeakKB: Int?
        /// 大量输出场景的规模（写进报告，方便复算）。
        var pasteBytes: Int
        var heavyKeyCount: Int
        var resizeStormCount: Int
        /// 测量过程中的问题（探针没解析出来之类）。
        var notes: [String]

        /// 一行人话摘要，给检查输出与交付说明用。
        var summary: String {
            var lines: [String] = []
            lines.append("帧率：空闲 " + format(idle.framesPerSecond) + " 帧/秒；逐键输入 "
                + format(active.framesPerSecond) + " 帧/秒（" + format(active.bytesPerSecond / 1024)
                + " KB/秒，单帧平均 " + format(active.meanFrameBytes) + " 字节）")
            lines.append("输入到画面延迟：" + renderLatency.summary
                + "（其中流侧：收到含该输入的字节 " + streamLatency.summary + "）")
            lines.append("内存：基准进程 起始 " + ProcessMemory.megabytes(memoryBaseline)
                + " / 峰值 " + ProcessMemory.megabytes(memoryPeak)
                + " / 结束 " + ProcessMemory.megabytes(memoryEnd)
                + "；生产端 codex terminal " + producerText)
            lines.append("大量输出 1（改窗口尺寸触发整屏重绘）：" + resize.summary)
            lines.append("大量输出 2（大画面下连续敲 " + String(heavyKeyCount) + " 键）：" + heavyKeys.summary)
            lines.append("大量输出 3（连续改 " + String(resizeStormCount) + " 次窗口尺寸）：" + resizeStorm.summary)
            lines.append("大量输出 4（清屏 + 终端重置触发整屏重绘）：" + repaint.summary)
            lines.append("大量输出 5（大块粘贴 " + String(pasteBytes / 1024) + " KB）：" + paste.summary)
            if let agentHeavy {
                lines.append("大量输出 6（真 agent 跑 seq 1 20000）：" + agentHeavy.summary)
            }
            for note in notes {
                lines.append("注意：" + note)
            }
            return lines.joined(separator: "\n")
        }

        var producerText: String {
            guard let baseline = producerBaselineKB else { return "未知" }
            let peak = producerPeakKB ?? baseline
            return String(format: "%.1f MB → 峰值 %.1f MB", Double(baseline) / 1024, Double(peak) / 1024)
        }

        private func format(_ value: Double) -> String {
            String(format: "%.1f", value)
        }
    }

    /// 真依赖不在场时的跳过信号。
    struct PerfSkip: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    static func run(_ runner: CheckRunner) {
        checkMetricMath(runner)

        let client = CAOClient.fromEnvironment()
        do {
            _ = try client.health()
        } catch {
            runner.skip(
                "终端流性能基线：帧率、输入到画面的延迟、内存",
                "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + describe(error)
            )
            return
        }

        let options = Options.standard
        do {
            let report = try measure(client: client, options: options)
            runner.check("终端流性能基线：帧率、输入到画面的延迟、内存") {
                try validate(report)
                print(report.summary)
                writeJSON(report)
            }
        } catch let skip as PerfSkip {
            runner.skip("终端流性能基线：帧率、输入到画面的延迟、内存", skip.reason)
        } catch {
            runner.skip(
                "终端流性能基线：帧率、输入到画面的延迟、内存",
                "真链路没跑起来：" + describe(error)
            )
        }
    }

    // MARK: - 不依赖服务端的检查

    /// 统计量算得对不对：口径错了数字就没意义，先把这个守住。
    private static func checkMetricMath(_ runner: CheckRunner) {
        runner.check("性能基线：帧率与延迟统计口径正确") {
            let metrics = TerminalStreamMetrics(
                frameCount: 100,
                totalBytes: 10_000,
                duration: 2,
                maxFrameBytes: 400
            )
            try requireEqual(metrics.framesPerSecond, 50, "帧率")
            try requireEqual(metrics.bytesPerSecond, 5_000, "字节吞吐")
            try requireEqual(metrics.meanFrameBytes, 100, "单帧平均字节")

            let stats = TerminalLatencyStats(samples: [10, 20, 30, 40, 50])
            try requireEqual(stats.minimum, 10, "最小延迟")
            try requireEqual(stats.median, 30, "中位延迟")
            try requireEqual(stats.maximum, 50, "最大延迟")
            try requireEqual(stats.p95, 48, "p95 延迟")
        }
    }

    // MARK: - 真链路测量

    /// 跑一次完整测量。
    private static func measure(client: CAOClient, options: Options) throws -> Report {
        // 1. 选一个能用的 profile（真读服务端清单，不写死）。
        let catalog = CAOAgentCatalogClient(client: client)
        let profiles: [CAOAgentProfile]
        do {
            profiles = try catalog.fetchProfiles()
        } catch {
            throw PerfSkip("读不到真实 profile 清单：" + describe(error))
        }
        guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            throw PerfSkip("服务端一个 profile 都没有")
        }

        // 2. 建真 session（provider codex：本机的 codex CLI 是装好的）。
        let sessionName = "museloop-perf-"
            + String(ProcessInfo.processInfo.processIdentifier) + "-"
            + String(Int(Date().timeIntervalSince1970))
        let creator = CAOSessionCreator(client: client)
        let created: CAOCreatedSession
        do {
            created = try creator.create(
                CAOSessionCreateRequest(
                    agentProfile: profile.name,
                    provider: "codex",
                    sessionName: sessionName
                )
            )
        } catch {
            throw PerfSkip("建不出真 session：" + describe(error))
        }
        defer { deleteSession(client: client, sessionName: created.sessionName) }

        // 3. 连真终端 WebSocket，字节喂给真渲染器。
        let mirror = ScreenMirror(cols: 80, rows: 24)
        let probe = StreamProbe(mirror: mirror)
        let sessionBox = SessionBox()
        let streamClient = TerminalStreamClient(client: client)
        let streamTask = Task {
            do {
                try await streamClient.stream(
                    terminalID: created.terminalID,
                    onBytes: { probe.record($0) },
                    onSession: { sessionBox.store($0) }
                )
            } catch {
                probe.setError(describe(error))
            }
        }
        defer {
            sessionBox.session?.close()
            streamTask.cancel()
        }

        // 4. 等握手完成（拿到 session 才能发帧）。
        let handshakeDeadline = Date().addingTimeInterval(20)
        while sessionBox.session == nil, Date() < handshakeDeadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        guard let session = sessionBox.session else {
            throw PerfSkip("终端 WebSocket 没连上：" + (probe.error ?? "等不到握手完成"))
        }

        // 5. 等 agent 把初始画面画出来，再开始量。
        Thread.sleep(forTimeInterval: 3)

        // 内存采样器：全程按固定间隔采，峰值就是峰值。
        let sampler = MemorySampler(interval: options.memorySampleInterval)
        sampler.start()
        defer { sampler.stop() }
        let memoryBaseline = ProcessMemory.footprintBytes()
        let producerBaselineKB = producerMemoryKB(terminalID: created.terminalID)

        // 6. 空闲阶段：终端没有新输出时的帧率。
        let idleStart = probe.mark()
        let idleStartTime = probe.markTime()
        Thread.sleep(forTimeInterval: options.idleSeconds)
        let idle = probe.metrics(from: idleStart, since: idleStartTime)

        // 7. 逐键输入阶段：连续敲键，量活跃时的帧率与字节吞吐。
        let activeStart = probe.mark()
        let activeStartTime = probe.markTime()
        for index in 0..<options.keyCount {
            session.sendInput(String(Character(UnicodeScalar(97 + index % 26)!)))
            Thread.sleep(forTimeInterval: options.keyInterval)
        }
        Thread.sleep(forTimeInterval: 1)
        let active = probe.metrics(from: activeStart, since: activeStartTime)

        // 8. 输入到画面的延迟：每个探针送一个独一无二的字符，
        //    量「送出去」到「字节里出现」「画面上出现」各花了多久。
        var notes: [String] = []
        let markers = Self.probeMarkers
        var renderLatencies: [Double] = []
        var streamLatencies: [Double] = []
        for index in 0..<min(options.latencyProbes, markers.count) {
            let marker = markers[index]
            let bytes = Array(marker.utf8)
            let sentAt = Date().timeIntervalSince1970
            probe.addPending(id: index, bytes: bytes, sentAt: sentAt)
            session.sendInput(marker)
            let deadline = Date().addingTimeInterval(options.latencyTimeout)
            while Date() < deadline {
                if let render = probe.renderLatency(id: index), let stream = probe.streamLatency(id: index) {
                    renderLatencies.append(render)
                    streamLatencies.append(stream)
                    break
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
            if renderLatencies.count <= index {
                notes.append("探针「" + marker + "」在 " + String(Int(options.latencyTimeout))
                    + " 秒内没解析出来（真终端没回显这个字符）")
            }
            Thread.sleep(forTimeInterval: 0.1)
        }

        // 9. 大量输出场景 1：把窗口改大，让 agent 重绘整屏。
        //
        // 这是可控的大输出源：屏幕越大，一次重绘的字节越多。
        // 镜像端要跟着改尺寸，否则渲染出来的画面与服务端对不上。
        let resizeStart = probe.mark()
        let resizeStartTime = probe.markTime()
        mirror.resize(cols: options.heavyCols, rows: options.heavyRows)
        session.sendResize(rows: options.heavyRows, cols: options.heavyCols)
        Thread.sleep(forTimeInterval: 3)
        let resize = probe.metrics(from: resizeStart, since: resizeStartTime)

        // 10. 大量输出场景 2：大画面下连续敲键，每一键都要重绘。
        //
        // 必须在输入框还有余量的时候量：codex 的输入框有长度上限，填满之后按键不再回显，
        // 那时量到的就不是「按键的重绘成本」了（实测踩过，所以粘贴那一段放在最后做）。
        let heavyStart = probe.mark()
        let heavyStartTime = probe.markTime()
        for index in 0..<options.heavyKeyCount {
            session.sendInput(String(Character(UnicodeScalar(97 + index % 26)!)))
            Thread.sleep(forTimeInterval: options.heavyKeyInterval)
        }
        Thread.sleep(forTimeInterval: 2)
        let heavyKeys = probe.metrics(from: heavyStart, since: heavyStartTime)

        // 11. 大量输出场景 3：连续改窗口尺寸，每次都整屏重绘。
        //
        // 这是最可控的大输出源：与服务端和 agent 的行为无关，纯粹由画面大小决定。
        let stormStart = probe.mark()
        let stormStartTime = probe.markTime()
        for index in 0..<options.resizeStormCount {
            let cols = index % 2 == 0 ? options.heavyCols : 80
            let rows = index % 2 == 0 ? options.heavyRows : 24
            mirror.resize(cols: cols, rows: rows)
            session.sendResize(rows: rows, cols: cols)
            Thread.sleep(forTimeInterval: 0.2)
        }
        Thread.sleep(forTimeInterval: 1)
        let resizeStorm = probe.metrics(from: stormStart, since: stormStartTime)

        // 12. 大量输出场景 4：清屏与终端重置，强制 agent 重画整屏。
        //
        // Ctrl+L 是清屏，ESC c 是终端完全重置：这两个是全屏重绘里最重的两种，
        // 用来量「一次整屏重绘到底有多少字节」。
        let clearStart = probe.mark()
        let clearStartTime = probe.markTime()
        session.sendInput("\u{0C}")
        Thread.sleep(forTimeInterval: 2)
        session.sendInput("\u{1B}c")
        Thread.sleep(forTimeInterval: 2)
        let repaint = probe.metrics(from: clearStart, since: clearStartTime)

        // 13. 大量输出场景 5：一次粘贴一大块。
        //
        // 实测结论（记在这里，别再重复踩）：codex 的输入框有长度上限，
        // 粘贴超过上限的部分会被丢掉，所以「一次粘 64 KB」并不会换来 64 KB 的画面输出。
        let pasteStart = probe.mark()
        let pasteStartTime = probe.markTime()
        let pasteText = String(repeating: "museloop-perf-大量输出测试行\n", count: max(1, options.pasteBytes / 40))
        session.sendInput(pasteText)
        Thread.sleep(forTimeInterval: 3)
        let paste = probe.metrics(from: pasteStart, since: pasteStartTime)

        // 14. 可选的「真 agent 大量输出」：让 agent 真的跑一条输出很大的命令。
        //
        // 默认不做（要花模型调用，且各次输出量不可控），用 MUSELOOP_PERF_AGENT_HEAVY=1 打开。
        var agentHeavy: TerminalStreamMetrics?
        if ProcessInfo.processInfo.environment["MUSELOOP_PERF_AGENT_HEAVY"] == "1" {
            let agentStart = probe.mark()
            let agentStartTime = probe.markTime()
            // 文字与回车必须分两帧送、间隔约 2 秒（票 #13 的实测约束）。
            session.sendInput("请在终端里运行 seq 1 20000，把命令的输出原样打出来")
            Thread.sleep(forTimeInterval: 2)
            session.sendInput("\r")
            let agentDeadline = Date().addingTimeInterval(options.agentHeavySeconds)
            while Date() < agentDeadline {
                Thread.sleep(forTimeInterval: 0.2)
            }
            agentHeavy = probe.metrics(from: agentStart, since: agentStartTime)
        }
        let producerPeakKB = producerMemoryKB(terminalID: created.terminalID)
        let memoryEnd = ProcessMemory.footprintBytes()

        return Report(
            sessionName: created.sessionName,
            terminalID: created.terminalID,
            idle: idle,
            active: active,
            streamLatency: TerminalLatencyStats(samples: streamLatencies),
            renderLatency: TerminalLatencyStats(samples: renderLatencies),
            resize: resize,
            heavyKeys: heavyKeys,
            resizeStorm: resizeStorm,
            repaint: repaint,
            paste: paste,
            agentHeavy: agentHeavy,
            memoryBaseline: memoryBaseline,
            memoryPeak: sampler.peak,
            memoryEnd: memoryEnd,
            producerBaselineKB: producerBaselineKB,
            producerPeakKB: producerPeakKB,
            pasteBytes: options.pasteBytes,
            heavyKeyCount: options.heavyKeyCount,
            resizeStormCount: options.resizeStormCount,
            notes: notes
        )
    }

    /// 验收标准：三个数字都测到了，而且不像假数据。
    private static func validate(_ report: Report) throws {
        try require(report.active.frameCount > 0, "逐键输入阶段一帧都没收到")
        try require(report.active.framesPerSecond > 1, "逐键输入时的帧率只有 "
            + String(format: "%.2f", report.active.framesPerSecond) + " 帧/秒，不像真实终端流")
        try require(
            !report.renderLatency.samples.isEmpty,
            "没有测到任何「输入到画面」的延迟样本"
        )
        try require(
            report.renderLatency.median < 2_000,
            "输入到画面的中位延迟有 "
                + String(format: "%.0f", report.renderLatency.median) + " ms，太慢了"
        )
        try require(report.memoryPeak != nil, "没采到内存数据")
        try require(
            report.paste.totalBytes > 0 || report.heavyKeys.totalBytes > 0,
            "大量输出场景一个字节都没收到"
        )
    }

    /// 探针字符：十来个冷僻符号，画面上几乎不会出现，认准了就是它。
    private static let probeMarkers: [String] = [
        "Ω", "Δ", "Σ", "Θ", "Λ",
        "Ξ", "Π", "Φ", "Ψ", "Γ"
    ]

    // MARK: - 报告落盘

    /// 需要留档时用 MUSELOOP_PERF_JSON 指定路径，写一份 JSON。
    private static func writeJSON(_ report: Report) {
        guard let path = ProcessInfo.processInfo.environment["MUSELOOP_PERF_JSON"],
              !path.isEmpty else { return }
        var object: [String: Any] = [:]
        object["session"] = report.sessionName
        object["terminal_id"] = report.terminalID
        object["idle"] = metricsObject(report.idle)
        object["active"] = metricsObject(report.active)
        object["paste"] = metricsObject(report.paste)
        object["resize"] = metricsObject(report.resize)
        object["resize_storm"] = metricsObject(report.resizeStorm)
        object["repaint"] = metricsObject(report.repaint)
        if let agentHeavy = report.agentHeavy {
            object["agent_heavy"] = metricsObject(agentHeavy)
        }
        object["heavy_keys"] = metricsObject(report.heavyKeys)
        object["render_latency_ms"] = report.renderLatency.samples
        object["stream_latency_ms"] = streamLatencySamples(report)
        object["memory_baseline_bytes"] = report.memoryBaseline ?? NSNull()
        object["memory_peak_bytes"] = report.memoryPeak ?? NSNull()
        object["memory_end_bytes"] = report.memoryEnd ?? NSNull()
        object["producer_baseline_kb"] = report.producerBaselineKB ?? NSNull()
        object["producer_peak_kb"] = report.producerPeakKB ?? NSNull()
        object["notes"] = report.notes
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]) else {
            return
        }
        try? data.write(to: URL(fileURLWithPath: path))
        print("      · 报告已写到 " + path)
    }

    private static func metricsObject(_ metrics: TerminalStreamMetrics) -> [String: Any] {
        [
            "frames": metrics.frameCount,
            "bytes": metrics.totalBytes,
            "seconds": metrics.duration,
            "frames_per_second": metrics.framesPerSecond,
            "bytes_per_second": metrics.bytesPerSecond,
            "mean_frame_bytes": metrics.meanFrameBytes,
            "max_frame_bytes": metrics.maxFrameBytes
        ]
    }

    private static func streamLatencySamples(_ report: Report) -> [Double] {
        report.streamLatency.samples
    }

    // MARK: - 辅助

    /// 生产端（codex terminal 进程）的常驻内存，单位 KB。
    ///
    /// 走真 herdr-core：按 CAO terminal id 的标签找到真 terminal，取它的进程号，
    /// 再用 ps 读真实 RSS。
    private static func producerMemoryKB(terminalID: String) -> Int? {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let terminals = try? client.terminalList(),
              let terminal = terminals.first(where: { $0.labels["cao.terminal_id"] == terminalID }),
              let pid = terminal.pid else {
            return nil
        }
        guard let result = try? Shell.run(
            "/bin/ps",
            arguments: ["-o", "rss=", "-p", String(pid)],
            workingDirectory: URL(fileURLWithPath: "/")
        ), result.exitCode == 0 else {
            return nil
        }
        return Int(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 建完用完的 session 要删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

/// 渲染镜像：用 SwiftTerm 头less 终端复刻 App 的渲染路径。
///
/// App 里画面是 SwiftTerm 的 TerminalView 画的；这里用同一套 SwiftTerm 内核，
/// 差别只是没有 NSView 包装，所以「输入到画面」的延迟里包含真实的渲染耗时。
final class ScreenMirror: @unchecked Sendable {
    private let headless: HeadlessTerminal
    private let lock = NSLock()

    init(cols: Int, rows: Int) {
        headless = HeadlessTerminal(
            queue: DispatchQueue(label: "museloop.perf.mirror"),
            onEnd: { _ in }
        )
        headless.terminal.resize(cols: cols, rows: rows)
    }

    /// 把一段 PTY 字节喂进渲染器。
    func feed(_ bytes: [UInt8]) {
        lock.lock()
        headless.dataReceived(slice: bytes[...])
        lock.unlock()
    }

    /// 改画面尺寸（服务端改了 PTY 尺寸，客户端这边也要跟着改）。
    func resize(cols: Int, rows: Int) {
        lock.lock()
        headless.terminal?.resize(cols: cols, rows: rows)
        lock.unlock()
    }

    /// 当前屏幕上的文字（可见区域逐行拼起来）。
    func screenText() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let terminal = headless.terminal else { return "" }
        var text = ""
        for row in 0..<terminal.rows {
            if let line = terminal.getLine(row: row) {
                text += line.translateToString(trimRight: true)
                text += "\n"
            }
        }
        return text
    }
}

/// 帧探针：收流线程写，测量线程读。
///
/// 它记三件事：帧数与字节数（算帧率）、探针字符在字节里出现的时刻（流侧延迟）、
/// 探针字符在画面上出现的时刻（画面侧延迟）。
final class StreamProbe: @unchecked Sendable {
    /// 待解析的探针。
    private struct Pending {
        let id: Int
        let bytes: [UInt8]
        let sentAt: TimeInterval
    }

    private let lock = NSLock()
    private let mirror: ScreenMirror
    private var frameTimes: [TimeInterval] = []
    private var frameSizes: [Int] = []
    private var pending: [Pending] = []
    private var streamLatencies: [Int: Double] = [:]
    private var renderLatencies: [Int: Double] = [:]
    private var failure = ""

    init(mirror: ScreenMirror) {
        self.mirror = mirror
    }

    /// 收到一帧。
    func record(_ bytes: [UInt8]) {
        let now = Date().timeIntervalSince1970
        // 先渲染：画面侧延迟要把渲染耗时算进去。
        mirror.feed(bytes)

        lock.lock()
        frameTimes.append(now)
        frameSizes.append(bytes.count)
        if !pending.isEmpty {
            let screen = mirror.screenText()
            var stillPending: [Pending] = []
            for probe in pending {
                if streamLatencies[probe.id] == nil, Self.contains(probe.bytes, in: bytes) {
                    streamLatencies[probe.id] = (now - probe.sentAt) * 1000
                }
                if renderLatencies[probe.id] == nil, screen.contains(Self.text(probe.bytes)) {
                    renderLatencies[probe.id] = (Date().timeIntervalSince1970 - probe.sentAt) * 1000
                }
                if streamLatencies[probe.id] == nil || renderLatencies[probe.id] == nil {
                    stillPending.append(probe)
                }
            }
            pending = stillPending
        }
        lock.unlock()
    }

    /// 登记一个探针（在送出输入之前调用）。
    func addPending(id: Int, bytes: [UInt8], sentAt: TimeInterval) {
        lock.lock()
        pending.append(Pending(id: id, bytes: bytes, sentAt: sentAt))
        lock.unlock()
    }

    /// 流侧延迟（毫秒）：字节里出现探针字符的时刻。
    func streamLatency(id: Int) -> Double? {
        lock.lock()
        defer { lock.unlock() }
        return streamLatencies[id]
    }

    /// 画面侧延迟（毫秒）：画面上出现探针字符的时刻。
    func renderLatency(id: Int) -> Double? {
        lock.lock()
        defer { lock.unlock() }
        return renderLatencies[id]
    }

    /// 记一个基准点，返回它对应的帧下标。
    func mark() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return frameTimes.count
    }

    /// 记一个基准点的墙钟时刻（用来算观察窗口有多长）。
    func markTime() -> TimeInterval {
        Date().timeIntervalSince1970
    }

    /// 从某个基准点算到现在的流指标。
    ///
    /// 时长用墙钟（基准点到此刻），不用「第一帧到最后一帧」：
    /// 没有新输出时后者会算成 0 秒，把观察窗口抹掉。
    func metrics(from index: Int, since start: TimeInterval) -> TerminalStreamMetrics {
        lock.lock()
        defer { lock.unlock() }
        let begin = min(index, frameTimes.count)
        let sizes = Array(frameSizes[begin...])
        let bytes = sizes.reduce(0, +)
        let duration = max(0, Date().timeIntervalSince1970 - start)
        return TerminalStreamMetrics(
            frameCount: sizes.count,
            totalBytes: bytes,
            duration: duration,
            maxFrameBytes: sizes.max() ?? 0
        )
    }

    /// 收流出错时记一笔。
    func setError(_ message: String) {
        lock.lock()
        failure = message
        lock.unlock()
    }

    var error: String? {
        lock.lock()
        defer { lock.unlock() }
        return failure.isEmpty ? nil : failure
    }

    /// 判断一段字节里有没有这个标记（只看这一帧，标记是单字符，够用）。
    private static func contains(_ needle: [UInt8], in haystack: [UInt8]) -> Bool {
        guard !needle.isEmpty, haystack.count >= needle.count else { return false }
        for start in 0...(haystack.count - needle.count) {
            if Array(haystack[start..<(start + needle.count)]) == needle { return true }
        }
        return false
    }

    private static func text(_ bytes: [UInt8]) -> String {
        String(decoding: bytes, as: UTF8.self)
    }
}

/// 内存采样器：按固定间隔采进程内存，记下峰值。
final class MemorySampler: @unchecked Sendable {
    private let interval: Double
    private let lock = NSLock()
    private var peakBytes: Int?
    private var running = false

    init(interval: Double) {
        self.interval = interval
    }

    func start() {
        lock.lock()
        running = true
        lock.unlock()
        let thread = Thread { [weak self] in
            while true {
                guard let self else { return }
                self.lock.lock()
                let alive = self.running
                self.lock.unlock()
                if !alive { return }
                if let bytes = ProcessMemory.footprintBytes() {
                    self.lock.lock()
                    if let current = self.peakBytes {
                        self.peakBytes = max(current, bytes)
                    } else {
                        self.peakBytes = bytes
                    }
                    self.lock.unlock()
                }
                Thread.sleep(forTimeInterval: self.interval)
            }
        }
        thread.name = "museloop.perf.memory"
        thread.start()
    }

    func stop() {
        lock.lock()
        running = false
        lock.unlock()
    }

    var peak: Int? {
        lock.lock()
        defer { lock.unlock() }
        return peakBytes
    }
}

/// 跨线程传连接的小口袋。
final class SessionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: TerminalStreamSession?

    func store(_ session: TerminalStreamSession) {
        lock.lock()
        storage = session
        lock.unlock()
    }

    var session: TerminalStreamSession? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
