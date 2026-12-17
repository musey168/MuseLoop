import Foundation

/// 请求 ID：每次探活/拉起一个唯一串，日志里 grep 它就能把一次操作的日志串起来。
public struct RequestID: Equatable, Sendable, CustomStringConvertible {
    public let value: String

    public init(value: String) {
        self.value = value
    }

    /// 生成一个可 grep 的请求 ID：req-<秒级时间戳>-<8 位十六进制随机数>。
    public static func generate(now: Date = Date()) -> RequestID {
        let stamp = Int(now.timeIntervalSince1970)
        let hex = RandomBytes.make(count: 4).map { String(format: "%02x", $0) }.joined()
        return RequestID(value: "req-\(stamp)-\(hex)")
    }

    public var description: String { value }
}

/// 随机字节来源，单独拆出来方便测试固定输出。
public enum RandomBytes {
    public static func make(count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255)
        }
        return bytes
    }
}

/// 日志级别。
public enum DaemonLogLevel: String, Sendable {
    case info = "INFO"
    case warning = "WARN"
    case error = "ERROR"
}

/// daemon 日志：写进 ~/Library/Logs/MuseLoop/daemons.log，同时打到标准输出。
///
/// 日志格式固定为：
/// `<ISO 时间> <级别> [<请求 ID>] <daemon> <消息>`
/// 请求 ID 单独一档，方便 `grep req-1713...` 把一次操作的日志捞出来。
public final class DaemonLogger {
    /// 日志文件路径。
    public let fileURL: URL
    /// 是否同时打到标准输出。默认关：App 的标准输出会被自检命令当成结果解析，
    /// daemon 日志只进文件（~/Library/Logs/MuseLoop/daemons.log）。
    public let echoesToStandardOutput: Bool

    private let lock = NSLock()
    private let formatter: ISO8601DateFormatter

    public init(fileURL: URL? = DaemonLogger.defaultLogFileURL(), echoesToStandardOutput: Bool = false) {
        self.fileURL = fileURL ?? DaemonLogger.defaultLogFileURL()!
        self.echoesToStandardOutput = echoesToStandardOutput
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        self.formatter = formatter
    }

    /// 默认日志位置：~/Library/Logs/MuseLoop/daemons.log。
    public static func defaultLogFileURL() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Library/Logs/MuseLoop/daemons.log")
    }

    /// 写一条日志。返回写入的整行文本，方便测试直接断言。
    @discardableResult
    public func log(
        _ level: DaemonLogLevel,
        _ message: String,
        daemon: DaemonID? = nil,
        requestID: RequestID
    ) -> String {
        let stamp = formatter.string(from: Date())
        let daemonPart = daemon.map { $0.rawValue } ?? "-"
        let line = "\(stamp) \(level.rawValue) [\(requestID.value)] \(daemonPart) \(message)"

        lock.lock()
        defer { lock.unlock() }
        append(line)
        if echoesToStandardOutput {
            print(line)
        }
        return line
    }

    private func append(_ line: String) {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            handle.seekToEndOfFile()
            handle.write(data)
        } else {
            try? data.write(to: fileURL)
        }
    }
}
