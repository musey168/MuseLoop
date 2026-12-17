import Foundation

/// 通知的跳转路由（票 #22）。
///
/// 用户点了通知，App 得知道该跳回哪个 CAO session。
/// 路由信息有两个来源，优先级从高到低：
/// 1. 系统通知的 `userInfo`（系统原样带回来，最可靠）；
/// 2. 通知标识 `identifier` 里的字段（兜底：userInfo 可能缺字段）。
///
/// 标识的形状是 `museloop|<CAO session>|<terminal>|<种类>|<轮次>`，
/// 用 `|` 分是因为 CAO session 名由 CAO 自己生成，不含 `|`。
public enum NotificationRouter {
    /// userInfo 里放 CAO session 名的键。
    public static let sessionKey = "museloop.session"
    /// userInfo 里放 terminal 标识的键。
    public static let terminalKey = "museloop.terminal"
    /// userInfo 里放通知种类的键。
    public static let kindKey = "museloop.kind"
    /// 标识的分隔符。
    public static let separator = "|"
    /// 标识的前缀。
    public static let identifierPrefix = "museloop"

    /// 造一个通知标识。
    public static func makeIdentifier(
        sessionName: String,
        terminalID: String,
        kind: NotificationEventKind,
        epoch: Int
    ) -> String {
        [identifierPrefix, sessionName, terminalID, kind.rawValue, String(epoch)]
            .joined(separator: separator)
    }

    /// 从标识里取 CAO session 名。取不出就返回 nil，不猜。
    public static func sessionName(fromIdentifier identifier: String) -> String? {
        let parts = identifier.components(separatedBy: separator)
        guard parts.count >= 5, parts[0] == identifierPrefix else { return nil }
        let name = parts[1]
        return name.isEmpty ? nil : name
    }

    /// 从标识里取 terminal 标识。取不出就返回 nil。
    public static func terminalID(fromIdentifier identifier: String) -> String? {
        let parts = identifier.components(separatedBy: separator)
        guard parts.count >= 5, parts[0] == identifierPrefix else { return nil }
        let terminalID = parts[2]
        return terminalID.isEmpty ? nil : terminalID
    }

    /// 从 userInfo 里取 CAO session 名。取不出就返回 nil。
    public static func sessionName(fromUserInfo userInfo: [AnyHashable: Any]) -> String? {
        guard let name = userInfo[sessionKey] as? String, !name.isEmpty else { return nil }
        return name
    }

    /// 从 userInfo 里取 terminal 标识。取不出就返回 nil。
    public static func terminalID(fromUserInfo userInfo: [AnyHashable: Any]) -> String? {
        guard let id = userInfo[terminalKey] as? String, !id.isEmpty else { return nil }
        return id
    }

    /// 解析一条通知的跳转目标：CAO session 名与 terminal 标识。
    ///
    /// userInfo 优先，标识兜底。两个都没有就返回 nil（点开也不知道去哪，就别乱跳）。
    public static func route(
        identifier: String,
        userInfo: [AnyHashable: Any] = [:]
    ) -> (sessionName: String, terminalID: String?)? {
        let session = sessionName(fromUserInfo: userInfo) ?? sessionName(fromIdentifier: identifier)
        guard let session else { return nil }
        let terminal = terminalID(fromUserInfo: userInfo) ?? terminalID(fromIdentifier: identifier)
        return (sessionName: session, terminalID: terminal)
    }
}
