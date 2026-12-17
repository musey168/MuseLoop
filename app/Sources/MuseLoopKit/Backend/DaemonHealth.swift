import Foundation

/// CAO daemon 的探活结果。
public struct DaemonHealth: Equatable, Sendable {
    /// 是否拿到了 HTTP 响应。
    public let reachable: Bool
    /// HTTP 状态码，拿到响应才有。
    public let statusCode: Int?
    /// 响应正文前若干字符，拿到响应才有。
    public let body: String?

    public init(reachable: Bool, statusCode: Int? = nil, body: String? = nil) {
        self.reachable = reachable
        self.statusCode = statusCode
        self.body = body
    }

    /// 响应里 status 字段是不是 ok。
    public var isHealthy: Bool {
        guard reachable, let statusCode, statusCode == 200 else { return false }
        guard let body, let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return true
        }
        return (object["status"] as? String) == "ok"
    }

    /// 解析成结构化健康结果。跟 CAO 客户端用的是同一套解析。
    public var health: CAOHealth? {
        guard let body, let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return CAOHealth(json: object)
    }
}

/// 对 CAO daemon 做真实探活：直接发 HTTP GET /health。
///
/// 探活失败时抛 OperationError，错误里带齐「错在哪 / 正确用法 / 下一步」，
/// 上层写日志后就能直接定位原因。
public enum DaemonHealthProbe {
    /// CAO daemon 的默认地址。
    public static let defaultBaseURL = URL(string: "http://127.0.0.1:9889")!
    /// 探活路径。
    public static let healthPath = "/health"

    /// 探活地址。
    public static func healthURL(baseURL: URL) -> URL {
        baseURL.appendingPathComponent(healthPath)
    }

    /// 发一次真实请求探活。失败抛 OperationError。
    ///
    /// 传输走 CAOTransport，和 CAO 客户端是同一条路：只有一处 HTTP 实现。
    public static func probe(baseURL: URL = defaultBaseURL, timeout: TimeInterval = 3) throws -> DaemonHealth {
        let url = healthURL(baseURL: baseURL)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        let response: CAOTransport.Response
        do {
            response = try CAOTransport.send(
                request,
                timeout: timeout,
                usage: usageText(baseURL: baseURL),
                nextStep: nextStepText(url: url)
            )
        } catch let error as OperationError {
            // 把错在哪说成「探活」，上层日志更好查。
            throw OperationError(
                location: "CAO daemon 探活 " + error.location,
                usage: error.usage,
                nextStep: error.nextStep,
                cause: error.cause
            )
        }

        guard response.isSuccess else {
            throw badStatusError(url: url, statusCode: response.statusCode, body: response.text)
        }
        return DaemonHealth(reachable: true, statusCode: response.statusCode, body: response.text)
    }

    /// 探活并写日志：成功记 info，失败记 error（带 location / usage / next_step）。
    @discardableResult
    public static func probeAndLog(
        baseURL: URL = defaultBaseURL,
        timeout: TimeInterval = 3,
        logger: Logger = .shared,
        requestID: RequestID? = nil
    ) -> DaemonHealth? {
        do {
            let health = try probe(baseURL: baseURL, timeout: timeout)
            logger.log(
                health.isHealthy ? .info : .warn,
                "daemon.probe",
                health.isHealthy ? "CAO daemon 探活正常" : "CAO daemon 起来了但状态不是 ok",
                requestID: requestID,
                fields: [
                    "url": baseURL.absoluteString,
                    "subject": "cao-daemon",
                    "status_code": String(health.statusCode ?? -1)
                ]
            )
            return health
        } catch let error as OperationError {
            logger.failure(
                error,
                requestID: requestID,
                event: "daemon.probe",
                fields: ["url": baseURL.absoluteString, "subject": "cao-daemon"]
            )
            return nil
        } catch {
            logger.log(
                .error,
                "daemon.probe",
                "CAO daemon 探活失败：" + error.localizedDescription,
                requestID: requestID,
                fields: ["url": baseURL.absoluteString, "subject": "cao-daemon"]
            )
            return nil
        }
    }

    /// 探活失败时的正确用法说明。
    static func usageText(baseURL: URL) -> String {
        var authority = baseURL.absoluteString
        if authority.hasSuffix("/") { authority.removeLast() }
        return "cao-server 必须常驻在 " + authority + "，App 只读探活结果，不自己拉起 daemon"
    }

    /// 探活失败时的下一步。
    static func nextStepText(url: URL) -> String {
        "先在终端跑 curl -s " + url.absoluteString + " 看有没有响应；没响应就启动 cao-server，之后重试本操作"
    }

    /// daemon 回了但状态码不对时的错误说明。
    private static func badStatusError(url: URL, statusCode: Int, body: String?) -> OperationError {
        OperationError(
            location: "CAO daemon 探活 GET " + url.absoluteString,
            usage: "cao-server 正常时 /health 返回 200 且 status 为 ok",
            nextStep: "看 cao-server 的日志确认启动是否完整，重启 daemon 后重试本操作",
            cause: "HTTP 状态码 " + String(statusCode) + "，正文：" + (body.map { String($0.prefix(200)) } ?? "空")
        )
    }
}
