import Foundation

/// CAO HTTP 客户端基础：健康检查、错误处理、本机回环访问。
///
/// 约定：
/// - 只访问本机回环地址上的 cao-server（127.0.0.1 / localhost）。
/// - 传输层失败抛 OperationError（错在哪/正确用法/下一步/原因四件套）。
/// - 接口返回非 2xx 抛 CAOError，带状态码与可读的 detail。
/// - 每次调用都写日志，成功失败都带请求 ID。
public struct CAOClient {
    /// cao-server 的默认地址。
    public static let defaultBaseURL = URL(string: "http://127.0.0.1:9889")!

    /// 环境变量：直接给完整地址时用它。
    public static let baseURLEnvironmentKey = "MUSELOOP_CAO_BASE_URL"
    /// 环境变量：只给端口时用它，地址固定为本机回环。
    public static let portEnvironmentKey = "MUSELOOP_CAO_PORT"
    /// 环境变量：本地 token 模式下用的 bearer。
    public static let tokenEnvironmentKey = "CAO_AUTH_LOCAL_TOKEN"

    /// cao-server 的地址。
    public let baseURL: URL
    /// bearer token（可选）。CAO 鉴权默认关闭，本地 token 模式才需要。
    public let token: String?
    /// 单次请求超时秒数。
    public let timeout: TimeInterval
    /// 日志去处。
    public let logger: Logger

    public init(
        baseURL: URL = CAOClient.defaultBaseURL,
        token: String? = nil,
        timeout: TimeInterval = 10,
        logger: Logger = .shared
    ) {
        self.baseURL = baseURL
        self.token = token
        self.timeout = timeout
        self.logger = logger
    }

    /// 按环境变量造一个客户端：
    /// - `MUSELOOP_CAO_BASE_URL` 给出完整地址；
    /// - `MUSELOOP_CAO_PORT` 只给端口，地址固定 http://127.0.0.1:<port>；
    /// - `CAO_AUTH_LOCAL_TOKEN` 是本地 token 模式的 bearer。
    public static func fromEnvironment(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        logger: Logger = .shared
    ) -> CAOClient {
        let baseURL: URL
        if let raw = environment[baseURLEnvironmentKey], !raw.isEmpty {
            baseURL = URL(string: raw) ?? defaultBaseURL
        } else if let port = environment[portEnvironmentKey], !port.isEmpty {
            baseURL = URL(string: "http://127.0.0.1:" + port) ?? defaultBaseURL
        } else {
            baseURL = defaultBaseURL
        }
        let token = environment[tokenEnvironmentKey].flatMap { $0.isEmpty ? nil : $0 }
        return CAOClient(baseURL: baseURL, token: token, timeout: 10, logger: logger)
    }

    /// 换一个超时时长，别的都一样。
    ///
    /// 建 session 这类要等 provider 初始化的请求，预算比默认的 10 秒长得多，
    /// 但地址、token、日志去处都保持一致。
    public func withTimeout(_ seconds: TimeInterval) -> CAOClient {
        CAOClient(baseURL: baseURL, token: token, timeout: seconds, logger: logger)
    }

    /// 一次接口调用的结果。
    public struct Result {
        /// HTTP 状态码。
        public let statusCode: Int
        /// 响应正文原始字节。
        public let data: Data
        /// 响应正文（UTF-8 解码失败时为空）。
        public let text: String

        public init(statusCode: Int, data: Data, text: String) {
            self.statusCode = statusCode
            self.data = data
            self.text = text
        }

        /// 正文解析成 JSON 对象。解析不了返回 nil。
        public var jsonObject: [String: Any]? {
            try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }

        /// 正文解析成 JSON 数组。解析不了返回 nil。
        public var jsonArray: [[String: Any]]? {
            try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        }
    }

    // MARK: - 健康检查

