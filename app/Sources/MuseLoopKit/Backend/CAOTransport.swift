import Foundation

/// CAO HTTP 的唯一出口：所有对 cao-server 的请求都从这里发。
///
/// 分工：
/// - 传输层只管「发出去、收回来」，连接失败、超时时抛 OperationError（带错在哪/正确用法/下一步/原因）。
/// - 状态码不是 2xx 时由调用方决定怎么解释（探活与普通接口的解释不一样）。
public enum CAOTransport {
    /// 一次 HTTP 往返的结果。
    public struct Response {
        /// HTTP 状态码。
        public let statusCode: Int
        /// 响应正文（UTF-8 解码失败时为空）。
        public let text: String
        /// 响应正文原始字节。
        public let data: Data

        public init(statusCode: Int, data: Data, text: String) {
            self.statusCode = statusCode
            self.data = data
            self.text = text
        }

        /// 正文是不是 2xx。
        public var isSuccess: Bool {
            (200..<300).contains(statusCode)
        }
    }

    /// 发一次请求。连不上、超时都抛 OperationError，错误里带齐四件套。
    ///
    /// - Parameters:
    ///   - request: 要发的请求。
    ///   - timeout: 超时秒数。
    ///   - usage: 出错时告诉调用方「这件事本来该怎么用」。
    ///   - nextStep: 出错时告诉调用方「下一步做什么」。
    public static func send(
        _ request: URLRequest,
        timeout: TimeInterval,
        usage: String,
        nextStep: String
    ) throws -> Response {
        var outgoing = request
        outgoing.timeoutInterval = timeout
        let method = outgoing.httpMethod ?? "GET"
        let location = method + " " + (outgoing.url?.absoluteString ?? "?")

        var outcome: Result<Response, Error>?
        let semaphore = DispatchSemaphore(value: 0)
        let task = URLSession.shared.dataTask(with: outgoing) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                outcome = .failure(error)
                return
            }
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            let payload = data ?? Data()
            outcome = .success(
                Response(
                    statusCode: statusCode,
                    data: payload,
                    text: String(data: payload, encoding: .utf8) ?? ""
                )
            )
        }
        task.resume()

        if semaphore.wait(timeout: .now() + timeout + 1) == .timedOut {
            throw OperationError(
                location: location,
                usage: usage,
                nextStep: nextStep,
                cause: "请求超时（超过 " + String(Int(timeout)) + " 秒）"
            )
        }
        guard let outcome else {
            throw OperationError(
                location: location,
                usage: usage,
                nextStep: nextStep,
                cause: "请求没有返回结果"
            )
        }
        switch outcome {
        case .success(let response):
            return response
        case .failure(let error):
            throw OperationError(
                location: location,
                usage: usage,
                nextStep: nextStep,
                cause: describe(error: error)
            )
        }
    }

    /// 把系统错误翻成人话。
    public static func describe(error: Error) -> String {
        let nsError = error as NSError
        var text = nsError.localizedDescription
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorCannotConnectToHost:
                text = "连接被拒绝：目标端口没有进程在听（daemon 没起来）"
            case NSURLErrorTimedOut:
                text = "连接超时：daemon 在监听但不回响应"
            case NSURLErrorCannotFindHost:
                text = "找不到主机：地址写错了"
            default:
                text = text + "（" + nsError.domain + " " + String(nsError.code) + "）"
            }
        }
        return text
    }
}
