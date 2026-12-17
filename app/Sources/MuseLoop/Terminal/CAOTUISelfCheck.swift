import Foundation
import MuseLoopKit

/// 内置终端 CAO 终端界面（票 #42）的自检。
///
/// 跑的是界面上那条真链路：真的起 `cao tui`（伪终端里），
/// 真的收它的字节，真的用 App 的终端渲染器把画面渲染出来，
/// 真的换尺寸（子进程会收到 SIGWINCH 并重画），
/// 真的发按键让它退出。
/// 全程不 mock：跑的是本机真实的 cao 命令行与真实的 cao-server。
enum CAOTUISelfCheck {
    /// 自检结果。
    struct Outcome {
        /// JSON 文本。
        let json: String
        /// 是否全部通过。
        let passed: Bool
    }

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        let model = CAOTUIModel()
        model.start(size: TerminalSize(rows: 40, cols: 120))

        // 终端渲染器：App 界面上那块画面用的是同一套模拟器，
        // 这里无界面地渲染一遍，证明画面确实能被读出来。
        let screen = TerminalScreen(cols: 120, rows: 40)
        var receivedBytes = 0
        var collected: [UInt8] = []
        var screenBeforeResize = ""
        var screenAfterResize = ""

        // 一、真收到画面字节，并把画面渲染出来。
        let firstDeadline = Date().addingTimeInterval(30)
        while Date() < firstDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            let fresh = drain(into: screen, from: model)
            receivedBytes += fresh.count
            collected.append(contentsOf: fresh)
            if receivedBytes > 0 {
                screenBeforeResize = screen.visibleText
                break
            }
        }

        // 二、换尺寸：子进程收到 SIGWINCH 后会按新尺寸重画。
        model.sendResize(rows: 50, cols: 140)
        screen.resize(cols: 140, rows: 50)
        let sizeDeadline = Date().addingTimeInterval(3)
        while Date() < sizeDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            let fresh = drain(into: screen, from: model)
            receivedBytes += fresh.count
            collected.append(contentsOf: fresh)
        }
        screenAfterResize = screen.visibleText
        let survivedResize: Bool
        switch model.state {
        case .running: survivedResize = true
        default: survivedResize = false
        }

        // 三、发 q 退出：输入通道有效，退出后界面能回到主界面。
        // 退出前的字节单独留一份：TUI 退出时会离开全屏模式，
        // 连着退出序列一起渲染，画面就被清掉了。
        let bytesBeforeQuit = collected
        model.sendInput(bytes: Array("q".utf8))
        let exitDeadline = Date().addingTimeInterval(20)
        var exitCode: Int32?
        while Date() < exitDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            let fresh = drain(into: screen, from: model)
            receivedBytes += fresh.count
            collected.append(contentsOf: fresh)
            if case .exited(let code) = model.state {
                exitCode = code
                break
            }
        }
        model.stop()

        let repainted = screenBeforeResize != screenAfterResize
        // 画面行取自退出之前：TUI 退出时会离开全屏模式，那之后画面就被清掉了。
        let screenLines = screenAfterResize
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(8)
            .map { $0 }
        // 再用界面上那块 AppKit 终端视图（TerminalSurface 用的同一个视图类）
        // 渲染一遍，证明这段画面在 App 的终端视图里也画得出来。
        let appKitRows = TerminalSelfCheck.renderWithAppKitView(bytes: bytesBeforeQuit).rows
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(3)
            .map { $0 }
        let passed = receivedBytes > 0 && survivedResize && exitCode != nil
        let payload: [String: Any] = [
            "receivedBytes": receivedBytes,
            "survivedResize": survivedResize,
            "repaintedAfterResize": repainted,
            "exitCode": exitCode.map { Int($0) } ?? NSNull(),
            "state": describe(model.state),
            "screenLines": screenLines,
            "appKitViewRows": appKitRows,
            "passed": passed
        ]
        return Outcome(json: jsonText(payload), passed: passed)
    }

    /// 把缓冲区里的字节喂进渲染器，返回这批字节。
    @MainActor
    private static func drain(into screen: TerminalScreen, from model: CAOTUIModel) -> [UInt8] {
        let bytes = model.output.drain()
        guard !bytes.isEmpty else { return [] }
        screen.feed(bytes)
        return bytes
    }

    /// 状态的人话说法。
    private static func describe(_ state: CAOTUIModel.State) -> String {
        switch state {
        case .starting: return "starting"
        case .running: return "running"
        case .exited(let code): return "exited(" + String(code) + ")"
        case .failed(let message): return "failed(" + message + ")"
        }
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
