import Foundation

/// 可执行文件的搜索路径：所有「找某个 CLI 在哪」的地方共用这一份清单。
///
/// 起因（票 fix/codex-detection-gui-path）：GUI（Finder / LaunchServices）启动的 App
/// 拿到的 PATH 只有 `/usr/bin:/bin:/usr/sbin:/sbin`，用户级安装目录（`~/.local/bin` 等）
/// 不在其中，于是 codex 被误判成「没装」。daemon 侧此前已经单独补过这些目录，
/// 两边各写一份必然会再次分叉，所以统一放到这里。
public enum ExecutableSearchPaths {
    /// 覆盖搜索路径的环境变量（冒号分隔）。
    /// 检查里需要构造「确定找不到某个可执行文件」的场景时用它，而不是依赖 PATH 恰好不含某目录。
    public static let overrideEnvironmentKey = "MUSELOOP_SEARCH_PATH_ENTRIES"

    /// 用户级安装目录（相对 HOME）。常见的 CLI 安装位置。
    public static let userInstallDirectoryNames = [
        ".local/bin",        // codex / openai 官方安装脚本默认落点
        ".bun/bin",         // bun 全局包
        ".npm-global/bin"   // npm 全局包
    ]

    /// 系统级安装目录。Homebrew 与 MacPorts 的常见位置。
    public static let systemInstallDirectories = [
        "/opt/homebrew/bin",  // Apple Silicon Homebrew
        "/usr/local/bin",     // Intel Homebrew / 源码安装
        "/opt/local/bin"     // MacPorts
    ]

    /// PATH 完全缺失时使用的兜底目录。
    public static let fallbackPathEntries = [
        "/usr/local/bin",
        "/opt/homebrew/bin",
        "/usr/bin",
        "/bin",
        "/usr/sbin",
        "/sbin"
    ]

    /// 完整搜索路径：环境里的 PATH 目录 + PATH 之外的用户级与系统级安装目录。
    ///
    /// - Parameter environment: 读 PATH 与 HOME 用；没给 PATH 时用 `fallbackPathEntries`。
    /// - Returns: 按顺序去重后的目录列表；顺序即优先级（PATH 里的优先）。
    public static func defaultPathEntries(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        // 显式覆盖优先：检查需要完全控制搜索路径时用它。
        if let raw = environment[overrideEnvironmentKey], !raw.isEmpty {
            return dedupe(raw.split(separator: ":").map(String.init).filter { !$0.isEmpty })
        }

        var entries: [String] = []
        if let raw = environment["PATH"], !raw.isEmpty {
            entries = raw.split(separator: ":").map(String.init).filter { !$0.isEmpty }
        } else {
            entries = fallbackPathEntries
        }

        entries.append(contentsOf: userInstallDirectories(environment: environment))
        entries.append(contentsOf: systemInstallDirectories)
        return dedupe(entries)
    }

    /// 用户级安装目录的绝对路径。HOME 取环境变量，取不到时用当前用户的家目录。
    public static func userInstallDirectories(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        let home = environment["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        return userInstallDirectoryNames.map { home + "/" + $0 }
    }

    /// 去重并保持顺序。
    private static func dedupe(_ entries: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in entries where !seen.contains(entry) {
            seen.insert(entry)
            result.append(entry)
        }
        return result
    }
}
