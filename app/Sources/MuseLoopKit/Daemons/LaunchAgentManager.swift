import Foundation

/// 用 launchd 管理 daemon 常驻：写 LaunchAgent plist、bootstrap/kickstart/bootout。
///
/// 为什么用 LaunchAgent：daemon 必须在 App 窗口关掉后继续活着，launchd 是 macOS 上唯一
/// 官方支持的常驻托管方式（见 GLOSSARY：daemon 由 LaunchAgent 管理）。
public final class LaunchAgentManager {
    /// launchctl 的可执行文件。
    public static let launchctlPath = "/bin/launchctl"

    /// plist 存放目录，默认 ~/Library/LaunchAgents。
    public let agentsDirectory: URL
    /// daemon 自己的日志目录，默认 ~/Library/Logs/MuseLoop。
    public let logsDirectory: URL

    public init(agentsDirectory: URL? = nil, logsDirectory: URL? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.agentsDirectory = agentsDirectory ?? home.appendingPathComponent("Library/LaunchAgents")
        self.logsDirectory = logsDirectory ?? home.appendingPathComponent("Library/Logs/MuseLoop")
    }

    /// 当前用户的 launchd 域（GUI 会话）。
    public var domain: String { "gui/\(getuid())" }

    /// plist 路径。
    public func plistURL(for label: String) -> URL {
        agentsDirectory.appendingPathComponent("\(label).plist")
    }

    /// daemon 进程日志路径。
    public func logURL(for spec: DaemonSpec) -> URL {
        logsDirectory.appendingPathComponent("\(spec.id.rawValue).log")
    }

    /// 这个 LaunchAgent 是否已经加载到 launchd。
    public func isLoaded(label: String) -> Bool {
        let result = run(Self.launchctlPath, ["print", "\(domain)/\(label)"])
        return result.exitCode == 0
    }

    /// 拿到 LaunchAgent 正在跑的进程 PID；没在跑返回 nil。
    public func runningPID(label: String) -> Int32? {
        let result = run(Self.launchctlPath, ["print", "\(domain)/\(label)"])
        guard result.exitCode == 0 else { return nil }
        for line in result.stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: CharacterSet.whitespaces)
            if trimmed.hasPrefix("pid = ") {
                return Int32(trimmed.dropFirst("pid = ".count).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    /// 写入 plist（内容变化时覆盖）并让 launchd 跑起来。
    /// - Returns: 实际执行的动作描述，写进日志。
    @discardableResult
    public func load(spec: DaemonSpec) throws -> String {
        let url = plistURL(for: spec.launchAgentLabel)
        let data = try PropertyListSerialization.data(fromPropertyList: plist(for: spec), format: .xml, options: 0)
        try FileManager.default.createDirectory(at: agentsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logsDirectory, withIntermediateDirectories: true)

        let existing = try? Data(contentsOf: url)
        let changed = existing != data
        if changed {
            try data.write(to: url, options: .atomic)
        }

        if isLoaded(label: spec.launchAgentLabel) {
            if changed {
                // plist 变了要让 launchd 重新读一遍：先卸后装。
                _ = unload(label: spec.launchAgentLabel)
            } else {
                let kick = run(Self.launchctlPath, ["kickstart", "\(domain)/\(spec.launchAgentLabel)"])
                if kick.exitCode == 0 {
                    return "kickstart"
                }
                throw LaunchAgentError.commandFailed(command: "kickstart \(spec.launchAgentLabel)", detail: kick.stderr)
            }
        }

        let bootstrap = run(Self.launchctlPath, ["bootstrap", domain, url.path])
        if bootstrap.exitCode != 0 {
            // 并发或残留状态：再确认一次是否已经在跑。
            if isLoaded(label: spec.launchAgentLabel) {
                return "bootstrap(already-loaded)"
            }
            throw LaunchAgentError.commandFailed(command: "bootstrap \(spec.launchAgentLabel)", detail: bootstrap.stderr)
        }
        return changed ? "bootstrap(updated)" : "bootstrap"
    }

    /// 从 launchd 卸掉这个 LaunchAgent（进程会被停掉）。
    @discardableResult
    public func unload(label: String) -> String {
        let result = run(Self.launchctlPath, ["bootout", "\(domain)/\(label)"])
        return result.exitCode == 0 ? "bootout" : "bootout(failed)"
    }

    /// 生成 LaunchAgent 的 plist 内容。
    public func plist(for spec: DaemonSpec) -> [String: Any] {
        var keepAlive: [String: Any] = [:]
        // 只在异常退出时重启：正常退出（例如端口已被占用而放弃）不无限重试。
        keepAlive["SuccessfulExit"] = false

        var plist: [String: Any] = [:]
        plist["Label"] = spec.launchAgentLabel
        plist["ProgramArguments"] = [spec.executablePath] + spec.arguments
        plist["RunAtLoad"] = true
        plist["KeepAlive"] = keepAlive
        plist["ThrottleInterval"] = 10
        plist["ProcessType"] = "Background"
        plist["StandardOutPath"] = logURL(for: spec).path
        plist["StandardErrorPath"] = logURL(for: spec).path
        if !spec.environment.isEmpty {
            plist["EnvironmentVariables"] = spec.environment
        }
        if let workingDirectory = spec.workingDirectory {
            plist["WorkingDirectory"] = workingDirectory
        }
        return plist
    }

    /// 跑一条命令，返回退出码与输出。
    @discardableResult
    private func run(_ path: String, _ arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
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
            return (127, "", "\(error)")
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: outData, as: UTF8.self), String(decoding: errData, as: UTF8.self))
    }
}

/// LaunchAgent 管理过程中的错误。
public enum LaunchAgentError: Error, CustomStringConvertible {
    case commandFailed(command: String, detail: String)

    public var description: String {
        switch self {
        case let .commandFailed(command, detail):
            let tail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return tail.isEmpty ? "\(command) 失败" : "\(command) 失败：\(tail)"
        }
    }
}
