import Foundation
import Darwin
import CryptoKit

/// 一个只在本机回环上跑的假 CAO 服务端（票 #80 的第 10、12、13 条检查用）。
///
/// 只实现本检查需要的几个接口，别的都回 404：
/// - GET /terminals/{id}            → {"status": "processing"}（terminal 状态）
/// - GET /terminals/{id}/output     → {"output": "…"}（终端画面文本）
/// - GET /terminals/{id}/inbox/messages → JSON 数组（收件箱）
/// - GET /terminals/{id}/ws         → WebSocket 升级（把客户端发来的控制帧记下来）
///
/// 为什么自己起一个而不是 mock：这几条坑都是「线上真的发生了什么」才暴露的
/// （帧的形状、请求里的 limit、断线后的补发），mock 掉就等于没测。
final class PitfallFakeServer {
    /// 客户端发来的一帧。
    struct Frame {
        /// 帧原文（JSON 文本）。
        let raw: String
        /// 帧里 type=input 的 data 字段（回车帧就是回车符）。
        let data: String
        /// 收到这帧的时刻。
        let at: Date
    }

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var boundPort: UInt16 = 0
    private var stopped = false
    private var currentClientFD: Int32 = -1
    private var receivedFrames: [Frame] = []
    private var receivedRequestLines: [String] = []
    private var connectionCount = 0
    /// 画面文本（回给 /output）。
    var screenText = "Working("
    /// 状态文本（回给 /terminals/{id}）。
    var statusText = "processing"

    /// 收到的控制帧。
    var frames: [Frame] {
        lock.lock()
        defer { lock.unlock() }
        return receivedFrames
    }

