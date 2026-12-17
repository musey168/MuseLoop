import Foundation

/// 回放时每个步骤的派生状态。
///
/// 这七种状态是「按事件折叠」出来的，不是服务端直接给的步骤状态：
/// retried（重试中）与 cancelled（已取消）在服务端没有对应的步骤状态，
/// 是回放时从「被追问 / 某次尝试失败」与「运行被取消」推导出来的。
public enum CAODerivedStepState: String, Equatable, Sendable, CaseIterable {
    /// 还没开始。
    case pending
    /// 正在跑。
    case running
    /// 已经完成。
    case completed
    /// 跑过又来一次（被追问或某次尝试失败过），还在跑。
    case retried
    /// 被跳过。
    case skipped
    /// 失败。
    case failed
    /// 运行被取消，步骤被带停。
    case cancelled

    /// 界面上显示的中文标签。
    public var displayName: String {
        switch self {
        case .pending: return "排队中"
        case .running: return "进行中"
        case .completed: return "已完成"
        case .retried: return "重试中"
        case .skipped: return "已跳过"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }

    /// 是不是已经落到终态（不会再变了）。
    public var isSettled: Bool {
        switch self {
        case .completed, .skipped, .failed, .cancelled: return true
        case .pending, .running, .retried: return false
        }
    }

    /// 服务端事件里写的步骤状态 → 派生状态。
    ///
    /// completed_unvalidated 归到「已完成」：两者都是「跑完了、不是失败」。
    /// 认不出的原值当 nil 处理，调用方按事件类型兜底，不猜成别的终态。
    static func fromEngineState(_ state: String?) -> CAODerivedStepState? {
        guard let state, !state.isEmpty else { return nil }
        switch state.lowercased() {
        case "pending": return .pending
        case "running": return .running
        case "completed": return .completed
        case "completed_unvalidated": return .completed
        case "failed": return .failed
        case "skipped": return .skipped
        default: return nil
        }
    }
}

/// 某一刻的回放状态：运行整体状态 + 每个步骤的派生状态。
public struct CAOWorkflowPlaybackState: Equatable, Sendable {
    /// 运行整体状态（running / completed / failed / cancelled）。
    /// 服务端还没说过运行状态时是 nil——不知道就说不知道。
    public let runState: String?
    /// 步骤标识 → 派生状态。
    public let steps: [String: CAODerivedStepState]
    /// 步骤出现的先后顺序（按第一次出现在事件里的次序）。
    public let stepOrder: [String]

    public init(
        runState: String? = nil,
        steps: [String: CAODerivedStepState] = [:],
        stepOrder: [String] = []
    ) {
        self.runState = runState
        self.steps = steps
        self.stepOrder = stepOrder
    }

    /// 某个步骤在这一刻的状态。它还没出现过时是 nil。
    public func stepState(_ stepID: String) -> CAODerivedStepState? {
        steps[stepID]
    }
}

/// 一次运行的回放读模型：在事件时间线之上做「纯投影」。
///
/// 规矩只有三条：
/// 1. 回放是客户端对事件时间线的折叠，不重新执行运行，服务端不参与。
/// 2. 顺序只看 seq（服务端给的唯一排序依据），不看时间戳。
/// 3. 缺口只画服务端声明的缺口，绝不拿序号自己推算。
///
/// 同样的 (events, index) 永远折叠出同样的状态：回放是确定性的。
public struct CAOWorkflowPlayback: Equatable, Sendable {
    /// 按 seq 排好序的事件（回放与拖动条索引的就是这串）。
    public let events: [CAOWorkflowEvent]
    /// 服务端声明的缺口。
    public let gaps: [CAOWorkflowEventGap]

    public init(events: [CAOWorkflowEvent], gaps: [CAOWorkflowEventGap] = []) {
        self.events = events.sorted { $0.seq < $1.seq }
        self.gaps = gaps.sorted {
            $0.beforeSeq != $1.beforeSeq ? $0.beforeSeq < $1.beforeSeq : $0.afterSeq < $1.afterSeq
        }
    }

    /// 从票 #30 的事件时间线读模型建回放。
    public init(timeline: CAOWorkflowEventTimeline) {
        self.init(events: timeline.events, gaps: timeline.gaps)
    }

    /// 事件个数（拖动条上的刻度数）。
    public var eventCount: Int {
        events.count
    }

    /// 最后一个刻度的下标。没有事件时是 0。
    public var lastIndex: Int {
        max(0, events.count - 1)
    }

    /// 服务端声明的缺口挂在哪条事件前面（用那条事件的 seq 标识）。
    public var gapBeforeSeqs: [Int] {
        gaps.map { $0.beforeSeq }
    }

