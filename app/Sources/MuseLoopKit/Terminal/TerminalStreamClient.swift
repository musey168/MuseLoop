import Foundation

/// 终端实时流连不上或被关掉时的原因。
///
/// 服务端在 accept 之前就有四道闸（回环白名单、Origin 校验、鉴权、terminal 是否被回收），
/// 每一道闸失败都有一个固定的关闭码；accept 之后还有两种（terminal 不存在、attach 失败）。
/// 这里把关闭码翻成人话，界面上直接显示，不再让用户看裸数字。
public enum TerminalStreamError: Error, CustomStringConvertible, Equatable {
    /// 握手阶段就被服务端拒绝（服务端回了 HTTP 拒绝响应，没有建立 WebSocket）。
    case handshakeRejected(reason: String)
    /// 连接建立后被服务端关掉（带关闭码）。
    case serverClosed(code: Int, reason: String)
    /// 传输层失败：连不上、超时、被本机网络栈掐断。
    case transport(String)

    public var description: String {
        switch self {
        case .handshakeRejected(let reason):
            return "服务端拒绝了终端 WebSocket 握手：" + reason
        case .serverClosed(let code, let reason):
            return "终端连接被服务端关闭（关闭码 " + String(code) + "）：" + reason
        case .transport(let reason):
            return "终端连接失败：" + reason
        }
    }

    /// 把服务端的关闭码翻成人话。
    ///
    /// 码值来自 CAO 服务端（main.py 的终端 WebSocket 路由）：
    /// - 4003 对端 IP 不在 WS_ALLOWED_CLIENTS 白名单，或 tmux 目标名非法；
    /// - 4004 terminal 不存在或 attach 失败；
    /// - 4401 鉴权没通过（缺 bearer 或 scope 不足）；
    /// - 4403 Origin 校验不通过；
    /// - 4409 terminal 运行时已被回收。
    public static func reason(forCloseCode code: Int) -> String {
        switch code {
        case 4003:
            return "本机 IP 不在服务端允许的客户端白名单里（WS_ALLOWED_CLIENTS），或 tmux 目标名非法"
        case 4004:
            return "terminal 不存在，或服务端 attach 到 tmux 失败"
        case 4401:
            return "鉴权没通过：服务端开了鉴权，握手必须带 bearer，且 scope 需要 cao:write 或 cao:admin"
        case 4403:
            return "Origin 校验不通过：原生客户端不要自己加 Origin 头"
        case 4409:
            return "这个 terminal 的运行时已经被回收，需要重新建一个"
        default:
            return "服务端关闭了连接（关闭码 " + String(code) + "）"
        }
    }
}

/// CAO 终端实时流的客户端：连 /terminals/{terminal_id}/ws，把服务端推来的 PTY 字节交给上层。
///
/// 协议事实（CAO v2.5.5 参考源码，只读）：
/// - 服务端 → 客户端是**二进制帧**，内容是 PTY 原始字节，必须按字节喂给终端渲染器；
/// - 客户端 → 服务端是**文本帧**（JSON 控制消息），两种 type：
///   input（把文本写进 PTY）与 resize（改 PTY 尺寸）。
///   票 #12 只读；票 #13 起可以通过拿到的 TerminalStreamSession 发这两类控制帧。
///
/// 鉴权：原生客户端用 Authorization 头带 bearer；服务端也接受 ?token= 查询参数，但原生客户端优先用头。
public struct TerminalStreamClient {
    /// 底层 CAO 客户端（复用票 #9 的那一个，保证地址与 token 的口径一致）。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 终端 WebSocket 的地址。
    ///
    /// http:// 换成 ws://，路径是 /terminals/{terminal_id}/ws。
    public func webSocketURL(terminalID: String) -> URL? {
        guard var components = URLComponents(url: client.baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = (components.scheme == "https") ? "wss" : "ws"
        components.path = "/terminals/" + terminalID + "/ws"
        return components.url
    }

    /// 建一条终端 WebSocket 连接（握手交给 `TerminalStreamSession` 去做）。
    ///
    /// 什么时候用这个而不是 `stream(...)`：只想发控制帧、不需要收流的场景
    /// （票 #19：把任务文字送进 conductor 的终端）。`stream(...)` 是收流循环，
    /// 它的返回值是流结束；这里要的只是「一条能发帧的连接」。
    ///
    /// - Throws: 拼不出 WebSocket 地址时抛 `TerminalStreamError.transport`。
    public func openSession(terminalID: String) throws -> TerminalStreamSession {
        guard let url = webSocketURL(terminalID: terminalID) else {
            throw TerminalStreamError.transport("拼不出 WebSocket 地址：" + client.baseURL.absoluteString)
        }
        var request = URLRequest(url: url)
        if let token = client.token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        return TerminalStreamSession(request: request)
    }

    /// 连上终端，把服务端推来的字节喂给 `onBytes`。函数返回即代表流结束（正常结束或出错）。
    ///
    /// - Parameter onBytes: 每次收到一帧就调用一次，参数是这一帧的原始字节。
    ///   回调在后台线程上被调用，实现方要自己保证线程安全。
    /// - Throws: `TerminalStreamError`，说明连接为什么没成。
    public func stream(
        terminalID: String,
        onBytes: @escaping ([UInt8]) -> Void,
        onSession: ((TerminalStreamSession) -> Void)? = nil
    ) async throws {
        guard let url = webSocketURL(terminalID: terminalID) else {
            throw TerminalStreamError.transport("拼不出 WebSocket 地址：" + client.baseURL.absoluteString)
        }

        var request = URLRequest(url: url)
        if let token = client.token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }

        let session = TerminalStreamSession(request: request)
        if let onSession {
            session.onOpen = { opened in onSession(opened) }
        }
        session.start()
        defer { session.close() }

        do {
            while true {
                let message = try await session.receive()
                switch message {
                case .data(let data):
                    onBytes([UInt8](data))
                case .string(let text):
                    // 服务端正常不发明文帧；真收到了也按字节喂，不丢内容。
                    onBytes(Array(text.utf8))
                @unknown default:
                    continue
                }
            }
        } catch {
            throw Self.classify(error: error, closeCode: session.closeCode)
        }
    }

