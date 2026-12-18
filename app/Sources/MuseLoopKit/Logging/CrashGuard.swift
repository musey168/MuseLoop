import Foundation
import Combine

/// 崩的方式。
public enum CrashKind: String, Sendable {
    /// 运行中被 App 级兜底接住的错误：进程还在，界面上给出了提示。
    case caught
    /// 真崩了：进程收到信号（Swift 的致命错误、数组越界、段错误都走这条）。
    case uncaughtSignal = "uncaught_signal"
    /// 真崩了：进程抛出未捕获的 Objective-C 异常。
    case uncaughtException = "uncaught_exception"
}

/// 一次崩溃的记录：说清「发生了什么」与「下一步」。
public struct CrashNotice: Equatable, Sendable {
    /// 记录标识（认领时用）。
    public let id: String
    /// 崩了的时间。
    public let timestamp: Date
    /// 崩的方式。
    public let kind: CrashKind
    /// 发生了什么：一句话人话。
    public let summary: String
    /// 细节：错误原文或信号名。
    public let detail: String
    /// 下一步：出了这个事该做什么。
    public let nextStep: String
    /// 哪一块崩了。
    public let context: String
    /// 崩溃日志的落盘位置。
    public let logPath: String

    public init(
        id: String,
        timestamp: Date,
        kind: CrashKind,
        summary: String,
        detail: String,
        nextStep: String,
        context: String,
        logPath: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.summary = summary
        self.detail = detail
        self.nextStep = nextStep
        self.context = context
        self.logPath = logPath
    }
}

/// App 级崩溃兜底（票 #52 B7）。
///
/// 做什么：
/// 1. 装上信号与未捕获异常的处理器：真崩的时候先把崩溃记录写进
///    `~/Library/Logs/MuseLoop/crash.log`，再按标准方式结束进程——
///    不是一声不响地没了。
/// 2. 运行中的错误交给 `record(error:context:)`：写记录 + 在界面上给出提示，进程不退出。
/// 3. 下次启动读出上一次没认领的崩溃记录，界面上提示「上次崩了」。
///
/// 崩溃日志格式：JSON Lines，一行一条 JSON。字段顺序固定：
/// `kind` / `context` / `detail` / `log_path` / `next_step` / `summary` / `ts` / `id`。
/// 认领一条记录时追加一行 `kind=acknowledged`，里面带被认领的 `id`。
/// `ts` 与 `id` 放在最后：信号处理里只有这两个是运行时才算的，
/// 前面的字段在装处理器时就渲染好了（信号处理里不能分配内存）。
public final class CrashGuard: ObservableObject {
    /// 全 App 共用的兜底。
    public static let shared = CrashGuard()

    /// 崩溃日志文件名。目录跟主日志同一个（可用 `MUSELOOP_LOG_DIR` 覆盖）。
    public static let fileName = "crash.log"

    /// 崩溃日志的落盘位置。
    public static var logURL: URL {
        LogStore.directory.appendingPathComponent(fileName)
    }

    /// 界面上的提示（出了事才有值）。
    @Published public private(set) var notice: CrashNotice?

    /// 处理器装上了没有。
    public private(set) var isInstalled = false

    /// 这一份崩溃日志落在哪儿（自检时可以指到临时文件）。
    public let logURL: URL
    private let lock = NSLock()
    private var storedNotice: CrashNotice?
    private let sink: FileLogSink

    public init(sink: FileLogSink? = nil, logURL: URL? = nil) {
        let url = logURL ?? CrashGuard.logURL
        self.logURL = url
        self.sink = sink ?? FileLogSink(url: url)
        // 启动时读一次：上一次崩了还没认领，这次开起来就提示。
        let pending = CrashGuard.readPendingNotice(from: url)
        storedNotice = pending
        notice = pending
    }

    /// 当前提示（线程安全，界面外的代码也能读）。
    public var currentNotice: CrashNotice? {
        lock.lock()
        defer { lock.unlock() }
        return storedNotice
    }

    /// 记一次运行中的错误：写记录 + 在界面上给出提示。进程不退出。
    @discardableResult
    public func record(error: Error, context: String) -> CrashNotice {
        let detail: String
        if let operationError = error as? OperationError {
            detail = operationError.description
        } else if let caoError = error as? CAOError {
            detail = caoError.description
        } else {
            detail = String(describing: error)
        }
        return record(kind: .caught, detail: detail, context: context)
    }

