import Foundation

/// 一条日志。渲染成 JSON Lines（一行一条 JSON），方便 grep 与机器解析。
public struct LogEntry: Sendable {
    /// 敏感字段名里含这些词时，值会被替换成 `***`。
    static let redactedKeys = ["token", "secret", "password", "authorization", "api_key", "apikey", "cookie"]
    static let redactedPlaceholder = "***"

    public let timestamp: Date
    public let level: LogLevel
    public let requestID: RequestID?
    public let event: String
    public let message: String
    public let fields: [String: String]

    public init(
        timestamp: Date = Date(),
        level: LogLevel,
        requestID: RequestID?,
        event: String,
        message: String,
        fields: [String: String] = [:]
    ) {
        self.timestamp = timestamp
        self.level = level
        self.requestID = requestID
        self.event = event
        self.message = message
        self.fields = fields
    }

    /// 渲染成一行 JSON。字段顺序固定，方便人和脚本对照。
    public var jsonLine: String {
        var object: [String: String] = [
            "ts": ISO8601DateFormatter.museloop.string(from: timestamp),
            "level": level.rawValue,
            "event": event,
            "msg": message
        ]
        if let requestID {
            object[requestID.fieldName] = requestID.rawValue
        }
        for (key, value) in fields {
            object[key] = Self.redact(key: key, value: value)
        }
        // 自己拼 JSON，不走 JSONSerialization：它会把 / 转成 \/，
        // 那样 grep "POST /sessions" 就搜不到了。
        let body = object.keys.sorted()
            .map { key in "\"" + key + "\":" + Self.escape(object[key] ?? "") }
            .joined(separator: ",")
        return "{" + body + "}"
    }

    /// JSON 字符串转义。只转义必须的字符，斜杠原样保留。
    static func escape(_ text: String) -> String {
        var out = "\""
        for character in text {
            switch character {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if let ascii = character.asciiValue, ascii < 0x20 {
                    out += String(format: "\\u%04x", ascii)
                } else {
                    out.append(character)
                }
            }
        }
        return out + "\""
    }

    /// 敏感字段脱敏：键名命中敏感词就把值换成 `***`。
    static func redact(key: String, value: String) -> String {
        let lowered = key.lowercased()
        if redactedKeys.contains(where: { lowered.contains($0) }) {
            return redactedPlaceholder
        }
        return value
    }
}

extension ISO8601DateFormatter {
    /// 全 App 共用同一个时间格式器：UTC，毫秒精度。
    static let museloop: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()
}
