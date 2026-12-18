import AppKit
import Foundation
import MuseLoopKit
import UserNotifications

/// 系统通知的接线（票 #22）。
///
/// 这一层只做三件事：
/// 1. 申请通知权限（用户没授权就发不出去，先问一句）；
/// 2. 把「用户点了哪条通知」翻译成「回到哪个 CAO session、哪个 terminal」；
/// 3. App 在前台时也把通知横幅显示出来（不然用户以为没通知）。
///
/// 通知内容与去重在 `MuseLoopKit` 的 Notifications 里，这里不掺和。
final class NotificationCenterBridge: NSObject, UNUserNotificationCenterDelegate {
    /// 当前进程里的桥（AppDelegate 用）。
    static let shared = NotificationCenterBridge()

    /// 用户点了通知：回调带上 CAO session 名与 terminal 标识。
    var onOpenSession: ((String, String?) -> Void)?

    /// 通知权限 granted / denied / notDetermined。
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    /// 装上代理并申请权限。App 启动时调用一次。
    ///
    /// 进程不是打包过的 App 时不做任何系统调用：系统通知接口在那种进程里
    /// 不可用，硬调会直接把进程带崩（通知内容仍然照常记日志）。
    func install() {
        guard SystemNotificationPoster.isAvailable else {
            Logger.shared.log(
                .info,
                "app.notification.unavailable",
                L10n.s("The current process is not the packaged app, so the system notification wiring is skipped (notifications are still logged)"),
                fields: ["subject": "museloop-app"]
            )
            return
        }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            let status: UNAuthorizationStatus = granted ? .authorized : .denied
            DispatchQueue.main.async {
                self?.authorizationStatus = status
                Logger.shared.log(
                    .info,
                    "app.notification.authorized",
                    granted ? L10n.s("System notification permission granted") : L10n.s("System notification permission was not granted, so notifications only go to the log"),
                    fields: [
                        "subject": "museloop-app",
                        "granted": granted ? "yes" : "no",
                        "error": error?.localizedDescription ?? ""
                    ]
                )
            }
        }
    }

    /// App 在前台时也把通知显示出来。
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    /// 用户点了通知：回到对应的 CAO session。
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        DispatchQueue.main.async { [weak self] in
            self?.handleClick(identifier: request.identifier, userInfo: request.content.userInfo)
        }
        completionHandler()
    }

    /// 处理「用户点了通知」：解析出 CAO session 名与 terminal 标识，交给 App 跳转。
    ///
    /// 与系统通知的接线分开写，是为了让自检能直接调这一段：
    /// 系统那边只能真弹窗，路由这一段必须能自己验。
    @discardableResult
    func handleClick(identifier: String, userInfo: [AnyHashable: Any]) -> (sessionName: String, terminalID: String?)? {
        let route = NotificationRouter.route(identifier: identifier, userInfo: userInfo)
        Logger.shared.log(
            .info,
            "app.notification.clicked",
            route == nil ? L10n.s("The notification was clicked but it is unclear which CAO session to return to") : L10n.s("Notification clicked, returned to CAO session ") + (route?.sessionName ?? ""),
            fields: [
                "subject": "museloop-app",
                "notification_id": identifier,
                "session": route?.sessionName ?? "",
                "terminal": route?.terminalID ?? ""
            ]
        )
        if let route {
            onOpenSession?(route.sessionName, route.terminalID)
        }
        return route
    }
}
