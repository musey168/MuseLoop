import Foundation

/// herdr-core 的唯一出口：起一个 hc connect 子进程，用 stdin/stdout 说 JSON-RPC。
///
/// 做法照抄 CAO 自己的客户端 src/cli_agent_orchestrator/clients/hc_rpc.py：
/// - 线上格式是 JSON-RPC 2.0，一行一个 JSON 对象；
/// - 客户端发 hello 握手，之后按 id 匹配响应；
/// - plain 模式下 core 一次只处理一个请求，所以同一个连接上的调用要串行。
///
/// 与 CAO 侧（CAOTransport/CAOClient）并列：那边走 HTTP，这边走 hc connect 子进程。
public enum HCTransport {
    /// 客户端环境里要剔除的变量：它们会把 hc 指向调用方的 core，而不是本 session 的 core。
    /// 依据：herdr-core 文档 security.md「HC_SOCKET overrides the client endpoint」。
    public static let callerCoreEnvironmentKeys = [
        "HC_TERMINAL_ID",
        "HC_TERMINAL_SOCKET",
        "HC_SCOPE",
        "HC_SOCKET"
    ]

    /// 找 hc 可执行文件。先看环境变量，再在 PATH 上找 hc，找不到才找 herdr-core。
    public static func locateBinary(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        if let explicit = environment["MUSELOOP_HC_BINARY"], !explicit.isEmpty {
            return explicit
        }
        let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/local/bin"
        for name in ["hc", "herdr-core"] {
            for directory in path.split(separator: ":") {
                let candidate = String(directory) + "/" + name
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    /// 造一个 hc connect 子进程要用的环境：剔掉调用方 core 的变量，写上 HC_SESSION。
    public static func makeEnvironment(
        session: String,
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env = base
        for key in callerCoreEnvironmentKeys {
            env.removeValue(forKey: key)
        }
        env["HC_SESSION"] = session
        return env
    }
}

/// 一条 hc connect 连接：负责起进程、逐行读写 JSON-RPC。
final class HCConnection {
    /// 收到的消息队列（按行解析出来的 JSON 对象）。
    private var messages: [[String: Any]] = []
    /// 连接是否已经断了（子进程退出或 stdout 关闭）。
    private var closed = false
    /// 队列锁：读线程写、调用线程读。
    private let messageQueue = DispatchQueue(label: "museeloop.herdr.messages")
    /// 有新消息时叫醒等待的人。
    private let arrived = DispatchSemaphore(value: 0)
    /// 子进程。
    private let process = Process()
    /// 自己 dup 出来的 stdin 写端。
    ///
    /// 为什么要自己 dup：Process 起进程后会动管道写端的 fd（父进程那份可能被关掉、
    /// 换成别的 fd），拿着旧 fd 写就会写到别的地方去，hc 收不到请求。
    /// 自己 dup 一份私有的写端，fd 稳定，Process 怎么动都影响不到它。
    private let stdinWriteDescriptor: Int32
    /// stdout 的原始字节缓冲（半行还没读全时留着）。
    private var stdoutBuffer = Data()
    /// stderr 最近的内容，出错时给排查用。
    private var stderrTail = ""
    /// 读 stderr 的线程用的锁。
    private let stderrLock = NSLock()

    /// 起一个 hc connect 子进程。
    ///
    /// - Parameters:
    ///   - binary: hc 可执行文件路径。
    ///   - session: hc session 名。
    ///   - environment: 传给子进程的环境。
    init(binary: String, session: String, environment: [String: String]) throws {
        // 自己建管道：写端要 dup 一份私有的，Process 之后怎么动 fd 都不影响它。
        var descriptors: [Int32] = [0, 0]
        guard pipe(&descriptors) == 0 else {
            throw OperationError(
                location: "起 hc connect 子进程",
                usage: "hc connect 用 stdin/stdout 说话",
                nextStep: "重试本操作；若一直失败，先确认本机文件描述符没有耗尽",
                cause: "建管道失败"
            )
        }
        let readDescriptor = descriptors[0]
        let writeDescriptor = descriptors[1]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        self.stdinWriteDescriptor = dup(writeDescriptor)

        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["connect", "--session", session]
        process.environment = environment
        // 子进程的 stdin 是管道的读端；父进程写写端。
        process.standardInput = FileHandle(fileDescriptor: readDescriptor, closeOnDealloc: false)
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw OperationError(
                location: "起 hc connect 子进程（" + binary + " connect --session " + session + "）",
                usage: "MuseLoop 通过 hc connect 与 herdr-core 说话，hc 必须装在本机且在 PATH 上",
                nextStep: "先在终端跑 hc --version 确认 herdr-core 装好了，再重试本操作",
                cause: "起不来子进程：" + error.localizedDescription
            )
        }

        // 子进程已经拿到了读端；父进程这份关掉，免得管道永远等不到 EOF。
        Darwin.close(readDescriptor)
        // 父进程只留自己 dup 的那份写端。
        Darwin.close(writeDescriptor)
        // 子进程退出后再往管道写会触发 SIGPIPE，直接把整个进程打死；
        // 这里忽略掉，让它变成一次普通的写失败。
        signal(SIGPIPE, SIG_IGN)

        // 读 stdout：解析出完整的一行就入队。
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.readStandardOutput(stdoutPipe.fileHandleForReading)
        }
        // 读 stderr：只保留尾部一小段，避免管道写满把子进程卡住。
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.readStandardError(stderrPipe.fileHandleForReading)
        }
    }