    /// 记一次崩溃：写记录 + 在界面上给出提示。
    @discardableResult
    public func record(kind: CrashKind, detail: String, context: String) -> CrashNotice {
        let path = logURL.path
        let notice = CrashNotice(
            id: UUID().uuidString,
            timestamp: Date(),
            kind: kind,
            summary: CrashGuard.summary(for: kind, detail: detail),
            detail: detail,
            nextStep: CrashGuard.nextStep(for: kind, logPath: path),
            context: context,
            logPath: path
        )
        sink.write(CrashGuard.jsonLine(for: notice))
        setNotice(notice)
        Logger.shared.log(
            .error,
            "app.crash",
            notice.summary,
            fields: [
                "subject": "museloop-app",
                "crash_kind": kind.rawValue,
                "context": context,
                "next_step": notice.nextStep
            ]
        )
        return notice
    }

    /// 提示已经看过了：记一笔，下次启动不再提示。
    ///
    /// 幂等：先把当前提示原子地取走，再写认领标记；
    /// 没有提示可认领时直接返回（重复点「知道了」不会多写、不会出错）。
    public func dismiss() {
        lock.lock()
        let current = storedNotice
        storedNotice = nil
        lock.unlock()
        guard let current else { return }
        sink.write(CrashGuard.acknowledgedLine(for: current))
        if Thread.isMainThread {
            notice = nil
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.notice = nil
            }
        }
    }

    /// 装上信号与未捕获异常的处理器。装过一次就不再装。
    public func install() {
        guard !isInstalled else { return }
        isInstalled = true
        let path = logURL.path
        let state = CrashSignalState.shared
        // 真崩时直接写这个 fd：信号处理里不能做会分配内存的事。
        state.descriptor = open(path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        state.logPath = path
        // 一个进程最多崩一次，记录标识在装处理器时就定下来。
        state.identifier = CrashSignalState.cString(
            "c-" + String(Int(Date().timeIntervalSince1970)) + "-" + String(getpid())
        )
        // 信号：Swift 的致命错误、数组越界、段错误都会走到这里。
        for number in CrashSignalState.handledSignals {
            let name = CrashSignalState.signalName(number)
            // 前缀在装处理器时就渲染好：信号处理里只做拼字符串与写文件。
            state.prefixes[number] = CrashSignalState.prefix(
                kind: CrashKind.uncaughtSignal.rawValue,
                context: "museloop-app",
                detail: name,
                logPath: path,
                nextStep: CrashGuard.nextStep(for: .uncaughtSignal, logPath: path),
                summary: CrashGuard.summary(for: .uncaughtSignal, detail: name)
            )
            // 记下原来的处理器：真崩时先让它把标准的崩溃报告（Swift 回溯）打出来。
            let previous = signal(number, SIG_IGN)
            state.previous[number] = previous
            signal(number, museloopSignalHandler)
        }
        // Objective-C 的未捕获异常。
        NSSetUncaughtExceptionHandler(museloopExceptionHandler)
    }

    /// 上一次崩了还没认领的记录（下次启动提示用）。
    ///
    /// 口径：看**最近一条**崩溃记录——它没被认领才提示。
    /// 认领过就不再提示（日志里留着历史，但不再反复打扰人）。
    /// 这样「认领之后不再提示」跟日志里还躺着多少条旧记录无关。
    public static func readPendingNotice(from url: URL) -> CrashNotice? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var acknowledged: Set<String> = []
        var latestCrash: CrashNotice?
        for line in text.split(separator: "\n") {
            guard let object = CrashGuard.parseObject(String(line)) else { continue }
            let kind = object["kind"] ?? ""
            if kind == "acknowledged" {
                if let ackID = object["ack_id"] { acknowledged.insert(ackID) }
                continue
            }
            guard let notice = CrashGuard.notice(from: object) else { continue }
            latestCrash = notice
        }
        guard let latestCrash else { return nil }
        return acknowledged.contains(latestCrash.id) ? nil : latestCrash
    }

    /// 「发生了什么」的一句话。
    public static func summary(for kind: CrashKind, detail: String) -> String {
        switch kind {
        case .caught:
            return "MuseLoop 出了一处错误，已经被兜底接住，App 还能用。"
        case .uncaughtSignal:
            return "MuseLoop 崩了（收到 " + detail + "），App 已经退出。"
        case .uncaughtException:
            return "MuseLoop 崩了（未捕获的 Objective-C 异常），App 已经退出。"
        }
    }

    /// 「下一步」：出了这个事该做什么。
    public static func nextStep(for kind: CrashKind, logPath: String) -> String {
        switch kind {
        case .caught:
            return "按下面「发生了什么」里的提示处理；还不行就打开崩溃日志 "
                + logPath + " 看最后一条记录，把这个文件发给维护 MuseLoop 的人。"
        case .uncaughtSignal, .uncaughtException:
            return "重新打开 MuseLoop 继续用；崩溃原因在崩溃日志 "
                + logPath + " 的最后一条记录里。反复崩就把这个文件发给维护 MuseLoop 的人。"
        }
    }

    /// 一条崩溃记录渲染成一行 JSON（字段顺序固定，见类型注释）。
    static func jsonLine(for notice: CrashNotice) -> String {
        let head = CrashSignalState.prefix(
            kind: notice.kind.rawValue,
            context: notice.context,
            detail: notice.detail,
            logPath: notice.logPath,
            nextStep: notice.nextStep,
            summary: notice.summary
        )
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        // 前缀已经开到 "ts":" 上了，这里直接接时间原文，
        // 后面 "","id":" 那段负责把 ts 的引号闭上（与信号路径同一套拼法）。
        return String(cString: head)
            + formatter.string(from: notice.timestamp)
            + "\",\"id\":"
            + quote(notice.id)
            + "}"
    }

    /// 认领一行 JSON。
    static func acknowledgedLine(for notice: CrashNotice) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return "{\"kind\":\"acknowledged\",\"ack_id\":" + quote(notice.id)
            + ",\"ts\":" + quote(formatter.string(from: notice.timestamp)) + "}"
    }

    /// JSON 字符串转义（与主日志同一套口径：斜杠不转义）。
    ///
    /// `LogEntry.escape` 自己就带两端引号，这里直接用它，不要再包一层。
    static func quote(_ text: String) -> String {
        LogEntry.escape(text)
    }

    /// 解析一行 JSON。
    static func parseObject(_ line: String) -> [String: String]? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else { return nil }
        var result: [String: String] = [:]
        for (key, value) in dictionary {
            if let text = value as? String {
                result[key] = text
            } else if let number = value as? NSNumber {
                result[key] = number.stringValue
            }
        }
        return result
    }

    /// 从一行 JSON 还原一条崩溃记录。
    private static func notice(from object: [String: String]) -> CrashNotice? {
        guard let kindRaw = object["kind"], let kind = CrashKind(rawValue: kindRaw) else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let timestamp = object["ts"].flatMap { formatter.date(from: $0) } ?? Date()
        return CrashNotice(
            id: object["id"] ?? "",
            timestamp: timestamp,
            kind: kind,
            summary: object["summary"] ?? "",
            detail: object["detail"] ?? "",
            nextStep: object["next_step"] ?? "",
            context: object["context"] ?? "",
            logPath: object["log_path"] ?? ""
        )
    }

    /// 更新提示（界面上的那份 + 线程安全的那份）。
    private func setNotice(_ newValue: CrashNotice?) {
        lock.lock()
        storedNotice = newValue
        lock.unlock()
        if Thread.isMainThread {
            notice = newValue
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.notice = newValue
            }
        }
    }
}

