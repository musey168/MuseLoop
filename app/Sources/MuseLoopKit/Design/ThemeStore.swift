import AppKit
import Combine
import SwiftUI

/// 主题偏好与当前主题的持有者。
///
/// 照搬旧 MuseLoop 的主题系统：
/// - 明暗偏好持久化键 `ao.theme`，取值 `system`（默认）/ `light` / `dark`；
/// - 命名主题持久化键 `ao.theme-style`，取值是主题 id，默认 `orchestrate`；
/// - 跟随系统时读 macOS 的有效外观，系统外观变化要跟着变；
/// - 系统强调色取 `NSColor.controlAccentColor`，转成 `#RRGGBB`。
public final class ThemeStore: ObservableObject {
    /// 明暗偏好的持久化键（旧版同名）。
    public static let appearanceStorageKey = "ao.theme"
    /// 命名主题的持久化键（旧版同名）。
    public static let themeStyleStorageKey = "ao.theme-style"

    /// 明暗偏好。
    @Published public var appearancePreference: AppearanceMode {
        didSet { defaults.set(appearancePreference.rawValue, forKey: Self.appearanceStorageKey) }
    }

    /// 命名主题 id。
    @Published public var themeID: String {
        didSet {
            defaults.set(themeID, forKey: Self.themeStyleStorageKey)
            objectWillChange.send()
        }
    }

    /// 系统外观（浅色或深色）。跟随系统时用它。
    @Published public private(set) var systemAppearance: AppearanceMode

    private let defaults: UserDefaults
    private var appearanceObservation: NSKeyValueObservation?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedAppearance = defaults.string(forKey: Self.appearanceStorageKey)
        self.appearancePreference = AppearanceMode(rawValue: storedAppearance ?? "system") ?? .system
        let storedTheme = defaults.string(forKey: Self.themeStyleStorageKey)
        self.themeID = ThemeCatalog.theme(id: storedTheme ?? "")?.id ?? ThemeCatalog.defaultThemeID
        self.systemAppearance = ThemeStore.currentSystemAppearance()
        startObservingSystemAppearance()
    }

    deinit {
        appearanceObservation?.invalidate()
    }

    /// 解析后的实际明暗。
    public var resolvedAppearance: AppearanceMode {
        appearancePreference == .system ? systemAppearance : appearancePreference
    }

    /// 当前主题定义。
    public var theme: ThemeDefinition {
        ThemeCatalog.theme(id: themeID) ?? ThemeCatalog.defaultTheme
    }

    /// 当前主题派生出来的 token。
    public var tokens: ThemeTokens {
        ThemeTokens.derive(
            palette: theme.palette(for: resolvedAppearance),
            mode: resolvedAppearance,
            themeID: theme.id
        )
    }

    /// 系统强调色（`#RRGGBB`）。
    public var systemAccentHex: String {
        ThemeStore.systemAccentHex()
    }

    /// 系统强调色（`#RRGGBB`），静态入口。
    public static func systemAccentHex() -> String {
        hexColor(NSColor.controlAccentColor)
    }

    /// 设置明暗偏好。
    public func setAppearance(_ mode: AppearanceMode) {
        appearancePreference = mode
    }

    /// 设置命名主题。取不到主题 id 时不换（不静默兜底成别的配色）。
    @discardableResult
    public func setTheme(id: String) -> Bool {
        guard ThemeCatalog.theme(id: id) != nil else { return false }
        themeID = id
        return true
    }

    /// 重新读一次系统外观（休眠或切后台期间可能漏掉变化）。
    public func refreshSystemAppearance() {
        let current = ThemeStore.currentSystemAppearance()
        if current != systemAppearance {
            systemAppearance = current
        }
    }

    // MARK: - 系统外观

    /// 观察 macOS 的有效外观变化，跟随系统时界面跟着变。
    private func startObservingSystemAppearance() {
        let app = NSApplication.shared
        appearanceObservation = app.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refreshSystemAppearance() }
        }
    }

    /// 当前的系统外观（浅色或深色）。
    public static func currentSystemAppearance() -> AppearanceMode {
        let app = NSApplication.shared
        if app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return .dark
        }
        // 没有 App 上下文时读用户偏好（AppleInterfaceStyle = Dark 表示深色）。
        if UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" {
            return .dark
        }
        return .light
    }

    /// NSColor 转 `#RRGGBB`（旧版 ThemeController 的做法）。
    public static func hexColor(_ color: NSColor) -> String {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        return String(
            format: "#%02X%02X%02X",
            Int(round(rgb.redComponent * 255)),
            Int(round(rgb.greenComponent * 255)),
            Int(round(rgb.blueComponent * 255))
        )
    }
}

public extension Color {
    /// 用 token 里的 hex 构造颜色，支持 `#rrggbb` 与 `#rrggbbaa`。
    init(designHex: String) {
        var value = designHex.hasPrefix("#") ? String(designHex.dropFirst()) : designHex
        if value.count == 3 {
            value = value.map { String(repeating: $0, count: 2) }.joined()
        }
        let rgb = String(value.prefix(6))
        let alphaHex = value.count >= 8 ? String(value.dropFirst(6).prefix(2)) : "ff"
        let intValue = UInt64(rgb, radix: 16) ?? 0
        let alphaValue = UInt64(alphaHex, radix: 16) ?? 255
        self.init(
            .sRGB,
            red: Double((intValue >> 16) & 0xFF) / 255,
            green: Double((intValue >> 8) & 0xFF) / 255,
            blue: Double(intValue & 0xFF) / 255,
            opacity: Double(alphaValue) / 255
        )
    }
}