    /// 子进程还在吗。
    var isAlive: Bool {
        process.isRunning
    }

    /// 写一条请求。
    func write(_ object: [String: Any]) throws {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else {
            throw OperationError(
                location: "写 hc 请求",
                usage: "hc 请求体是 JSON-RPC 2.0 的对象，参数必须是可序列化的 JSON",
                nextStep: "检查参数里有没有 Date、Data 这类不能直接序列化的值",
                cause: "请求体序列化失败"
            )
        }
        let payload = Array((text + "\n").utf8)
        let written = payload.withUnsafeBytes { raw -> Int in
            Darwin.write(stdinWriteDescriptor, raw.baseAddress, raw.count)
        }
        if written != payload.count {
            throw OperationError(
                location: "写 hc 请求",
                usage: "hc connect 用 stdin/stdout 通信，一行一个 JSON-RPC 对象",
                nextStep: "重连后重试；若一直连不上，用 hc server status 看 core 是否还活着",
                cause: "只写进去了 " + String(written) + " 字节，应为 " + String(payload.count) + " 字节"
            )
        }
    }

    /// 取下一条消息。超时返回 nil；连接断了返回 nil。
    func nextMessage(timeout: TimeInterval) -> [String: Any]? {
        let deadline = DispatchTime.now() + timeout
        while true {
            if let message = takeMessage() {
                return message
            }
            if isClosed {
                return nil
            }
            let remaining = deadline.uptimeNanoseconds - DispatchTime.now().uptimeNanoseconds
            if remaining <= 0 {
                return takeMessage()
            }
            let seconds = Double(remaining) / 1_000_000_000
            if arrived.wait(timeout: .now() + seconds) == .timedOut {
                return takeMessage()
            }
        }
    }

    /// stderr 的尾部内容。
    var standardErrorTail: String {
        stderrLock.lock()
        defer { stderrLock.unlock() }
        return stderrTail
    }

    /// 关掉连接：结束子进程，丢掉队列里剩下的消息。
    func close() {
        if process.isRunning {
            process.terminate()
            // 给它一点时间自己退；不退就强杀。
            let deadline = Date().addingTimeInterval(2)
            while process.isRunning && Date() < deadline {
                usleep(20_000)
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        Darwin.close(stdinWriteDescriptor)
        messageQueue.sync {
            closed = true
            messages.removeAll()
        }
        arrived.signal()
    }

    // MARK: - 内部实现

    /// 从队列里取一条消息，没有就返回 nil。
    private func takeMessage() -> [String: Any]? {
        let result = messageQueue.sync { () -> [String: Any]? in
            if messages.isEmpty {
                return nil
            }
            return messages.removeFirst()
        }
        return result
    }

    /// 连接是不是已经断了。
    private var isClosed: Bool {
        messageQueue.sync { closed }
    }

    /// 读 stdout，逐行解析成 JSON 对象。
    private func readStandardOutput(_ handle: FileHandle) {
        while true {
            // availableData：有数据就返回多少算多少。
            // 不能用 read(upToCount:)：它会等凑满指定的字节数才返回，
            // 一条几百字节的响应就会一直卡着，直到连接断开。
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            stdoutBuffer.append(chunk)
            while let index = stdoutBuffer.firstIndex(of: 0x0A) {
                // 先拷成独立的一段：removeSubrange 会让原来的切片失效。
                let lineData = Data(stdoutBuffer[stdoutBuffer.startIndex..<index])
                stdoutBuffer.removeSubrange(stdoutBuffer.startIndex...index)
                enqueue(lineData)
            }
        }
        // 进程退出后把剩下的半行也算进去。
        if !stdoutBuffer.isEmpty {
            enqueue(stdoutBuffer)
            stdoutBuffer = Data()
        }
        messageQueue.sync {
            closed = true
        }
        arrived.signal()
    }

    /// 读 stderr，只留尾部 4KB。
    private func readStandardError(_ handle: FileHandle) {
        while true {
            let data = handle.availableData
            guard !data.isEmpty else { break }
            stderrLock.lock()
            stderrTail = String(decoding: data, as: UTF8.self) + stderrTail
            if stderrTail.count > 4096 {
                stderrTail = String(stderrTail.suffix(4096))
            }
            stderrLock.unlock()
        }
    }

    /// 一行文本入队。解析不了 JSON 的行直接丢掉（服务端可能打了别的日志）。
    private func enqueue(_ lineData: Data) {
        let line = String(decoding: lineData, as: UTF8.self)
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            return
        }
        messageQueue.sync {
            messages.append(object)
        }
        arrived.signal()
    }
}
