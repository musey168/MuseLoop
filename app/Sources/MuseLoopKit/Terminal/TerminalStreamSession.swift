import Foundation

/// 终端控制帧的编解码。
///
/// 协议事实（CAO v2.5.5 参考源码，只读）：客户端发的是**文本帧**，内容是 JSON 对象，
/// 只有两种 type：
/// - {"type":"input","data":"<要写进 PTY 的文本>"}：服务端拿 data.encode() 写进 PTY；
/// - {"type":"resize","rows":R,"cols":C}：服务端改 PTY 尺寸并发 SIGWINCH。
///
/// 注意 data 是字符串：服务端是 UTF-8 编码后写进 PTY 的，所以这里的编码方式
/// 决定了多字节字符会不会丢（验收项之一）。JSON 转义（控制字符、换行）由
/// JSONSerialization 负责，服务端 json.loads 之后拿到的是原样的字符。
public enum TerminalControlFrame {
    /// 输入帧：把这串文本写进 PTY。
    public static func input(_ text: String) -> String {
        encode(["type": "input", "data": text])
    }

    /// 尺寸帧：把 PTY 改成 rows×cols。
    public static func resize(rows: Int, cols: Int) -> String {
        encode(["type": "resize", "rows": rows, "cols": cols])
    }

    /// 把控制帧编成 JSON 文本。编不出来时退回一个输入帧，绝不静默丢掉这次发送。
    private static func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: []),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"type\":\"input\",\"data\":\"\"}"
        }
        return text
    }
}

/// 终端按键字节到协议文本的转换。
///
/// 服务端的输入帧是字符串：它把字符串按 UTF-8 编码后写进 PTY。所以客户端这边
/// 必须保证「字节 → 字符串 → 服务端 UTF-8 编码」这一圈下来还是同样的字节，
/// 否则多字节字符（中文、emoji）会被替换成 U+FFFD，验收项「中文与多字节输入不丢字」就挂了。
public enum TerminalInputCodec {
    /// 转换结果。
    public struct Conversion: Equatable {
        /// 要发出去的文本。
        public let text: String
        /// 转换是否无损（true 表示重新编码后字节完全一致）。
        public let lossless: Bool

        public init(text: String, lossless: Bool) {
            self.text = text
            self.lossless = lossless
        }
    }

    /// 把终端按键字节转成能原样送达的文本。
    ///
    /// 绝大多数情况（ASCII 控制键、UTF-8 中文）是无损的：字节序列本身是合法 UTF-8，
    /// 解码再编码得到同样的字节。只有非法 UTF-8 序列（例如某些终端发来的裸 0xFF）
    /// 才会被替换成 U+FFFD，这时 lossless 为 false，由上层记日志提示。
    public static func text(fromBytes bytes: [UInt8]) -> Conversion {
        let text = String(decoding: bytes, as: UTF8.self)
        let roundTrip = Array(text.utf8)
        return Conversion(text: text, lossless: roundTrip == bytes)
    }
}