    /// 尾部缺口：缺口的位置在最后一条事件之后（运行结束时服务端声明的洞）。
    ///
    /// 它的 before_seq 是服务端给的哨兵值，对不上任何一条事件，
    /// 所以要单独认出来画在拖动条的最右端。
    public var trailingGaps: [CAOWorkflowEventGap] {
        let lastSeq = events.last?.seq ?? 0
        return gaps.filter { $0.beforeSeq > lastSeq }
    }

    /// 哪些事件的下标前面有服务端声明的缺口（拖动条上要画粗刻度的那些位置）。
    public var gapBeforeIndices: [Int] {
        events.enumerated().compactMap { index, event in
            gapBefore(seq: event.seq) != nil ? index : nil
        }
    }

    /// 挂在某条事件前面的缺口（没有就是 nil）。
    public func gapBefore(seq: Int) -> CAOWorkflowEventGap? {
        let lastSeq = events.last?.seq ?? 0
        guard seq <= lastSeq else { return nil }
        return gaps.first { $0.beforeSeq == seq }
    }

    // MARK: - 折叠

    /// 某一刻的状态：把下标 0...index 的事件按顺序折叠一遍。
    ///
    /// 折叠规则（与服务端事件语义一致）：
    /// - 步骤事件带 state 时以它为准，completed_unvalidated 归到「已完成」；
    /// - 「被追问」与「某次尝试失败」把步骤标成「重试中」，这个标记一直粘着，
    ///   直到步骤落到终态为止（不是闪一帧就消失）；
    /// - 运行被取消时，把还在跑的步骤全部带停成「已取消」。
    public func state(atIndex index: Int) -> CAOWorkflowPlaybackState {
        guard !events.isEmpty else {
            return CAOWorkflowPlaybackState()
        }
        let upper = min(max(0, index), events.count - 1)
        var states: [String: CAODerivedStepState] = [:]
        var order: [String] = []
        var retried: Set<String> = []
        var runState: String?

        for event in events[0...upper] {
            // 运行级事件：运行整体状态。
            switch event.eventType {
            case "run.started":
                runState = "running"
                continue
            case "run.completed":
                runState = "completed"
                continue
            case "run.failed":
                runState = "failed"
                continue
            case "run.cancelled":
                runState = "cancelled"
                // 运行被取消：还在跑的步骤全部带停。
                for (stepID, stepState) in states where !stepState.isSettled {
                    states[stepID] = .cancelled
                }
                continue
            default:
                break
            }

            // 运行级事件里带的 state 也是结局（例如 run.completed 带 state=completed）。
            if event.stepID == nil {
                if let engineState = event.state, !engineState.isEmpty, runState == nil {
                    runState = engineState
                }
                continue
            }

            let stepID = event.stepID ?? ""
            if states[stepID] == nil {
                order.append(stepID)
            }

            // 重试信号：标成「重试中」，这个标记粘到步骤落到终态为止。
            if event.eventType == "step.reprompted" || event.eventType == "step.attempt.failed" {
                retried.insert(stepID)
                states[stepID] = .retried
                continue
            }

            // 步骤落到终态：以事件类型为准，顺手清掉重试标记。
            if event.eventType == "step.completed" {
                states[stepID] = CAODerivedStepState.fromEngineState(event.state) ?? .completed
                retried.remove(stepID)
                continue
            }
            if event.eventType == "step.failed" {
                states[stepID] = .failed
                retried.remove(stepID)
                continue
            }
            if event.eventType == "step.skipped" {
                states[stepID] = .skipped
                retried.remove(stepID)
                continue
            }

            // 还在跑的事件：优先用服务端记的状态，否则按「进行中」算。
            var next = CAODerivedStepState.fromEngineState(event.state) ?? .running
            if next == .running && retried.contains(stepID) {
                next = .retried
            }
            states[stepID] = next
        }

        // 运行还没落终态事件，就是还没结束：
        // 服务端不保证 run.started 一定落库（实测有运行缺这一条），
        // 所以「有步骤事件、又没有结束事件」也按「运行中」算。
        // 运行真的结束了但结束事件丢了，缺口标记会另行声明，这里不替它猜结局。
        if runState == nil && !order.isEmpty {
            runState = "running"
        }

        return CAOWorkflowPlaybackState(runState: runState, steps: states, stepOrder: order)
    }

    /// 某一刻某个步骤的派生状态。
    public func stepState(atIndex index: Int, stepID: String) -> CAODerivedStepState? {
        state(atIndex: index).stepState(stepID)
    }

    /// 某一刻运行整体的派生状态。
    public func runState(atIndex index: Int) -> String? {
        state(atIndex: index).runState
    }

    /// 某条事件记下的结局（没有结局就是 nil）。
    ///
    /// 结局取自事件类型而不是事件里的 state：
    /// step.attempt.failed 记的是「这一步还在跑，只是这次尝试失败了」，
    /// 看 state 会把一条已经失败的运行显示成「进行中」。
    public func outcome(atIndex index: Int) -> CAODerivedStepState? {
        guard events.indices.contains(index) else { return nil }
        let event = events[index]
        switch event.eventType {
        case "step.completed":
            return .completed
        case "step.failed", "step.attempt.failed", "run.failed":
            return .failed
        case "step.skipped":
            return .skipped
        case "run.completed":
            return .completed
        case "run.cancelled":
            return .cancelled
        default:
            return nil
        }
    }

