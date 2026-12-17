import Foundation

/// 日志文件位置。默认 ~/Library/Logs/MuseLoop/museloop.log，
/// 可用环境变量 MUSELOOP_LOG_DIR 覆盖目录（检查与排障时用）。
public enum LogStore {
    public static let logDirectoryEnvironmentKey = "MUSELOOP_LOG_DIR"
    public static let fileName = "museloop.log"

    /// 日志目录。
    public static var directory: URL {
        if let override = ProcessInfo.processInfo.environment[logDirectoryEnvironmentKey], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MuseLoop", isDirectory: true)
    }

    /// 日志文件完整路径。
    public static var logFileURL: URL {
        directory.appendingPathComponent(fileName)
    }

    /// 默认的落盘 sink。
    public static func defaultSink() -> FileLogSink {
        FileLogSink(url: logFileURL)
    }
}