    /// 收到的 HTTP 请求行（含查询串）。
    var requestLines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return receivedRequestLines
    }

    /// 一共接过几次 WebSocket 连接（用来判断「重连真的发生了」）。
    var connections: Int {
        lock.lock()
        defer { lock.unlock() }
        return connectionCount
    }

    /// 起服务。返回根地址（http://127.0.0.1:端口）。
    @discardableResult
    func start() throws -> URL {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw PitfallServerError("建 socket 失败：" + String(cString: strerror(errno)))
        }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            throw PitfallServerError("绑端口失败：" + String(cString: strerror(errno)))
        }
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        guard named == 0 else {
            close(fd)
            throw PitfallServerError("读端口失败：" + String(cString: strerror(errno)))
        }
        guard listen(fd, 16) == 0 else {
            close(fd)
            throw PitfallServerError("listen 失败：" + String(cString: strerror(errno)))
        }
        lock.lock()
        listenFD = fd
        boundPort = UInt16(bigEndian: actual.sin_port)
        lock.unlock()

        let thread = Thread { [weak self] in self?.acceptLoop() }
        thread.stackSize = 512 * 1024
        thread.start()
        return baseURL
    }

    /// 根地址。
    var baseURL: URL {
        URL(string: "http://127.0.0.1:" + String(boundPort))!
    }

    /// 停服务。
    func stop() {
        lock.lock()
        let wasRunning = !stopped
        stopped = true
        let fd = listenFD
        let client = currentClientFD
        lock.unlock()
        guard wasRunning else { return }
        if client >= 0 {
            shutdown(client, SHUT_RDWR)
            close(client)
        }
        if fd >= 0 {
            // 连自己一下，把卡在 accept 上的线程叫醒。
            let wake = socket(AF_INET, SOCK_STREAM, 0)
            if wake >= 0 {
                var address = sockaddr_in()
                address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                address.sin_family = sa_family_t(AF_INET)
                address.sin_port = boundPort.bigEndian
                address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
                _ = withUnsafePointer(to: &address) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        connect(wake, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
                close(wake)
            }
            close(fd)
        }
    }

    /// 模拟断线：把当前的 WebSocket 连接掐掉（客户端那边会看到连接断掉）。
    func dropCurrentConnection() {
        lock.lock()
        let client = currentClientFD
        currentClientFD = -1
        lock.unlock()
        guard client >= 0 else { return }
        shutdown(client, SHUT_RDWR)
        close(client)
    }

    // MARK: - 内部实现

    private func acceptLoop() {
        while true {
            lock.lock()
            let fd = listenFD
            let isStopped = stopped
            lock.unlock()
            if isStopped || fd < 0 { return }
            let client = accept(fd, nil, nil)
            if client < 0 {
                lock.lock()
                let isStoppedNow = stopped
                lock.unlock()
                if isStoppedNow || errno == EINTR { return }
                return
            }
            let thread = Thread { [weak self] in self?.handle(client: client) }
            thread.stackSize = 512 * 1024
            thread.start()
        }
    }

    /// 处理一次连接：先读请求行与请求头，再决定是 HTTP 还是 WebSocket。
    private func handle(client: Int32) {
        defer { close(client) }
        guard let head = readHead(client) else { return }
        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.first ?? ""
        let isWebSocket = head.lowercased().contains("upgrade: websocket")
        if isWebSocket {
            handleWebSocket(client: client, head: head)
            return
        }
        lock.lock()
        receivedRequestLines.append(requestLine)
        lock.unlock()
        let path = requestLine.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        let route = path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        let body: String
        if route.hasSuffix("/output") {
            body = "{\"output\":\"" + escape(screenText) + "\"}"
        } else if route.hasSuffix("/inbox/messages") {
            body = "[]"
        } else if route.contains("/terminals/") {
            body = "{\"status\":\"" + escape(statusText) + "\"}"
        } else {
            body = "{\"detail\":\"not found\"}"
        }
        writeHTTP(client: client, status: route.contains("/terminals/") ? "200 OK" : "404 Not Found", body: body)
    }

    /// WebSocket：完成握手，然后一直读帧。
    private func handleWebSocket(client: Int32, head: String) {
        guard let key = PitfallFakeServer.websocketKey(in: head) else { return }
        let accept = PitfallFakeServer.websocketAccept(key: key)
        let response = "HTTP/1.1 101 Switching Protocols\r\n"
            + "Upgrade: websocket\r\n"
            + "Connection: Upgrade\r\n"
            + "Sec-WebSocket-Accept: " + accept + "\r\n\r\n"
        guard writeAll(client: client, bytes: Array(response.utf8)) else { return }

        lock.lock()
        currentClientFD = client
        connectionCount += 1
        lock.unlock()

        while true {
            guard let frame = readFrame(client) else { break }
            switch frame.opcode {
            case 0x1: // 文本帧：控制帧（input / resize）
                let text = String(decoding: frame.payload, as: UTF8.self)
                let data = PitfallFakeServer.inputData(in: text)
                lock.lock()
                receivedFrames.append(Frame(raw: text, data: data, at: Date()))
                lock.unlock()
            case 0x8: // 关闭帧
                writeFrame(client: client, opcode: 0x8, payload: [])
                break
            case 0x9: // ping：回 pong
                writeFrame(client: client, opcode: 0xA, payload: Array(frame.payload))
            default:
                break
            }
        }
        lock.lock()
        if currentClientFD == client { currentClientFD = -1 }
        lock.unlock()
    }

    /// 读请求行与请求头（读到空行为止）。
    private func readHead(_ fd: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 1024)
        var data = Data()
        while data.range(of: Data("\r\n\r\n".utf8)) == nil, data.count < 65536 {
            let count = buffer.withUnsafeMutableBytes { pointer -> Int in
                guard let base = pointer.baseAddress else { return -1 }
                return Darwin.read(fd, base, pointer.count)
            }
            if count <= 0 { return nil }
            data.append(contentsOf: buffer[0..<count])
        }
        guard let range = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        return String(decoding: data.subdata(in: 0..<range.lowerBound), as: UTF8.self)
    }

    /// 读一个 WebSocket 帧。
    private func readFrame(_ fd: Int32) -> (opcode: UInt8, payload: Data)? {
        var header = [UInt8](repeating: 0, count: 2)
        guard readExactly(fd, into: &header, count: 2) else { return nil }
        let opcode = header[0] & 0x0F
        let masked = (header[1] & 0x80) != 0
        var length = Int(header[1] & 0x7F)
        if length == 126 {
            var extended = [UInt8](repeating: 0, count: 2)
            guard readExactly(fd, into: &extended, count: 2) else { return nil }
            length = (Int(extended[0]) << 8) | Int(extended[1])
        } else if length == 127 {
            var extended = [UInt8](repeating: 0, count: 8)
            guard readExactly(fd, into: &extended, count: 8) else { return nil }
            length = 0
            for byte in extended { length = (length << 8) | Int(byte) }
        }
        var mask = [UInt8](repeating: 0, count: 4)
        if masked {
            guard readExactly(fd, into: &mask, count: 4) else { return nil }
        }
        var payload = [UInt8](repeating: 0, count: length)
        if length > 0 {
            guard readExactly(fd, into: &payload, count: length) else { return nil }
        }
        if masked {
            for index in payload.indices { payload[index] ^= mask[index % 4] }
        }
        return (opcode, Data(payload))
    }

    /// 读满 count 个字节。
    private func readExactly(_ fd: Int32, into buffer: inout [UInt8], count: Int) -> Bool {
        var read = 0
        while read < count {
            let got = buffer.withUnsafeMutableBytes { pointer -> Int in
                guard let base = pointer.baseAddress else { return -1 }
                return Darwin.read(fd, base.advanced(by: read), count - read)
            }
            if got <= 0 { return false }
            read += got
        }
        return true
    }

    /// 写一个 WebSocket 帧（服务端发的不加掩码）。
    private func writeFrame(client: Int32, opcode: UInt8, payload: [UInt8]) {
        var frame: [UInt8] = [0x80 | opcode]
        if payload.count < 126 {
            frame.append(UInt8(payload.count))
        } else if payload.count <= 0xFFFF {
            frame.append(126)
            frame.append(UInt8((payload.count >> 8) & 0xFF))
            frame.append(UInt8(payload.count & 0xFF))
        } else {
            frame.append(127)
            for shift in stride(from: 56, through: 0, by: -8) {
                frame.append(UInt8((payload.count >> shift) & 0xFF))
            }
        }
        frame.append(contentsOf: payload)
        _ = writeAll(client: client, bytes: frame)
    }

    /// 写一段 HTTP 响应。
    private func writeHTTP(client: Int32, status: String, body: String) {
        var head = "HTTP/1.1 " + status + "\r\n"
        head += "Content-Type: application/json\r\n"
        head += "Content-Length: " + String(body.utf8.count) + "\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(Data(body.utf8))
        _ = writeAll(client: client, bytes: Array(payload))
    }

    /// 写全部字节。
    private func writeAll(client: Int32, bytes: [UInt8]) -> Bool {
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { pointer -> Int in
                guard let base = pointer.baseAddress else { return -1 }
                return Darwin.write(client, base.advanced(by: offset), bytes.count - offset)
            }
            if written <= 0 { return false }
            offset += written
        }
        return true
    }

    /// 从握手请求里取 Sec-WebSocket-Key。
    static func websocketKey(in head: String) -> String? {
        for line in head.components(separatedBy: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            if parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "sec-websocket-key" {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    /// 算 Sec-WebSocket-Accept（RFC 6455）。
    static func websocketAccept(key: String) -> String {
        let magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data((key + magic).utf8))
        return Data(digest).base64EncodedString()
    }

    /// 从一帧控制消息里取 type=input 的 data。
    static func inputData(in text: String) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            return ""
        }
        return object["data"] as? String ?? ""
    }

    /// JSON 里要转义的字符。
    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}

/// 假服务端起不来时的错。
struct PitfallServerError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