    // MARK: - 显示用的文字

    /// 某条事件的一句话说明（界面上那一行写什么）。
    ///
    /// 带用时的几类事件，用「这一步最近一次开始」到事件本身的时间差算。
    public func label(atIndex index: Int) -> String {
        guard events.indices.contains(index) else { return "" }
        let event = events[index]
        let attemptText = event.attempt.map { "第 " + String($0) + " 次" } ?? "这次"
        switch event.eventType {
        case "step.started":
            return "步骤开始"
        case "step.attempt.started":
            return attemptText + "尝试开始"
        case "terminal.created":
            return "终端已创建"
        case "terminal.killed":
            return "终端已结束"
        case "step.attempt.failed":
            if let kind = event.errorKind, !kind.isEmpty {
                return attemptText + "尝试失败（" + kind + "）"
            }
            return attemptText + "尝试失败"
        case "step.reprompted":
            return "步骤被追问"
        case "step.output.received":
            return "收到输出"
        case "step.completed":
            if let seconds = duration(from: stepStart(of: event.stepID, atOrBefore: index), to: event) {
                return "步骤完成（用时 " + formatDuration(seconds) + "）"
            }
            return "步骤完成"
        case "step.failed":
            return "步骤失败"
        case "step.skipped":
            if let reason = event.reason, !reason.isEmpty {
                return "步骤已跳过（" + reason + "）"
            }
            return "步骤已跳过"
        case "run.started":
            return "运行开始"
        case "run.completed":
            return "运行完成" + runDurationSuffix(event)
        case "run.failed":
            return "运行失败" + runDurationSuffix(event)
        case "run.cancelled":
            return "运行已取消" + runDurationSuffix(event)
        default:
            return event.eventType
        }
    }

    /// 某条事件在拖动条上的说明（界面上那一行给用户看的完整句子）。
    public func positionText(atIndex index: Int) -> String {
        guard events.indices.contains(index) else { return "没有事件" }
        let event = events[index]
        var text = "第 " + String(index + 1) + " 个事件（共 " + String(events.count) + " 个）："
            + label(atIndex: index)
        if let stepID = event.stepID, !stepID.isEmpty {
            text += "（步骤 " + stepID + "）"
        }
        return text
    }

    // MARK: - 内部实现

    /// 某条事件之前，某个步骤最近一次「步骤开始」的事件。
    private func stepStart(of stepID: String?, atOrBefore index: Int) -> CAOWorkflowEvent? {
        guard let stepID, !stepID.isEmpty else { return nil }
        var found: CAOWorkflowEvent?
        for event in events[0...min(index, events.count - 1)]
        where event.eventType == "step.started" && event.stepID == stepID {
            found = event
        }
        return found
    }

    /// 运行结局事件后面的用时说明（没有已知的开始时间就是空）。
    private func runDurationSuffix(_ event: CAOWorkflowEvent) -> String {
        guard let start = events.first(where: { $0.eventType == "run.started" }) else { return "" }
        guard let seconds = duration(from: start, to: event) else { return "" }
        return "（用时 " + formatDuration(seconds) + "）"
    }

    /// 两个事件之间过了多少秒。时间戳缺失或倒退时是 nil（不编一个时长出来）。
    private func duration(from start: CAOWorkflowEvent?, to end: CAOWorkflowEvent) -> Int? {
        guard let start,
              let startMs = CAOEventTime.milliseconds(start.ts),
              let endMs = CAOEventTime.milliseconds(end.ts) else {
            return nil
        }
        guard endMs >= startMs else { return nil }
        return Int((endMs - startMs) / 1000)
    }

    /// 秒数说成一句话。
    private func formatDuration(_ seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 60 { return String(total) + " 秒" }
        if total < 3600 {
            let rest = total % 60
            if rest == 0 { return String(total / 60) + " 分" }
            return String(total / 60) + " 分 " + String(rest) + " 秒"
        }
        let rest = (total % 3600) / 60
        if rest == 0 { return String(total / 3600) + " 时" }
        return String(total / 3600) + " 时 " + String(rest) + " 分"
    }
}

/// 事件时间戳的解析：服务端给的是秒精度的 UTC（形如 2026-12-17T16:57:08Z）。
enum CAOEventTime {
    /// 解析成毫秒时间戳。解析不了或缺时间是 nil。
    static func milliseconds(_ ts: String) -> Double? {
        guard !ts.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = formatter.date(from: ts) else { return nil }
        return date.timeIntervalSince1970 * 1000
    }
}
