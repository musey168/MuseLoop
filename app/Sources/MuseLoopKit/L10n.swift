import Foundation

/// 本地化入口。
///
/// 文案本体放在 MuseLoopKit/Localization/Localizable.xcstrings（Apple 推荐的 String Catalog），
/// 键就是英文原文：视图层只写英文 key，具体语言由目录里的译文决定。
/// 视图层不许再出现中文字面量——LocalizationChecks 会机械检查这一点。
///
/// 语言怎么定：先看这个 App 自己的语言覆盖（AppleLanguages），
/// 再看系统语言；中文系统用 zh-Hans，其它一律用 en。
/// 不走 CFBundle 的 preferredLocalizations：SwiftPM 资源包不是主 bundle，
/// CFBundle 会拿主 bundle 的开发语言来选，中文系统上会拿到英文。
public enum L10n {
    /// 目录里的两种语言。
    public static let supportedLanguages = ["zh-Hans", "en"]

    /// 当前要用的语言代码。
    public static var language: String {
        for candidate in preferredLanguages {
            if candidate.hasPrefix("zh") { return "zh-Hans" }
            if candidate.hasPrefix("en") { return "en" }
        }
        return "en"
    }

    /// 语言偏好：这个 App 自己的覆盖优先，其次系统设置。
    private static var preferredLanguages: [String] {
        if let override = UserDefaults.standard.stringArray(forKey: "AppleLanguages"), !override.isEmpty {
            return override
        }
        return Locale.preferredLanguages
    }

    /// 各语言的 .strings 包，启动时取一次。
    private static let languageBundles: [String: Bundle] = {
        var result: [String: Bundle] = [:]
        for code in supportedLanguages {
            if let path = MuseLoopResources.bundle.path(forResource: code, ofType: "lproj"),
               let bundle = Bundle(path: path) {
                result[code] = bundle
            }
        }
        return result
    }()

    /// 取一条本地化文案。
    ///
    /// 找不到译文时回落到 key（英文原文），界面不会出现空字符串。
    public static func s(_ key: String) -> String {
        guard let bundle = languageBundles[language] else { return key }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// 取一条带参数的本地化文案，参数用 %@ 占位。
    public static func f(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: s(key), arguments: arguments)
    }

    /// 英文的复数：数量是 1 用单数，其余用复数。
    ///
    /// 两条文案在目录里各存一条，中文没有单复数之分，译文写成同一句。
    public static func plural(_ count: Int, _ singular: String, _ plural: String) -> String {
        count == 1 ? f(singular, count) : f(plural, count)
    }
}
