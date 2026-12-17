import Foundation
import MuseLoopKit

/// 终端自检的共用工具（票 #53）。
///
/// 票 #53 要修的问题：两条终端检查（--terminal-input-check / --terminal-reconnect-check）
/// 以前断言「agent 那一刻有没有吐字」，于是红不红取决于 agent 的输出时机。
/// 这里提供三类不依赖 agent 语义的证据：
/// 1. **就绪信号**：OSC 7501 状态上报（agent 自己说 working / idle / done）或首个输出字节；
/// 2. **送达证据**：连接管家数出来的「已经真正送出去的控制帧数」；
/// 3. **服务端画面**：从 herdr-core 读真屏幕，证明字节真的写进了 PTY 并被终端渲染出来。
enum TerminalSelfCheckSupport {
    // MARK: - 就绪信号

    /// 一条就绪信号。
    struct Ready {
        /// 信号来源："osc7501"（收到状态上报）或 "first-output"（收到首个输出字节）；没有就是空串。
        var signal: String
        /// 收到的 OSC 7501 状态词（working / idle / done …）。
        var states: [String]
        /// 等了多久（秒）。
        var seconds: Double
    }

    /// 终端就绪：等 OSC 7501 状态上报，或等首个输出字节。
    ///
    /// 这两个信号都不需要 agent「干活」：状态上报是 agent 自己说的状态，
    /// 首个输出是终端画出来第一屏。拿到就能确定「这个终端已经在跑了」。
    static func waitForReady(
        coordinator: TerminalStreamCoordinator,
        accumulated: () -> [UInt8],
        timeout: Double
    ) -> Ready {
        let start = Date()
        let deadline = start.addingTimeInterval(timeout)
        while Date() < deadline {
            let bytes = accumulated()
            let states = oscStates(in: bytes)
            if !states.isEmpty {
                return Ready(signal: "osc7501", states: states, seconds: Date().timeIntervalSince(start))
            }
            if coordinator.receivedByteCount > 0 {
                return Ready(signal: "first-output", states: states, seconds: Date().timeIntervalSince(start))
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return Ready(signal: "", states: oscStates(in: accumulated()), seconds: Date().timeIntervalSince(start))
    }

    /// 从字节里扫出 OSC 7501 状态上报里的状态词。
    ///
    /// 格式（真流里抓到的原文）：ESC ] 7501 ; state=working:app=codex BEL。
    static func oscStates(in bytes: [UInt8]) -> [String] {
        let text = String(decoding: bytes, as: UTF8.self)
        var result: [String] = []
        var cursor = text.startIndex
        while let marker = text.range(of: "7501;", range: cursor ..< text.endIndex) {
            cursor = marker.upperBound
            guard let key = text.range(of: "state=", range: cursor ..< text.endIndex) else { continue }
            var value = ""
            var index = key.upperBound
            while index < text.endIndex {
                let character = text[index]
                if character == ":" || character == ";" || character == "\u{07}"
                    || character == "\u{1B}" || character == "\n" || character == "\r" {
                    break
                }
                value.append(character)
                index = text.index(after: index)
            }
            if !value.isEmpty { result.append(value) }
        }
        return result
    }

    // MARK: - 服务端真实状态

    /// 服务端上这个 terminal 的地址（真 herdr-core）。
    static func serverAddress(terminalID: String) -> String? {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let terminals = try? client.terminalList(),
              let terminal = terminals.first(where: { $0.labels["cao.terminal_id"] == terminalID }) else {
            return nil
        }
        return terminal.address
    }

    /// 读服务端上这个 terminal 的真实屏幕（真 herdr-core 的 terminal.read）。
    ///
    /// 拿不到就是空串：读不到屏幕不等于检查失败，调用方自己决定这条算不算证据。
    static func serverScreen(terminalID: String) -> String {
        guard let address = serverAddress(terminalID: terminalID) else { return "" }
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let result = try? client.terminalRead(address) else { return "" }
        return result.text
    }

    /// 服务端上这个 terminal 的真实尺寸（真 herdr-core 的 terminal.list）。
    static func serverSize(terminalID: String) -> (cols: Int, rows: Int)? {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let terminals = try? client.terminalList(),
              let terminal = terminals.first(where: { $0.labels["cao.terminal_id"] == terminalID }),
              let cols = terminal.cols,
              let rows = terminal.rows else {
            return nil
        }
        return (cols, rows)
    }

    /// 服务端上这个 terminal 的 agent 状态词（OSC 7501 上报来的，hc 那边存下来了）。
    static func serverAgentState(terminalID: String) -> String {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let terminals = try? client.terminalList(),
              let terminal = terminals.first(where: { $0.labels["cao.terminal_id"] == terminalID }),
              let state = terminal.agentState else {
            return ""
        }
        return state
    }

    // MARK: - 通用工具

    /// 等一个条件成立（用主线程 run loop 等：模型是 @MainActor）。
    static func waitUntil(timeout: Double, condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    /// 判断一段文字里有没有这个字符串。
    static func contains(_ text: String, _ needle: String) -> Bool {
        !needle.isEmpty && text.contains(needle)
    }
}
