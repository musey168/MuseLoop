import Foundation

/// daemon 探活与拉起的总控。
///
/// 行为约定：
/// - 每次探活/拉起生成一个唯一请求 ID，同一次操作的所有日志都带这个 ID。
/// - daemon 没在跑时，通过 LaunchAgent 拉起（launchd 常驻，App 窗口关掉也继续跑）。
/// - 拉起后轮询到健康为止，超时才算失败，并把原因如实报出来。
public final class DaemonSupervisor {
    private let specs: [DaemonSpec]
    private let launchAgents: LaunchAgentManager
    private let logger: DaemonLogger
    private let pollInterval: TimeInterval

    public init(
        specs: [DaemonSpec],
        launchAgents: LaunchAgentManager = LaunchAgentManager(),
        logger: DaemonLogger = DaemonLogger(),
        pollInterval: TimeInterval = 0.5
    ) {
        self.specs = specs
        self.launchAgents = launchAgents
        self.logger = logger
        self.pollInterval = pollInterval
    }

    /// 管理的 daemon 描述。
    public var managedSpecs: [DaemonSpec] { specs }

    /// 只探活，不做任何拉起动作。
    @discardableResult
    public func refresh(requestID: RequestID = .generate()) -> [DaemonState] {
        specs.map { spec in
            let result = probe(spec)
            let state = DaemonState(
                id: spec.id,
                displayName: spec.id.displayName,
                health: result.healthy ? .healthy : .unhealthy,
                detail: result.detail,
                requestID: requestID.value,
                managedByLaunchAgent: launchAgents.isLoaded(label: spec.launchAgentLabel),
                checkedAt: Date()
            )
            logger.log(
                result.healthy ? .info : .warning,
                "探活：\(state.health.rawValue)（\(result.detail)）",
                daemon: spec.id,
                requestID: requestID
            )
            return state
        }
    }

    /// 探活 + 缺则拉起 + 等到健康。返回每个 daemon 的最终状态。
    @discardableResult
    public func ensureRunning(requestID: RequestID = .generate()) -> [DaemonState] {
        var states: [DaemonState] = []
        for spec in specs {
            states.append(ensureRunning(spec, requestID: requestID))
        }
        return states
    }

    /// 单独处理一个 daemon：活着就只报状态，没活就拉起。
    @discardableResult
    public func ensureRunning(_ spec: DaemonSpec, requestID: RequestID) -> DaemonState {
        let result = probe(spec)
        if result.healthy {
            logger.log(.info, "已在运行，无需拉起", daemon: spec.id, requestID: requestID)
            return state(spec: spec, health: .healthy, detail: result.detail, requestID: requestID)
        }

        logger.log(.warning, "未在运行，准备拉起（\(result.detail)）", daemon: spec.id, requestID: requestID)
        do {
            let action = try launchAgents.load(spec: spec)
            logger.log(.info, "LaunchAgent 已\(action)：\(spec.launchAgentLabel)", daemon: spec.id, requestID: requestID)
        } catch {
            logger.log(.error, "拉起失败：\(error)", daemon: spec.id, requestID: requestID)
            return state(spec: spec, health: .unhealthy, detail: "拉起失败：\(error)", requestID: requestID)
        }

        let deadline = Date().addingTimeInterval(spec.startTimeout)
        var last = result
        while Date() < deadline {
            Thread.sleep(forTimeInterval: pollInterval)
            last = probe(spec)
            if last.healthy {
                logger.log(.info, "拉起成功", daemon: spec.id, requestID: requestID)
                return state(spec: spec, health: .healthy, detail: last.detail, requestID: requestID)
            }
        }
        logger.log(.error, "拉起超时（\(spec.startTimeout)s）：\(last.detail)", daemon: spec.id, requestID: requestID)
        return state(spec: spec, health: .unhealthy, detail: "拉起超时：\(last.detail)", requestID: requestID)
    }

    /// 重启一个 daemon：先停再拉。
    @discardableResult
    public func restart(_ spec: DaemonSpec, requestID: RequestID = .generate()) -> DaemonState {
        logger.log(.info, "开始重启", daemon: spec.id, requestID: requestID)
        let action = launchAgents.unload(label: spec.launchAgentLabel)
        logger.log(.info, "已(action)", daemon: spec.id, requestID: requestID)
        return ensureRunning(spec, requestID: requestID)
    }

    private func state(spec: DaemonSpec, health: DaemonHealth, detail: String, requestID: RequestID) -> DaemonState {
        DaemonState(
            id: spec.id,
            displayName: spec.id.displayName,
            health: health,
            detail: detail,
            requestID: requestID.value,
            managedByLaunchAgent: launchAgents.isLoaded(label: spec.launchAgentLabel),
            checkedAt: Date()
        )
    }

    /// 探活：返回是否健康与一句人话说明。
    public func probe(_ spec: DaemonSpec) -> (healthy: Bool, detail: String) {
        switch spec.probe {
        case let .httpHealth(url):
            return probeHTTP(url)
        case let .command(path, arguments):
            return probeCommand(path: path, arguments: arguments)
        }
    }

    private func probeHTTP(_ url: URL) -> (healthy: Bool, detail: String) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let semaphore = DispatchSemaphore(value: 0)
        var body: Data?
        var statusCode: Int?
        var failure: String?
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            body = data
            statusCode = (response as? HTTPURLResponse)?.statusCode
            // 只留人话描述：NSError 的完整 dump 太长，日志里没法看
            failure = error.map { "\($0.localizedDescription)" }
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + 5) == .timedOut {
            task.cancel()
            return (false, "请求超时：(url.absoluteString)")
        }
        if let failure {
            return (false, "请求失败：\(String(failure.prefix(120)))")
        }
        guard let statusCode else {
            return (false, "没有响应：\(url.absoluteString)")
        }
        guard (200..<300).contains(statusCode) else {
            return (false, "HTTP \(statusCode)：\(url.absoluteString)")
        }
        let text = body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        guard text.contains("\"status\":\"ok\"") else {
            return (false, "响应不是 ok：\(text.prefix(200))")
        }
        return (true, "HTTP \(statusCode) ok")
    }

    private func probeCommand(path: String, arguments: [String]) -> (healthy: Bool, detail: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            return (false, "命令跑不起来：\(error)")
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let exitCode = process.terminationStatus
        let stdout = String(decoding: outData, as: UTF8.self)
        let stderr = String(decoding: errData, as: UTF8.self)
        if exitCode == 0 {
            let summary = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return (true, summary.isEmpty ? "命令退出码 0" : String(summary.prefix(120)))
        }
        let tail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, "退出码 \(exitCode)\(tail.isEmpty ? "" : "：" + String(tail.prefix(120)))")
    }
}
