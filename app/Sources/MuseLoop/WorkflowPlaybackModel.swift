import Foundation
import Combine
import MuseLoopKit

/// 界面上「一次运行的回放与拖动条」的数据源。
///
/// 数据源就是票 #30 的事件时间线读模型（WorkflowEventTimelineModel）：
/// 回放不重新执行运行，也不另开一条 HTTP 通道——它把同一条事件时间线
/// 按位置折叠成「那一刻运行是什么样」。
///
/// 三条规矩：
/// 1. 回放是纯投影：同样的事件 + 同样的位置，永远得到同样的状态。
/// 2. 位置用事件下标表示（seq 排序后的下标），拖动条上的刻度一一对应事件。
/// 3. 缺口只画服务端声明的缺口，不自己拿序号推算。
@MainActor
final class WorkflowPlaybackModel: ObservableObject {
    /// 正在看的运行标识。
    let runID: String

    /// 回放读模型（事件 + 服务端声明的缺口）。
    @Published private(set) var playback: CAOWorkflowPlayback = CAOWorkflowPlayback(events: [])
    /// 当前停在第几个事件（拖动条上的位置）。
    @Published private(set) var selectedIndex: Int = 0
    /// 是不是在播放。
    @Published private(set) var isPlaying = false
    /// 是不是跟着最新事件走（用户一拖动就停下跟随）。
    @Published private(set) var isFollowing = true
    /// 播放倍速（1 / 2 / 4）。
    @Published private(set) var speed = 1
    /// 读失败的说明（人话）。
    @Published private(set) var errorMessage: String?

    /// 票 #30 的事件时间线读模型：回放的数据源。
    private let timelineModel: WorkflowEventTimelineModel
    /// 订阅时间线条目的变化。
    private var cancellables: Set<AnyCancellable> = []
    /// 播放用的计时器。
    private var timer: Timer?
    /// 一个事件走一步要多久（毫秒），倍速在此基础上缩放。
    private let baseInterval: TimeInterval

    init(
        runID: String,
        timelineModel: WorkflowEventTimelineModel? = nil,
        baseInterval: TimeInterval = 0.8
    ) {
        self.runID = runID
        // 默认就用票 #30 的事件时间线读模型：回放不另开 HTTP 通道。
        self.timelineModel = timelineModel ?? WorkflowEventTimelineModel(runID: runID)
        self.baseInterval = baseInterval
    }

    // MARK: - 派生出来的界面状态

    /// 事件总数（拖动条上的刻度数）。
    var eventCount: Int {
        playback.eventCount
    }

    /// 最后一个刻度的下标。
    var lastIndex: Int {
        playback.lastIndex
    }

    /// 停在最末尾时为 true。
    var isAtEnd: Bool {
        selectedIndex >= lastIndex
    }

    /// 这一刻的状态：运行整体 + 每个步骤的派生状态。
    var currentState: CAOWorkflowPlaybackState {
        playback.state(atIndex: selectedIndex)
    }

    /// 这一刻的说明（拖动条下面那一行）。
    var positionText: String {
        playback.positionText(atIndex: selectedIndex)
    }

    /// 有没有事件可放。
    var canPlay: Bool {
        playback.eventCount > 0
    }

    // MARK: - 生命周期

    /// 进入界面时调用：读事件时间线，并开始跟随。
    func start() {
        subscribe()
        timelineModel.start()
    }

    /// 离开界面时调用：停掉跟随与播放。
    func stop() {
        timer?.invalidate()
        timer = nil
        isPlaying = false
        timelineModel.stop()
    }

    // MARK: - 播放控制

    /// 播放 / 暂停。
    func togglePlaying() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    /// 开始播放。从当前位置往后走，走到最后一个事件就停。
    func play() {
        guard canPlay else { return }
        // 已经在末尾时，从头再放一遍。
        if isAtEnd {
            selectedIndex = 0
        }
        isFollowing = false
        isPlaying = true
        startTimer()
    }

    /// 暂停。
    func pause() {
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    /// 拖到某个事件（拖动条与事件列表都走这里）。
    func jump(toIndex index: Int) {
        guard canPlay else { return }
        pause()
        selectedIndex = min(max(0, index), lastIndex)
        isFollowing = false
    }

    /// 前进 / 后退一个事件。
    func jump(by delta: Int) {
        jump(toIndex: selectedIndex + delta)
    }

    /// 回到第一个事件。
    func goToStart() {
        jump(toIndex: 0)
    }

    /// 跳到最后一个事件。
    func goToEnd() {
        jump(toIndex: lastIndex)
    }

    /// 回到最新事件并重新跟随（运行还在跑时新事件会自动跟上来）。
    func goToLatest() {
        pause()
        selectedIndex = lastIndex
        isFollowing = true
    }

    /// 改倍速。
    func setSpeed(_ value: Int) {
        speed = max(1, value)
        if isPlaying {
            startTimer()
        }
    }

    // MARK: - 内部实现

    /// 订阅票 #30 的时间线：条目一变就重建回放读模型。
    private func subscribe() {
        guard cancellables.isEmpty else { return }
        timelineModel.$entries
            .sink { [weak self] entries in
                self?.apply(entries: entries)
            }
            .store(in: &cancellables)
    }

    /// 时间线条目变了：重建回放，并处理跟随。
    private func apply(entries: [CAOWorkflowTimelineEntry]) {
        var events: [CAOWorkflowEvent] = []
        var gaps: [CAOWorkflowEventGap] = []
        for entry in entries {
            switch entry {
            case .event(let event): events.append(event)
            case .gap(let gap): gaps.append(gap)
            }
        }
        playback = CAOWorkflowPlayback(events: events, gaps: gaps)
        errorMessage = timelineModel.errorMessage

        if playback.eventCount == 0 {
            selectedIndex = 0
            return
        }
        // 跟着最新事件走：新事件到了就跟着挪；用户拖过之后就不再跟。
        if isFollowing {
            selectedIndex = playback.lastIndex
        } else if selectedIndex > playback.lastIndex {
            selectedIndex = playback.lastIndex
        }
    }

    /// 播放计时器：按倍速往前挪一个事件。
    private func startTimer() {
        timer?.invalidate()
        let interval = max(0.05, baseInterval / Double(speed))
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                guard self.selectedIndex < self.lastIndex else {
                    // 走到末尾就停下：一次运行是有限的。
                    self.pause()
                    return
                }
                self.selectedIndex += 1
            }
        }
        timer.tolerance = 0.05
        self.timer = timer
    }
}
