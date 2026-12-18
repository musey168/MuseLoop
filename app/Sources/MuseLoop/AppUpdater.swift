import AppKit
import Sparkle
import MuseLoopKit

/// 自动更新（票 #82）。
///
/// 用的是成熟方案 Sparkle 2，不自研更新通道：
/// - Sparkle 2 是 MIT 许可，官方提供 SwiftPM 二进制 target（本仓库锁 2.11.0）；
/// - 选型依据与许可原文出处见 docs/adr/0006-sparkle-auto-update.md；
/// - App 只负责把 Sparkle 接起来并暴露一个「检查更新」入口，其余（拉 appcast、
///   校验 EdDSA 签名、下载、增量更新、装完重启）都由 Sparkle 自己做。
///
/// 配置放在 Info.plist（打包脚本写入，见 scripts/package-app.sh）：
/// - SUFeedURL：appcast 地址；
/// - SUPublicEDKey：appcast 与更新包的 EdDSA 公钥。
///
/// 没配齐就不建 Sparkle 控制器：Sparkle 2 在配置缺失时会弹「联系开发者」的窗，
/// 本地开发包没有更新源，不该弹这个窗。
@MainActor
final class AppUpdater {
    /// 全局单例：Sparkle 的控制器一旦建好就一直活着。
    static let shared = AppUpdater()

    /// Sparkle 的标准控制器（标准 UI：检查中、发现新版本、下载进度、装完重启）。
    private var controller: SPUStandardUpdaterController?

    private init() {}

    /// appcast 地址（没有就是空串）。
    var feedURL: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        return value ?? ""
    }

    /// EdDSA 公钥是否写进了 Info.plist（Sparkle 2 校验更新包与 appcast 靠它）。
    var hasPublicKey: Bool {
        let value = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        return !(value ?? "").isEmpty
    }

    /// 更新通道是否配好了：地址与公钥都在才算配好。
    var isConfigured: Bool {
        !feedURL.isEmpty && hasPublicKey
    }

    /// Sparkle.framework 是否真的嵌进了 App（没嵌的话 App 连启动都起不来）。
    var isFrameworkEmbedded: Bool {
        let binary = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Frameworks/Sparkle.framework")
            .appendingPathComponent("Versions/Current/Sparkle")
        return FileManager.default.fileExists(atPath: binary.path)
    }

    /// 启动更新器。App 启动完成后在主线程调一次。
    func start() {
        guard isConfigured, controller == nil else { return }
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        Logger.shared.log(
            .info,
            "app.updater.start",
            "Sparkle 更新器已启动",
            fields: [
                "subject": "museloop-app",
                "feed_url": feedURL
            ]
        )
    }

    /// 用户点了「检查更新」。
    func checkForUpdates() {
        guard let controller else {
            showNotConfiguredAlert()
            return
        }
        controller.checkForUpdates(nil)
    }

    /// 自检用：现在能不能真的检查更新。
    func statusReport() -> [String: Any] {
        let canCheck = controller?.updater.canCheckForUpdates ?? false
        return [
            "configured": isConfigured,
            "feedURL": feedURL,
            "hasPublicKey": hasPublicKey,
            "frameworkEmbedded": isFrameworkEmbedded,
            "controllerStarted": controller != nil,
            "canCheckForUpdates": canCheck
        ]
    }

    /// 没配更新源时的提示：说清为什么点不了，别静默失败。
    private func showNotConfiguredAlert() {
        let alert = NSAlert()
        alert.messageText = "这个版本没有配置更新源"
        alert.informativeText = "Info.plist 里缺少 SUFeedURL 或 SUPublicEDKey，所以没法检查更新。"
            + "开发包与未接入更新通道的构建属于这种情况。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
