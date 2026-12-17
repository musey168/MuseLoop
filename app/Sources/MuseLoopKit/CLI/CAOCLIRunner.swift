import Foundation

/// 起 `cao` 子进程的运行器：系统页里那些没有 HTTP 路由的能力走这里。
///
/// 约定：
/// - 只有一条出口：`run`。HTTP 侧走 CAOTransport，命令行侧走这里，两者并列，互不越层。
/// - 退出码、标准输出、标准错误都原样带回；命令失败不抛异常，
///   由调用方决定是显示还是抛错（`runChecked` 提供抛错版本）。
/// - 起不来、超时这类「命令根本没跑成」的情况抛 OperationError，四件套齐全。
// Sendable 说明：runner 本身只带值类型配置与一个日志去处，
// 每次 run 都是新起进程，没有跨线程可变状态，所以标 @unchecked。
public struct CAOCLIRunner: @unchecked Sendable {
    /// 绝对路径候选，优先于 PATH 搜索。
    public var explicitCandidates: [String]
    /// PATH 目录列表。
    public var pathEntries: [String]
    /// 传给子进程的环境变量覆盖。
    public var environmentOverrides: [String: String]
    /// 单条命令的超时时间（秒）。
    public var timeout: TimeInterval
    /// 日志去处。
    public var logger: Logger

    public init(
        explicitCandidates: [String] = [],
        pathEntries: [String]? = nil,
        environmentOverrides: [String: String] = [:],
        timeout: TimeInterval = 20,
        logger: Logger = .shared
    ) {
        self.explicitCandidates = explicitCandidates
        self.pathEntries = pathEntries ?? CAOCLIRunner.defaultPathEntries()
        self.environmentOverrides = environmentOverrides
        self.timeout = timeout
        self.logger = logger
    }

    /// 当前环境的 PATH 目录。
    public static func defaultPathEntries(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        let raw = environment["PATH"] ?? "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        return raw.split(separator: ":").map(String.init)
    }

    /// 找 `cao` 可执行文件：先看显式候选，再扫 PATH 目录。
    public func locateExecutable() -> String? {
        let fileManager = FileManager.default
        for candidate in self.explicitCandidates where fileManager.isExecutableFile(atPath: candidate) {
            return candidate
        }
        for directory in self.pathEntries {
            let candidate = (directory as NSString).appendingPathComponent("cao")
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// 跑一条命令。
    ///
    /// - Returns: 结果里带着退出码、标准输出、标准错误。
    /// - Throws: 只有「命令没跑成」（找不到 `cao`、起不来、超时）才抛；
    ///   命令跑了但退出码非 0 时照常返回结果，失败原因在 stderr 与退出码里。
    @discardableResult
    public func run(_ command: CAOCLICommand) throws -> CAOCLIResult {
        let request = self.logger.beginRequest(
            "cli.run",
            "跑 CAO 命令行：" + command.displayCommand,
            fields: ["subject": "cao-cli", "command": command.displayCommand]
        )

        guard let executable = self.locateExecutable() else {
            let error = OperationError(
                location: command.displayCommand,
                usage: "系统页靠 PATH 上的 cao 命令行拿这些没有 HTTP 路由的能力",
                nextStep: "先装好 CAO 命令行（which cao 能找到它），再回到系统页重跑",
                cause: "PATH 里找不到 cao 可执行文件（找过 " + self.pathEntries.joined(separator: "、") + "）"
            )
            request.failure(error, event: "cli.run.failed")
            throw error
        }

        let outcome = try self.spawn(executable: executable, arguments: command.arguments, timeout: self.timeout)
        let result = CAOCLIResult(
            command: command,
            exitCode: outcome.exitCode,
            stdout: outcome.stdout,
            stderr: outcome.stderr,
            duration: outcome.duration
        )

        request.log(
            .info,
            "cli.run.done",
            "CAO 命令行跑完：" + command.displayCommand,
            fields: [
                "subject": "cao-cli",
                "exit_code": String(result.exitCode),
                "duration_ms": String(Int(result.duration * 1000)),
                "stderr_bytes": String(result.stderr.utf8.count)
            ]
        )
        if !result.succeeded {
            request.failure(
                CAOCLIError(
                    command: command,
                    exitCode: result.exitCode,
                    stdout: result.stdout,
                    stderr: result.stderr
                ).operationError,
                event: "cli.run.failed"
            )
        }
        return result
    }

    /// 跑一条命令，失败就抛错。抛出的错带退出码与 stderr。
    public func runChecked(_ command: CAOCLICommand) throws -> CAOCLIResult {
        let result = try self.run(command)
        guard result.succeeded else {
            throw CAOCLIError(
                command: command,
                exitCode: result.exitCode,
                stdout: result.stdout,
                stderr: result.stderr
            )
        }
        return result
    }

    // MARK: - 内部实现

    /// 子进程的一次执行。
    private struct SpawnOutcome {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let duration: TimeInterval
    }

    /// 真的起进程。stdout 与 stderr 分开读，避免管道写满互相死等。
    private func spawn(executable: String, arguments: [String], timeout: TimeInterval) throws -> SpawnOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in self.environmentOverrides {
            environment[key] = value
        }
        process.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let started = Date()
        do {
            try process.run()
        } catch {
            throw OperationError(
                location: (arguments.isEmpty ? executable : executable + " " + arguments.joined(separator: " ")),
                usage: "cao 命令行应该能在这个路径上直接跑起来",
                nextStep: "检查这个可执行文件是否损坏或没有执行权限，然后重试",
                cause: "起不来：" + error.localizedDescription
            )
        }

        let collector = OutputBox()
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) {
            collector.stdout = outPipe.fileHandleForReading.readDataToEndOfFile()
        }
        DispatchQueue.global().async(group: group) {
            collector.stderr = errPipe.fileHandleForReading.readDataToEndOfFile()
        }

        let exited = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            process.waitUntilExit()
            exited.signal()
        }

        if exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = exited.wait(timeout: .now() + 2)
            throw OperationError(
                location: executable + " " + arguments.joined(separator: " "),
                usage: "只读命令应当在 " + String(Int(timeout)) + " 秒内跑完",
                nextStep: "确认 cao 命令行没有卡在等待输入上，然后重试",
                cause: "命令超时（超过 " + String(Int(timeout)) + " 秒）"
            )
        }
        group.wait()

        return SpawnOutcome(
            exitCode: process.terminationStatus,
            stdout: String(decoding: collector.stdout, as: UTF8.self),
            stderr: String(decoding: collector.stderr, as: UTF8.self),
            duration: Date().timeIntervalSince(started)
        )
    }
}

/// 子进程输出收集器。跨线程读写，所以用引用盒并只在一个线程里写。
private final class OutputBox {
    var stdout = Data()
    var stderr = Data()
}
