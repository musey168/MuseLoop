import Foundation

/// 一条 inbox 消息的投递状态。
///
/// 取值与 CAO 后端的 MessageStatus 一致（`models/inbox.py`）：
/// pending（还在队列里）、delivered（已经贴到 terminal 的输入框）、failed（投递失败）。
public enum CAOInboxStatus: String, Equatable, Sendable, CaseIterable {
    case pending
    case delivered
    case failed

    /// 界面上的中文标签。
    public var displayName: String {
        switch self {
        case .pending: return "待投递"
        case .delivered: return "已送达"
        case .failed: return "投递失败"
        }
    }
}

/// 一条 inbox 消息（terminal 之间的消息投递记录）。
///
/// 字段与 `GET /terminals/{terminal_id}/inbox/messages` 的返回一一对应
/// （CAO 后端 `get_inbox_messages_endpoint` 的 result 组装）。
public struct CAOInboxMessage: Identifiable, Equatable, Sendable {
    /// 消息标识（CAO 库里是整数，这里统一当字符串用）。
    public let id: String
    /// 发送方 terminal 标识（App 手动发的消息是 `ui`）。
    public let senderID: String
    /// 接收方 terminal 标识。
    public let receiverID: String
    /// 消息正文（worker 的回执原文就在这里）。
    public let message: String
    /// 投递状态。
    public let status: CAOInboxStatus
    /// 落库时间。CAO 没给就是 nil。
    public let createdAt: Date?

    public init(
        id: String,
        senderID: String,
        receiverID: String,
        message: String,
        status: CAOInboxStatus,
        createdAt: Date?
    ) {
        self.id = id
        self.senderID = senderID
        self.receiverID = receiverID
        self.message = message
        self.status = status
        self.createdAt = createdAt
    }

    /// 从后端返回的一行 JSON 解析。
    ///
    /// 缺字段就返回 nil：宁可少一条，也不要造一条读不出来的话。
    public init?(json: [String: Any]) {
        let id = CAOInboxMessage.string(from: json["id"]) ?? ""
        let sender = json["sender_id"] as? String ?? ""
        let receiver = json["receiver_id"] as? String ?? ""
        let message = json["message"] as? String ?? ""
        let status = CAOInboxStatus(rawValue: (json["status"] as? String ?? "").lowercased()) ?? .pending
        guard !id.isEmpty, !sender.isEmpty, !receiver.isEmpty else { return nil }
        self.init(
            id: id,
            senderID: sender,
            receiverID: receiver,
            message: message,
            status: status,
            createdAt: CAOInboxMessage.date(from: json["created_at"])
        )
    }

    /// 标识字段可能是整数也可能是字符串（后端库里是整数），都收下。
    public static func string(from value: Any?) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    /// 解析时间：CAO 给的是 ISO-8601（带时区）。
    static func date(from value: Any?) -> Date? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}

/// 手动发一条 inbox 消息的结果。
///
/// 对应 `POST /terminals/{receiver_id}/inbox/messages` 的返回：
/// success、message_id、delivery（delivered / queued / failed / uncertain / in_progress）。
public struct CAOInboxSendResult: Equatable, Sendable {
    /// 这次投递本身成功没有（queued 与 in_progress 也算成功：消息已落库，只是还没贴进去）。
    public let success: Bool
    /// 消息标识。
    public let messageID: String?
    /// 投递结果的人话标签。
    public let delivery: String
    /// 失败原因（没有就为空）。
    public let error: String?

    public init(success: Bool, messageID: String?, delivery: String, error: String?) {
        self.success = success
        self.messageID = messageID
        self.delivery = delivery
        self.error = error
    }
}

