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
    /// 字节缓冲区：收包线程写，界面线程读。
    let output = TerminalOutput()

    private let terminalID: String
    private let streamClient: TerminalStreamClient
    private var task: Task<Void, Never>?

    init(terminalID: String, streamClient: TerminalStreamClient = TerminalStreamClient()) {
        self.terminalID = terminalID
        self.streamClient = streamClient
    }

    /// 开始连。
    func start() {
        guard task == nil else { return }
        state = .connecting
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
