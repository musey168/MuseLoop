import Foundation
import Darwin

/// 起服务器失败时抛的错。
public struct LoopbackServerError: Error, CustomStringConvertible {
    /// 人话说明。
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// 一个只在本机回环上跑的最小 HTTP 服务器。
///
/// 用途：验收「服务端提供一份文件」这类场合（站点只读预设 ui-presets.json）
/// ——起一个真的 HTTP 服务器、发真的字节，而不是在检查里把 HTTP 层 mock 掉。
/// 只做一问一答：读请求行与请求头，回一个预置的响应，然后关连接。
///
/// 只在本机回环上监听，不对外暴露；用完必须 stop()。
public final class LoopbackJSONServer {
    /// 一个路由的响应。
    public struct Response: Sendable {
        /// HTTP 状态码。
        public var status: Int
        /// 响应正文。
        public var body: Data
        /// Content-Type。
        public var contentType: String

        public init(status: Int = 200, body: Data, contentType: String = "application/json") {
            self.status = status
            self.body = body
            self.contentType = contentType
        }

        /// 一份 JSON 响应。
        public static func json(_ text: String, status: Int = 200) -> Response {
            Response(status: status, body: Data(text.utf8))
        }
    }

    /// 路由表：路径 → 响应。
    private let routes: [String: Response]
    /// 路由表里没有的路径给什么。
    private let fallback: Response
    /// 监听的 socket。
    private var listenFD: Int32 = -1
    /// 实际绑到的端口。
    private var boundPort: UInt16 = 0
    /// 是否已经停了。
    private let lock = NSLock()
    private var stopped = false

    public init(routes: [String: Response], fallback: Response = Response.json("{\"detail\":\"not found\"}", status: 404)) {
        self.routes = routes
        self.fallback = fallback
    }

    /// 实际绑到的端口。
    public var port: UInt16 {
        lock.lock()
        defer { lock.unlock() }
        return boundPort
    }

    /// 服务器的根地址（http://127.0.0.1:端口）。
    public var baseURL: URL {
        URL(string: "http://127.0.0.1:" + String(port))!
    }

    /// 起服务。返回它的根地址。
    @discardableResult
    public func start() throws -> URL {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw LoopbackServerError("建 socket 失败：" + String(cString: strerror(errno)))
        }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        // 端口 0 = 让系统挑一个没人用的端口。
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            close(fd)
            throw LoopbackServerError("绑 127.0.0.1 失败：" + String(cString: strerror(errno)))
        }
        guard listen(fd, 16) == 0 else {
            close(fd)
            throw LoopbackServerError("listen 失败：" + String(cString: strerror(errno)))
        }
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        lock.lock()
        boundPort = UInt16(bigEndian: actual.sin_port)
        listenFD = fd
        lock.unlock()

        let worker = Thread { [weak self] in
            self?.acceptLoop()
        }
        worker.name = "loopback-json-server"
        worker.start()
        return baseURL
    }

    /// 停掉服务器并关掉 socket。
    public func stop() {
        lock.lock()
        let wasRunning = !stopped
        stopped = true
        let fd = listenFD
        lock.unlock()
        guard wasRunning, fd >= 0 else { return }
        // 先连自己一下，把阻塞在 accept 上的线程叫醒，再关 socket。
        let wake = socket(AF_INET, SOCK_STREAM, 0)
        if wake >= 0 {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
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

    /// 收连接的循环。stop() 之后退出。
    private func acceptLoop() {
        while true {
            let client = accept(listenFD, nil, nil)
            if client < 0 {
                lock.lock()
                let isStopped = stopped
                lock.unlock()
                if isStopped || errno == EINTR { return }
                return
            }
            handle(client: client)
            close(client)
        }
    }

    /// 处理一次请求：读请求行与请求头，回一个预置响应。
    private func handle(client: Int32) {
        var buffer = [UInt8](repeating: 0, count: 8192)
        var request = Data()
        var headerEnd: Range<Data.Index>?
        while headerEnd == nil, request.count < 65536 {
            let count = buffer.withUnsafeMutableBytes { pointer -> Int in
                guard let base = pointer.baseAddress else { return -1 }
                return Darwin.read(client, base, pointer.count)
            }
            if count <= 0 { break }
            request.append(contentsOf: buffer[0..<count])
            headerEnd = request.range(of: Data("\r\n\r\n".utf8))
        }
        guard let headerEnd else { return }
        let head = String(decoding: request.subdata(in: 0..<headerEnd.lowerBound), as: UTF8.self)
        let firstLine = head.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        let rawPath = parts.count > 1 ? String(parts[1]) : "/"
        let path = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        let response = routes[path] ?? fallback
        write(response: response, to: client)
    }

    /// 把响应写回去。
    private func write(response: Response, to fd: Int32) {
        let reason: String
        switch response.status {
        case 200: reason = "OK"
        case 201: reason = "Created"
        case 204: reason = "No Content"
        case 400: reason = "Bad Request"
        case 404: reason = "Not Found"
        default: reason = "Status"
        }
        var head = "HTTP/1.1 " + String(response.status) + " " + reason + "\r\n"
        head += "Content-Type: " + response.contentType + "\r\n"
        head += "Content-Length: " + String(response.body.count) + "\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(response.body)
        payload.withUnsafeBytes { pointer in
            guard let base = pointer.baseAddress else { return }
            var offset = 0
            while offset < payload.count {
                let written = Darwin.write(fd, base.advanced(by: offset), payload.count - offset)
                if written <= 0 { return }
                offset += written
            }
        }
    }
}

/// 找一个现在没人听的本机回环端口。
///
/// 做法：绑一下拿到系统分配的端口号，马上放开——之后这个端口多半没人听，
/// 用来验证「连不上」这条路。
public enum LoopbackPorts {
    /// 没人听的端口。取不到就返回 nil。
    public static func unusedPort() -> UInt16? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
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
        guard bound == 0 else { return nil }
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        return UInt16(bigEndian: actual.sin_port)
    }
}
