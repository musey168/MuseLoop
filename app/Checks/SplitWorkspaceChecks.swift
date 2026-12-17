import Foundation
import AppKit
import MuseLoopKit

/// 票 #15 的检查：分屏工作区。
///
/// 纯逻辑的检查不依赖服务端；
/// 真链路的检查自己建两个 CAO session（夹具自己建自己删，名字带进程号），
/// 连两个真的终端 WebSocket，收真的字节，喂给真的画面宿主，
/// 然后真切布局、真改尺寸。
/// 真依赖不在场时显式 skip，不记成失败。
struct SplitWorkspaceChecks {
    static func run(_ runner: CheckRunner) {
        checkPaneCountGrowth(runner)
        checkShrinkKeepsFocused(runner)
        checkClosePaneCollapses(runner)
        checkRetainTerminals(runner)
        // 真链路的检查要占住主线程（画面宿主是主线程上的对象）。
        MainActor.assumeIsolated {
            runLiveChecks(runner)
        }
    }

    // MARK: - 纯逻辑

    /// 分屏打开：自动开第二格。
    private static func checkPaneCountGrowth(_ runner: CheckRunner) {
        runner.check("分屏布局：分屏打开会自动开第二格") {
            var layout = SplitLayout.openInFocused(.empty, "terminal-a")
            layout = SplitLayout.openInSplit(layout, "terminal-b")
            try requireEqual(layout.count, .two, "格数")
            try requireEqual(layout.panes.count, 2, "格子数量")
            try requireEqual(layout.panes[0], "terminal-a", "第 1 格")
            try requireEqual(layout.panes[1], "terminal-b", "第 2 格")
            try requireEqual(layout.focused, 1, "焦点格")
        }
    }

    /// 缩到一格：保留正在用的那一格。
    private static func checkShrinkKeepsFocused(_ runner: CheckRunner) {
        runner.check("分屏布局：缩到一格时保留正在用的那一格") {
            var layout = SplitLayout.openInFocused(.empty, "terminal-a")
            layout = SplitLayout.openInSplit(layout, "terminal-b")
            layout = SplitLayout.setPaneCount(layout, .one)
            try requireEqual(layout.count, .one, "格数")
            try requireEqual(layout.panes[0], "terminal-b", "留下来的那一格")
        }
    }

    /// 关掉一格：只剩一格有内容时收拢成单屏。
    private static func checkClosePaneCollapses(_ runner: CheckRunner) {
        runner.check("分屏布局：关掉一格会收拢层级") {
            var layout = SplitLayout.openInFocused(.empty, "terminal-a")
            layout = SplitLayout.openInSplit(layout, "terminal-b")
            layout = SplitLayout.closePane(layout, 1)
            try requireEqual(layout.count, .one, "关掉一格后的格数")
            try requireEqual(layout.panes[0], "terminal-a", "留下来的那一格")
        }
    }

    /// terminal 不在了：那一格清空。
    private static func checkRetainTerminals(_ runner: CheckRunner) {
        runner.check("分屏布局：terminal 没了就清掉那一格") {
            var layout = SplitLayout.openInFocused(.empty, "terminal-a")
            layout = SplitLayout.openInSplit(layout, "terminal-b")
            layout = SplitLayout.retainTerminals(layout, ["terminal-a"])
            try requireEqual(layout.panes[0], "terminal-a", "还在的那一格")
            try requireEqual(layout.panes[1], nil, "没了的那一格")
        }
    }

    // MARK: - 真链路

