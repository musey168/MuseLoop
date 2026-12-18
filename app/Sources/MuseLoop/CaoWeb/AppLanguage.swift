import Foundation

/// 界面语言：只有中文与英文两种（用户 2026-12-18）。
enum AppLanguage: String, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case enUS = "en-US"

    var id: String { rawValue }
    var displayName: String { self == .zhHans ? "中文" : "English" }

    /// 默认跟随系统：系统首选语言是中文就用中文，否则英文。
    static var systemDefault: AppLanguage {
        let first = Locale.preferredLanguages.first ?? "en"
        return first.lowercased().hasPrefix("zh") ? .zhHans : .enUS
    }
}
