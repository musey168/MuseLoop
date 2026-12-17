import Foundation

/// 关键路径失败时抛出的错误，必须同时说清三件事：
/// - 错在哪：location
/// - 正确用法：usage
/// - 下一步：nextStep
public struct OperationError: Error, CustomStringConvertible, Sendable {
    /// 错在哪：具体是哪个接口、哪个文件、哪一步。
    public let location: String
    /// 正确用法：这件事本来该怎么用。
    public let usage: String
    /// 下一步：出了这个错之后该做什么。
    public let nextStep: String
    /// 底层原因（错误码、系统报错原文等）。
    public let cause: String

    public init(location: String, usage: String, nextStep: String, cause: String) {
        self.location = location
        self.usage = usage
        self.nextStep = nextStep
        self.cause = cause
    }

    public var description: String {
        location + "：" + cause + "。用法：" + usage + "。下一步：" + nextStep
    }

    /// 写进日志的字段，键名与规范一致。
    public var logFields: [String: String] {
        [
            "location": location,
            "usage": usage,
            "next_step": nextStep,
            "cause": cause
        ]
    }
}
