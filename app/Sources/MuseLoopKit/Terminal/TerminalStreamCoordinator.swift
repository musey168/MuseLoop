import Foundation

/// 终端流连接的状态。
///
/// 界面要能分清这几种情况，不能一律显示「已断开」：
/// - 正在第一次连接；
/// - 已经连上、正在收画面；
/// - 断了，正在按退避节奏重连（第几次、等多久）；
/// - 彻底连不上（而且说了为什么）。
public enum TerminalStreamState: Equatable, Sendable {
    /// 还没开始。
    case idle
    /// 正在第一次连接。
    case connecting(attempt: Int)
    /// 已经连上。
    case connected
    /// 断了，正在重连。
    case reconnecting(attempt: Int, delay: TimeInterval)
    /// 连不上了，带上原因（retryable 表示再试有没有用）。
    case failed(reason: String, retryable: Bool)

    /// 界面上显示的一行字。
    public var displayText: String {
        switch self {
        case .idle:
            return "还没开始"
        case .connecting:
            return "正在连接…"
        case .connected:
            return "实时输出中"
        case .reconnecting(let attempt, let delay):
            if delay > 0 {
                return "断线了，正在重连（第 " + String(attempt) + " 次，"
                    + String(format: "%.1f", delay) + " 秒后）"
            }
            return "断线了，正在重连（第 " + String(attempt) + " 次）"
        case .failed(let reason, _):
            return "已断开：" + reason
        }
    }
}

/// 终端 WebSocket 的连接管家：负责连上、断线重连、断线期间不丢输入。
///
/// 这一层是票 #14 的核心。以前只有一个裸连接：断了就断了，界面停在最后一帧，
/// 用户不知道发生了什么；用户在那期间打的字直接消失，没有任何提示——这就是静默失败。
///
/// 这里做四件事：
/// 1. 断线后按指数退避自动重连，服务端会重新 attach 到同一个 tmux window，
///    所以画面能恢复（历史滚屏由 tmux 保留，客户端已渲染的部分不补）。
/// 2. 断线期间用户输入的帧排队，连上以后按原顺序补发，每帧只发一次（不丢、不重）。
/// 3. 心跳探活：连接看着还在但没反应（TCP 半开）时，主动 ping，
    ///    pong 不回来就当这条连接死了，重连。这是最难查的一类静默失败。
/// 4. 永久性失败（terminal 不存在、鉴权不过、运行时被回收）不再无限重试，
///    把原因明说出来，免得界面一直转圈。
public final class TerminalStreamCoordinator: @unchecked Sendable {
    /// 建连接的方式。默认用真的 TerminalStreamSession；检查里用它拿到当前连接做断线实验。
    public typealias SessionFactory = (URLRequest) -> TerminalStreamSession

    /// 收到字节时回调（后台线程）。
    public var onBytes: (([UInt8]) -> Void)?
    /// 状态变化时回调（后台线程）。
    public var onState: ((TerminalStreamState) -> Void)?
    /// 画面停滞时回调，参数是距离上一次收到字节过了多少秒。
    public var onStall: ((TimeInterval) -> Void)?

    private let terminalID: String
    private let client: CAOClient
    private let policy: TerminalReconnectPolicy
    private let logger: Logger
    private let sessionFactory: SessionFactory?

    private let lock = NSLock()
    private let work = DispatchQueue(label: "museloop.terminal.coordinator")

    private var stateValue: TerminalStreamState = .idle
    private var started = false
    private var stopped = false
    /// 已经重连了几次（连上以后归零）。
    private var attempt = 0
    private var session: TerminalStreamSession?
    /// 当前连接的令牌：避免旧连接的回调把新连接的状态搅乱。
    private var token = UUID()
    /// 断线期间排队的控制帧（按输入顺序）。
    private var outbox: [String] = []
    /// 最近一次要求的尺寸（重连后要补发）。
    private var lastSize: (rows: Int, cols: Int)?
    private var bytesReceived = 0
    /// 已经真正交给连接的控制帧数（用来证明「一帧只送一次」）。
    private var deliveredFrames = 0
    private var reconnectItem: DispatchWorkItem?
    private var pingItem: DispatchWorkItem?
    private var watchdog = TerminalLivenessWatchdog()
    private var stall = TerminalStallDetector()
    private var receiveTask: Task<Void, Never>?