// MARK: - 真崩的时候（信号与未捕获异常）

/// 信号处理里能用的状态。放在文件级是为了让 C 函数指针能拿到它。
final class CrashSignalState {
    static let shared = CrashSignalState()

    /// 崩溃日志的文件描述符。
    var descriptor: Int32 = -1
    /// 崩溃日志的路径（写进记录里）。
    var logPath: String = ""
    /// 每个信号对应的记录前缀（装处理器时就渲染好）。
    var prefixes: [Int32: [CChar]] = [:]
    /// 原来的信号处理器（装处理器时记下）。
    var previous: [Int32: (@convention(c) (Int32) -> Void)] = [:]
    /// 这次进程的崩溃记录标识（装处理器时就定下来）。
    var identifier: [CChar] = CrashSignalState.cString("c-unknown")

    /// 已经处理过一次（防止递归）。
    private var handling = false

    /// 接管的信号。
    static let handledSignals: [Int32] = [SIGILL, SIGABRT, SIGTRAP, SIGSEGV, SIGBUS, SIGFPE]

    /// 处理一个信号：写一条崩溃记录，然后按标准方式结束进程。
    func handle(signal number: Int32) {
        guard !handling else { exit(CrashGuard.crashExitCode) }
        handling = true
        let name = CrashSignalState.signalName(number)
        let prefix = prefixes[number] ?? CrashSignalState.prefix(
            kind: CrashKind.uncaughtSignal.rawValue,
            context: "museloop-app",
            detail: name,
            logPath: logPath,
            nextStep: CrashGuard.nextStep(for: .uncaughtSignal, logPath: logPath),
            summary: CrashGuard.summary(for: .uncaughtSignal, detail: name)
        )
        writeRecord(prefix: prefix)
        // 让原来的处理器把标准的崩溃报告打出来（Swift 回溯就在里面）。
        if let previousHandler = previous[number] {
            // SIG_DFL 是 0，SIG_IGN 是 1：这两种不用调用。
            let address = unsafeBitCast(previousHandler, to: Int.self)
            if address != 0 && address != 1 {
                previousHandler(number)
            }
        }
        // 恢复默认处理再抛一次：让进程按标准方式结束（父进程看得到是真崩了）。
        signal(number, SIG_DFL)
        raise(number)
        exit(CrashGuard.crashExitCode)
    }

