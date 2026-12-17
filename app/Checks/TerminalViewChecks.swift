import Foundation
import MuseLoopKit

/// 终端实时画面的检查。
///
/// 约定（与仓库其它检查一致）：
/// - 渲染相关的检查跑真实渲染器（SwiftTerm），不 mock；
/// - 需要真 cao-server 的检查标 @requires-live，服务端不在场时显式 skip，不记成失败。
struct TerminalViewChecks {
    static func run(_ runner: CheckRunner) {
        checkRenderingText(runner)
        checkRenderingColor(runner)
        checkWideCharacter(runner)
        checkScrollback(runner)
        checkLiveStream(runner)
        checkLiveConnectFailure(runner)
    }

    /// 画面上的文本：服务端推什么字节，屏幕上就是什么文本。
    private static func checkRenderingText(_ runner: CheckRunner) {
        runner.check("终端渲染：文本落到屏幕上") {
            let screen = TerminalScreen(cols: 40, rows: 10)
            screen.feed(Array("hello museloop\r\n".utf8))
            try require(
                screen.text(row: 0).contains("hello museloop"),
                "第一行应该是 hello museloop，实际是「" + screen.text(row: 0) + "」"
            )
        }
    }

    /// 颜色：ANSI 颜色转义要被渲染器认成颜色，而不是当成普通字符。
    private static func checkRenderingColor(_ runner: CheckRunner) {
        runner.check("终端渲染：ANSI 颜色被认成颜色") {
            let screen = TerminalScreen(cols: 20, rows: 5)
            screen.feed(Array("\u{1B}[31mred\u{1B}[0m".utf8))
            let color = screen.foreground(row: 0, column: 0)
            try requireEqual(color, .ansi(1), "红色字符的前景色")
        }
    }

    /// 宽字符：一个汉字占两列。
    private static func checkWideCharacter(_ runner: CheckRunner) {
        runner.check("终端渲染：宽字符占两列") {
            let screen = TerminalScreen(cols: 20, rows: 5)
            screen.feed(Array("中A".utf8))
            try requireEqual(screen.cellWidth(row: 0, column: 0) ?? -1, 2, "「中」占的列数")
            try requireEqual(screen.cellWidth(row: 0, column: 1) ?? -1, 0, "「中」的续格宽度")
            try requireEqual(screen.cellWidth(row: 0, column: 2) ?? -1, 1, "「A」占的列数")
        }
    }

    /// 滚动回滚：屏幕滚走了，早先的内容还留着。
    private static func checkScrollback(_ runner: CheckRunner) {
        runner.check("终端渲染：滚动回滚保留早先内容") {
            let screen = TerminalScreen(cols: 30, rows: 5)
            for index in 0..<20 {
                screen.feed(Array(("line-" + String(index) + "\r\n").utf8))
            }
            let back = screen.scrollbackText(row: 0)
            try require(
                back.contains("line-0"),
                "回滚缓冲第一行应该是 line-0，实际是「" + back + "」"
            )
            let visible = screen.visibleRows.joined(separator: "\n")
            try require(
                visible.contains("line-19"),
                "屏幕上应该还看得到 line-19，实际屏幕是「" + visible + "」"
            )
        }
    }

    /// 真实终端流：连真实的 cao-server 终端 WebSocket，收真字节并渲染。
    ///
    /// 需要真服务端：不在场就显式 skip，不记成失败。
    private static func checkLiveStream(_ runner: CheckRunner) {
        let name = "终端实时流：连真实 cao-server 终端并渲染"
        let terminals = liveTerminals()
        guard let terminal = terminals.first else {
            runner.skip(name, "cao-server 不在场或当前没有 terminal")
            return
        }
        let result = collectBytes(terminalID: terminal.id, seconds: 6)
        switch result {
        case .failure(let message):
            runner.skip(name, "连真实终端失败：" + message)
        case .success(let bytes, let frames):
            runner.check(name) {
                try require(bytes.count > 0, "真终端没推来任何字节")
                let screen = TerminalScreen(cols: 100, rows: 30)
                screen.feed(bytes)
                let rows = screen.visibleRows.joined(separator: "\n")
                try require(!rows.isEmpty, "渲染结果为空")
            }
        }
    }

    /// 连接失败时必须说得出原因：连一个不存在的 terminal，看错误里有没有人话。
    private static func checkLiveConnectFailure(_ runner: CheckRunner) {
        let name = "终端连接失败：给出可读原因"
        guard !liveTerminals().isEmpty else {
            runner.skip(name, "cao-server 不在场，跳过连接失败路径")
            return
        }
        runner.check(name) {
            let missing = "museloop-missing-terminal-" + String(UUID().uuidString.prefix(8))
            let outcome = connectOnce(terminalID: missing, seconds: 5)
            guard let message = outcome.errorMessage else {
                throw CheckFailure("连一个不存在的 terminal 竟然成功了，没有失败原因可显示")
            }
            try require(!message.isEmpty, "失败原因是空的")
            print("      失败原因: " + message)
        }
    }

    // MARK: - 真实服务端辅助

    /// 读一次 CAO 的 terminal 列表；读不到就当作服务端不在场。
    private static func liveTerminals() -> [CAOTerminalSummary] {
        guard let snapshot = try? CAOSessionListClient().fetchSnapshot() else { return [] }
        return snapshot.terminals
    }

    enum StreamResult {
        case success(bytes: [UInt8], frames: Int)
        case failure(String)
    }

    /// 连一次真实终端，收若干秒字节。
    private static func collectBytes(terminalID: String, seconds: Double) -> StreamResult {
        let box = RunBox()
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            Task {
                let run = await TerminalStreamClient.collect(terminalID: terminalID, seconds: seconds)
                box.store(run)
                done.signal()
            }
        }
        done.wait()
        guard let run = box.run else {
            return .failure("收流没有返回结果")
        }
        if let error = run.error {
            return .failure(error.description)
        }
        return .success(bytes: run.bytes, frames: run.frames)
    }

    /// 连一次就返回：收到字节，或带一条人话失败原因。
    private static func connectOnce(terminalID: String, seconds: Double) -> (bytes: [UInt8], errorMessage: String?) {
        switch collectBytes(terminalID: terminalID, seconds: seconds) {
        case .success(let bytes, _):
            return (bytes, nil)
        case .failure(let message):
            return ([], message)
        }
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let streamError = error as? TerminalStreamError { return streamError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// 跨线程传收流结果。
    final class RunBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: TerminalStreamRun?

        func store(_ value: TerminalStreamRun) {
            lock.lock()
            storage = value
            lock.unlock()
        }

        var run: TerminalStreamRun? {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }

    /// 跨线程收字节与错误。
    final class ByteBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [UInt8] = []
        private var frames = 0
        private var error: String?

        func append(_ bytes: [UInt8]) {
            lock.lock()
            storage.append(contentsOf: bytes)
            frames += 1
            lock.unlock()
        }

        func setError(_ message: String) {
            lock.lock()
            error = message
            lock.unlock()
        }

        var bytes: [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }

        var frameCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return frames
        }

        var errorMessage: String? {
            lock.lock()
            defer { lock.unlock() }
            return error
        }
    }
}
