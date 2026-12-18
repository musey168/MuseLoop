import Foundation

/// daemon 探活与拉起的总控。
///
/// 行为约定：
/// - 每次探活/拉起是一次请求，用票 #5 的 RequestID 串起整条链路，
///   所有日志都走票 #5 的 Logger（JSON Lines，落在 ~/Library/Logs/MuseLoop/museloop.log）。
/// - HTTP 探活复用票 #5 的 Backend/DaemonHealth.swift 里的 DaemonHealthProbe，
///   全 App 只有这一份 HTTP 探活实现。
/// - daemon 没在跑时，通过 LaunchAgent 拉起（launchd 常驻，App 窗口关掉也继续跑）。
/// - 拉起后轮询到健康为止，超时才算失败，并把原因如实报出来。
public final class DaemonSupervisor {
    private let specs: [DaemonSpec]
    private let launchAgents: LaunchAgentManager
    private let logger: Logger
    private let pollInterval: TimeInterval

    public init(
        specs: [DaemonSpec],
        launchAgents: LaunchAgentManager = LaunchAgentManager(),
        logger: Logger = .shared,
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
    public func refresh() -> [DaemonState] {
        let context = logger.beginRequest(
            "daemon.probe",
            "探活 daemon",
            fields: ["subject": "museloop-daemons"]
        )
        return specs.map { spec in
            let result = probe(spec, context: context)
            let state = makeState(
                spec: spec,
                status: result.healthy ? .healthy : .unhealthy,
                detail: result.detail,
                requestID: context.id
            )
            context.log(
                result.healthy ? .info : .warn,
                "daemon.probe",
                "探活 " + spec.id.displayName + "：" + state.status.rawValue + "（" + result.detail + "）",
                fields: ["subject": spec.id.subject]
            )
            return state
        }
    }

    /// 探活 + 缺则拉起 + 等到健康。返回每个 daemon 的最终状态。
    @discardableResult
    public func ensureRunning() -> [DaemonState] {
        let context = logger.beginRequest(
            "daemon.launch",
            "拉起没在运行的 daemon",
            fields: ["subject": "museloop-daemons"]
        )
        return specs.map { spec in
            ensureRunning(spec, context: context)
        }
    }

    /// 重启一个 daemon：先停再拉。
    @discardableResult
    public func restart(_ spec: DaemonSpec) -> DaemonState {
        let context = logger.beginRequest(
            "daemon.restart",
            "重启 " + spec.id.displayName,
            fields: ["subject": spec.id.subject]
        )
        let action = launchAgents.unload(label: spec.launchAgentLabel)
        context.log(.info, "daemon.restart", "已" + action, fields: ["subject": spec.id.subject])
        return ensureRunning(spec, context: context)
    }

    /// 单独处理一个 daemon：活着就只报状态，没活就拉起。
    @discardableResult
    public func ensureRunning(_ spec: DaemonSpec, context: RequestContext) -> DaemonState {
        let result = probe(spec, context: context)
        if result.healthy {
            context.log(.info, "daemon.launch", spec.id.displayName + " 已在运行，无需拉起", fields: ["subject": spec.id.subject])
            return makeState(spec: spec, status: .healthy, detail: result.detail, requestID: context.id)
        }

        context.log(
            .warn,
            "daemon.launch",
            spec.id.displayName + " 未在运行，准备拉起（" + result.detail + "）",
            fields: ["subject": spec.id.subject]
        )
        do {
            let action = try launchAgents.load(spec: spec)
            context.log(
                .info,
                "daemon.launch",
                "LaunchAgent 已" + action + "：" + spec.launchAgentLabel,
                fields: ["subject": spec.id.subject]
            )
        } catch {
            context.failure(
                OperationError(
                    location: "LaunchAgent 加载 " + spec.launchAgentLabel,
                    usage: "LaunchAgent 需要 ~/Library/LaunchAgents 下的 plist 与 launchd 的 gui 域权限",
                    nextStep: "确认 App 有写 ~/Library/LaunchAgents 的权限，再点一次重新拉起",
                    cause: String(describing: error)
                ),
                event: "daemon.launch",
                fields: ["subject": spec.id.subject]
            )
            return makeState(spec: spec, status: .unhealthy, detail: "拉起失败：" + String(describing: error), requestID: context.id)
        }

        let deadline = Date().addingTimeInterval(spec.startTimeout)
        var last = result
        while Date() < deadline {
            Thread.sleep(forTimeInterval: pollInterval)
            // 轮询期间不逐次报错：一次拉起过程只报最终结果，日志才不会被刷屏。
            last = probe(spec, context: context, logFailures: false)
            if last.healthy {
                context.log(.info, "daemon.launch", spec.id.displayName + " 拉起成功", fields: ["subject": spec.id.subject])
                return makeState(spec: spec, status: .healthy, detail: last.detail, requestID: context.id)
            }
        }
        context.failure(
            OperationError(
                location: "拉起 " + spec.id.displayName,
                usage: spec.id.displayName + " 启动后要在 " + String(Int(spec.startTimeout)) + " 秒内探活通过",
                nextStep: "看 ~/Library/Logs/MuseLoop/" + spec.id.rawValue + ".log 里的启动日志，再点一次重新拉起",
                cause: "拉起超时：" + last.detail
            ),
            event: "daemon.launch",
            fields: ["subject": spec.id.subject]
        )
        return makeState(spec: spec, status: .unhealthy, detail: "拉起超时：" + last.detail, requestID: context.id)
    }

    /// 探活：返回是否健康与一句人话说明。
    public func probe(
        _ spec: DaemonSpec,
        context: RequestContext? = nil,
        logFailures: Bool = true
    ) -> (healthy: Bool, detail: String) {
        let requestContext = context ?? logger.beginRequest(
            "daemon.probe",
            "探活 " + spec.id.displayName,
            fields: ["subject": spec.id.subject]
        )
        switch spec.probe {
        case let .httpHealth(baseURL):
            return probeHTTP(baseURL: baseURL, spec: spec, context: requestContext, logFailures: logFailures)
        case let .command(path, arguments):
            return probeCommand(path: path, arguments: arguments, spec: spec, context: requestContext, logFailures: logFailures)
        }
    }

    private func makeState(spec: DaemonSpec, status: DaemonStatus, detail: String, requestID: RequestID) -> DaemonState {
        DaemonState(
            id: spec.id,
            displayName: spec.id.displayName,
            status: status,
            detail: detail,
            requestID: requestID,
            managedByLaunchAgent: launchAgents.isLoaded(label: spec.launchAgentLabel),
            isInstalled: FileManager.default.isExecutableFile(atPath: spec.executablePath),
            checkedAt: Date()
        )
    }

    /// HTTP 探活：复用票 #5 的 DaemonHealthProbe，失败时按规范写错误日志。
    private func probeHTTP(
        baseURL: URL,
        spec: DaemonSpec,
        context: RequestContext,
        logFailures: Bool
    ) -> (healthy: Bool, detail: String) {
        do {
            let health = try DaemonHealthProbe.probe(baseURL: baseURL)
            if health.isHealthy {
                return (true, "HTTP " + String(health.statusCode ?? 0) + " ok")
            }
            context.log(
                .warn,
                "daemon.probe",
                spec.id.displayName + " 起来了但状态不是 ok",
                fields: ["subject": spec.id.subject, "url": baseURL.absoluteString]
            )
            return (false, "响应不是 ok：" + String((health.body ?? "").prefix(120)))
        } catch let error as OperationError {
            if logFailures {
                context.failure(error, event: "daemon.probe", fields: ["subject": spec.id.subject])
            }
            return (false, error.cause)
        } catch {
            if logFailures {
                context.log(
                    .error,
                    "daemon.probe",
                    spec.id.displayName + " 探活失败：" + error.localizedDescription,
                    fields: ["subject": spec.id.subject, "url": baseURL.absoluteString]
                )
            }
            return (false, error.localizedDescription)
        }
    }

    /// 命令探活：跑一条命令，退出码 0 才算健康。用于 herdr-core。
    private func probeCommand(
        path: String,
        arguments: [String],
        spec: DaemonSpec,
        context: RequestContext,
        logFailures: Bool
    ) -> (healthy: Bool, detail: String) {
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
            if logFailures {
                context.failure(
                    OperationError(
                        location: "执行 " + path + " " + arguments.joined(separator: " "),
                        usage: "探活 herdr-core 要能跑 hc server status --json",
                        nextStep: "确认 " + path + " 可执行，或重新安装 herdr-core",
                        cause: error.localizedDescription
                    ),
                    event: "daemon.probe",
                    fields: ["subject": spec.id.subject]
                )
            }
            return (false, "命令跑不起来：" + error.localizedDescription)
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
        if logFailures {
            context.failure(
                OperationError(
                    location: "执行 " + path + " " + arguments.joined(separator: " "),
                    usage: "hc server status 正常时退出码是 0",
                    nextStep: "先跑一次 " + path + " " + arguments.joined(separator: " ") + " 看报错，再点一次重新拉起",
                    cause: "退出码 " + String(exitCode) + (tail.isEmpty ? "" : "：" + String(tail.prefix(120)))
                ),
                event: "daemon.probe",
                fields: ["subject": spec.id.subject]
            )
        }
        return (false, "退出码 " + String(exitCode) + (tail.isEmpty ? "" : "：" + String(tail.prefix(120))))
    }
}