/// CAO inbox 的客户端：读一个 terminal 的 inbox、往一个 terminal 的 inbox 发消息。
///
/// 数据来源只有 CAO（ADR 0003：CAO 为主）。App 不自己存消息正文，
/// 只在本地记「哪条消息读过了」（见 AppState 的 readInboxMessageIDs）。
public struct CAOInboxClient: @unchecked Sendable {
    /// HTTP 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一个 terminal 的 inbox。
    ///
    /// - Parameters:
    ///   - terminalID: 收消息的 terminal 标识。
    ///   - limit: 最多取多少条（后端上限 100）。
    ///   - status: 只取某个状态的消息（nil 表示全要）。
    ///   - order: `desc` 是新的在前，`asc` 是老的在前。
    ///   - senderID: 只取某个发送方的消息。
    public func fetchMessages(
        terminalID: String,
        limit: Int = 50,
        status: CAOInboxStatus? = nil,
        order: String = "desc",
        senderID: String? = nil
    ) throws -> [CAOInboxMessage] {
        guard var components = URLComponents(
            url: client.url(for: "/terminals/" + terminalID + "/inbox/messages"),
            resolvingAgainstBaseURL: false
        ) else {
            throw OperationError(
                location: "CAO inbox GET /terminals/" + terminalID + "/inbox/messages",
                usage: "terminal 标识是 8 位十六进制，地址由 cao-server 的 baseURL 决定",
                nextStep: "核对 terminal 标识，再重试",
                cause: "拼不出请求地址"
            )
        }
        var items = [
            URLQueryItem(name: "limit", value: String(min(max(limit, 1), 100))),
            URLQueryItem(name: "order", value: order)
        ]
        if let status {
            items.append(URLQueryItem(name: "status", value: status.rawValue))
        }
        if let senderID, !senderID.isEmpty {
            items.append(URLQueryItem(name: "sender_id", value: senderID))
        }
        components.queryItems = items
        guard let url = components.url else {
            throw OperationError(
                location: "CAO inbox GET /terminals/" + terminalID + "/inbox/messages",
                usage: "查询参数只有 limit、status、order、sender_id 四个",
                nextStep: "核对参数后重试",
                cause: "拼不出请求地址"
            )
        }
        let result = try client.request(method: "GET", url: url)
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO inbox GET " + url.absoluteString,
                usage: "这个接口返回一个 JSON 数组，每项是一条消息",
                nextStep: "确认 cao-server 版本是 2.5.5，再重试本操作",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOInboxMessage(json: $0) }
    }

    /// 往一个 terminal 的 inbox 发消息（CAO 会自己去贴到对方的输入框）。
    ///
    /// - Parameters:
    ///   - message: 消息正文（回执原文）。
    ///   - receiverID: 收消息的 terminal 标识。
    ///   - senderID: 发送方标识。App 手动发的消息用 `ui`（与 CAO Web UI 一致）。
    public func send(
        message: String,
        toReceiverID: String,
        senderID: String = "ui"
    ) throws -> CAOInboxSendResult {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw OperationError(
                location: "CAO inbox POST /terminals/" + toReceiverID + "/inbox/messages",
                usage: "message 是必填的查询参数，不能是空字符串",
                nextStep: "先写下要发的内容，再发",
                cause: "消息内容是空的"
            )
        }
        guard var components = URLComponents(
            url: client.url(for: "/terminals/" + toReceiverID + "/inbox/messages"),
            resolvingAgainstBaseURL: false
        ) else {
            throw OperationError(
                location: "CAO inbox POST /terminals/" + toReceiverID + "/inbox/messages",
                usage: "terminal 标识是 8 位十六进制，地址由 cao-server 的 baseURL 决定",
                nextStep: "核对 terminal 标识，再重试",
                cause: "拼不出请求地址"
            )
        }
        components.queryItems = [
            URLQueryItem(name: "sender_id", value: senderID),
            URLQueryItem(name: "message", value: text)
        ]
        guard let url = components.url else {
            throw OperationError(
                location: "CAO inbox POST /terminals/" + toReceiverID + "/inbox/messages",
                usage: "查询参数只有 sender_id 与 message 两个",
                nextStep: "核对参数后重试",
                cause: "拼不出请求地址"
            )
        }
        let result = try client.request(method: "POST", url: url)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO inbox POST " + url.absoluteString,
                usage: "这个接口返回一个 JSON 对象，里面有 success、message_id、delivery",
                nextStep: "确认 cao-server 版本是 2.5.5，再重试本操作",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return CAOInboxSendResult(
            success: (object["success"] as? Bool) ?? false,
            messageID: CAOInboxMessage.string(from: object["message_id"]),
            delivery: (object["delivery"] as? String) ?? "",
            error: object["error"] as? String
        )
    }
}