    /// 真链路：两个自己的 session、两个真的终端流、两块真的画面。
    @MainActor
    private static func runLiveChecks(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        guard (try? client.health()) != nil else {
            let reason = "cao-server 连不上（" + client.baseURL.absoluteString + "）"
            runner.skip("分屏：两个 terminal 同屏都有内容", reason)
            runner.skip("分屏：切换布局后回滚内容不丢", reason)
            runner.skip("分屏：布局变化后终端尺寸同步", reason)
            return
        }

        // 1. 建两个自己的 session（夹具自己建自己删）。
        let catalog = CAOAgentCatalogClient(client: client)
        let creator = CAOSessionCreator(client: client)
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        var created: [CAOCreatedSession] = []
        do {
            let profiles = try catalog.fetchProfiles()
            guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
                let reason = "服务端一个 profile 都没有"
                runner.skip("分屏：两个 terminal 同屏都有内容", reason)
                runner.skip("分屏：切换布局后回滚内容不丢", reason)
                runner.skip("分屏：布局变化后终端尺寸同步", reason)
                return
            }
            for suffix in ["a", "b"] {
                created.append(try creator.create(
                    CAOSessionCreateRequest(
                        agentProfile: profile.name,
                        provider: "codex",
                        sessionName: "museloop-split-" + pid + "-" + suffix
                    )
                ))
            }
        } catch {
            cleanup(client: client, sessions: created)
            let reason = "建不出自己的 session：" + describe(error)
            runner.skip("分屏：两个 terminal 同屏都有内容", reason)
            runner.skip("分屏：切换布局后回滚内容不丢", reason)
            runner.skip("分屏：布局变化后终端尺寸同步", reason)
            return
        }
        defer { cleanup(client: client, sessions: created) }

        // 2. 连两个真的终端 WebSocket。
        let streamClient = TerminalStreamClient(client: client)
        var sinks: [ByteSink] = []
        var boxes: [SessionBox] = []
        var tasks: [Task<Void, Never>] = []
        for session in created {
            let sink = ByteSink()
            let box = SessionBox()
            sinks.append(sink)
            boxes.append(box)
            // 收流放在后台（不能占住主线程：主线程要画画面）。
            let task = Task.detached {
                do {
                    try await streamClient.stream(
                        terminalID: session.terminalID,
                        onBytes: { bytes in sink.append(bytes) },
                        onSession: { opened in box.store(opened) }
                    )
                } catch {
                    sink.setError(describe(error))
                }
            }
            tasks.append(task)
        }
        defer {
            for box in boxes { box.session?.close() }
            for task in tasks { task.cancel() }
        }

        // 3. 等两个都收到真字节。
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            if sinks.allSatisfy({ $0.bytes.count > 0 }) { break }
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard sinks.allSatisfy({ $0.bytes.count > 0 }) else {
            let reason = "两个终端都没收到字节：" + sinks.map { $0.error ?? "空" }.joined(separator: " / ")
            runner.skip("分屏：两个 terminal 同屏都有内容", reason)
            runner.skip("分屏：切换布局后回滚内容不丢", reason)
            runner.skip("分屏：布局变化后终端尺寸同步", reason)
            return
        }

        // 4. 两块画面：各挂一个容器，把收到的字节喂进去。
        let pool = TerminalHostPool()
        var hosts: [TerminalHost] = []
        var containers: [NSView] = []
        for (index, session) in created.enumerated() {
            let host = pool.host(for: session.terminalID)
            let sink = sinks[index]
            host.pendingBytes = { sink.drain() }
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
            host.attach(to: container)
            hosts.append(host)
            containers.append(container)
        }

