import Foundation

/// 从真实 cao-server 的终端 WebSocket 抓一段原始 PTY 字节。
///
/// 走的是 App 将来要走的那条路（URLSessionWebSocketTask + 二进制帧），
/// 不做 mock。检查里用它证明"真实终端流"确实是带转义序列的。
enum TerminalStreamCapture {
    struct Result {
        let bytes: [UInt8]
        let failure: String?
    }

    /// 抓 seconds 秒。返回空数组表示没抓到（服务端不在或没有这个 terminal）。
    static func capture(
        terminalID: String,
        seconds: Double,
        baseURL: URL
    ) -> Result {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return Result(bytes: [], failure: "拼不出 WebSocket 地址")
        }
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path = "/terminals/" + terminalID + "/ws"
        guard let url = components.url else {
            return Result(bytes: [], failure: "拼不出 WebSocket 地址")
        }

        let task = URLSession.shared.webSocketTask(with: url)
        task.resume()
        let lock = NSLock()
        var chunks: [Data] = []
        let deadline = Date().addingTimeInterval(seconds)
        let finished = DispatchSemaphore(value: 0)

        func receiveOnce() {
            task.receive { result in
                var shouldContinue = false
                lock.lock()
                if case .success(.data(let data)) = result {
                    chunks.append(data)
                    shouldContinue = Date() < deadline
                }
                lock.unlock()
                if shouldContinue {
                    receiveOnce()
                } else {
                    finished.signal()
                }
            }
        }
        receiveOnce()
        _ = finished.wait(timeout: .now() + seconds + 5)
        task.cancel(with: .goingAway, reason: nil)

        lock.lock()
        let all = chunks.flatMap { Array($0) }
        lock.unlock()
        if all.isEmpty {
            return Result(bytes: [], failure: "没抓到字节")
        }
        return Result(bytes: all, failure: nil)
    }
}
