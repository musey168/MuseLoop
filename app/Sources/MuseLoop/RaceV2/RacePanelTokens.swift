import SwiftUI
import MuseLoopKit

/// 面板用的 token 桥。
///
/// 外壳（`RaceFiveTabShell`）把明暗写进 `\.colorScheme`，面板从这里读回来，
/// 于是面板里的两套 token 永远同源：
/// - `RaceTheme`：面板自己画表面、文字与状态色时用；
/// - `ThemeTokens`：底座 15 个共享组件读的那一套（`\.designTokens`）。
///
/// 两套都从同一份 Orchestrate 调色板派生，所以颜色看起来是一套。
enum RacePanelTokens {
    /// 面板主题 id（外壳用的就是这个）。
    static let themeID = "orchestrate"

    /// 明暗 → 面板主题。
    static func race(mode: RaceThemeMode) -> RaceTheme {
        RaceTheme(themeID: themeID, mode: mode)
    }

    /// 明暗 → 底座 token（共享组件读的那套）。
    static func base(mode: RaceThemeMode) -> ThemeTokens {
        let definition = ThemeCatalog.theme(id: themeID) ?? ThemeCatalog.defaultTheme
        let appearance: AppearanceMode = mode == .dark ? .dark : .light
        return ThemeTokens.derive(
            palette: definition.palette(for: appearance),
            mode: appearance,
            themeID: definition.id
        )
    }
}

/// 面板根视图用的环境注入：把底座 token 放进去，共享组件才有对的颜色。
struct RacePanelChrome<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private var mode: RaceThemeMode { scheme == .dark ? .dark : .light }

    var body: some View {
        content
            .environment(\.designTokens, RacePanelTokens.base(mode: mode))
    }
}
