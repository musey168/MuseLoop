import Foundation
import Combine
import MuseLoopKit

/// 运行详情里一个步骤的终端（票 #29）。
///
/// 它把两样东西合到一处：
/// - **实时画面**：走票 #12 的终端数据源（CAO 的终端 WebSocket）与票 #14 的重连协调器，
///   画面用票 #12 的终端视图渲染，所以与主终端显示一致；
/// - **只读记录**：实时流连不上（终端还没建起来、或已经结束）时，退回 CAO 的
///   步骤屏幕接口（GET .../steps/{step_id}/screen）；步骤结束后读存档
///   （GET .../steps/{step_id}/transcript）。
///
/// 只读：步骤的终端是 workflow 引擎在驱动的，往里打字会跟引擎抢终端，
/// 所以这里不发输入帧、也不改终端尺寸（与 CAO Web UI 的步骤终端一个口径）。
@MainActor
final class StepTerminalModel: ObservableObject {
    /// 界面上显示的状态。
    enum Status: Equatable {
        /// 还没开始（步骤还没排到）。
        case idle
        /// 步骤在跑，但终端还没建起来。
        case waitingForTerminal
        /// 正在连终端的实时流。
        case connecting
        /// 实时输出中。
        case live
        /// 断线了，正在重连（第几次）。
        case reconnecting(attempt: Int)
        /// 实时流连不上，改成只读轮询屏幕。
        case watching
        /// 步骤已经结束。
        case ended
        /// 连不上，也拿不到记录（带原因）。
        case failed(String)
    }

    /// 这次运行。
    let runID: String
    /// 这一步的标识。
    let stepID: String

    /// 当前状态。
    @Published private(set) var status: Status = .idle
    /// 步骤跑在哪个 terminal 上（服务端记下来的）。
    @Published private(set) var terminalID: String?
    /// 纯文本记录（屏幕或存档）。没有就是 nil。
    @Published private(set) var recordText: String?
    /// 记录的来源：「屏幕」或「存档」。
    @Published private(set) var recordLabel: String?
    /// 实时流收到的字节数。
    @Published private(set) var byteCount: Int = 0

    private let stepClient: CAOStepTerminalClient
    /// 票 #12 的终端数据源（含票 #14 的重连协调器）：实时画面走它。
    private var detail: TerminalDetailModel?
    /// 只读轮询屏幕的定时器（实时流连不上时的退路）。
    private var screenTimer: Timer?
    /// 步骤是不是还在跑。
    private var stepIsRunning = false
    /// 订阅（实时流的状态与字节数）。
    private var cancellables = Set<AnyCancellable>()

    init(
        runID: String,
        stepID: String,
        stepClient: CAOStepTerminalClient = CAOStepTerminalClient()
    ) {
        self.runID = runID
        self.stepID = stepID
        self.stepClient = stepClient
    }

    /// 实时流的字节缓冲区（票 #12 的那个）。没有实时流时是空缓冲区。
    var output: TerminalOutput {
        detail?.output ?? Self.emptyOutput
    }

    /// 实时流有没有真的送来字节。
    var hasLiveBytes: Bool {
        byteCount > 0
    }

    /// 状态的中文说法（界面上直接显示）。
    var statusText: String {
        switch status {
        case .idle: return L10n.s("Not started yet")
        case .waitingForTerminal: return L10n.s("Waiting for the terminal")
        case .connecting: return L10n.s("Connecting…")
        case .live: return L10n.s("Live output")
        case .reconnecting(let attempt): return L10n.s("Reconnecting (attempt ") + String(attempt) + L10n.s(")")
        case .watching: return L10n.s("Read-only polling")
        case .ended: return L10n.s("Finished")
        case .failed(let reason): return L10n.s("Disconnected: ") + reason
        }
    }

    /// 运行详情刷新时把这一步的最新状态喂进来。
    ///
    /// 这是界面数据源与 CAO 之间的唯一接口：终端标识、步骤状态都由它带进来。
    func update(step: CAOWorkflowStepDetail) {
        let running = step.isRunning
        stepIsRunning = running

        // 终端标识变了（重跑会换一个新终端）：换流。
        if step.terminalID != terminalID {
            terminalID = step.terminalID
            if running {
                restartStream()
            } else {
                // 已经结束的步骤不连实时流：画面从存档里取。
                stopStream()
            }
        }

        if running {
            if terminalID == nil {
                // 步骤在跑，但引擎还没把终端建起来。
                setStatus(.waitingForTerminal)
            }
            return
        }

        // 步骤结束了：收工，把最后的记录取回来。
        if !step.isSettled { return }
        stopStream()
        setStatus(.ended)
        loadTranscript()
    }

