import Foundation

/// codex CLI 的安装状态。
public enum CodexInstallState: Equatable {
    /// 装了，并且 codex --version 跑通了。
    case installed(path: String, version: String)
    /// 没找到可执行文件。
    case notInstalled
    /// 找到了可执行文件但跑不起来（CLI 损坏、权限、环境问题）。要和「没装」区分开，界面提示也不一样。
    case unusable(detail: String)
}

/// 登录方式。取自 codex login status 的输出特征，只做细分展示，不暴露任何凭据内容。
public enum CodexLoginMethod: String, Equatable {
    case chatGPT = "ChatGPT 账号"
    case apiKey = "API key"
    case accessToken = "access token"
    case personalAccessToken = "personal access token"
    case bedrockAPIKey = "Amazon Bedrock API key"
    case bedrockAWSAuth = "Amazon Bedrock AWS 凭据"
    case unknown = "已登录"
}

/// 登录状态。
public enum CodexLoginState: Equatable {
    /// 已登录（退出码 0）。
    case loggedIn(method: CodexLoginMethod)
    /// 未登录（退出码 1）。
    case notLoggedIn
    /// 其它退出码：CLI 异常，不能混成「未登录」。
    case failed(detail: String)
    /// codex 根本没装，登录状态无从谈起。
    case notInstalled
}

/// 一次检测得到的 codex 状态。
public struct CodexStatus: Equatable {
    public let install: CodexInstallState
    public let login: CodexLoginState

    public init(install: CodexInstallState, login: CodexLoginState) {
        self.install = install
        self.login = login
    }

    /// 给人看的状态描述。不含任何凭据内容。
    public var summary: String {
        switch install {
        case .notInstalled:
            return "未检测到 codex CLI"
        case .unusable(let detail):
            return "codex CLI 不可用：\(detail)"
        case .installed(_, let version):
            switch login {
            case .loggedIn(let method):
                return "codex \(version) 已登录（\(method.rawValue)）"
            case .notLoggedIn:
                return "codex \(version) 未登录"
            case .failed(let detail):
                return "codex \(version) 登录状态未知：\(detail)"
            case .notInstalled:
                return "codex \(version) 登录状态未知：codex 不可用"
            }
        }
    }

    /// 机器可读的报告，给 CLI 自检和检查用例用。
    public var report: CodexStatusReport {
        var executablePath = ""
        var version = ""
        switch install {
        case .installed(let path, let v):
            executablePath = path
            version = v
        case .notInstalled, .unusable:
            break
        }
        let loginState: String
        var loginMethod: String?
        var detail: String?
        switch login {
        case .loggedIn(let method):
            loginState = "loggedIn"
            loginMethod = method.rawValue
        case .notLoggedIn:
            loginState = "notLoggedIn"
        case .failed(let d):
            loginState = "failed"
            detail = d
        case .notInstalled:
            loginState = "notInstalled"
        }
        return CodexStatusReport(
            executablePath: executablePath,
            version: version,
            loginState: loginState,
            loginMethod: loginMethod,
            detail: detail,
            destination: destination.rawValue,
            summary: summary
        )
    }

    /// 首次启动该显示哪一块。
    public var destination: CodexOnboardingDestination {
        onboardingDestination(for: self)
    }
}

/// codex 状态的扁平报告，方便序列化给命令行自检。
public struct CodexStatusReport: Equatable {
    public let executablePath: String
    public let version: String
    public let loginState: String
    public let loginMethod: String?
    public let detail: String?
    /// 首次启动落点：mainInterface / installGuide / loginGuide / troubleshooting。
    public let destination: String
    /// 一句话状态描述。
    public let summary: String

    public init(executablePath: String,
                version: String,
                loginState: String,
                loginMethod: String?,
                detail: String?,
                destination: String,
                summary: String) {
        self.executablePath = executablePath
        self.version = version
        self.loginState = loginState
        self.loginMethod = loginMethod
        self.detail = detail
        self.destination = destination
        self.summary = summary
    }
}

/// 首次启动的落点：拿到状态后界面该显示哪一块。
public enum CodexOnboardingDestination: String, Equatable {
    /// 已登录，直接进主界面。
    case mainInterface
    /// 没装 codex，给安装引导。
    case installGuide
    /// 装了没登录，给登录引导。
    case loginGuide
    /// codex 存在但不可用，给排查提示。
    case troubleshooting
}

/// 由状态决定首次启动的落点。界面只认这个决定，不自己判断。
public func onboardingDestination(for status: CodexStatus) -> CodexOnboardingDestination {
    switch status.install {
    case .notInstalled:
        return .installGuide
    case .unusable:
        return .troubleshooting
    case .installed:
        switch status.login {
        case .loggedIn:
            return .mainInterface
        case .notLoggedIn:
            return .loginGuide
        case .failed:
            return .troubleshooting
        case .notInstalled:
            return .installGuide
        }
    }
}

/// codex CLI 检测器。
///
/// 依赖注入点只有三处，方便在检查里换搜索路径与环境：
///   - explicitCandidates：绝对路径候选，优先于 PATH 搜索。
///   - pathEntries：PATH 目录列表。
///   - environmentOverrides：传给子进程的环境变量覆盖（例如 CODEX_HOME）。
/// 其余行为一律走真实进程，不做 mock。
public struct CodexDetector {
    public var explicitCandidates: [String]
    public var pathEntries: [String]
    public var environmentOverrides: [String: String]
    /// 单条命令的超时时间。超时按异常处理（failed / unusable），不无限等。
    public var commandTimeout: TimeInterval

