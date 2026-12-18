import Foundation

/// 本地化入口。
///
/// 文案本体放在 MuseLoopKit/Localization/Localizable.xcstrings（Apple 推荐的 String Catalog），
/// 键就是英文原文：视图层只写英文 key，具体语言由目录里的译文决定。
/// 视图层不许再出现中文字面量——LocalizationChecks 会机械检查这一点。
public enum L10n {
    /// 取一条本地化文案。
    ///
    /// 找不到译文时回落到 key（英文原文），界面不会出现空字符串。
    public static func s(_ key: String) -> String {
        MuseLoopResources.bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// 取一条带参数的本地化文案，参数用 %@ 占位。
    public static func f(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: s(key), arguments: arguments)
    }
}
