import Foundation

/// 一次会话操作的唯一标识。
///
/// 格式固定为 `req_` 加 16 位小写十六进制（取 UUID 的前 8 字节），
/// 这样一条链路上的所有日志都能被一次 `grep req_xxxxxxxx` 捞出来。
public struct RequestID: Hashable, CustomStringConvertible, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// 生成一个新的请求 ID。
    public static func next() -> RequestID {
        let hex = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        return RequestID(rawValue: "req_" + hex.prefix(16))
    }

    public var description: String { rawValue }

    /// 日志字段名：JSON 里统一用 snake_case。
    public var fieldName: String { "request_id" }
}
