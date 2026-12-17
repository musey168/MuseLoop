import Foundation

/// 盯着 terminal 的原生状态，把状态变化变成通知事件（票 #22）。
///
/// 规则很简单：
/// - **状态变了**才可能是事件（第一次看到某个 terminal 只是建立基线，不通知）；
/// - 只有「完成了」与「需要处理」两类状态值得通知；
/// - 同一个事件（同一个 terminal、同一种状态、第几轮）只通知一次，去重键带上轮次。
///
/// 轮次的作用：terminal 做完一件事又被派了新活，再做完时应该再通知一次，
/// 但它停在「已完成」这件事本身不该被反复通知。
public struct TerminalStatusWatcher {
    /// 每个 terminal 最近一次看到的原生状态。
    public private(set) var lastStatus: [String: CAOTerminalStatus] = [:]
    /// 去重键集合：已经通知过的事件在里面，不再通知。
    public private(set) var notifiedKeys: Set<String> = []
    /// 轮次计数：`terminal|种类|状态` -> 第几轮。
    private var epochs: [String: Int] = [:]

    public init() {}

    /// 处理一次真实读到的 terminal 列表，返回这段时间发生的变化事件。
    ///
    /// - Parameter terminals: CAO 给的 terminal 列表（状态以它为准）。
    /// - Returns: 要通知的事件，按列表里的顺序排。
    public mutating func process(terminals: [CAOTerminalSummary]) -> [NotificationEvent] {
        var events: [NotificationEvent] = []
        for terminal in terminals {
            let previous = lastStatus[terminal.id]
            lastStatus[terminal.id] = terminal.status
            // 第一次看到它：只是建立基线，没有观察到变化，不通知。
            guard let previous else { continue }
            guard previous != terminal.status else { continue }
            guard let kind = NotificationEventKind.forStatus(terminal.status) else { continue }

            let counterKey = "\(terminal.id)|\(kind.rawValue)|\(terminal.status.rawValue)"
            let epoch = (epochs[counterKey] ?? 0) + 1
            epochs[counterKey] = epoch
            let dedupeKey = counterKey + "|" + String(epoch)
            guard !notifiedKeys.contains(dedupeKey) else { continue }
            notifiedKeys.insert(dedupeKey)

            events.append(NotificationEvent(
                kind: kind,
                terminalID: terminal.id,
                sessionName: terminal.sessionName,
                agentProfile: terminal.agentProfile,
                title: Self.title(for: kind),
                body: Self.body(for: kind, terminal: terminal),
                dedupeKey: dedupeKey
            ))
        }
        prune(keeping: Set(terminals.map { $0.id }))
        return events
    }

    /// 忘掉已经不存在的 terminal 的状态（它们走了，基线也就不用留了）。
    ///
    /// 去重键与轮次不删：同一个 terminal 的同一件事只该通知过一次。
    private mutating func prune(keeping alive: Set<String>) {
        lastStatus = lastStatus.filter { alive.contains($0.key) }
    }

    /// 通知标题。
    private static func title(for kind: NotificationEventKind) -> String {
        switch kind {
        case .completed: return "worker 完成了任务"
        case .needsAttention: return "worker 需要你处理"
        }
    }

    /// 通知正文：说清是谁、在哪个 CAO session、哪个 terminal。
    private static func body(for kind: NotificationEventKind, terminal: CAOTerminalSummary) -> String {
        let shortID = String(terminal.id.prefix(8))
        switch kind {
        case .completed:
            return "\(terminal.agentProfile) 在 CAO session \(terminal.sessionName) 里完成了任务（terminal \(shortID)）"
        case .needsAttention:
            return "\(terminal.agentProfile) 在 CAO session \(terminal.sessionName) 里等你处理（terminal \(shortID)）"
        }
    }
}
