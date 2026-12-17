import Foundation
import UserNotifications

/// 真的把通知交给 macOS 通知中心（票 #22）。
///
/// 环境限制说清楚：
/// - 进程得是一个真正的 App（打包过、有 bundle identifier），否则系统通知接口不可用；
/// - 没有图形会话时（后台进程、CI 容器）系统也不会弹窗。
///
/// 这两种情况下都返回 `loggedOnly`：请求本身照样记进日志，
/// 所以「通知发出去了」这件事在日志里永远看得见。
public final class SystemNotificationPoster: NotificationPosting {
    public init() {}

    /// 当前进程能不能用系统通知。
    public static var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    @discardableResult
    public func post(_ request: NotificationRequest) -> NotificationDelivery {
        guard Self.isAvailable else {
            return .loggedOnly(reason: "当前进程不是打包过的 App，系统通知接口不可用")
        }
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.body = request.body
        content.userInfo = request.userInfo
        let notification = UNNotificationRequest(
            identifier: request.identifier,
            content: content,
            trigger: nil
        )
        let center = UNUserNotificationCenter.current()
        center.add(notification) { error in
            if let error {
                Logger.shared.log(
                    .warn,
                    "app.notification.system_failed",
                    "系统通知中心收下通知时出错：" + error.localizedDescription,
                    fields: [
                        "subject": "museloop-app",
                        "notification_id": request.identifier,
                        "dedupe_key": request.dedupeKey
                    ]
                )
            }
        }
        return .delivered
    }
}