    /// 处理一个未捕获的 Objective-C 异常：写一条崩溃记录，然后退出。
    func handle(exception: NSException) {
        guard !handling else { exit(CrashGuard.crashExitCode) }
        handling = true
        let detail = (exception.reason ?? "未知原因") + "（" + exception.name.rawValue + "）"
        let prefix = CrashSignalState.prefix(
            kind: CrashKind.uncaughtException.rawValue,
            context: "museloop-app",
            detail: detail,
            logPath: logPath,
            nextStep: CrashGuard.nextStep(for: .uncaughtException, logPath: logPath),
            summary: CrashGuard.summary(for: .uncaughtException, detail: detail)
        )
        writeRecord(prefix: prefix)
        exit(CrashGuard.crashExitCode)
    }

    /// 往崩溃日志里写一条记录。
    ///
    /// 信号处理里只做拼字符串与写文件这两件事：不分配内存，不碰 Objective-C。
    private func writeRecord(prefix: [CChar]) {
        guard descriptor >= 0 else { return }
        // 时间：gmtime_r 与 strftime 不分配内存，可以在信号处理里用。
        var now = time(nil)
        var parts = tm()
        _ = gmtime_r(&now, &parts)
        var stamp = [CChar](repeating: 0, count: 64)
        strftime(&stamp, stamp.count, "%Y-%m-%dT%H:%M:%SZ", &parts)
        var line = [CChar](repeating: 0, count: 8192)
        let total = line.withUnsafeMutableBufferPointer { output -> Int in
            guard let out = output.baseAddress else { return 0 }
            return prefix.withUnsafeBufferPointer { head -> Int in
                stamp.withUnsafeBufferPointer { text -> Int in
                    identifier.withUnsafeBufferPointer { ident -> Int in
                        guard let headBase = head.baseAddress,
                              let textBase = text.baseAddress,
                              let identBase = ident.baseAddress else { return 0 }
                        var length = strlcpy(out, headBase, output.count)
                        length = strlcat(out, textBase, output.count)
                        length = strlcat(out, "\",\"id\":\"", output.count)
                        length = strlcat(out, identBase, output.count)
                        length = strlcat(out, "\"}\n", output.count)
                        return length
                    }
                }
            }
        }
        guard total > 0 else { return }
        line.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = write(descriptor, base, total)
        }
    }

    /// 渲染一条记录的前缀（从 kind 到 summary，后面接 ts 与 id）。
    ///
    /// 字段顺序固定：kind / context / detail / log_path / next_step / summary / ts / id。
    /// 结尾停在 `"ts":"` 上——信号处理里只有 ts 与 id 是运行时才算的。
    static func prefix(
        kind: String,
        context: String,
        detail: String,
        logPath: String,
        nextStep: String,
        summary: String
    ) -> [CChar] {
        let text = "{\"kind\":" + CrashGuard.quote(kind)
            + ",\"context\":" + CrashGuard.quote(context)
            + ",\"detail\":" + CrashGuard.quote(detail)
            + ",\"log_path\":" + CrashGuard.quote(logPath)
            + ",\"next_step\":" + CrashGuard.quote(nextStep)
            + ",\"summary\":" + CrashGuard.quote(summary)
            + ",\"ts\":\""
        return cString(text)
    }

    /// 把一段文字变成 C 字符串（末尾带结束符）。
    static func cString(_ text: String) -> [CChar] {
        let count = text.utf8.count + 1
        var buffer = [CChar](repeating: 0, count: count)
        buffer.withUnsafeMutableBufferPointer { target in
            guard let base = target.baseAddress else { return }
            text.withCString { source in
                _ = strlcpy(base, source, target.count)
            }
        }
        return buffer
    }

    /// 信号名。人看的名字，跟系统的一样。
    static func signalName(_ number: Int32) -> String {
        switch number {
        case SIGILL: return "SIGILL"
        case SIGABRT: return "SIGABRT"
        case SIGTRAP: return "SIGTRAP"
        case SIGSEGV: return "SIGSEGV"
        case SIGBUS: return "SIGBUS"
        case SIGFPE: return "SIGFPE"
        default: return "信号 " + String(number)
        }
    }
}

/// 真崩时的退出码：跟普通退出区分开，验收脚本一眼看得出这是崩了。
public extension CrashGuard {
    static let crashExitCode: Int32 = 86
}

/// 信号处理函数（C 函数指针，不能捕获上下文）。
private func museloopSignalHandler(_ number: Int32) {
    CrashSignalState.shared.handle(signal: number)
}

/// 未捕获异常处理函数。
private func museloopExceptionHandler(_ exception: NSException) {
    CrashSignalState.shared.handle(exception: exception)
}
