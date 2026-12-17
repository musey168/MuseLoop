import Foundation

/// 日志去处。一条日志渲染成 JSON 行后交给 sink 落地。
public protocol LogSink: AnyObject {
    func write(_ line: String)
}

/// 把日志写进文件的 sink。超过上限就滚动，保留若干个历史文件。
public final class FileLogSink: LogSink {
    /// 单个文件上限：5 MB。
    public static let defaultMaxBytes = 5 * 1024 * 1024
    /// 保留的历史文件个数。
    public static let defaultKeepFiles = 3

    public let url: URL
    private let maxBytes: Int
    private let keepFiles: Int
    private let queue = DispatchQueue(label: "com.museloop.logsink")
    private let fileManager = FileManager.default

    public init(url: URL, maxBytes: Int = FileLogSink.defaultMaxBytes, keepFiles: Int = FileLogSink.defaultKeepFiles) {
        self.url = url
        self.maxBytes = maxBytes
        self.keepFiles = keepFiles
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    public func write(_ line: String) {
        let data = (line + "\n").data(using: .utf8) ?? Data()
        queue.sync {
            rotateIfNeeded(incoming: data.count)
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                handle.write(data)
            } else {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    /// 当前日志文件大小，字节。
    public var currentSize: Int {
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? Int) ?? 0
    }

    /// 写之前先看要不要滚动：超过上限就依次改名 .1 .2 .3。
    private func rotateIfNeeded(incoming: Int) {
        guard currentSize + incoming > maxBytes else { return }
        let base = url.deletingPathExtension().lastPathComponent
        let dir = url.deletingLastPathComponent()
        let oldest = dir.appendingPathComponent(base + "." + String(keepFiles))
        try? fileManager.removeItem(at: oldest)
        if keepFiles > 1 {
            for index in stride(from: keepFiles - 1, through: 1, by: -1) {
                let from = dir.appendingPathComponent(base + "." + String(index))
                let to = dir.appendingPathComponent(base + "." + String(index + 1))
                if fileManager.fileExists(atPath: from.path) {
                    try? fileManager.removeItem(at: to)
                    try? fileManager.moveItem(at: from, to: to)
                }
            }
            let first = dir.appendingPathComponent(base + ".1")
            try? fileManager.removeItem(at: first)
            try? fileManager.moveItem(at: url, to: first)
        } else {
            try? fileManager.removeItem(at: url)
        }
    }
}

/// 把日志留在内存里的 sink，检查用。
public final class CapturingLogSink: LogSink {
    public private(set) var lines: [String] = []

    public init() {}

    public func write(_ line: String) {
        lines.append(line)
    }
}

/// 同时写多个 sink。
public final class TeeLogSink: LogSink {
    private let sinks: [LogSink]

    public init(_ sinks: [LogSink]) {
        self.sinks = sinks
    }

    public func write(_ line: String) {
        for sink in sinks {
            sink.write(line)
        }
    }
}
