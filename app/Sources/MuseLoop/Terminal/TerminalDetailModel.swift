import Foundation
import Combine
import MuseLoopKit

/// 终端画面的尺寸（行、列）。
struct TerminalSize: Equatable {
    /// 行数。
    let rows: Int
    /// 列数。
    let cols: Int

    /// 界面上显示用的写法，例如 40×120。
    var displayText: String {
        String(rows) + "×" + String(cols)
    }
}

/// 终端实时画面的数据源：连上 CAO 的终端 WebSocket，把收到的字节交给界面渲染。
///
/// 票 #13 起，这个数据源也负责把用户的输入与窗口尺寸发给服务端：
/// - 输入帧 type=input：文本或按键字节写进 agent 的 PTY；
/// - 尺寸帧 type=resize：服务端改 PTY 尺寸并给子进程发 SIGWINCH。
///
/// 票 #14 起，连接交给 TerminalStreamCoordinator 管：
/// - 断线自动重连，重连后画面恢复；
/// - 断线期间打的字先排队，连上以后补发（不丢，也不重复送）；
/// - 连不上的时候说清楚为什么，不留一块不动的画面让人猜。
@MainActor
final class TerminalDetailModel: ObservableObject {
    /// 界面状态。
    enum State: Equatable {
        /// 正在连。
        case connecting
        /// 已经在收流。
        case streaming
        /// 断了，正在重连（第几次、等多久）。
        case reconnecting(attempt: Int, delay: Double)
        /// 连不上或断了，带上原因。
        case failed(String)
    }

    /// 当前状态。
    @Published private(set) var state: State = .connecting
    /// 画面是从哪儿回看回来的（hc 屏幕 / CAO 文字记录 / 没有）。
    @Published private(set) var restoredFrom: String?
    /// 字节缓冲区：收包线程写，界面线程读。
    let output = TerminalOutput()
    /// 最近一次发给服务端的尺寸（没发过就是 nil）。
    @Published private(set) var sentSize: TerminalSize?
    /// 已经发出去（或已排队）的输入帧数。
    @Published private(set) var sentInputCount: Int = 0
    /// 排队等着补发的输入帧数（断线期间打的字）。
    @Published private(set) var queuedInputCount: Int = 0
    /// 服务端健康检查的提醒（例如输入会被静默丢弃）。
    @Published private(set) var healthWarnings: [String] = []
    /// 输入没原样送到时的提醒（票 #51 第 2 条：非法 UTF-8 被替换成 U+FFFD）。
    /// 没有这类问题时是 nil；界面上直接显示这句话（用户必须知道自己打的字被换了）。
    @Published private(set) var inputNotice: String?

    private let terminalID: String
    /// 回看画面的数据源：重开 App 时先把之前的画面取回来。
    private let restorer: TerminalSnapshotRestorer
    private let coordinator: TerminalStreamCoordinator
    private let healthProbe: TerminalHealthProbe
    private let logger: Logger

    init(
        terminalID: String,
        streamClient: TerminalStreamClient = TerminalStreamClient(),
        restorer: TerminalSnapshotRestorer = TerminalSnapshotRestorer(),
        logger: Logger = .shared,
        coordinator: TerminalStreamCoordinator? = nil
    ) {
        self.terminalID = terminalID
        self.restorer = restorer
        self.logger = logger
        self.coordinator = coordinator ?? TerminalStreamCoordinator(
            terminalID: terminalID,
            client: streamClient.client,
            logger: logger
        )
        self.healthProbe = TerminalHealthProbe(client: streamClient.client, logger: logger)
    }

    /// 开始连。
    func start() {
        // 先回看：把关 App 之前的那一屏取回来，界面上立刻能看到东西。
        restoreSnapshot()
        coordinator.onBytes = { [weak self] bytes in
            // 收包线程：TerminalOutput 自己是线程安全的，这里不碰界面状态。
            self?.output.append(bytes)
        }
        coordinator.onState = { [weak self] state in
            Task { @MainActor [weak self] in
                self?.apply(state: state)
            }
        }
        coordinator.start()
        refreshHealth()
    }

    /// 停止连（关掉界面时调用）。
    func stop() {
        coordinator.stop()
    }

    /// 手动再试一次（界面上「重试」按钮）。
    func retry() {
        coordinator.retryNow()
    }

    /// 把当前连接掐断（模拟网络掉线；自检与排障用）。
    func simulateConnectionDrop() {
        coordinator.abortCurrentConnection()
    }

