import Foundation

/// 通知的种类（票 #22）。
///
/// 只有两类值得打断人：**worker 干完了**，以及 **worker 在等人处理**。
/// 其余状态（空闲、在干活、已停止）不通知：它们不值得把人叫回来。
public enum NotificationEventKind: String, CaseIterable, Sendable {
    /// worker 干完了任务。
    case completed
    /// worker 在等人回答，或直接出错了。
    case needsAttention

    /// 界面上的中文标签。
    public var displayName: String {
        switch self {
        case .completed: return "已完成"
        case .needsAttention: return "需要处理"
        }
    }

    /// 这个 terminal 状态要不要通知。返回 nil 表示不通知。
    ///
    /// 状态以 CAO 给的为准（它源自 herdr-core 的原生状态）。
    public static func forStatus(_ status: CAOTerminalStatus) -> NotificationEventKind? {
        switch status {
        case .completed:
            return .completed
        case .waitingUserAnswer, .error:
            return .needsAttention
        case .idle, .processing, .stopped, .unknown:
            return nil
        }
    }
}

/// 一次要通知的事件：状态变化的结果，还不是通知本身。
///
/// 事件带一个去重键（`dedupeKey`）：同一个键只应该发一次通知。
public struct NotificationEvent: Equatable, Sendable {
    /// 通知种类。
    public let kind: NotificationEventKind
    /// CAO 的 terminal 标识（8 位十六进制）。
    public let terminalID: String
    /// 所属 CAO session 名。点通知要跳回的就是它。
    public let sessionName: String
    /// profile 名（角色）。
    public let agentProfile: String
    /// 通知标题。
    public let title: String
    /// 通知正文。
    public let body: String
    /// 去重键：同一个事件只发一次。
    public let dedupeKey: String

    public init(
        kind: NotificationEventKind,
        terminalID: String,
        sessionName: String,
        agentProfile: String,
        title: String,
        body: String,
        dedupeKey: String
    ) {
        self.kind = kind
        self.terminalID = terminalID
        self.sessionName = sessionName
        self.agentProfile = agentProfile
        self.title = title
        self.body = body
        self.dedupeKey = dedupeKey
    }
}

/// 交给系统的通知请求：事件变成了系统能懂的东西。
///
/// `identifier` 是给系统的唯一标识（同一个 identifier 只会有一条），
/// `userInfo` 带着跳转所需的 CAO session 名与 terminal 标识。
public struct NotificationRequest: Equatable, Sendable {
    /// 系统通知的标识。
    public let identifier: String
    /// 通知标题。
    public let title: String
    /// 通知正文。
    public let body: String
    /// 去重键。
    public let dedupeKey: String
    /// CAO 的 terminal 标识。
    public let terminalID: String
    /// CAO session 名（点通知跳回这里）。
    public let sessionName: String
    /// 通知种类。
    public let kind: NotificationEventKind
    /// 跳转用的附加信息。
    public let userInfo: [String: String]

    public init(
        identifier: String,
        title: String,
        body: String,
        dedupeKey: String,
        terminalID: String,
        sessionName: String,
        kind: NotificationEventKind,
        userInfo: [String: String]
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.dedupeKey = dedupeKey
        self.terminalID = terminalID
        self.sessionName = sessionName
        self.kind = kind
        self.userInfo = userInfo
    }
}
