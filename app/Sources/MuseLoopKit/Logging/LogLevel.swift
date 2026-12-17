import Foundation

/// 日志级别。完整规范见 `docs/logging-spec.md`。
public enum LogLevel: String, Comparable, CaseIterable, Sendable {
    case debug
    case info
    case warn
    case error

    /// 级别排序用的严重度，数字越大越严重。
    public var severity: Int {
        switch self {
        case .debug: return 10
        case .info: return 20
        case .warn: return 30
        case .error: return 40
        }
    }

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.severity < rhs.severity
    }
}