    /// 把传输层的错误归到 TerminalStreamError，保留服务端关闭码。
    static func classify(error: Error, closeCode: Int) -> TerminalStreamError {
        let code = closeCode
        // 服务端带自定义关闭码关掉连接时，URLSession 同时给一个取消类错误。
        // 这种情况下以关闭码为准，因为关闭码才说得出「为什么」。
        if code != 0, code != 1000, code != 1006 {
            return .serverClosed(code: code, reason: TerminalStreamError.reason(forCloseCode: code))
        }
        if let urlError = error as? URLError, urlError.code == .badServerResponse {
            // 握手被拒时 URLSession 报的是「服务端回了非 2xx」。
            // 服务端的拒绝原因写在错误描述里（例如 403 Forbidden），一并带出去。
            let detail = urlError.localizedDescription
            return .handshakeRejected(
                reason: "服务端在握手阶段就拒绝了连接（" + detail
                    + "）。常见原因：回环白名单 WS_ALLOWED_CLIENTS、Origin 校验、鉴权 token 或 scope 不足"
            )
        }
        return .transport(CAOTransport.describe(error: error))
    }
}

/// 一次「限时收流」的结果。
public struct TerminalStreamRun: Sendable {
    /// 收到的字节（PTY 原始字节，按到达顺序拼接）。
    public let bytes: [UInt8]
    /// 收到的帧数。
    public let frames: Int
    /// 失败原因；为 nil 表示按时收工或流自己结束了。
    public let error: TerminalStreamError?

    public init(bytes: [UInt8], frames: Int, error: TerminalStreamError?) {
        self.bytes = bytes
        self.frames = frames
        self.error = error
    }
}

extension TerminalStreamClient {
    /// 限时收流：连上终端，最多收 `seconds` 秒。
    ///
    /// - 收到时间上限就主动收工（这是正常结束，不是失败）；
    /// - 服务端拒绝或断线时，把原因放在 `error` 里。
    public static func collect(
        terminalID: String,
        seconds: Double,
        client: TerminalStreamClient = TerminalStreamClient()
    ) async -> TerminalStreamRun {
        let sink = TerminalByteSink()
        let stream = Task {
            do {
                try await client.stream(terminalID: terminalID) { bytes in
                    sink.append(bytes)
                }
                sink.finish(error: nil)
            } catch let error as TerminalStreamError {
                sink.finish(error: error)
            } catch {
                sink.finish(error: .transport(CAOTransport.describe(error: error)))
            }
        }
        let deadline = Date().addingTimeInterval(seconds)
        while !sink.isFinished, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        if !sink.isFinished {
            // 收到时间上限：主动收工。
            stream.cancel()
        }
        return TerminalStreamRun(bytes: sink.bytes, frames: sink.frames, error: sink.error)
    }
}

/// 收字节的小口袋：WebSocket 回调在后台线程上写，读取方在别的线程上读。
final class TerminalByteSink: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UInt8] = []
    private var frameCount = 0
    private var finished = false
    private var failure: TerminalStreamError?

    func append(_ bytes: [UInt8]) {
        lock.lock()
        storage.append(contentsOf: bytes)
        frameCount += 1
        lock.unlock()
    }

    func finish(error: TerminalStreamError?) {
        lock.lock()
        finished = true
        failure = error
        lock.unlock()
    }

    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    var bytes: [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var frames: Int {
        lock.lock()
        defer { lock.unlock() }
        return frameCount
    }

    var error: TerminalStreamError? {
        lock.lock()
        defer { lock.unlock() }
        return failure
    }
}
