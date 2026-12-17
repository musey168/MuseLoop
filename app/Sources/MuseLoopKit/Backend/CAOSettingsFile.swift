import Foundation
import CryptoKit
import Darwin

/// CAO 的 settings.json 读写器。
///
/// 为什么记忆目录要走这个文件：CAO 2.5.5 的 HTTP 接口只给了
/// GET /settings/memory（只有开关），没有给记忆目录写接口；
/// agent 目录与技能目录都有 HTTP 写接口，那两个仍然走 HTTP。
///
/// 写文件时的约定（照抄 CAO 的 utils/atomic_file.py）：
/// - 用同一把跨进程文件锁（CAO_HOME/locks/<sha256(目标路径)[:16]>.lock），
///   cao-server 与 cao CLI 用的是同一把，写入不会和它们抢同一个文件；
/// - 先写同目录临时文件再 rename，替换是原子的；
/// - 只改调用方要改的那一段，其余内容原样保留。
public struct CAOSettingsFile {
    /// 环境变量：直接指定 settings.json 路径（测试与隔离环境用）。
    public static let pathEnvironmentKey = "MUSELOOP_CAO_SETTINGS_PATH"

    /// settings.json 的绝对路径。
    public let path: String

    public init(path: String? = nil) {
        self.path = path ?? CAOSettingsFile.defaultPath()
    }

    /// 找 settings.json：
    /// 1. 环境变量 MUSELOOP_CAO_SETTINGS_PATH；
    /// 2. 环境变量 CAO_HOME_DIR（CAO 主目录）下的 settings.json；
    /// 3. 默认的 ~/.aws/cli-agent-orchestrator/settings.json。
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let override = environment[pathEnvironmentKey], !override.isEmpty {
            return (override as NSString).expandingTildeInPath
        }
        let home: String
        if let caoHome = environment["CAO_HOME_DIR"], !caoHome.isEmpty {
            home = (caoHome as NSString).expandingTildeInPath
        } else {
            home = NSHomeDirectory() + "/.aws/cli-agent-orchestrator"
        }
        return home + "/settings.json"
    }

    /// CAO 主目录（settings.json 所在目录）。
    public var homeDirectory: String {
        (self.path as NSString).deletingLastPathComponent
    }

    // MARK: - 读

    /// 读 settings.json 的内容。
    ///
    /// 文件不存在时返回空字典（CAO 也把「文件不存在」当成「用默认值」）。
    /// 文件在但读不了或不是 JSON 对象时抛错——这时配置状态是未知的，
    /// 不能拿默认值冒充真实配置。
    public func read() throws -> [String: Any] {
        let url = URL(fileURLWithPath: self.path)
        guard FileManager.default.fileExists(atPath: self.path) else { return [:] }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CAODirectorySettingsError(
                location: self.path,
                message: "读不了 settings.json：" + error.localizedDescription
            )
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CAODirectorySettingsError(
                location: self.path,
                message: "settings.json 不是 JSON 对象（配置状态未知，不能用默认值冒充）"
            )
        }
        return object
    }

    // MARK: - 写

    /// 改一段配置并写回 settings.json。
    ///
    /// - Parameter mutate: 在读到的内容上改一段。改完的字典整体写回。
    public func update(_ mutate: (inout [String: Any]) -> Void) throws {
        let lockPath = self.lockPath()
        try CAOSettingsFile.withLock(at: lockPath) {
            var contents = try self.read()
            mutate(&contents)
            try self.write(contents)
        }
    }

    /// 写回 settings.json（原子替换）。
    public func write(_ contents: [String: Any]) throws {
        let data: Data
        do {
            data = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
        } catch {
            throw CAODirectorySettingsError(
                location: self.path,
                message: "配置内容没法序列化成 JSON：" + error.localizedDescription
            )
        }
        let directory = URL(fileURLWithPath: self.homeDirectory)
        let temporary = directory.appendingPathComponent(
            ".settings.json.tmp-" + String(ProcessInfo.processInfo.processIdentifier) + "-" + String(UUID().uuidString.prefix(8))
        )
        do {
            try data.write(to: temporary, options: .atomic)
            // 替换前确认临时文件在，这样 rename 不会跨文件系统。
            _ = try FileManager.default.replaceItemAt(URL(fileURLWithPath: self.path), withItemAt: temporary)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw CAODirectorySettingsError(
                location: self.path,
                message: "写 settings.json 失败：" + error.localizedDescription
            )
        }
    }

    // MARK: - 锁

    /// CAO 那把跨进程锁的路径：CAO_HOME/locks/<sha256(目标绝对路径)[:16]>.lock。
    public func lockPath() -> String {
        let identity = CAOSettingsFile.resolvedPath(self.path)
        let digest = SHA256.hash(data: Data(identity.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return self.homeDirectory + "/locks/" + String(hex.prefix(16)) + ".lock"
    }

    /// 拿锁跑一段代码。最多等 10 秒（与 CAO 的超时一致）。
    static func withLock<T>(at path: String, timeout: TimeInterval = 10, _ body: () throws -> T) throws -> T {
        let directory = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(
            atPath: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let descriptor = open(path, O_WRONLY | O_CREAT, 0o600)
        if descriptor < 0 {
            throw CAODirectorySettingsError(location: path, message: "打不开 CAO 的锁文件（errno " + String(errno) + "）")
        }
        defer { close(descriptor) }
        let deadline = Date().addingTimeInterval(timeout)
        var acquired = false
        while Date() < deadline {
            if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
                acquired = true
                break
            }
            if errno != EWOULDBLOCK {
                throw CAODirectorySettingsError(location: path, message: "拿 CAO 的锁失败（errno " + String(errno) + "）")
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        guard acquired else {
            throw CAODirectorySettingsError(
                location: path,
                message: "等了 " + String(Int(timeout)) + " 秒还没拿到 CAO 的锁（别的进程正在写 settings.json）"
            )
        }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }

    // MARK: - 记忆目录

    /// 从 settings.json 的内容里读出记忆目录设置。
    public static func memoryDirectory(
        from contents: [String: Any],
        settingsPath: String
    ) -> CAOMemoryDirectorySettings {
        let memory = contents["memory"] as? [String: Any] ?? [:]
        let vault = memory["vault"] as? [String: Any] ?? [:]
        let vaults = vault["vaults"] as? [[String: Any]] ?? []
        let spec = vaults.first ?? [:]
        let home = (settingsPath as NSString).deletingLastPathComponent
        return CAOMemoryDirectorySettings(
            vaultRoot: spec["root"] as? String ?? "",
            vaultEnabled: vault["enabled"] as? Bool ?? false,
            managedFolder: spec["managed_folder"] as? String ?? "memory",
            memoryRoot: home + "/memory"
        )
    }

    // MARK: - 内部实现

    /// 解析后的绝对路径（与 Python 的 Path.resolve() 一样把软链接也解开）。
    static func resolvedPath(_ path: String) -> String {
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            return String(cString: resolved)
        }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }
}

extension CAOSettingsFile: @unchecked Sendable {}