    public init(explicitCandidates: [String] = [],
                pathEntries: [String]? = nil,
                environmentOverrides: [String: String] = [:],
                commandTimeout: TimeInterval = 10) {
        self.explicitCandidates = explicitCandidates
        self.pathEntries = pathEntries ?? CodexDetector.defaultPathEntries()
        self.environmentOverrides = environmentOverrides
        self.commandTimeout = commandTimeout
    }

    /// 默认搜索路径：PATH 目录 + PATH 之外的用户级安装目录（~/.local/bin 等）。
    ///
    /// GUI（Finder / LaunchServices）启动的 App 拿到的 PATH 不全，靠补这些目录才能找到
    /// 用户自己装的 codex；清单与 daemon 侧共用 `ExecutableSearchPaths`，避免两边分叉。
    public static func defaultPathEntries(environment: [String: String] = ProcessInfo.processInfo.environment) -> [String] {
        ExecutableSearchPaths.defaultPathEntries(environment: environment)
    }

    /// 检测 codex 的安装与登录状态。
    public func detect() -> CodexStatus {
        guard let executable = locateExecutable() else {
            return CodexStatus(install: .notInstalled, login: .notInstalled)
        }

        // 第一步：能不能跑起来。codex --version 成功才算「装了」。
        let versionRun = run(executable, arguments: ["--version"])
        guard versionRun.exitCode == 0 else {
            let detail = versionRun.stderr.trimmed.isEmpty ? versionRun.stdout.trimmed : versionRun.stderr.trimmed
            return CodexStatus(
                install: .unusable(detail: detail.isEmpty ? "codex --version 退出码 \(versionRun.exitCode)" : detail),
                login: .failed(detail: "codex --version 未通过")
            )
        }
        let version = Self.parseVersion(versionRun.stdout) ?? versionRun.stdout.trimmed

        // 第二步：登录状态。看退出码，输出只用来细分登录方式。
        let loginRun = run(executable, arguments: ["login", "status"])
        let login: CodexLoginState
        switch loginRun.exitCode {
        case 0:
            login = .loggedIn(method: Self.parseLoginMethod(loginRun.stdout + "\n" + loginRun.stderr))
        case 1:
            login = .notLoggedIn
        default:
            let detail = loginRun.stderr.trimmed.isEmpty ? loginRun.stdout.trimmed : loginRun.stderr.trimmed
            login = .failed(detail: detail.isEmpty ? "codex login status 退出码 \(loginRun.exitCode)" : detail)
        }

        return CodexStatus(install: .installed(path: executable, version: version), login: login)
    }

    /// 找可执行文件：先看显式候选，再扫 PATH 目录。
    public func locateExecutable() -> String? {
        let fileManager = FileManager.default
        for candidate in explicitCandidates where fileManager.isExecutableFile(atPath: candidate) {
            return candidate
        }
        for directory in pathEntries {
            let candidate = (directory as NSString).appendingPathComponent("codex")
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// 跑一条 codex 命令。返回退出码与输出，不写文件、不读文件。
    private func run(_ executable: String, arguments: [String]) -> CommandOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        // 子进程也要能拿到完整搜索路径：codex 自己会去找它依赖的工具
        // （node、git、ripgrep 等），PATH 缺目录时它们会「消失」。
        if !pathEntries.isEmpty {
            environment["PATH"] = pathEntries.joined(separator: ":")
        }
        for (key, value) in environmentOverrides {
            environment[key] = value
        }
        process.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return CommandOutcome(exitCode: -1, stdout: "", stderr: "无法启动 \(executable)：\(error.localizedDescription)")
        }

        let collector = OutputCollector()
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            collector.stdout = outPipe.fileHandleForReading.readDataToEndOfFile()
            collector.stderr = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + commandTimeout) == .timedOut {
            process.terminate()
            return CommandOutcome(exitCode: -1, stdout: "", stderr: "命令超时（\(Int(commandTimeout)) 秒）")
        }
        return CommandOutcome(
            exitCode: process.terminationStatus,
            stdout: String(decoding: collector.stdout, as: UTF8.self),
            stderr: String(decoding: collector.stderr, as: UTF8.self)
        )
    }

    /// 从 codex-cli 0.178.0 里取版本号。
    static func parseVersion(_ output: String) -> String? {
        for line in output.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("codex-cli ") {
                return String(trimmed.dropFirst("codex-cli ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    /// 从登录输出里细分登录方式。匹配不到就归为 unknown（仍然是已登录）。
    static func parseLoginMethod(_ output: String) -> CodexLoginMethod {
        let text = output.lowercased()
        if text.contains("logged in using personal access token") { return .personalAccessToken }
        if text.contains("logged in using access token") { return .accessToken }
        if text.contains("logged in using chatgpt") { return .chatGPT }
        if text.contains("amazon bedrock api key") { return .bedrockAPIKey }
        if text.contains("amazon bedrock aws") { return .bedrockAWSAuth }
        if text.contains("api key configured") { return .apiKey }
        return .unknown
    }
}

/// 一次命令执行的结果。
struct CommandOutcome {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

/// 收集子进程输出。跨线程用引用盒子，避免数据竞争。
final class OutputCollector {
    var stdout = Data()
    var stderr = Data()
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