    public init(
        terminalID: String,
        client: CAOClient = CAOClient.fromEnvironment(),
        policy: TerminalReconnectPolicy = .standard,
        logger: Logger = .shared,
        sessionFactory: SessionFactory? = nil
    ) {
        self.terminalID = terminalID
        self.client = client
        self.policy = policy
        self.logger = logger
        self.sessionFactory = sessionFactory
    }

    // MARK: - 对外状态

    /// 当前状态。
    public var state: TerminalStreamState {
        lock.lock()
        defer { lock.unlock() }
        return stateValue
    }

    /// 一共收到多少字节。
    public var receivedByteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return bytesReceived
    }

    /// 还有多少帧排队等着补发。
    public var queuedFrameCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return outbox.count
    }

    /// 已经送给服务端的控制帧数。
    ///
    /// 验收「输入不丢、不重复送达」时看这个数：
    /// 断线期间排队的帧数 + 补发后送出的帧数必须对得上，
    /// 每一帧只该出现在这里一次。
    public var deliveredFrameCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return deliveredFrames
    }

    /// 当前这条连接（检查里用它模拟断线）。
    public var currentSession: TerminalStreamSession? {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    // MARK: - 生命周期

    /// 开始连。重复调用没有副作用。
    public func start() {
        lock.lock()
        if started || stopped {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()
        connect(attempt: 1)
    }

    /// 彻底停掉（关界面时调用）。
    public func stop() {
        lock.lock()
        stopped = true
        let current = session
        lock.unlock()
        // 票 #48：先关连接。连接里排队没送出去的帧会回到 outbox（handleSendFailure），
        // 这样「关掉时还没送出去的输入」这笔账才算得准。
        current?.close()
        lock.lock()
        let pendingFrames = outbox.count
        session = nil
        outbox.removeAll()
        reconnectItem?.cancel()
        reconnectItem = nil
        pingItem?.cancel()
        pingItem = nil
        lock.unlock()
        receiveTask?.cancel()
        receiveTask = nil
        if pendingFrames > 0 {
            logger.log(
                .warn,
                "terminal.input.discarded",
                "关闭终端视图时还有输入没送出去，这些输入被丢掉了",
                fields: ["subject": terminalID, "frames": String(pendingFrames)]
            )
        }
    }

    /// 手动再试一次（界面上的「重试」按钮，或永久失败之后人工重来）。
    public func retryNow() {
        lock.lock()
        stopped = false
        started = false
        attempt = 0
        lock.unlock()
        start()
    }

    /// 主动掐掉当前连接（模拟网络掉线；界面上也可以当「强制重连」用）。
    public func abortCurrentConnection() {
        lock.lock()
        let current = session
        lock.unlock()
        current?.abort()
    }

    // MARK: - 输入与尺寸

    /// 发送一段文本。
    ///
    /// 连接没就绪时不会丢：帧会排队，连上以后按原顺序补发，每帧只发一次。
    public func sendInput(text: String) {
        enqueue(frame: TerminalControlFrame.input(text))
    }

    /// 发送终端按键字节。
    @discardableResult
    public func sendInput(bytes: [UInt8]) -> TerminalInputCodec.Conversion {
        let conversion = TerminalInputCodec.text(fromBytes: bytes)
        if !conversion.lossless {
            logger.log(
                .warn,
                "terminal.input.lossy",
                "这段按键不是合法 UTF-8，已用替换字符送出",
                fields: ["subject": terminalID, "bytes": String(bytes.count)]
            )
        }
        enqueue(frame: TerminalControlFrame.input(conversion.text))
        return conversion
    }

    /// 把窗口尺寸同步给服务端。
    ///
    /// 服务端每接一次连接都会新建一个 24×80 的 PTY，所以尺寸要记下来，
    /// 每次连上以后都补发一次。
    public func sendResize(rows: Int, cols: Int) {
        lock.lock()
        lastSize = (rows, cols)
        let connected = stateValue == .connected
        let current = session
        lock.unlock()
        guard connected, let current else { return }
        current.sendResize(rows: rows, cols: cols)
    }

    // MARK: - 内部实现

    /// 建请求：ws:// 或 wss://，带上 bearer。
    private static func makeRequest(terminalID: String, client: CAOClient) -> URLRequest? {
        guard var components = URLComponents(url: client.baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = (components.scheme == "https") ? "wss" : "ws"
        components.path = "/terminals/" + terminalID + "/ws"
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        if let token = client.token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    /// 单调时钟（看门狗用，不要用墙上时间：系统改时间会把判断搅乱）。
    private static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    /// 连一次。
    private func connect(attempt attemptNumber: Int) {
        guard let request = Self.makeRequest(terminalID: terminalID, client: client) else {
            setState(.failed(reason: "拼不出终端 WebSocket 地址", retryable: false))
            return
        }
        let session = sessionFactory?(request) ?? TerminalStreamSession(request: request, logger: logger)
        let token = UUID()
        lock.lock()
        if stopped {
            lock.unlock()
            session.close()
            return
        }
        self.attempt = attemptNumber
        self.session = session
        self.token = token
        self.watchdog = TerminalLivenessWatchdog(now: Self.now)
        lock.unlock()

        setState(attemptNumber <= 1 ? .connecting(attempt: attemptNumber) : .reconnecting(attempt: attemptNumber, delay: 0))
        logger.log(
            .info,
            "terminal.stream.connecting",
            "正在连终端 WebSocket",
            fields: ["subject": terminalID, "attempt": String(attemptNumber)]
        )

        session.onOpen = { [weak self] opened in self?.handleOpen(token: token, session: opened) }
        session.onClose = { [weak self] closed in self?.handleClose(token: token, session: closed) }
        session.onSendFailure = { [weak self] frame in self?.handleSendFailure(token: token, frame: frame) }
        session.start()

        receiveTask = Task { [weak self] in
            do {
                while true {
                    let message = try await session.receive()
                    self?.handleMessage(message, token: token)
                }
            } catch {
                self?.handleTransportFailure(token: token, error: error, closeCode: session.closeCode)
            }
        }
        schedulePing(token: token)
    }

    /// 收到服务端推来的消息。
    private func handleMessage(_ message: URLSessionWebSocketTask.Message, token: UUID) {
        guard isCurrent(token) else { return }
        let bytes: [UInt8]
        switch message {
        case .data(let data):
            bytes = [UInt8](data)
        case .string(let text):
            // 服务端正常不发明文帧；真收到了也按字节喂，不丢内容。
            bytes = Array(text.utf8)
        @unknown default:
            return
        }
        guard !bytes.isEmpty else { return }
        lock.lock()
        bytesReceived += bytes.count
        stall.recordBytes(at: Self.now)
        watchdog.recordAlive(at: Self.now)
        lock.unlock()
        onBytes?(bytes)
    }

    /// 握手完成：进入已连接状态，补发排队的输入与尺寸。
    private func handleOpen(token: UUID, session: TerminalStreamSession) {
        guard isCurrent(token) else { return }
        lock.lock()
        attempt = 0
        let frames = outbox
        outbox.removeAll()
        let size = lastSize
        watchdog.recordAlive(at: Self.now)
        lock.unlock()

        setState(.connected)
        logger.log(
            .info,
            "terminal.stream.connected",
            "终端流已连接",
            fields: ["subject": terminalID, "queued": String(frames.count)]
        )

        // 服务端每接一次连接都会新建一个 24×80 的 PTY：尺寸要再发一次。
        if let size {
            session.sendResize(rows: size.rows, cols: size.cols)
            logger.log(
                .debug,
                "terminal.resize.resent",
                "重连后补发了一次窗口尺寸",
                fields: ["subject": terminalID, "rows": String(size.rows), "cols": String(size.cols)]
            )
        }

        // 补发断线期间排队的输入：按原顺序，每帧只发一次。
        framesLoop: for frame in frames {
            // 票 #51 第 6 条：只有「真的送上线」的那一帧才计入 deliveredFrames。
            switch session.sendReportingOutcome(frame) {
            case .delivered:
                lock.lock()
                deliveredFrames += 1
                lock.unlock()
            case .queued:
                // 这一帧已经在会话自己的排队里（握手刚完成时不该出现）：
                // 不能再放进 outbox，否则同一帧会被送两次。也不计数（还没上线）。
                continue framesLoop
            case .rejected:
                // 刚连上就又关了：这帧放回队首，等下一次连接。
                lock.lock()
                outbox.insert(frame, at: 0)
                lock.unlock()
                break framesLoop
            }
        }
    }

    /// 服务端关掉连接。
    private func handleClose(token: UUID, session: TerminalStreamSession) {
        guard isCurrent(token) else { return }
        let code = session.closeCode
        if Self.isPermanentCloseCode(code) {
            fail(reason: TerminalStreamError.reason(forCloseCode: code), retryable: false)
        } else {
            scheduleReconnect(reason: "服务端关掉了连接（关闭码 " + String(code) + "）")
        }
    }

    /// 传输层失败（连不上、被掐断、超时）。
    private func handleTransportFailure(token: UUID, error: Error, closeCode: Int) {
        guard isCurrent(token) else { return }
        let classified = TerminalStreamClient.classify(error: error, closeCode: closeCode)
        switch classified {
        case .serverClosed(let code, let reason):
            if Self.isPermanentCloseCode(code) {
                fail(reason: reason, retryable: false)
            } else {
                scheduleReconnect(reason: reason)
            }
        case .handshakeRejected(let reason):
            // 握手就被拒：再连一百次也一样，明说。
            fail(reason: reason, retryable: false)
        case .transport(let reason):
            scheduleReconnect(reason: reason)
        }
    }

    /// 一帧发不出去：这帧要回到队首，不能丢。
    private func handleSendFailure(token: UUID, frame: String) {
        guard isCurrent(token) else { return }
        lock.lock()
        outbox.insert(frame, at: 0)
        lock.unlock()
        logger.log(
            .warn,
            "terminal.input.requeued",
            "有一帧没送出去，已经放回队首等重连后补发",
            fields: ["subject": terminalID]
        )
        // 连接多半已经坏了：掐掉它，走重连那条路。
        lock.lock()
        let current = session
        lock.unlock()
        current?.abort()
    }

    /// 排一次重连。
    ///
    /// 一次断线会同时触发两条回调（服务端关连接 + 收流出错），
    /// 所以要先看是不是已经排好了一次重连：已经排好的话就别再排一次，
    /// 否则退避次数会算重（本来等 2 秒变成等 4 秒）。
    private func scheduleReconnect(reason: String) {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        if reconnectItem != nil {
            // 已经排好了一次重连，等它就行。
            lock.unlock()
            logger.log(
                .debug,
                "terminal.stream.reconnect.pending",
                "已经排好了一次重连，等它就行",
                fields: ["subject": terminalID]
            )
            return
        }
        attempt += 1
        let attemptNumber = attempt
        lock.unlock()

        guard policy.allowsRetry(attempt: attemptNumber) else {
            fail(
                reason: "重连 " + String(attemptNumber) + " 次都没成功：" + reason,
                retryable: false
            )
            return
        }

        let delay = policy.delay(forAttempt: attemptNumber, jitter: Double.random(in: 0...1))
        setState(.reconnecting(attempt: attemptNumber, delay: delay))
        logger.log(
            .warn,
            "terminal.stream.reconnecting",
            "终端流断了，准备重连：" + reason,
            fields: ["subject": terminalID, "attempt": String(attemptNumber), "delay": String(delay)]
        )

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // 这一次的重连已经用掉了：清掉标记，后面再断线可以重新排。
            self.lock.lock()
            self.reconnectItem = nil
            self.lock.unlock()
            self.connect(attempt: attemptNumber)
        }
        lock.lock()
        reconnectItem?.cancel()
        reconnectItem = item
        lock.unlock()
        work.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// 彻底失败：说清楚为什么，并且不再自动重试。
    private func fail(reason: String, retryable: Bool) {
        lock.lock()
        stopped = true
        let current = session
        session = nil
        reconnectItem?.cancel()
        reconnectItem = nil
        pingItem?.cancel()
        pingItem = nil
        lock.unlock()
        current?.close()
        setState(.failed(reason: reason, retryable: retryable))
        logger.log(
            .error,
            "terminal.stream.failed",
            "终端流连不上了：" + reason,
            fields: ["subject": terminalID, "retryable": String(retryable)]
        )
    }

    /// 送一帧：能马上送就送，送不了就排队。
    private func enqueue(frame: String) {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            logger.log(
                .warn,
                "terminal.input.dropped",
                "连接已经不可用，这次输入没有送出去",
                fields: ["subject": terminalID]
            )
            return
        }
        let current = session
        let connected = stateValue == .connected
        lock.unlock()

        if connected, let current, current.isOpen {
            // 票 #51 第 6 条：帧真的送上线了才记账。
            // 这里必须先看 isOpen：握手还没完成时 session.send 会把帧排进 pendingFrames
            // 并返回 true —— 那是「排队」，不是「送到了」，以前就是这么被算错的。
            // 握手没完成的帧交给下面的 outbox，等连上以后统一补发并在那里记账。
            if current.sendReportingOutcome(frame) == .delivered {
                lock.lock()
                deliveredFrames += 1
                lock.unlock()
                return
            }
            // 连接刚好在这一瞬间断了：落到下面的 outbox，等重连后补发。
        }

        lock.lock()
        outbox.append(frame)
        let queued = outbox.count
        lock.unlock()
        logger.log(
            .info,
            "terminal.input.queued",
            "连接还没就绪，输入先排队，连上以后补发",
            fields: ["subject": terminalID, "queued": String(queued)]
        )
        ensureReconnect()
    }

    /// 保证有人在重连（排队里有东西但没人重连时要补上）。
    private func ensureReconnect() {
        lock.lock()
        let current = stateValue
        let pending = reconnectItem != nil
        lock.unlock()
        guard !pending else { return }
        switch current {
        case .idle:
            connect(attempt: 1)
        case .failed:
            // 永久失败：不偷偷重试，等人点「重试」。
            break
 default:
            scheduleReconnect(reason: "连接不可用，还有输入要送")
        }
    }

    /// 心跳：ping 一下，pong 不回来就当这条连接死了。
    private func schedulePing(token: UUID) {
        let item = DispatchWorkItem { [weak self] in
            self?.performPing(token: token)
        }
        lock.lock()
        pingItem = item
        lock.unlock()
        work.asyncAfter(deadline: .now() + policy.pingInterval, execute: item)
    }

    /// 真正发心跳，并检查画面是不是停滞了。
    private func performPing(token: UUID) {
        guard isCurrent(token) else { return }
        lock.lock()
        let current = session
        let isConnected = stateValue == .connected
        let stalled = stall.isStalled(now: Self.now, threshold: policy.stallThreshold)
        let idleSeconds = Self.now - stall.lastByteAt
        lock.unlock()

        if stalled {
            logger.log(
                .info,
                "terminal.stream.stalled",
                "连接还在，但很久没有新画面了",
                fields: ["subject": terminalID, "idle": String(Int(idleSeconds))]
            )
            onStall?(idleSeconds)
        }

        guard let current else { return }
        current.sendPing(timeout: policy.pongTimeout) { [weak self] ok in
            guard let self else { return }
            if ok {
                self.lock.lock()
                self.watchdog.recordAlive(at: Self.now)
                self.lock.unlock()
            } else {
                // 静默失败：连接看着还在，ping 没人回。
                self.logger.log(
                    .warn,
                    "terminal.stream.unresponsive",
                    "心跳没有回应，这条连接多半是死的，准备重连",
                    fields: ["subject": self.terminalID]
                )
                self.scheduleReconnect(reason: "心跳没有回应")
                current.abort()
            }
        }
        schedulePing(token: token)
    }

    /// 这条回调是不是来自当前连接。
    private func isCurrent(_ candidate: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return candidate == token
    }

    /// 换状态并通知上层。
    private func setState(_ newState: TerminalStreamState) {
        lock.lock()
        stateValue = newState
        lock.unlock()
        onState?(newState)
    }

    /// 哪些关闭码是「再连也没用」的。
    ///
    /// 服务端关闭码（CAO main.py 的终端 WebSocket 路由）：
    /// - 4003 对端 IP 不在白名单，或 tmux 目标名非法；
    /// - 4004 terminal 不存在或 attach 失败；
    /// - 4401 鉴权没过；
    /// - 4403 Origin 校验没过；
    /// - 4409 terminal 的运行时已被回收（要重新建终端才行）。
    /// 这些情况无限重试就是「界面一直转圈但永远连不上」，属于静默失败。
    public static func isPermanentCloseCode(_ code: Int) -> Bool {
        switch code {
        case 4003, 4004, 4401, 4403, 4409:
            return true
        default:
            return false
        }
    }
}