    /// 关掉这个步骤的终端（界面消失时调用）。
    func stop() {
        stopStream()
        screenTimer?.invalidate()
        screenTimer = nil
    }

    // MARK: - 实时流

    /// 按当前终端标识重新起一条实时流。
    private func restartStream() {
        stopStream()
        cancellables.removeAll()
        screenTimer?.invalidate()
        screenTimer = nil
        guard let terminalID, !terminalID.isEmpty else {
            setStatus(stepIsRunning ? .waitingForTerminal : .idle)
            return
        }
        let detail = TerminalDetailModel(terminalID: terminalID)
        // 票 #12 的数据源把连接状态与字节数发布出来，这里订阅它们。
        detail.$state
            .sink { [weak self] state in
                Task { @MainActor [weak self] in
                    self?.apply(streamState: state)
                }
            }
            .store(in: &cancellables)
        detail.output.$version
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.byteCount = self?.detail?.output.totalBytes ?? 0
                }
            }
            .store(in: &cancellables)
        self.detail = detail
        detail.start()
        setStatus(.connecting)
    }

    /// 停掉实时流。
    ///
    /// 只关连接，不丢画面：缓冲区和字节数都留着，步骤结束后界面上还停着最后一帧。
    private func stopStream() {
        detail?.stop()
    }

    /// 实时流状态变了：翻成界面状态。
    private func apply(streamState: TerminalDetailModel.State) {
        switch streamState {
        case .connecting:
            setStatus(.connecting)
        case .streaming:
            setStatus(.live)
        case .reconnecting(let attempt, _):
            setStatus(.reconnecting(attempt: attempt))
        case .failed(let reason):
            if stepIsRunning {
                // 实时流连不上，但步骤还在跑：退到只读轮询屏幕。
                setStatus(.watching)
                startScreenPolling()
            } else {
                setStatus(.failed(reason))
            }
        }
    }

    // MARK: - 只读记录

    /// 开始只读轮询屏幕（实时流连不上时的退路）。
    private func startScreenPolling() {
        guard screenTimer == nil else { return }
        pollScreen()
        let timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollScreen()
            }
        }
        timer.tolerance = 0.4
        screenTimer = timer
    }

    /// 读一次屏幕。
    private func pollScreen() {
        let runID = self.runID
        let stepID = self.stepID
        let client = self.stepClient
        Task.detached {
            let outcome = client.fetchScreen(runID: runID, stepID: stepID)
            await MainActor.run { [weak self] in
                self?.apply(screenOutcome: outcome)
            }
        }
    }

    /// 屏幕读回来了。
    private func apply(screenOutcome: CAOStepScreenOutcome) {
        switch screenOutcome {
        case .screen(let screen):
            recordText = screen.text
            recordLabel = L10n.s("Screen")
            if status == .watching || status == .waitingForTerminal {
                setStatus(.watching)
            }
        case .terminalEnded:
            // 终端结束了：停轮询，改读存档。
            screenTimer?.invalidate()
            screenTimer = nil
            setStatus(.ended)
            loadTranscript()
        case .notFound:
            // 终端还没建起来：继续等。
            break
        case .failed(let reason):
            screenTimer?.invalidate()
            screenTimer = nil
            setStatus(.failed(reason))
        }
    }

    /// 读步骤结束后的存档记录。
    private func loadTranscript() {
        let runID = self.runID
        let stepID = self.stepID
        let client = self.stepClient
        Task.detached {
            let transcript = try? client.fetchTranscript(runID: runID, stepID: stepID)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let transcript {
                    self.recordText = transcript.text
                    self.recordLabel = L10n.s("Archive")
                }
                self.setStatus(.ended)
            }
        }
    }

    /// 换状态（同一个状态不重复发通知）。
    private func setStatus(_ newStatus: Status) {
        guard status != newStatus else { return }
        status = newStatus
        Logger.shared.log(
            .debug,
            "workflow.step.terminal.status",
            L10n.s("Step terminal status: ") + statusText,
            fields: [
                "subject": "cao-server",
                "run_id": runID,
                "step_id": stepID,
                "terminal": terminalID ?? "",
                "status": String(describing: newStatus)
            ]
        )
    }

    /// 没有实时流时用的空缓冲区（保证界面拿到的对象是稳定的）。
    private static let emptyOutput = TerminalOutput()
}