    /// 查一次服务端健康，顺带把「输入会被静默丢弃」这类提醒显示出来。
    func refreshHealth() {
        let terminalID = self.terminalID
        let probe = self.healthProbe
        Task.detached {
            let report = probe.probe(terminalID: terminalID)
            await MainActor.run { [weak self] in
                self?.healthWarnings = report.warnings
            }
        }
    }

    // MARK: - 输入与尺寸（票 #13）

    /// 发送一段终端按键字节（快捷键、中文输入都走这里）。
    ///
    /// 字节先在 MuseLoopKit 里转成协议文本，多字节字符不会丢。
    /// 连接没就绪时不会丢：这帧排队，连上以后补发。
    func sendInput(bytes: [UInt8]) {
        let conversion = coordinator.sendInput(bytes: bytes)
        // 票 #51 第 2 条：字节没原样送到时，界面必须说清楚，不能只写一行日志。
        // （连接管家那边已经写过 terminal.input.lossy 日志了，这里不重复写。）
        if let notice = TerminalInputNotice.notice(for: conversion) {
            inputNotice = notice
        } else {
            // 这一段是好的输入：把上一条「字节没原样送到」的提示撤掉
            // （提示只对最近一次有问题的输入有效，不该一直挂着）。
            inputNotice = nil
        }
        sentInputCount += 1
        queuedInputCount = coordinator.queuedFrameCount
        logger.log(
            .debug,
            "terminal.input.sent",
            L10n.s("Handed the terminal input to the connection (queued while the connection is not ready)"),
            fields: [
                "subject": terminalID,
                "bytes": String(bytes.count),
                "queued": String(coordinator.queuedFrameCount)
            ]
        )
    }

    /// 发送一段文本（界面上输入框里的内容），末尾补一个回车。
    ///
    /// 回车要单独一帧送：实测把文字和回车合在一帧里，服务端那一次「写进 PTY」
    /// 会把回车当成粘贴内容的一部分，agent 的输入框不会提交。
    func sendText(_ text: String) {
        guard !text.isEmpty else { return }
        sendInput(bytes: Array(text.utf8))
        Task { [weak self] in
            // 隔两秒再送回车：实测隔 500ms 时 agent 的输入框还没收完这行字，
            // 回车会被当成粘贴内容的一部分，提交不了。
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self?.sendInput(bytes: [0x0D])
        }
    }

    /// 把窗口尺寸同步给服务端。
    func sendResize(rows: Int, cols: Int) {
        coordinator.sendResize(rows: rows, cols: cols)
        sentSize = TerminalSize(rows: rows, cols: cols)
        logger.log(
            .debug,
            "terminal.resize.sent",
            L10n.s("Sent the terminal size to the server (it is resent automatically after a reconnect)"),
            fields: ["subject": terminalID, "rows": String(rows), "cols": String(cols)]
        )
    }

    // MARK: - 状态

    /// 把连接管家的状态翻成界面状态。
    private func apply(state: TerminalStreamState) {
        switch state {
        case .idle, .connecting:
            self.state = .connecting
        case .connected:
            self.state = .streaming
        case .reconnecting(let attempt, let delay):
            self.state = .reconnecting(attempt: attempt, delay: delay)
            queuedInputCount = coordinator.queuedFrameCount
        case .failed(let reason, _):
            self.state = .failed(reason)
            queuedInputCount = coordinator.queuedFrameCount
            refreshHealth()
        }
    }

    // MARK: - 回看画面

    /// 回看画面：先问 herdr-core 要屏幕，没有就问 CAO 要文字记录。
    private func restoreSnapshot() {
        let terminalID = self.terminalID
        let restorer = self.restorer
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let snapshot = restorer.restore(terminalID: terminalID)
            DispatchQueue.main.async {
                guard let self else { return }
                self.restoredFrom = snapshot.source
                guard !snapshot.isEmpty else { return }
                self.output.append(Array(snapshot.text.utf8))
                Logger.shared.log(
                    .info,
                    "terminal.snapshot.restored",
                    L10n.s("Review screen: ") + snapshot.source,
                    fields: ["subject": "museloop-app", "terminal": String(terminalID.prefix(8))]
                )
            }
        }
    }

    /// 把错误翻成人话。
    nonisolated static func describe(_ error: Error) -> String {
        if let streamError = error as? TerminalStreamError {
            return streamError.description
        }
        if let operationError = error as? OperationError {
            return operationError.description
        }
        return String(describing: error)
    }
}
