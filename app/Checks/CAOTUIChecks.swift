import Foundation
import MuseLoopKit

/// 票 #42 的检查：内置终端里的 CAO 终端界面（`cao tui`）。
///
/// 跑的是真东西：本机真实的 `cao` 命令行、真实的 cao-server、真实的伪终端。
/// 不 mock：连字节都是 TUI 自己吐出来的。
enum CAOTUIChecks {
    /// 跑这一组检查。
    static func run(_ runner: CheckRunner) {
        // 真实依赖：CAO 命令行与 cao-server 都在场才跑，跑不了就显式跳过。
        guard let executable = CAOTUIProcess.locateExecutable() else {
            let reason = "本机没有 CAO 命令行（PATH 与常见安装位置里都找不到 cao）"
            runner.skip("cao tui 可执行文件找得到", reason)
            runner.skip("cao tui 在伪终端里起来并画出画面", reason)
            runner.skip("cao tui 换尺寸之后还在跑", reason)
            runner.skip("cao tui 收到按键后自己退出", reason)
            return
        }
        let client = CAOClient.fromEnvironment()
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }
        if let serverDown {
            runner.skip("cao tui 可执行文件找得到", serverDown)
            runner.skip("cao tui 在伪终端里起来并画出画面", serverDown)
            runner.skip("cao tui 换尺寸之后还在跑", serverDown)
            runner.skip("cao tui 收到按键后自己退出", serverDown)
            return
        }

        runner.check("cao tui 可执行文件找得到") {
            try require(FileManager.default.isExecutableFile(atPath: executable), "找到的 cao 不可执行：" + executable)
        }

        runner.check("cao tui 在伪终端里起来并画出画面") {
            let session = try startTUI(rows: 40, cols: 120)
            defer { session.cleanUp() }
            try require(
                session.collector.waitForBytes(atLeast: 200, timeout: 30),
                "30 秒内没有收到 cao tui 的画面字节"
            )
            let text = session.collector.text
            try require(
                !text.contains("0x0 area"),
                "cao tui 报终端尺寸是 0x0，说明尺寸没有送到子进程"
            )
            try require(
                text.contains(altScreenEnter),
                "画面里没有全屏切换序列，不像是终端界面在画"
            )
        }

        runner.check("cao tui 换尺寸之后还在跑") {
            let session = try startTUI(rows: 40, cols: 120)
            defer { session.cleanUp() }
            try require(
                session.collector.waitForBytes(atLeast: 200, timeout: 30),
                "30 秒内没有收到 cao tui 的画面字节"
            )
            session.process.resize(rows: 50, cols: 140)
            Thread.sleep(forTimeInterval: 2)
            try require(
                session.process.status == .running,
                "换尺寸之后进程状态不是 running：" + String(describing: session.process.status)
            )
        }

        runner.check("cao tui 收到按键后自己退出") {
            let session = try startTUI(rows: 40, cols: 120)
            defer { session.cleanUp() }
            try require(
                session.collector.waitForBytes(atLeast: 200, timeout: 30),
                "30 秒内没有收到 cao tui 的画面字节"
            )
            // TUI 的退出键就是 q（见 CAO 的 tui 源码）。
            session.process.send(bytes: Array("q".utf8))
            guard let code = session.collector.waitForExit(timeout: 20) else {
                throw CheckFailure("发了 q 之后 20 秒内没有退出")
            }
            try require(code == 0, "退出码不是 0：" + String(code))
        }
    }

    // MARK: - 内部实现

    /// 进入全屏的转义序列（终端界面开始画整屏时发的）。
    private static let altScreenEnter = "\u{1B}[?1049h"

    /// 一次真实的 `cao tui` 运行。
    private struct TUISession {
        let process: CAOTUIProcess
        let collector: TUICollector

        /// 收尾：进程还在就结束它，不给本机留后台进程。
        func cleanUp() {
            process.terminate()
        }
    }

    /// 起一次 `cao tui`。
    private static func startTUI(rows: Int, cols: Int) throws -> TUISession {
        let collector = TUICollector()
        let process = CAOTUIProcess()
        process.onBytes = { bytes in collector.append(bytes) }
        process.onExit = { code in collector.exited(code) }
        try process.start(rows: rows, cols: cols)
        return TUISession(process: process, collector: collector)
    }

    /// 收字节与退出码的盒子（跨线程）。
    private final class TUICollector: @unchecked Sendable {
        private let condition = NSCondition()
        private var buffer = Data()
        private var exitCode: Int32?

        func append(_ bytes: [UInt8]) {
            condition.lock()
            buffer.append(contentsOf: bytes)
            condition.broadcast()
            condition.unlock()
        }

        func exited(_ code: Int32) {
            condition.lock()
            exitCode = code
            condition.broadcast()
            condition.unlock()
        }

        /// 累计收到的字节数。
        var totalBytes: Int {
            condition.lock()
            defer { condition.unlock() }
            return buffer.count
        }

        /// 收到的原始文本（非法字节按替换字符处理）。
        var text: String {
            condition.lock()
            let data = buffer
            condition.unlock()
            return String(decoding: data, as: UTF8.self)
        }

        /// 等到字节数够了为止。
        func waitForBytes(atLeast minimum: Int, timeout: TimeInterval) -> Bool {
            let deadline = Date().addingTimeInterval(timeout)
            condition.lock()
            while buffer.count < minimum {
                if !condition.wait(until: deadline) {
                    break
                }
            }
            let reached = buffer.count >= minimum
            condition.unlock()
            return reached
        }

        /// 等进程退出，等到退出码。
        func waitForExit(timeout: TimeInterval) -> Int32? {
            let deadline = Date().addingTimeInterval(timeout)
            condition.lock()
            while exitCode == nil {
                if !condition.wait(until: deadline) {
                    break
                }
            }
            let code = exitCode
            condition.unlock()
            return code
        }
    }
}
