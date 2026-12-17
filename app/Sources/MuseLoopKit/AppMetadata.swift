import Foundation

/// App 的元信息，从运行时的 Info.plist 读出。
/// 打包脚本写的那份 Info.plist 是唯一事实来源，代码不另写一份常量。
public struct AppMetadata: Equatable {
    public let bundleIdentifier: String
    public let shortVersion: String
    public let minimumSystemVersion: String

    /// 从给定的 Info.plist 读取。
    public init(infoDictionary: [String: Any]) {
        bundleIdentifier = infoDictionary["CFBundleIdentifier"] as? String ?? ""
        shortVersion = infoDictionary["CFBundleShortVersionString"] as? String ?? ""
        minimumSystemVersion = infoDictionary["LSMinimumSystemVersion"] as? String ?? ""
    }

    /// 从当前运行的 App bundle 读取。
    public static func current() -> AppMetadata {
        let info = Bundle.main.infoDictionary ?? [:]
        return AppMetadata(infoDictionary: info)
    }
}
