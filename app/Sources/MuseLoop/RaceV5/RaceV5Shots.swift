import Foundation
import SwiftUI
import AppKit
import MuseLoopKit

/// v5 三栏 SOLO 的离屏截图入口（`--render-screens-v5 <输出目录>`）。
///
/// 数据全部来自本机真实 cao-server（会话列表、收件箱回执、终端实时流）；
/// 读不到就渲染空态，并在 index.md 里写清读的是什么、为什么空。
/// 主题只用旧 MuseLoop 的 Orchestrate 暗色/亮色两套（docs/DESIGN.md 第 2 节）。
@MainActor
enum RaceV5Shots {
    /// 渲染结果摘要。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 默认渲染宽度（点）。
    static let width: CGFloat = 1440
    /// 默认渲染高度（点）。
    static let height: CGFloat = 900
    /// 像素倍率（2 倍图）。
    static let scale: CGFloat = 2
    /// 窄窗口的尺寸。
    static let narrowSize = CGSize(width: 1100, height: 760)

    /// 一张截图。
    struct Shot {
        let fileName: String
        let title: String
        let dataNote: String
        let size: CGSize
        let view: AnyView
    }

    // MARK: - 入口

    /// 渲染全部界面，把 PNG 写进输出目录，再写一份 index.md。
    static func run(outputDirectory: URL) -> Summary {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        } catch {
            return Summary(json: "建不了输出目录：" + describe(error), succeeded: false)
        }

        let shots = buildShots()
        var rendered: [[String: Any]] = []
        var failures: [[String: Any]] = []

        for shot in shots {
            let url = outputDirectory.appendingPathComponent(shot.fileName + ".png")
            do {
                let size = try render(shot.view, size: shot.size, to: url)
                rendered.append([
                    "file": shot.fileName + ".png",
                    "title": shot.title,
                    "data": shot.dataNote,
                    "pixels": "\(size.width)x\(size.height)",
                    "bytes": size.bytes
                ])
                print("渲染 " + shot.fileName + ".png — " + shot.title)
            } catch {
                failures.append(["file": shot.fileName + ".png", "error": describe(error)])
                print("渲染失败 " + shot.fileName + ".png：" + describe(error))
            }
        }

        let index = indexMarkdown(shots: shots, rendered: rendered, failures: failures)
        let indexURL = outputDirectory.appendingPathComponent("index.md")
        try? index.write(to: indexURL, atomically: true, encoding: .utf8)