        // 画面要先量出尺寸才有内容可画（SwiftTerm 的第一次布局在下一轮消息循环里），
        // 尺寸没出来之前喂进去的字节会被丢掉，所以这里等它量好再喂。
        for (index, host) in hosts.enumerated() {
            let container = containers[index]
            let sizeDeadline = Date().addingTimeInterval(15)
            while Date() < sizeDeadline {
                container.layoutSubtreeIfNeeded()
                host.sync()
                let size = host.screenSize
                if size.cols >= 8, size.rows >= 3 { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            host.sync()
        }

        // 5. 验收标准 1：两个 terminal 同屏都有内容。
        //
        // 画面是边收边画的：这里再等一小会儿，让两块画面都把收到的字节画出来。
        let contentDeadline = Date().addingTimeInterval(15)
        while Date() < contentDeadline {
            for host in hosts { host.sync() }
            let first = hosts[0].visibleText().joined(separator: "\n")
            let second = hosts[1].visibleText().joined(separator: "\n")
            if !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !second.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                break
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        let firstText = hosts[0].visibleText().joined(separator: "\n")
        let secondText = hosts[1].visibleText().joined(separator: "\n")
        runner.check("分屏：两个 terminal 同屏都有内容") {
            try require(
                !firstText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "第一格画面是空的（这个 terminal 共收到 " + String(sinks[0].totalBytes) + " 字节）"
            )
            try require(
                !secondText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                "第二格画面是空的（这个 terminal 共收到 " + String(sinks[1].totalBytes) + " 字节）"
            )
            print("      · 两格都有内容：第一格 " + String(firstText.count) + " 字，第二格 " + String(secondText.count) + " 字")
        }

        // 6. 验收标准 2：切换布局后回滚内容不丢。
        //
        // 两部分证据：
        // a) 真终端：切布局前后画面都还有内容、画面宿主没换；
        // b) 一块专门喂固定字节的画面（滚动回滚的探针）：
        //    切布局前后滚动回滚里的历史行一字不差。
        let keptBefore = hosts.map { $0.retainedText().joined(separator: "\n") }
        let historyBefore = hosts.map { $0.historyText() }
        var layout = SplitLayout.openInFocused(.empty, created[0].terminalID)
        layout = SplitLayout.openInSplit(layout, created[1].terminalID)
        // 缩到一格：第二格从屏幕上摘下来（画面不销毁）。
        layout = SplitLayout.setPaneCount(layout, .one)
        hosts[1].detach()
        // 再回到两格：第二格挂回原来的画面。
        layout = SplitLayout.setPaneCount(layout, .two)
        hosts[1].attach(to: containers[1])
        hosts[1].sync()
        let keptAfter = hosts.map { $0.retainedText().joined(separator: "\n") }
        let historyAfter = hosts.map { $0.historyText() }

        // 探针画面：喂固定的一批行，把屏幕滚出历史来。
        let probe = pool.host(for: "museloop-split-probe")
        var probeBytes: [UInt8] = []
        for line in 0..<200 {
            probeBytes.append(contentsOf: Array(("MUSELOOP_SCROLLBACK_LINE_" + String(line) + "\r\n").utf8))
        }
        var probeRemaining = probeBytes
        probe.pendingBytes = {
            let out = probeRemaining
            probeRemaining = []
            return out
        }
        let probeContainer = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        probe.attach(to: probeContainer)
        let probeSizeDeadline = Date().addingTimeInterval(15)
        while Date() < probeSizeDeadline {
            probeContainer.layoutSubtreeIfNeeded()
            probe.sync()
            if probe.screenSize.cols >= 8, probe.screenSize.rows >= 3 { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        probe.sync()
        let probeHistoryBefore = probe.historyText()
        // 模拟切布局：这一格从屏幕上摘下来，再挂回新的一格。
        probe.detach()
        let probeContainerAfter = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        probe.attach(to: probeContainerAfter)
        probe.sync()
        let probeHistoryAfter = probe.historyText()

        runner.check("分屏：切换布局后回滚内容不丢") {
            try requireEqual(layout.count, .two, "切回两格后的格数")
            // 画面宿主没换：换宿主就等于换了一块新屏幕，历史内容自然没了。
            for (index, session) in created.enumerated() {
                try require(
                    pool.host(for: session.terminalID) === hosts[index],
                    "第 " + String(index + 1) + " 格换了新的画面宿主"
                )
            }
            for index in keptBefore.indices {
                try require(
                    !keptBefore[index].isEmpty,
                    "切布局前第 " + String(index + 1) + " 格就没有内容"
                )
                try require(
                    !keptAfter[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "切布局后第 " + String(index + 1) + " 格的画面空了"
                )
            }
            // 滚动回滚里的历史行只能往后加：切布局以后前面的行必须一字不差。
            for index in historyBefore.indices {
                let before = historyBefore[index]
                let after = Array(historyAfter[index].prefix(before.count))
                try requireEqual(after, before, "第 " + String(index + 1) + " 格的回滚历史")
            }
            // 探针画面：固定字节喂出来的滚动回滚，切布局以后一行都不能少。
            try require(
                probeHistoryBefore.count >= 100,
                "探针画面没造出滚动回滚（历史行只有 " + String(probeHistoryBefore.count) + " 行）"
            )
            try requireEqual(
                Array(probeHistoryAfter.prefix(probeHistoryBefore.count)),
                probeHistoryBefore,
                "探针画面的滚动回滚"
            )
            try require(
                probeHistoryAfter.joined(separator: "\n").contains("MUSELOOP_SCROLLBACK_LINE_0"),
                "探针画面的第一行回滚内容不见了"
            )
            print("      · 2 格 → 1 格 → 2 格之后，两格还是原来那块画面、内容都还在；"
                + "探针画面的回滚历史 " + String(probeHistoryBefore.count) + " 行 → "
                + String(probeHistoryAfter.count) + " 行，一行没少")
        }

        // 7. 验收标准 3：布局变化后终端尺寸同步。
        //
        // 做法：把画面容器的尺寸改掉（这就是布局变化），宿主上报新尺寸，
        // 我们把尺寸帧发给服务端，再读服务端（真 herdr-core）上的尺寸核对。
        var reported: (cols: Int, rows: Int)?
        hosts[0].onSizeChange = { rows, cols in
            reported = (cols, rows)
            boxes[0].session?.sendResize(rows: rows, cols: cols)
        }
        containers[0].frame = NSRect(x: 0, y: 0, width: 900, height: 520)
        containers[0].layoutSubtreeIfNeeded()
        hosts[0].sync()
        let sizeDeadline = Date().addingTimeInterval(20)
        var serverSize: (cols: Int, rows: Int)?
        while Date() < sizeDeadline {
            serverSize = readServerSize(terminalID: created[0].terminalID)
            if let reported, let serverSize,
               serverSize.cols == reported.cols, serverSize.rows == reported.rows {
                break
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        runner.check("分屏：布局变化后终端尺寸同步") {
            guard let reported else {
                throw CheckFailure("画面尺寸变了，但没有上报新尺寸")
            }
            try require(
                reported.cols > 8 && reported.rows > 3,
                "上报的尺寸不对：" + String(reported.cols) + "×" + String(reported.rows)
            )
            guard let serverSize else {
                throw CheckFailure("读不到服务端上的终端尺寸（herdr-core 没报这个 terminal）")
            }
            try requireEqual(serverSize.cols, reported.cols, "服务端上的列数")
            try requireEqual(serverSize.rows, reported.rows, "服务端上的行数")
            print("      · 画面改成 900×520 之后，服务端尺寸变成 "
                + String(serverSize.cols) + "×" + String(serverSize.rows))
        }
    }

    // MARK: - 辅助

    /// 读服务端（真 herdr-core）上这个 terminal 的尺寸。
    private static func readServerSize(terminalID: String) -> (cols: Int, rows: Int)? {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let terminals = try? client.terminalList() else { return nil }
        guard let terminal = terminals.first(where: { $0.labels["cao.terminal_id"] == terminalID }),
              let cols = terminal.cols,
              let rows = terminal.rows else {
            return nil
        }
        return (cols, rows)
    }

    /// 建完用完的 session 要删掉，不给别人的 CAO 留垃圾。
    private static func cleanup(client: CAOClient, sessions: [CAOCreatedSession]) {
        for session in sessions where !session.sessionName.isEmpty {
            _ = try? client.request(method: "DELETE", path: "/sessions/" + session.sessionName)
        }
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// 跨线程收字节的小口袋。
    final class ByteSink: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [UInt8] = []
        private var received: Int = 0
        private var failure = ""

        func append(_ bytes: [UInt8]) {
            lock.lock()
            storage.append(contentsOf: bytes)
            received += bytes.count
            lock.unlock()
        }

        func setError(_ message: String) {
            lock.lock()
            failure = message
            lock.unlock()
        }

        var bytes: [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }

        /// 一共收到过多少字节（取走之后也记着）。
        var totalBytes: Int {
            lock.lock()
            defer { lock.unlock() }
            return received
        }

        /// 取走还没喂进画面的字节。
        func drain() -> [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            let out = storage
            storage.removeAll(keepingCapacity: true)
            return out
        }

        var error: String? {
            lock.lock()
            defer { lock.unlock() }
            return failure.isEmpty ? nil : failure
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
}
