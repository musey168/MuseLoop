import Foundation

/// 把事件派发成通知（票 #22）。
///
/// 这一层管两件事：
/// - **去重**：同一个去重键只发一次，重复的记一条 `app.notification.suppressed` 日志；
/// - **留痕**：每发一条都写一条 `app.notification.posted` 日志，带通知内容与去重键。
public final class NotificationDispatcher {
    private let poster: NotificationPosting
    private let logger: Logger
    /// 已经发出去过的去重键。
    private var postedKeys: Set<String> = []

    /// 造一个派发器。
    /// - Parameters:
    ///   - poster: 通知出口。默认是真正的系统通知。
    ///   - logger: 日志。默认是 App 的全局日志。
    public init(poster: NotificationPosting = SystemNotificationPoster(), logger: Logger = .shared) {
        self.poster = poster
        self.logger = logger
    }

    /// 派发一批事件。
    ///
    /// - Returns: 真正发出去的请求（被去重挡掉的不在里面）。
    @discardableResult
    public func dispatch(_ events: [NotificationEvent]) -> [NotificationRequest] {
        var sent: [NotificationRequest] = []
        for event in events {
            guard !postedKeys.contains(event.dedupeKey) else {
                logger.log(
                    .info,
                    "app.notification.suppressed",
                    "同一个事件不重复通知",
                    fields: [
                        "subject": "museloop-app",
                        "dedupe_key": event.dedupeKey,
                        "session": event.sessionName,
                        "terminal": event.terminalID
                    ]
                )
                continue
            }
            postedKeys.insert(event.dedupeKey)

            let identifier = NotificationRouter.makeIdentifier(
                sessionName: event.sessionName,
                terminalID: event.terminalID,
                kind: event.kind,
                epoch: Self.epoch(fromDedupeKey: event.dedupeKey)
            )
            let request = NotificationRequest(
                identifier: identifier,
                title: event.title,
                body: event.body,
                dedupeKey: event.dedupeKey,
                terminalID: event.terminalID,
                sessionName: event.sessionName,
                kind: event.kind,
                userInfo: [
                    NotificationRouter.sessionKey: event.sessionName,
                    NotificationRouter.terminalKey: event.terminalID,
                    NotificationRouter.kindKey: event.kind.rawValue
                ]
            )
            let delivery = poster.post(request)
            logger.log(
                .info,
                "app.notification.posted",
                "发出通知：" + event.title,
                fields: [
                    "subject": "museloop-app",
                    "notification_id": request.identifier,
                    "dedupe_key": request.dedupeKey,
                    "kind": event.kind.rawValue,
                    "session": request.sessionName,
                    "terminal": request.terminalID,
                    "title": request.title,
                    "body": request.body,
                    "delivery": Self.deliveryText(delivery)
                ]
            )
            sent.append(request)
        }
        return sent
    }

    /// 已经发出去过几个去重键。
    public var postedCount: Int { postedKeys.count }

    /// 从去重键里取出轮次（去重键的形状：terminal|种类|状态|轮次）。
    private static func epoch(fromDedupeKey key: String) -> Int {
        let parts = key.components(separatedBy: "|")
        guard let last = parts.last, let value = Int(last) else { return 1 }
        return value
    }

    /// 投递结果的文字（写进日志）。
    private static func deliveryText(_ delivery: NotificationDelivery) -> String {
        switch delivery {
        case .delivered: return "delivered"
        case .loggedOnly(let reason): return "logged_only: " + reason
        }
    }
}
