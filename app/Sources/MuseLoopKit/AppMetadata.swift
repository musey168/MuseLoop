import Foundation

/// App 的元信息，从运行时的 Info.plist 读出。
/// 打包脚本写的那份 Info.plist 是唯一事实来源，代码不另写一份常量。
public struct AppMetadata: Equatable {
    public let bundleIdentifier: String
    public let shortVersion: String
    public let minimumSystemVersion: String
    /// 构建溯源（票 #82）：这个包是从哪个 commit、什么时候打的。
    /// 打包脚本 scripts/package-app.sh 把真实值写进 Info.plist，这里只读不猜。
    public let gitCommit: String
    /// 打包时工作区是否不干净（不干净 = 这个 commit 不完全等于产物）。
    public let gitDirty: Bool
    /// 构建时间（UTC，ISO-8601）。
    public let buildTime: String

    /// 从给定的 Info.plist 读取。
    public init(infoDictionary: [String: Any]) {
        bundleIdentifier = infoDictionary["CFBundleIdentifier"] as? String ?? ""
        shortVersion = infoDictionary["CFBundleShortVersionString"] as? String ?? ""
        minimumSystemVersion = infoDictionary["LSMinimumSystemVersion"] as? String ?? ""
        gitCommit = infoDictionary["MUSELOOPGitCommit"] as? String ?? ""
        gitDirty = (infoDictionary["MUSELOOPGitDirty"] as? String) == "true"
        buildTime = infoDictionary["MUSELOOPBuildTime"] as? String ?? ""
    }

    /// 从当前运行的 App bundle 读取。
    public static func current() -> AppMetadata {
        let info = Bundle.main.infoDictionary ?? [:]
        return AppMetadata(infoDictionary: info)
    }

    /// 人能读的版本说明：版本号 + commit + 构建时间 + 是否脏工作区。
    /// `--version` 直接打这段，排查线上问题时一眼能看出这个包是哪来的。
    public var versionText: String {
        var lines = ["MuseLoop \(shortVersion) (\(bundleIdentifier))"]
        lines.append("commit: \(gitCommit.isEmpty ? "unknown" : gitCommit)\(gitDirty ? " (dirty)" : "")")
        lines.append("built: \(buildTime.isEmpty ? "unknown" : buildTime)")
        return lines.joined(separator: "\n")
    }
}
