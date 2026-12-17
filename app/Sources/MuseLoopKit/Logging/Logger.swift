import Foundation

/// App 的日志入口。所有关键路径都从这里写日志。
public final class Logger {
    /// 全 App 共用的 logger，日志落到 ~/Library/Logs/MuseLoop/museloop.log。
    public static let shared = Logger(sink: LogStore.defaultSink())

    private let sink: LogSink
    private let minimumLevel: LogLevel

    public init(sink: LogSink, minimumLevel: LogLevel = .debug) {
        self.sink = sink
        self.minimumLevel = minimumLevel
    }

    /// 写一条日志。
    ///
    /// - Parameters:
    ///   - level: 级别。
    ///   - event: 事件名，形如 daemon.probe / session.create，固定小写加点。
    ///   - message: 一句人话，说清发生了什么。
    ///   - requestID: 链路 ID，来自 `beginRequest`。
    ///   - fields: 附加字段。规范里关键路径必带 subject（影响谁）。
    ///   - file/line: 记录调用点，回答「从哪查」。
    @discardableResult
    public func log(
        _ level: LogLevel,
        _ event: String,
        _ message: String,
        requestID: RequestID? = nil,
        fields: [String: String] = [:],
        file: String = #fileID,
        line: Int = #line
    ) -> LogEntry {
        guard level >= minimumLevel else {
            return LogEntry(level: level, requestID: requestID, event: event, message: message, fields: fields)
        }
        var allFields = fields
        allFields["source"] = sourceLabel(file: file, line: line)
        let entry = LogEntry(level: level, requestID: requestID, event: event, message: message, fields: allFields)
        sink.write(entry.jsonLine)
        return entry
    }

    /// 开一个请求上下文：拿到请求 ID，后续日志都带上它。
    @discardableResult
    public func beginRequest(
        _ event: String,
        _ message: String,
        fields: [String: String] = [:],
        file: String = #fileID,
        line: Int = #line
    ) -> RequestContext {
        let id = RequestID.next()
        log(.info, event, message, requestID: id, fields: fields, file: file, line: line)
        return RequestContext(id: id, logger: self, contextFields: fields)
    }

    /// 记录一次失败。错误日志必须带 location / usage / next_step 三个字段。
    @discardableResult
    public func failure(
        _ error: OperationError,
        requestID: RequestID? = nil,
        event: String = "operation.failed",
        fields: [String: String] = [:],
        file: String = #fileID,
        line: Int = #line
    ) -> LogEntry {
        var allFields = fields
        for (key, value) in error.logFields {
            allFields[key] = value
        }
        return log(
            .error,
            event,
            "操作失败：" + error.location,
            requestID: requestID,
            fields: allFields,
            file: file,
            line: line
        )
    }

    /// 调用点标签，回答「从哪查」。
    private func sourceLabel(file: String, line: Int) -> String {
        let name = file.split(separator: "/").last.map(String.init) ?? file
        return name + ":" + String(line)
    }
}

/// 一次请求的上下文。它带请求 ID，之后写的日志自动盖上这个 ID。
public final class RequestContext {
    /// 本次请求的 ID。
    public let id: RequestID
    private let logger: Logger
    /// 开请求时带的字段（例如 subject），链路上每条日志都自动带上。
    private let contextFields: [String: String]

    init(id: RequestID, logger: Logger, contextFields: [String: String]) {
        self.id = id
        self.logger = logger
        self.contextFields = contextFields
    }

    /// 写一条属于本请求的日志。
    @discardableResult
    public func log(
        _ level: LogLevel,
        _ event: String,
        _ message: String,
        fields: [String: String] = [:],
        file: String = #fileID,
        line: Int = #line
    ) -> LogEntry {
        var merged = contextFields
        for (key, value) in fields {
            merged[key] = value
        }
        return logger.log(level, event, message, requestID: id, fields: merged, file: file, line: line)
    }

    /// 记录本请求里的一次失败。
    @discardableResult
    public func failure(
        _ error: OperationError,
        event: String = "operation.failed",
        fields: [String: String] = [:],
        file: String = #fileID,
        line: Int = #line
    ) -> LogEntry {
        var merged = contextFields
        for (key, value) in fields {
            merged[key] = value
        }
        return logger.failure(error, requestID: id, event: event, fields: merged, file: file, line: line)
    }
}