        print("截图目录：" + outputDirectory.path)
        let payload: [String: Any] = [
            "outputDirectory": outputDirectory.path,
            "index": indexURL.path,
            "renderedCount": rendered.count,
            "failedCount": failures.count,
            "screens": rendered,
            "failures": failures
        ]
        return Summary(json: jsonText(payload), succeeded: failures.isEmpty && !rendered.isEmpty)
    }

    // MARK: - 渲染

    private static func render(_ view: AnyView, size: CGSize, to url: URL) throws -> (width: Int, height: Int, bytes: Int) {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = scale
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            throw ShotError.renderFailed
        }
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw ShotError.encodeFailed
        }
        try png.write(to: url)
        return (bitmap.pixelsWide, bitmap.pixelsHigh, png.count)
    }

    // MARK: - 真实数据

    /// 从本机 cao-server 拼出这一屏要用的数据。
    private static func realData() -> (data: RaceV5Data, note: String) {
        let client = CAOSessionListClient()
        guard let snapshot = try? client.fetchSnapshot() else {
            return (
                RaceV5Data(
                    sessionTitle: "cao-museloop",
                    rows: [],
                    receipts: [],
                    terminal: nil,
                    emptyNote: "连不上本机 cao-server（127.0.0.1:9889），读到的是空态。"
                ),
                "空态（本机 cao-server 连不上）"
            )
        }

        let inbox = CAOInboxClient()
        var inboxByTerminal: [String: [CAOInboxMessage]] = [:]
        for terminal in snapshot.terminals {
            inboxByTerminal[terminal.id] = (try? inbox.fetchMessages(terminalID: terminal.id, limit: 40)) ?? []
        }

        // 左栏的行。
        var rows: [RaceV5Row] = []
        for terminal in snapshot.terminals {
            let messages = inboxByTerminal[terminal.id] ?? []
            let earliest = messages.compactMap { $0.createdAt }.min()
            let status: RaceV5Status
            switch terminal.status {
            case .waitingUserAnswer: status = .needsYou
            case .processing: status = .running
            case .completed: status = .toReview
            case .error: status = .failed
            case .stopped: status = .background
            case .idle: status = .idle
            case .unknown: status = .idle
            }
            let elapsed = elapsedText(since: earliest ?? lastActiveDate(terminal.lastActive))
            let waiting = status == .needsYou ? ("等你 " + elapsed) : nil
            var artifacts: [String] = []
            if terminal.pendingInboxCount > 0 {
                artifacts.append("回执")
            }
            rows.append(RaceV5Row(
                id: terminal.id,
                name: (terminal.description?.isEmpty == false ? terminal.description : nil) ?? terminal.agentProfile,
                profile: terminal.agentProfile,
                summary: summaryText(for: terminal),
                status: status,
                duration: elapsed,
                waiting: waiting,
                artifacts: artifacts,
                pinned: false
            ))
        }
        // 分组顺序在视图里排；这里按「等你 → 待你看 → 运行中 → 其它」排一下，
        // 让默认视图第一眼就是最需要处理的。
        rows.sort { lhs, rhs in
            let order: [RaceV5Status] = [.needsYou, .toReview, .running, .background, .failed, .idle]
            let li = order.firstIndex(of: lhs.status) ?? 9
            let ri = order.firstIndex(of: rhs.status) ?? 9
            if li != ri { return li < ri }
            return lhs.id < rhs.id
        }

        // 选中的会话：有待处理回执的排最前，否则第一个。
        let selected = rows.first(where: { !$0.artifacts.isEmpty }) ?? rows.first
        let selectedTerminal = selected.flatMap { row in snapshot.terminals.first { $0.id == row.id } }
        // 中栏是「会话级」的回执流：这个 session 里所有 worker 交回来的回执。
        let sessionName = selectedTerminal?.sessionName ?? snapshot.sessions.first?.name ?? ""
        let messages = snapshot.terminals
            .filter { $0.sessionName == sessionName }
            .flatMap { inboxByTerminal[$0.id] ?? [] }

        // 中栏：回执流（新的在前）。
        let receipts = buildReceipts(messages)

        // 右栏：worker 实时画面（真实终端流）。
        // 依次试几个 terminal，取第一个真的有画面的（否则右栏只能空着）。
        var terminalView: RaceV5Terminal?
        var candidates = snapshot.terminals.sorted { lhs, rhs in
            lhs.pendingInboxCount > rhs.pendingInboxCount
        }
        if let selectedTerminal, !candidates.contains(where: { $0.id == selectedTerminal.id }) {
            candidates.insert(selectedTerminal, at: 0)
        }
        // 屏幕内容优先从 herdr-core 的 terminal.read 读（真的那一屏），
        // 读不到再退回 cao-server 的终端 WebSocket 流。
        let hc = HCClient.fromEnvironment()
        let hcAddresses = hcTerminalAddresses()
        for candidate in candidates.prefix(4) {
            var lines: [String] = []
            var errorText: String?
            if let address = hcAddresses[candidate.id], let read = try? hc.terminalRead(address, lines: 24) {
                lines = read.text.split(separator: "\n", omittingEmptySubsequences: false)
                    .map(String.init)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                if lines.count > 22 { lines = Array(lines.suffix(22)) }
            }
            if lines.isEmpty {
                let capture = captureTerminal(terminalID: candidate.id, seconds: 2.0)
                lines = capture.lines
                errorText = capture.error
            }
            terminalView = RaceV5Terminal(
                id: candidate.id,
                provider: candidate.provider,
                model: candidate.model ?? "",
                lines: lines,
                error: errorText
            )
            if !lines.isEmpty { break }
        }

        let note = "真实数据（连本机 cao-server：session "
            + String(snapshot.sessions.count) + " 个、terminal "
            + String(snapshot.terminals.count) + " 个、回执 "
            + String(messages.count) + " 条）"

        return (
            RaceV5Data(
                sessionTitle: sessionName.isEmpty ? "MuseLoop" : sessionName,
                rows: rows,
                receipts: receipts,
                terminal: terminalView,
                emptyNote: nil
            ),
            note
        )
    }

    /// 回执流：最新 3 条单独列出来，更早的折叠成一行「已完成 N 步」。
    private static func buildReceipts(_ messages: [CAOInboxMessage]) -> [RaceV5Receipt] {
        let sorted = messages.sorted { ($0.createdAt ?? Date.distantPast) > ($1.createdAt ?? Date.distantPast) }
        guard !sorted.isEmpty else { return [] }
        let head = sorted.prefix(3)
        let tail = sorted.dropFirst(3)

        var result: [RaceV5Receipt] = head.map { message in
            RaceV5Receipt(
                id: message.id,
                kind: .receipt,
                title: titleText(message.message),
                body: bodyText(message.message),
                time: timeText(message.createdAt),
                artifacts: ["回执"],
                collapsedSteps: 0,
                collapsedDuration: "",
                expanded: false,
                children: []
            )
        }
        if !tail.isEmpty {
            let times = tail.compactMap { $0.createdAt }.sorted()
            let span: String
            if let first = times.first, let last = times.last, last > first {
                span = "用时 " + elapsedText(since: first, until: last)
            } else {
                span = ""
            }
            result.append(RaceV5Receipt(
                id: "collapsed",
                kind: .receipt,
                title: "",
                body: "",
                time: timeText(times.last),
                artifacts: [],
                collapsedSteps: tail.count,
                collapsedDuration: span,
                expanded: false,
                children: tail.map { message in
                    RaceV5Receipt(
                        id: message.id,
                        kind: .receipt,
                        title: titleText(message.message),
                        body: "",
                        time: timeText(message.createdAt),
                        artifacts: [],
                        collapsedSteps: 0,
                        collapsedDuration: "",
                        expanded: false,
                        children: []
                    )
                }
            ))
        }
        return result
    }

    /// 抓一段真实终端流，还原成纯文本行。
    private static func captureTerminal(terminalID: String, seconds: Double) -> (lines: [String], error: String?) {
        let box = TerminalByteBox()
        let client = TerminalStreamClient()
        let task = Task.detached {
            do {
                try await client.stream(terminalID: terminalID) { chunk in
                    box.append(chunk)
                }
            } catch is CancellationError {
                box.setError("已经取消")
            } catch {
                box.setError(raceV5Describe(error))
            }
        }
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline && box.isEmpty {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        task.cancel()
        let bytes = box.bytes
        let rendered = PlainTextTerminalRenderer.render(bytes)
        var lines = rendered.lines
        if lines.count > 40 {
            lines = Array(lines.suffix(40))
        }
        return (lines, box.error)
    }

    /// CAO terminal id → herdr-core 的 terminal 地址（读不出就是空表）。
    private static func hcTerminalAddresses() -> [String: String] {
        let model = SessionListModel()
        model.refresh()
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline, model.snapshot == nil && model.errorMessage == nil {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        var result: [String: String] = [:]
        for terminal in model.map?.terminals ?? [] {
            if let address = terminal.hcAddress {
                result[terminal.id] = address
            }
        }
        return result
    }

    // MARK: - 截图清单

    private static func buildShots() -> [Shot] {
        let (real, note) = realData()
        let dark = RaceV5Theme.dark
        let light = RaceV5Theme.light
        let full = CGSize(width: width, height: height)
        var shots: [Shot] = []

        // 1. 默认态（真数据，左右两栏都展开）。
        shots.append(Shot(
            fileName: "01-default-dark",
            title: "默认态：真数据 · 三栏都展开 · 暗色",
            dataNote: note,
            size: full,
            view: AnyView(RaceV5Shell(data: real, theme: dark, leftExpanded: true, rightExpanded: true))
        ))

        // 2. 有数据态：同一份真数据，把「已完成 N 步」那组展开。
        var expandedData = real
        expandedData.receipts = expandedData.receipts.map { receipt in
            guard receipt.collapsedSteps > 0 else { return receipt }
            return RaceV5Receipt(
                id: receipt.id,
                kind: receipt.kind,
                title: receipt.title,
                body: receipt.body,
                time: receipt.time,
                artifacts: receipt.artifacts,
                collapsedSteps: receipt.collapsedSteps,
                collapsedDuration: receipt.collapsedDuration,
                expanded: true,
                children: receipt.children
            )
        }
        shots.append(Shot(
            fileName: "02-data-expanded",
            title: "有数据态：真数据 · 折叠的完成步骤展开 · 暗色",
            dataNote: note,
            size: full,
            view: AnyView(RaceV5Shell(data: expandedData, theme: dark, leftExpanded: true, rightExpanded: true))
        ))

        // 3. 空态（三栏都没有数据时的样子）。
        let empty = RaceV5Data(
            sessionTitle: "cao-museloop",
            rows: [],
            receipts: [],
            terminal: nil,
            emptyNote: "本机 cao-server 上没有会话。这一张是空态渲染（同一套 View，数据换成空）。"
        )
        shots.append(Shot(
            fileName: "03-empty-state",
            title: "空态：三栏都没有数据 · 暗色",
            dataNote: "空态渲染（同一套 View，数据换成空；真机上现在是有数据的）",
            size: full,
            view: AnyView(RaceV5Shell(data: empty, theme: dark, leftExpanded: true, rightExpanded: true))
        ))

        // 4. 窄窗口 1100×760：右栏自动收起，中央回执流变大。
        shots.append(Shot(
            fileName: "04-narrow-1100x760",
            title: "窄窗口 1100×760：右栏自动收起 · 暗色",
            dataNote: note,
            size: narrowSize,
            view: AnyView(RaceV5Shell(data: real, theme: dark, leftExpanded: true, rightExpanded: false))
        ))

        // 5. 浅色主题。
        shots.append(Shot(
            fileName: "05-light-theme",
            title: "浅色主题：真数据 · 三栏都展开",
            dataNote: note,
            size: full,
            view: AnyView(RaceV5Shell(data: real, theme: light, leftExpanded: true, rightExpanded: true))
        ))

        // 6. 左栏折叠：中央回执流占满整窗。
        shots.append(Shot(
            fileName: "06-left-collapsed",
            title: "左栏折叠：中央回执流占满 · 暗色",
            dataNote: note,
            size: full,
            view: AnyView(RaceV5Shell(data: real, theme: dark, leftExpanded: false, rightExpanded: true))
        ))

        return shots
    }

    // MARK: - 文本工具

    private static func summaryText(for terminal: CAOTerminalSummary) -> String {
        if let model = terminal.model, !model.isEmpty { return model }
        return terminal.windowName ?? terminal.provider
    }

    private static func titleText(_ message: String) -> String {
        let first = message.split(separator: "\n").first.map(String.init) ?? message
        return first.count > 42 ? String(first.prefix(42)) + "…" : first
    }

    private static func bodyText(_ message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 220 ? String(trimmed.prefix(220)) + "…" : trimmed
    }

    private static func timeText(_ date: Date?) -> String {
        guard let date else { return "--:--" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    /// 一段时长写成「12m」/「1h05m」。
    private static func elapsedText(since start: Date?, until end: Date? = nil) -> String {
        guard let start else { return "--" }
        let end = end ?? Date()
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        if seconds < 60 { return String(seconds) + "s" }
        let minutes = seconds / 60
        if minutes < 60 { return String(minutes) + "m" }
        return String(minutes / 60) + "h" + String(format: "%02d", minutes % 60) + "m"
    }

    private static func lastActiveDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    // MARK: - index.md

    private static func indexMarkdown(
        shots: [Shot],
        rendered: [[String: Any]],
        failures: [[String: Any]]
    ) -> String {
        var lines: [String] = []
        lines.append("# v5 三栏 SOLO · 截图索引")
        lines.append("")
        lines.append("渲染方式：`--render-screens-v5 <目录>`，SwiftUI `ImageRenderer` 离屏渲染，")
        lines.append("1440×900 点、2 倍像素（2880×1800 像素）；窄窗口那张是 1100×760 点。")
        lines.append("")
        lines.append("数据来源：本机 cao-server（127.0.0.1:9889）——会话/terminal 列表、收件箱回执、终端实时流。")
        lines.append("主题：旧 MuseLoop 的 Orchestrate 暗色与亮色两套（docs/DESIGN.md 第 2 节）。")
        lines.append("")
        lines.append("| 文件 | 界面 | 数据 | 像素 |")
        lines.append("| --- | --- | --- | --- |")
        for shot in shots {
            let file = shot.fileName + ".png"
            let row = rendered.first { ($0["file"] as? String) == file }
            let pixels = (row?["pixels"] as? String) ?? "渲染失败"
            lines.append("| `" + file + "` | " + shot.title + " | " + shot.dataNote + " | " + pixels + " |")
        }
        lines.append("")
        lines.append("已知限制：")
        lines.append("")
        lines.append("- 右栏是终端实时流的纯文本还原（MuseLoopKit 的 PlainTextTerminalRenderer），")
        lines.append("  全屏 TUI（带光标定位的 agent 界面）还原不出位置，显示的是纯命令行文本。")
        lines.append("- 行里的「已运行时长」按该 terminal 最早一条回执的时间算起；")
        lines.append("  最早的回执在 cao-server 落库之后才有，所以这个数比真实启动时间略小。")
        if !failures.isEmpty {
            lines.append("")
            lines.append("渲染失败的：")
            for failure in failures {
                lines.append("- `" + String(describing: failure["file"] ?? "") + "`："
                    + String(describing: failure["error"] ?? ""))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - 小工具

    enum ShotError: Error {
        case renderFailed
        case encodeFailed
    }

    private static func describe(_ error: Error) -> String {
        if let cao = error as? CAOError { return cao.description }
        if let operation = error as? OperationError { return operation.description }
        return String(describing: error)
    }

    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

/// 线程安全的字节盒子：终端流在后台线程回调，渲染在主线程读。
final class TerminalByteBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UInt8] = []
    private var errorText: String?

    var bytes: [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return storage.isEmpty
    }

    var error: String? {
        lock.lock()
        defer { lock.unlock() }
        return errorText
    }

    func append(_ chunk: [UInt8]) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(contentsOf: chunk)
    }

    func setError(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        errorText = text
    }
}

/// 文件级（不在主 actor 上）的错误说明函数：终端流的回调在后台线程上，
/// 那里不能碰 @MainActor 的静态方法。
private func raceV5Describe(_ error: Error) -> String {
    if let cao = error as? CAOError { return cao.description }
    if let operation = error as? OperationError { return operation.description }
    return String(describing: error)
}
