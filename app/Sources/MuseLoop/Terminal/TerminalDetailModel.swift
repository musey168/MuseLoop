import Foundation
import Combine
import MuseLoopKit

/// 终端实时画面的数据源：连上 CAO 的终端 WebSocket，把收到的字节交给界面渲染。
///
/// 只读：输入与尺寸变更属于票 #13，本票不发任何控制帧。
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

    private let terminalID: String
    private let streamClient: TerminalStreamClient
    /// 回看画面的数据源：重开 App 时先把之前的画面取回来。
    private let restorer: TerminalSnapshotRestorer
    private var task: Task<Void, Never>?

    init(
        terminalID: String,
        streamClient: TerminalStreamClient = TerminalStreamClient(),
        restorer: TerminalSnapshotRestorer = TerminalSnapshotRestorer()
    ) {
        self.terminalID = terminalID
        self.streamClient = streamClient
        self.restorer = restorer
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
                try await streamClient.stream(terminalID: terminalID) { bytes in
                    // 收包线程：TerminalOutput 自己是线程安全的，这里不碰界面状态。
                    output.append(bytes)
                    // 收到第一帧就算连上了，界面状态切到「实时输出中」。
                    Task { @MainActor [weak self] in
                        if self?.state == .connecting {
                            self?.state = .streaming
                        }
                    }
                }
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
