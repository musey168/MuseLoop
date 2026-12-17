import Foundation
import AppKit
import SwiftTerm
import MuseLoopKit

/// 终端实时画面的无界面自检。
///
/// 跑的是真链路：真 cao-server、真终端 WebSocket、真字节流。
/// 然后用两套渲染器各渲染一遍：
/// - SwiftTerm 的终端模拟器本体（MuseLoopKit 的 TerminalScreen），给出文本与颜色；
/// - App 界面上真正用的 AppKit 终端视图（SwiftTerm 的 TerminalView），给出可见行与宽字符宽度。
enum TerminalSelfCheck {
    /// 收流的结果。
    struct Collected {
        var terminalID: String = ""
        var bytes: [UInt8] = []
        var frames: Int = 0
        var streamError: String = ""
        var stage: String = "stream"
    }

    /// 第一步：连真实终端，收若干秒真实字节，并用模拟器渲染一遍。
    static func collect(terminalID: String?, seconds: Double = 6) async -> Collected {
        var targetID = terminalID ?? ""
        if targetID.isEmpty {
            do {
                let snapshot = try CAOSessionListClient().fetchSnapshot()
                targetID = snapshot.terminals.first?.id ?? ""
            } catch {
                var result = Collected()
                result.stage = "list"
                result.streamError = SessionListErrorText.describe(error)
                return result
            }
        }
        var collected = Collected()
        collected.terminalID = targetID
        guard !targetID.isEmpty else {
            collected.stage = "list"
            collected.streamError = "cao-server 上一个 terminal 都没有，先建一个再跑终端自检"
            return collected
        }

        let run = await TerminalStreamClient.collect(terminalID: targetID, seconds: seconds)
        collected.bytes = run.bytes
        collected.frames = run.frames
        if let error = run.error {
            collected.streamError = error.description
        }
        return collected
    }

    /// 第二步：用界面上那块 AppKit 终端视图渲染同一批字节，拿可见行快照。
    ///
    /// AppKit 的视图必须在主线程上创建，所以这一步由调用方在主线程上跑。
    @MainActor
    static func renderWithAppKitView(bytes: [UInt8]) -> (rows: [String], widths: [Int], error: String) {
        var rows: [String] = []
        var widths: [Int] = []
        let view = TerminalView(
            frame: NSRect(x: 0, y: 0, width: 1000, height: 600),
            font: NSFont(name: "Menlo", size: 13)
        )
        view.feed(byteArray: bytes[...])
        let snapshot = view.terminalStateSnapshot()
        rows = snapshot.visibleRows.map { $0.text }
        if let first = snapshot.visibleRows.first {
            widths = first.cellWidths
        }
        return (rows, widths, "")
    }

    /// 用界面上那块 AppKit 终端视图验宽字符：一个汉字占两列。
    ///
    /// 返回 (是否正确, 说明)。
    @MainActor
    static func verifyWideCharInAppKitView() -> (ok: Bool, detail: String) {
        let view = TerminalView(
            frame: NSRect(x: 0, y: 0, width: 800, height: 400),
            font: NSFont(name: "Menlo", size: 13)
        )
        view.feed(byteArray: Array("中A".utf8)[...])
        let snapshot = view.terminalStateSnapshot()
        guard let first = snapshot.visibleRows.first else {
            return (false, "AppKit 终端视图没有给出可见行")
        }
        let widths = first.cellWidths
        let wide = widths.first ?? 0
        let narrow = widths.count > 2 ? widths[2] : 0
        let ok = wide == 2 && narrow == 1
        return (ok, "宽字符宽度 " + String(wide) + "，下一个字符宽度 " + String(narrow))
    }

    /// 用界面上真正的数据源跑一遍：TerminalDetailModel 连流、切状态、收字节。
    ///
    /// 必须在主线程上跑（模型是 @MainActor），期间要转主线程的 run loop，
    /// 否则模型的状态更新没人处理。
    @MainActor
    static func runModelCheck(terminalID: String, seconds: Double) -> (state: String, bytes: Int, error: String) {
        let model = TerminalDetailModel(terminalID: terminalID)
        model.start()
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        model.stop()
        var state = "unknown"
        var message = ""
        switch model.state {
        case .connecting:
            state = "connecting"
        case .streaming:
            state = "streaming"
        case .reconnecting(let attempt, let delay):
            state = "reconnecting"
            message = "第 " + String(attempt) + " 次重连，等 "
                + String(format: "%.1f", delay) + " 秒"
        case .failed(let text):
            state = "failed"
            message = text
        }
        return (state, model.output.totalBytes, message)
    }

    /// 把收集结果与渲染结果拼成一份 JSON 输出。
    static func report(
        collected: Collected,
        screen: TerminalScreen,
        viewRows: [String],
        viewWidths: [Int],
        viewError: String,
        wideChar: (ok: Bool, detail: String),
        model: (state: String, bytes: Int, error: String)
    ) -> (json: String, ok: Bool) {
        let hasContent = screen.visibleRows.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let payload: [String: Any] = [
            "ok": collected.bytes.count > 0 && hasContent,
            "terminalId": collected.terminalID,
            "bytes": collected.bytes.count,
            "frames": collected.frames,
            "stage": collected.stage,
            "streamError": collected.streamError,
            "viewError": viewError,
            "modelState": model.state,
            "modelBytes": model.bytes,
            "modelError": model.error,
            "wideCharOk": wideChar.ok,
            "wideCharDetail": wideChar.detail,
            "screenRows": screen.visibleRows,
            "viewRows": viewRows,
            "viewCellWidths": viewWidths
        ]
        return (SelfCheckReport.terminalJSON(payload), (payload["ok"] as? Bool) == true)
    }
}

/// 收字节的小口袋：WebSocket 回调在后台线程上写。
final class ByteCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UInt8] = []
    private var frameCount = 0

    func append(_ bytes: [UInt8]) {
        lock.lock()
        storage.append(contentsOf: bytes)
        frameCount += 1
        lock.unlock()
    }

    var bytes: [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var frames: Int {
        lock.lock()
        defer { lock.unlock() }
        return frameCount
    }
}

/// 把错误翻成人话（自检输出里用）。
enum SessionListErrorText {
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