    /// 调通健康检查并解析结果。
    ///
    /// 连不上抛 OperationError；服务端回了非 2xx 抛 CAOError；
    /// 回了 2xx 但正文不是预期的健康 JSON，抛 OperationError。
    public func health() throws -> CAOHealth {
        let response = try request(method: "GET", path: "/health")
        guard let object = response.jsonObject else {
            throw OperationError(
                location: "CAO 健康检查 GET " + url(for: "/health").absoluteString,
                usage: "cao-server 的 /health 返回一个 JSON 对象，里面有 status、version、components",
                nextStep: "确认 " + baseURL.absoluteString + " 上跑的是 cao-server 而不是别的服务，再重试本操作",
                cause: "响应正文不是 JSON 对象：" + String(response.text.prefix(200))
            )
        }
        guard let health = CAOHealth(json: object) else {
            throw OperationError(
                location: "CAO 健康检查 GET " + url(for: "/health").absoluteString,
                usage: "cao-server 的 /health 返回一个 JSON 对象，里面有 status、version、components",
                nextStep: "确认 " + baseURL.absoluteString + " 上跑的是 cao-server 而不是别的服务，再重试本操作",
                cause: "响应 JSON 里没有 status 字段：" + String(response.text.prefix(200))
            )
        }
        logger.log(
            health.isHealthy ? .info : .warn,
            "cao.health",
            health.isHealthy ? "cao-server 健康检查正常" : "cao-server 起来了但状态不是 ok",
            fields: [
                "subject": "cao-server",
                "status": health.status,
                "version": health.version
            ]
        )
        return health
    }

    // MARK: - 普通调用

    /// 发一次 GET。
    public func get(_ path: String) throws -> Result {
        try request(method: "GET", path: path)
    }

    /// 发一次 POST，body 是 JSON 对象。
    public func post(_ path: String, json: [String: Any]) throws -> Result {
        try request(method: "POST", path: path, json: json)
    }

    /// 发一次 PUT，body 是 JSON 对象。
    public func put(_ path: String, json: [String: Any]) throws -> Result {
        try request(method: "PUT", path: path, json: json)
    }

    /// 发一次请求。非 2xx 一律抛 CAOError。
    public func request(method: String, path: String, json: [String: Any]? = nil) throws -> Result {
        try request(method: method, url: url(for: path), json: json)
    }

    /// 发一次请求，目标是完整 URL。需要带查询参数时用这个。
    public func request(method: String, url requestURL: URL, json: [String: Any]? = nil) throws -> Result {
        try requireLoopback(requestURL)

        let context = logger.beginRequest(
            "cao.request",
            "调用 CAO 接口 " + method + " " + requestURL.path,
            fields: ["subject": "cao-server", "method": method, "path": requestURL.path]
        )

        var request = URLRequest(url: requestURL)
        request.httpMethod = method
        if let token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
        }

        do {
            let response = try CAOTransport.send(
                request,
                timeout: timeout,
                usage: "cao-server 必须常驻在 " + baseURL.absoluteString + "，App 只访问本机回环地址",
                nextStep: "先在终端跑 curl -s " + requestURL.absoluteString + " 看有没有响应；没响应就启动 cao-server，之后重试本操作"
            )
            context.log(
                .info,
                "cao.request.done",
                "CAO 接口返回 " + String(response.statusCode),
                fields: ["status_code": String(response.statusCode)]
            )
            guard response.isSuccess else {
                let error = CAOError.make(
                    statusCode: response.statusCode,
                    body: response.data,
                    location: method + " " + requestURL.absoluteString
                )
                context.failure(error.operationError, event: "cao.request.failed")
                throw error
            }
            return Result(statusCode: response.statusCode, data: response.data, text: response.text)
        } catch let error as CAOError {
            throw error
        } catch let error as OperationError {
            context.failure(error, event: "cao.request.failed")
            throw error
        }
    }

    // MARK: - 内部实现

    /// 把路径拼成完整地址。
    public func url(for path: String) -> URL {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return baseURL.appendingPathComponent(trimmed)
    }

    /// 只允许本机回环地址。返回 false 时给出带四件套的错误。
    public static func isLoopback(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host == "localhost" || host == "::1" || host == "[::1]" { return true }
        return host.hasPrefix("127.")
    }

    /// 目标不是本机回环就拒绝发请求。
    private func requireLoopback(_ url: URL) throws {
        guard !CAOClient.isLoopback(url) else { return }
        throw OperationError(
            location: "CAO 客户端请求 " + url.absoluteString,
            usage: "MuseLoop 只访问本机回环地址上的 cao-server（127.0.0.1 或 localhost）",
            nextStep: "把地址改回 http://127.0.0.1:9889，或用 " + CAOClient.baseURLEnvironmentKey + " 指定本机回环地址",
            cause: "目标主机 " + (url.host ?? "未知") + " 不是本机回环地址"
        )
    }
}

// CAOClient 是不可变的值类型：地址、token、超时都不改，方法本身不改状态。
// 它的日志去处 FileLogSink 内部用串行队列写盘，跨线程调用是安全的。
// 因此它可以在后台队列里用（比如建 session 这种要等的请求）。
extension CAOClient: @unchecked Sendable {}
