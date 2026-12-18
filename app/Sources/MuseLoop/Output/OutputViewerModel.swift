import AppKit
import Foundation
import Combine
import MuseLoopKit

/// 输出查看器的数据源（票 #16）。
///
/// 界面上的两块内容：
/// - 原始输出 / 最近回复：走 GET /terminals/{id}/output（mode=full / mode=last）；
/// - 指定范围的历史：走 GET /terminals/{id}/output/range（offset / length）。
///
/// 大输出不卡死的两道防线：
/// 1. 网络请求放在后台线程，主线程只收结果；
/// 2. 显示时只留尾部一段窗口（OutputDisplayWindow），整段文字仍然留着，
///    要看更早的内容用范围读取。
@MainActor
final class OutputViewerModel: ObservableObject {
    /// 界面状态。
    enum State: Equatable {
        /// 还没读。
        case idle
        /// 正在读。
        case loading
        /// 读到了。
        case loaded
        /// 读失败，带上原因。
        case failed(String)
    }

    /// 当前状态。
    @Published private(set) var state: State = .idle
    /// 读到的原始内容（未经裁剪、不去控制码）。
    @Published private(set) var rawText: String = ""
    /// 服务端回的模式。
    @Published private(set) var serverMode: String = CAOTerminalOutputMode.full.rawValue
    /// 当前显示的模式。
    @Published private(set) var mode: CAOTerminalOutputMode = .full
    /// 显示窗口（尾部若干字节）。
    @Published private(set) var window: OutputDisplayWindow = OutputDisplayWindow(
        text: "", totalBytes: 0, shownBytes: 0, droppedBytes: 0
    )
    /// 范围读取的起始偏移（字节）。
    @Published var rangeOffset: Int = 0
    /// 范围读取的长度（字节）。
    @Published var rangeLength: Int = 64 * 1024
    /// 范围读取到的内容。
    @Published private(set) var rangeText: String = ""
    /// 范围内容来自哪儿（界面上要说清楚）。
    @Published private(set) var rangeSource: String = ""
    /// 范围读取失败时的原因。
    @Published private(set) var rangeError: String?
    /// 显示时是否去掉 ANSI 控制码。
    @Published var stripsANSI: Bool = true
    /// 显示窗口最多留多少字节。
    @Published var maxDisplayBytes: Int = OutputDisplay.defaultMaxBytes

    /// 要看的 terminal。
    let terminalID: String

    private let reader: CAOOutputReader
    private let logger: Logger

    init(
        terminalID: String,
        reader: CAOOutputReader = CAOOutputReader(),
        logger: Logger = .shared
    ) {
        self.terminalID = terminalID
        self.reader = reader
        self.logger = logger
    }

    /// 界面上显示的文字：按开关去掉控制码，再取尾部窗口。
    var displayText: String {
        let base = stripsANSI ? OutputDisplay.strippingANSI(rawText) : rawText
        return OutputDisplay.makeWindow(from: base, maxBytes: maxDisplayBytes).text
    }

    /// 界面上显示的窗口说明。
    var windowSummary: String {
        let base = stripsANSI ? OutputDisplay.strippingANSI(rawText) : rawText
        return OutputDisplay.makeWindow(from: base, maxBytes: maxDisplayBytes).summaryText
    }

    /// 读一次输出。
    func load(mode: CAOTerminalOutputMode? = nil) {
        if let mode { self.mode = mode }
        let terminalID = self.terminalID
        let reader = self.reader
        let mode = self.mode
        state = .loading
        rangeError = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            let started = Date()
            do {
                let payload = try reader.fetchOutput(terminalID: terminalID, mode: mode)
                let elapsed = Date().timeIntervalSince(started)
                await MainActor.run {
                    self?.apply(payload: payload, elapsed: elapsed)
                }
            } catch {
                let text = Self.describe(error)
                await MainActor.run {
                    self?.state = .failed(text)
                }
            }
        }
    }

    /// 读一段指定范围。
    ///
    /// 服务端返回空内容时（例如这个 terminal 没有落日志文件），
    /// 退回到本地切片：拿已经读到的原始输出按同样的偏移与长度切一段，
    /// 这样「指定范围」在两种情况下都能看到东西，界面上会说明来源。
    func loadRange() {
        let terminalID = self.terminalID
        let reader = self.reader
        let offset = max(0, rangeOffset)
        let length = rangeLength
        let localText = rawText
        rangeError = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let range = try reader.fetchRange(
                    terminalID: terminalID,
                    offset: offset,
                    length: length
                )
                if !range.data.isEmpty {
                    await MainActor.run {
                        self?.rangeText = range.data
                        self?.rangeSource = L10n.s("Server range read: offset ") + String(range.offset)
                            + L10n.s(", read ") + range.byteCount.formatted(.number) + L10n.s(" bytes")
                    }
                    return
                }
                // 服务端没有这段日志：本地切一段（数据仍然来自服务端读到的输出）。
                let sliced = OutputDisplay.slice(from: localText, offset: offset, length: length)
                await MainActor.run {
                    self?.rangeText = sliced
                    self?.rangeSource = L10n.s("The server has no log file for this terminal, so the slice is taken locally from the output that was read: ")
                        + L10n.s("Offset ") + offset.formatted(.number) + L10n.s(",  #2") + sliced.utf8.count.formatted(.number) + L10n.s(" bytes")
                }
            } catch {
                let text = Self.describe(error)
                await MainActor.run {
                    self?.rangeText = ""
                    self?.rangeSource = ""
                    self?.rangeError = text
                }
            }
        }
    }

    /// 把读到的内容写进剪贴板。
    @discardableResult
    func copyToPasteboard() -> Bool {
        let text = stripsANSI ? OutputDisplay.strippingANSI(rawText) : rawText
        guard !text.isEmpty else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return true
    }

    /// 收到一次成功读取。
    private func apply(payload: CAOOutputPayload, elapsed: Double) {
        rawText = payload.output
        serverMode = payload.mode
        state = .loaded
        logger.log(
            .info,
            "output.viewer.loaded",
            L10n.s("Read the terminal output"),
            fields: [
                "subject": terminalID,
                "mode": payload.mode,
                "bytes": String(payload.byteCount),
                "ms": String(Int(elapsed * 1000))
            ]
        )
    }

    /// 把错误翻成人话。
    nonisolated static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
