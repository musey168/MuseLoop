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
@MainActor
final class TerminalDetailModel: ObservableObject {
    /// 界面状态。
    enum State: Equatable {
        /// 正在连。
        case connecting
        /// 已经在收流。
        case streaming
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
    /// 已经发出去的输入帧数（界面上用来看输入是否真的在走）。
    @Published private(set) var sentInputCount: Int = 0

    private let terminalID: String
    private let streamClient: TerminalStreamClient
    /// 回看画面的数据源：重开 App 时先把之前的画面取回来。
    private let restorer: TerminalSnapshotRestorer
    private var task: Task<Void, Never>?
    /// 连上以后的这条连接：发输入与尺寸都要靠它。
    private var session: TerminalStreamSession?
    /// 连接还没建好时先记下尺寸，连上后补发。
    private var pendingSize: TerminalSize?
    private let logger: Logger

    init(
        terminalID: String,
        streamClient: TerminalStreamClient = TerminalStreamClient(),
        restorer: TerminalSnapshotRestorer = TerminalSnapshotRestorer(),
        logger: Logger = .shared
    ) {
        self.terminalID = terminalID
        self.streamClient = streamClient
        self.restorer = restorer
        self.logger = logger
    }

    /// 开始连。
    func start() {
        guard task == nil else { return }
        state = .connecting
        // 先回看：把关 App 之前的那一屏取回来，界面上立刻能看到东西。
        restoreSnapshot()
        let output = self.output
        let terminalID = self.terminalID
        let streamClient = self.streamClient
        task = Task { [weak self] in
            do {
                try await streamClient.stream(
                    terminalID: terminalID,
                    onBytes: { bytes in
                        // 收包线程：TerminalOutput 自己是线程安全的，这里不碰界面状态。
                        output.append(bytes)
                        // 收到第一帧就算连上了，界面状态切到「实时输出中」。
                        Task { @MainActor [weak self] in
                            if self?.state == .connecting {
                                self?.state = .streaming
                            }
                        }
                    },
                    onSession: { session in
                        // 握手完成：拿到这条连接，才能发输入与尺寸帧。
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.session = session
                            // 连接前算好的尺寸，连上后补发一次。
                            if let size = self.pendingSize {
                                self.sendResize(rows: size.rows, cols: size.cols)
                            }
                        }
                    }
                )
                await MainActor.run {
                    self?.state = .failed("服务端结束了这条终端流")
                }
            } catch is CancellationError {
                await MainActor.run {
                    self?.state = .failed("已断开")
                }
            } catch {
                await MainActor.run {
                    self?.state = .failed(Self.describe(error))
                }
            }
        }
    }

    /// 停止连（关掉界面时调用）。
    func stop() {
        task?.cancel()
        task = nil
        session?.close()
        session = nil
    }

    // MARK: - 输入与尺寸（票 #13）

    /// 发送一段终端按键字节（快捷键、中文输入都走这里）。
    ///
    /// 字节先在 MuseLoopKit 里转成协议文本，多字节字符不会丢。
    func sendInput(bytes: [UInt8]) {
        guard let session else {
            logger.log(
                .warn,
                "terminal.input.dropped",
                "终端还没连上，这次输入没发出去",
                fields: ["subject": terminalID, "bytes": String(bytes.count)]
            )
            return
        }
        session.sendInput(bytes: bytes)
        sentInputCount += 1
        logger.log(
            .debug,
            "terminal.input.sent",
            "已把终端输入发给服务端",
            fields: ["subject": terminalID, "bytes": String(bytes.count)]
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
        let size = TerminalSize(rows: rows, cols: cols)
        pendingSize = size
        guard let session else {
            // 连接还没建好：记下来，连上后补发。
            return
        }
        session.sendResize(rows: rows, cols: cols)
        sentSize = size
        logger.log(
            .debug,
            "terminal.resize.sent",
            "已把终端尺寸发给服务端",
            fields: ["subject": terminalID, "rows": String(rows), "cols": String(cols)]
        )
    }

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
                    "回看画面：" + snapshot.source,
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