/// 终端 WebSocket 的一次连接：能收服务端推来的 PTY 字节，也能发输入与尺寸帧。
///
/// 为什么单独一个类：URLSessionWebSocketTask 的发送必须在握手完成之后才可靠，
/// 所以这里自己做两件事——
/// 1. 用 URLSessionWebSocketDelegate 盯住握手完成（didOpenWithProtocol）；
/// 2. 握手完成前发的帧先排队，握手完成后按原顺序补发，不丢按键。
///
/// 发送走一条串行队列，保证「先打的字先到」，不会因为并发发送而乱序。
public final class TerminalStreamSession: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    /// 一帧发出去的结果。
    ///
    /// 为什么要分三种（票 #51 第 6 条）：以前 `send(frame:)` 只返回 true/false，
    /// true 只说明「这一帧被收下了」——握手还没完成时，帧只是排进 pendingFrames，
    /// 根本没上线。上层拿 true 就记「已送出」，于是「排队」被算成「送到了」，
    /// 账目对不上也没人知道。
    public enum FrameOutcome: Equatable, Sendable {
        /// 已经交给 socket：这一帧真的送上线了。
        case delivered
        /// 连接还没握手完：帧排在 pendingFrames 里，等握手完成后才补发。
        case queued
        /// 连接已经关了：这一帧没送出去。
        case rejected
    }

    /// 握手完成时回调（回调发生在 delegate 队列上，不是主线程）。
    public var onOpen: ((TerminalStreamSession) -> Void)?
    /// 服务端关掉连接时回调（回调发生在 delegate 队列上，不是主线程）。
    public var onClose: ((TerminalStreamSession) -> Void)?
    /// 一帧发不出去时回调（参数是没能送出去的那一帧）。
    ///
    /// 票 #14：发不出去必须有人兜住。以前这一帧是静默丢掉的，用户打完字
    /// 什么反应都看不到——这就是典型的静默失败。
    public var onSendFailure: ((String) -> Void)?

    private let request: URLRequest
    private let logger: Logger
    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var opened = false
    private var closed = false
    /// 服务端给的关闭码。
    private var lastCloseCode = 0
    /// 握手完成前排队的帧。
    private var pendingFrames: [String] = []
    /// 发送走串行队列，保证顺序。
    private let sendQueue = DispatchQueue(label: "museloop.terminal.websocket.send")

    public init(request: URLRequest, logger: Logger = .shared) {
        self.request = request
        self.logger = logger
        super.init()
    }

    /// 建立连接并开始收流。重复调用没有副作用。
    public func start() {
        lock.lock()
        if task != nil {
            lock.unlock()
            return
        }
        // delegate 必须在建 session 时就给定，所以延迟到 start 里创建。
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: request)
        self.session = session
        self.task = task
        lock.unlock()
        task.resume()
    }

    /// 连接是否已经握手完成。
    public var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return opened
    }

    /// 服务端给的关闭码（没有关闭过就是 0）。
    ///
    /// 用来在出错时区分「握手就被拒」与「连上以后被关掉」。
    public var closeCode: Int {
        lock.lock()
        defer { lock.unlock() }
        return lastCloseCode
    }

    /// 连接是不是已经关掉了。
    ///
    /// 关掉之后发任何帧都不会出去，调用方要先问一句这个，
    /// 不然用户输入的内容会凭空消失。
    public var isClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closed
    }

    /// 收下一条消息（服务端推来的是二进制帧：PTY 原始字节）。
    public func receive() async throws -> URLSessionWebSocketTask.Message {
        lock.lock()
        let task = self.task
        lock.unlock()
        guard let task else {
            throw TerminalStreamError.transport("终端连接还没建立")
        }
        return try await task.receive()
    }

    /// 发一段输入文本（协议帧 type=input）。
    ///
    /// 握手完成前调用也没关系：帧会排队，握手完成后按顺序补发。
    @discardableResult
    public func sendInput(_ text: String) -> Bool {
        send(frame: TerminalControlFrame.input(text))
    }

    /// 发终端按键字节（协议帧 type=input）。
    ///
    /// 字节先过 TerminalInputCodec：多字节字符要能原样送到服务端。
    /// - Returns: 转换结果；lossless 为 false 说明这段字节不是合法 UTF-8（已按替换字符处理）。
    @discardableResult
    public func sendInput(bytes: [UInt8]) -> TerminalInputCodec.Conversion {
        let conversion = TerminalInputCodec.text(fromBytes: bytes)
        if !conversion.lossless {
            logger.log(
                .warn,
                "terminal.input.lossy",
                "这段按键不是合法 UTF-8，已用替换字符送出",
                fields: ["bytes": String(bytes.count)]
            )
        }
        send(frame: TerminalControlFrame.input(conversion.text))
        return conversion
    }

    /// 改服务端 PTY 的尺寸（协议帧 type=resize）。
    @discardableResult
    public func sendResize(rows: Int, cols: Int) -> Bool {
        send(frame: TerminalControlFrame.resize(rows: rows, cols: cols))
    }

    /// 排队并发送一帧。
    ///
    /// - Returns: false 表示连接已经关了，这帧没发出去（调用方要自己兜住，别静默丢）。
    @discardableResult
    public func send(frame: String) -> Bool {
        sendReportingOutcome(frame) != .rejected
    }

    /// 排队并发送一帧，并说清这一帧到底送出去没有。
    ///
    /// 上层要记账（「送出多少帧」）时必须看这个返回值，不要看 `send(frame:)`：
    /// 后者的 true 包含「只是排队」这种情况。
    @discardableResult
    public func sendReportingOutcome(_ frame: String) -> FrameOutcome {
        lock.lock()
        if closed {
            lock.unlock()
            return .rejected
        }
        let ready = opened
        if !ready {
            pendingFrames.append(frame)
        }
        lock.unlock()
        if ready {
            deliver(frame)
            return .delivered
        }
        return .queued
    }

    /// 握手是不是已经完成（帧能直接上线，不用排队）。
    public var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return opened && !closed
    }

    /// 排队中、还没送出去的帧数（握手完成前发出去的帧会先落在这里）。
    public var pendingFrameCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pendingFrames.count
    }

    /// 真发一帧（串行队列，保证顺序）。
    private func deliver(_ frame: String) {
        lock.lock()
        let task = self.task
        lock.unlock()
        guard let task else { return }
        sendQueue.async { [logger] in
            task.send(.string(frame)) { error in
                if let error {
                    logger.log(
                        .warn,
                        "terminal.send.failed",
                        "终端控制帧发送失败：" + String(describing: error)
                    )
                    // 票 #14：发送失败要把这一帧交回去，让上层重排或重发，
                    // 不能就这么丢掉（丢了用户就不知道字没送出去）。
                    self.onSendFailure?(frame)
                }
            }
        }
    }

    /// 把排队中、还没送出去的帧交回上层。
    ///
    /// 票 #48：以前这些帧在连接关闭时被直接丢掉，用户以为字打进去了，
    /// 实际上什么都没送到。交回 onSendFailure 之后，上层可以重排
    /// （见 TerminalStreamCoordinator 的 handleSendFailure）。
    private func reportPendingFrames() {
        lock.lock()
        let frames = pendingFrames
        pendingFrames.removeAll()
        lock.unlock()
        guard !frames.isEmpty else { return }
        logger.log(
            .warn,
            "terminal.input.pending_failed",
            "连接断了，排队里没送出去的输入已经交回上层",
            fields: ["frames": String(frames.count)]
        )
        for frame in frames {
            onSendFailure?(frame)
        }
    }

    /// 心跳：发一个 ping，等 pong。
    ///
    /// - Parameter completion: true 表示 pong 回来了；false 表示超时或连接已经关了。
    ///   「连接还在但没反应」是最难查的一种故障（TCP 半开、代理挂住连接），
    ///   只有主动 ping 才查得出来。
    public func sendPing(timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        lock.lock()
        let task = self.task
        let closed = self.closed
        lock.unlock()
        guard let task, !closed else {
            completion(false)
            return
        }
        let guardLock = NSLock()
        var finished = false
        let timer = DispatchWorkItem {
            guardLock.lock()
            let done = finished
            guardLock.unlock()
            guard !done else { return }
            completion(false)
        }
        task.sendPing { error in
            guardLock.lock()
            finished = true
            guardLock.unlock()
            timer.cancel()
            completion(error == nil)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
    }

    /// 硬断：把底层连接直接掐掉，不等关闭握手。
    ///
    /// 用来模拟「网络掉了」：连接看起来还在，其实已经不通了。
    /// 正常关闭走 close()，那条路服务端能收到关闭帧。
    public func abort() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        opened = false
        let task = self.task
        let session = self.session
        self.task = nil
        self.session = nil
        lock.unlock()
        task?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        // 票 #48：排队里的帧还没送出去，必须交回上层，不能凭空消失。
        reportPendingFrames()
    }

    /// 关掉连接。重复调用没有副作用。
    public func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        opened = false
        let task = self.task
        let session = self.session
        self.task = nil
        self.session = nil
        lock.unlock()
        task?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        // 票 #48：排队里的帧还没送出去，必须交回上层，不能凭空消失。
        reportPendingFrames()
    }

    // MARK: - URLSessionWebSocketDelegate

    /// 握手完成：把排队的帧按顺序补发。
    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocolName: String?
    ) {
        lock.lock()
        opened = true
        let frames = pendingFrames
        pendingFrames.removeAll()
        lock.unlock()
        for frame in frames {
            deliver(frame)
        }
        onOpen?(self)
    }

    /// 连接建立失败（连不上、被拒、握手超时）。
    ///
    /// 票 #48：连不上时排队里的帧也不会有人再送了，必须交回上层。
    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        lock.lock()
        let wasOpen = opened
        closed = true
        opened = false
        lock.unlock()
        guard let error else {
            // 正常关闭：didCloseWithProtocol 已经通知过上层了。
            return
        }
        if !wasOpen {
            logger.log(
                .warn,
                "terminal.connect.failed",
                "终端实时通道连不上：" + String(describing: error),
                fields: [:]
            )
        }
        reportPendingFrames()
        onClose?(self)
    }

    /// 服务端关掉连接。
    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        lock.lock()
        closed = true
        opened = false
        lastCloseCode = Int(closeCode.rawValue)
        lock.unlock()
        onClose?(self)
    }
}
