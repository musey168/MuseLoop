import Foundation
import Combine
import MuseLoopKit

/// 内置终端里 `cao tui` 的数据源。
///
/// 复用现成的部件，不重造一套：
/// - 终端画面：票 #12 的 TerminalSurface（SwiftTerm 视图）；
/// - 输入与尺寸：票 #13 的两条回调（按键字节、窗口行列）；
/// - 字节缓冲：票 #12 的 TerminalOutput；
/// - 进程：票 #42 的 CAOTUIProcess（伪终端里跑 cao tui）。
@MainActor
final class CAOTUIModel: ObservableObject {
    /// 界面状态。
    enum State: Equatable {
        /// 正在起。
        case starting
        /// 在跑，可以操作。
        case running
        /// 已经退出，带退出码。
        case exited(Int32)
        /// 起不来，带一句人话说明。
        case failed(String)
    }

    /// 当前状态。
    @Published private(set) var state: State = .starting
    /// 字节缓冲区：后台读线程写，界面线程读。
    let output = TerminalOutput()
    /// 最近一次发给 cao tui 的尺寸。
    @Published private(set) var sentSize: TerminalSize?

    private let process: CAOTUIProcess

    init(process: CAOTUIProcess = CAOTUIProcess()) {
        self.process = process
        self.process.onBytes = { [weak self] bytes in
            // 读线程：TerminalOutput 自己是线程安全的，这里不碰界面状态。
            self?.output.append(bytes)
        }
        self.process.onExit = { [weak self] code in
            Task { @MainActor [weak self] in
                self?.state = .exited(code)
            }
        }
    }

    /// 起 `cao tui`。
    ///
    /// - Parameter size: 初始终端尺寸（行、列）。
    func start(size: TerminalSize = TerminalSize(rows: 40, cols: 120)) {
        guard state == .starting else { return }
        do {
            try process.start(rows: size.rows, cols: size.cols)
            state = .running
            sentSize = size
        } catch {
            state = .failed(Self.describe(error))
        }
    }

    /// 关掉进程（界面关掉时调用）。
    func stop() {
        process.terminate()
    }

    /// 发送终端按键字节。
    func sendInput(bytes: [UInt8]) {
        process.send(bytes: bytes)
    }

    /// 同步终端尺寸。
    func sendResize(rows: Int, cols: Int) {
        process.resize(rows: rows, cols: cols)
        sentSize = TerminalSize(rows: rows, cols: cols)
    }

    /// 把错误翻成人话。
    nonisolated static func describe(_ error: Error) -> String {
        if let operationError = error as? OperationError {
            return operationError.description
        }
        return String(describing: error)
    }
}
