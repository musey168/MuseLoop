import Foundation

/// 通知发出去的结果。
public enum NotificationDelivery: Equatable, Sendable {
    /// 已经交给系统了（系统弹不弹是系统的事，App 这边请求发出去了）。
    case delivered
    /// 没交给系统：环境不允许（例如进程没有 App bundle，或没有图形会话）。
    /// 只记了日志。
    case loggedOnly(reason: String)
}

/// 发通知的接口（票 #22）。
///
/// 抽成接口是为了让「发通知」这一步可以被检查直接观察：
/// 检查要看到请求的内容与去重行为，而不是等系统弹窗。
public protocol NotificationPosting: AnyObject {
    /// 发一条通知，返回真实投递结果。
    @discardableResult
    func post(_ request: NotificationRequest) -> NotificationDelivery
}

/// 把请求记下来的通知出口（检查用）。
///
/// 它不是替身：系统那一步由 `SystemNotificationPoster` 走真实接口，
/// 这里只负责把「发了什么」留下来给检查断言。
public final class RecordingNotificationPoster: NotificationPosting {
    /// 已经发出去的请求，按顺序排。
    public private(set) var requests: [NotificationRequest] = []
    /// 每次投递的结果。
    public private(set) var deliveries: [NotificationDelivery] = []

    public init() {}

    @discardableResult
    public func post(_ request: NotificationRequest) -> NotificationDelivery {
        requests.append(request)
        let delivery = NotificationDelivery.delivered
        deliveries.append(delivery)
        return delivery
    }

    /// 发出去过几条。
    public var count: Int { requests.count }
}
