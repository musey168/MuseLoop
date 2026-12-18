import Foundation
import Combine
import MuseLoopKit

/// 界面上「一次运行的事件流与时间线」的数据源。
///
/// 读的是 CAO 的 GET /workflows/runs/{run_id}/events：
/// 先批量读一次拿到全部历史，再跟随事件流（SSE）接后面的新事件。
///
/// 两条规矩：
/// 1. 事件按 seq 排（seq 是服务端给的唯一排序依据），不按时间戳排。
/// 2. 缺口只画服务端声明的缺口，绝不拿序号自己推算。
@MainActor
final class WorkflowEventTimelineModel: ObservableObject {
    /// 正在看的运行标识。
    let runID: String
    /// 时间线条目（事件与缺口按位置交错，已排好序）。
    @Published private(set) var entries: [CAOWorkflowTimelineEntry] = []
    /// 读失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 正在跟随服务端的事件流。
    @Published private(set) var isFollowing = false
    /// 最近一次更新（读到了新事件或新缺口）。
    @Published private(set) var lastUpdated: Date?

    private let timelineClient: CAOWorkflowEventTimelineClient
    /// 停止跟随的标记。跟随线程看到它就退出。
    private let stopFlag = StopFlag()
    /// 跟随断线后重连的间隔。
    private let reconnectInterval: TimeInterval

    init(
        runID: String,
        timelineClient: CAOWorkflowEventTimelineClient = CAOWorkflowEventTimelineClient(),
        reconnectInterval: TimeInterval = 2
    ) {
        self.runID = runID
        self.timelineClient = timelineClient
        self.reconnectInterval = reconnectInterval
    }

    /// 事件数（不含缺口）。
    var eventCount: Int {
        entries.count { !$0.isGap }
    }

    /// 服务端声明的缺口数。
    var gapCount: Int {
        entries.count { $0.isGap }
    }

    /// 进入界面时调用：读一次历史，然后跟随事件流。
    func start() {
        guard !stopFlag.isStopped else { return }
        isLoading = true
        let client = timelineClient
        let runID = self.runID
        let reconnectInterval = self.reconnectInterval
        let stopFlag = self.stopFlag

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // 后台线程里攒事件与缺口，攒好一批就送回主线程更新界面。
            var events: [CAOWorkflowEvent] = []
            var gaps: [CAOWorkflowEventGap] = []
            var cursor: Int?

            // 把攒好的内容送到主线程更新界面。
            func publishNow() {
                let timeline = CAOWorkflowEventTimeline(events: events, gaps: gaps)
                Task { @MainActor [weak self] in
                    self?.apply(timeline: timeline)
                }
            }

            // 第一步：批量读一次历史。
            do {
                let page = try client.fetchTimeline(runID: runID)
                events = page.events
                gaps = page.gaps
                cursor = page.nextAfterSeq ?? page.maxSeq
                publishNow()
            } catch {
                Task { @MainActor [weak self] in
                    self?.apply(error: error)
                }
                return
            }

            // 第二步：跟随服务端的事件流。流由服务端在运行进入终态时关闭。
            Task { @MainActor [weak self] in
                self?.isLoading = false
                self?.isFollowing = true
            }
            var attempt = 0
            while !stopFlag.isStopped && attempt < 20 {
                attempt += 1
                var endedNormally = false
                do {
                    try client.follow(
                        runID: runID,
                        afterSeq: cursor,
                        onEvent: { event in
                            events.append(event)
                            if cursor == nil || event.seq > cursor! {
                                cursor = event.seq
                            }
                            publishNow()
                        },
                        onGap: { gap in
                            gaps.append(gap)
                            publishNow()
                        }
                    )
                    endedNormally = true
                } catch {
                    Task { @MainActor [weak self] in
                        self?.apply(error: error)
                    }
                }
                // 流正常结束 = 服务端认为运行已经到终态，不必再连。
                if endedNormally { break }
                if stopFlag.isStopped { break }
                Thread.sleep(forTimeInterval: reconnectInterval)
            }
            Task { @MainActor [weak self] in
                self?.isFollowing = false
            }
        }
    }

    /// 停止跟随。
    func stop() {
        stopFlag.stop()
        isFollowing = false
    }

    /// 手动刷新：重读一次历史。
    func refresh() {
        let client = timelineClient
        let runID = self.runID
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let page = try client.fetchTimeline(runID: runID)
                Task { @MainActor [weak self] in
                    self?.isLoading = false
                    self?.apply(timeline: CAOWorkflowEventTimeline(
                        events: page.events,
                        gaps: page.gaps,
                        nextAfterSeq: page.nextAfterSeq
                    ))
                }
            } catch {
                Task { @MainActor [weak self] in
                    self?.apply(error: error)
                }
            }
        }
    }

    // MARK: - 内部实现

    /// 收到新内容：排好序，更新界面。
    private func apply(timeline: CAOWorkflowEventTimeline) {
        entries = timeline.entries
        errorMessage = nil
        lastUpdated = Date()
        Logger.shared.log(
            .info,
            "workflow.timeline.refreshed",
            L10n.s("Event timeline updated: ") + String(timeline.events.count) + L10n.s(" events, ")
                + String(timeline.gaps.count) + L10n.s(" gaps"),
            fields: [
                "subject": "cao-server",
                "run_id": runID,
                "events": String(timeline.events.count),
                "gaps": String(timeline.gaps.count)
            ]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        isLoading = false
        isFollowing = false
        let message = Self.describe(error)
        errorMessage = message
        Logger.shared.log(
            .error,
            "workflow.timeline.failed",
            L10n.s("Failed to read the event timeline: ") + message,
            fields: ["subject": "cao-server", "run_id": runID]
        )
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        if let timelineError = error as? CAOWorkflowEventTimelineError { return timelineError.description }
        return String(describing: error)
    }
}

/// 跟随线程与主线程之间的停止标记。
///
/// 用一个锁保护：跟随线程读、界面线程写。
final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    /// 是不是已经被叫停。
    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    /// 叫停跟随。
    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
}
