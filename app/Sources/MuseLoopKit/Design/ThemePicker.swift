import SwiftUI

/// 设置里的明暗选择：跟随系统 / 浅色 / 深色。
///
/// 明暗偏好与主题 id 都由 `ThemeStore` 持有并持久化（旧版的两个键）。
public struct AppearancePicker: View {
    @Environment(\.designTokens) private var tokens
    @ObservedObject var store: ThemeStore

    public init(store: ThemeStore) {
        self.store = store
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.s2) {
            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                let isSelected = store.appearancePreference == mode
                Button {
                    store.setAppearance(mode)
                } label: {
                    Text(label(for: mode))
                        .font(DesignTokens.Typography.font(.button))
                        .tracking(DesignTokens.Typography.tracking(.button))
                        .foregroundColor(
                            isSelected
                                ? Color(designHex: tokens.primaryForeground)
                                : Color(designHex: tokens.foreground)
                        )
                        .padding(.horizontal, DesignTokens.Spacing.s3)
                        .frame(height: DesignTokens.ControlSize.form)
                        .background(
                            isSelected
                                ? Color(designHex: tokens.primary)
                                : Color(designHex: tokens.secondary)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.clear : Color(designHex: tokens.border),
                                    lineWidth: 1
                                )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func label(for mode: AppearanceMode) -> String {
        switch mode {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

/// 设置里的主题选择：20 个命名主题，每个带色板预览。
///
/// 色板预览用调色板原始值（accent + 状态色相），顺序固定：
/// accent → red → orange → yellow → green → blue → purple。
public struct ThemePicker: View {
    @Environment(\.designTokens) private var tokens
    @ObservedObject var store: ThemeStore
    private let columns: Int

    public init(store: ThemeStore, columns: Int = 4) {
        self.store = store
        self.columns = columns
    }

    public var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.s3), count: columns),
            spacing: DesignTokens.Spacing.s3
        ) {
            ForEach(ThemeCatalog.themes, id: \.id) { theme in
                Button {
                    store.setTheme(id: theme.id)
                } label: {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.s2) {
                        HStack(spacing: DesignTokens.Spacing.s1) {
                            ForEach(swatchColors(of: theme), id: \.self) { hex in
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(Color(designHex: hex))
                                    .frame(width: 12, height: 12)
                            }
                        }
                        Text(theme.label)
                            .font(DesignTokens.Typography.font(.caption))
                            .tracking(DesignTokens.Typography.tracking(.caption))
                            .foregroundColor(Color(designHex: tokens.foreground))
                            .lineLimit(1)
                    }
                    .padding(DesignTokens.Spacing.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(designHex: tokens.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.Radius.radius, style: .continuous)
                            .strokeBorder(
                                store.themeID == theme.id
                                    ? Color(designHex: tokens.ring)
                                    : Color(designHex: tokens.border),
                                lineWidth: store.themeID == theme.id
                                    ? DesignTokens.FocusRing.width
                                    : 1
                            )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 色板预览的取色与排布（照旧版 ThemePaletteSwatch）。
    private func swatchColors(of theme: ThemeDefinition) -> [String] {
        let palette = theme.dark
        return [palette.accent, palette.red, palette.orange, palette.yellow, palette.green, palette.blue, palette.purple]
    }
}

/// 设置页里的「外观」分区：明暗偏好（跟随系统 / 浅色 / 深色）与 20 个命名主题。
///
/// 明暗与主题的选择由 `ThemeStore` 持久化（旧版的 `ao.theme` 与 `ao.theme-style`）。
public struct AppearanceSection: View {
    @StateObject private var store = ThemeStore()
    @Environment(\.designTokens) private var tokens

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s3) {
            SectionHeader(title: "外观")
            Card {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.s4) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.s2) {
                        Text("明暗")
                            .font(DesignTokens.Typography.font(.title))
                            .tracking(DesignTokens.Typography.tracking(.title))
                            .foregroundColor(Color(designHex: tokens.foreground))
                        AppearancePicker(store: store)
                    }
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.s2) {
                        Text("主题")
                            .font(DesignTokens.Typography.font(.title))
                            .tracking(DesignTokens.Typography.tracking(.title))
                            .foregroundColor(Color(designHex: tokens.foreground))
                        ThemePicker(store: store)
                    }
                }
            }
            // 明暗与主题换的是整套 token，分区自己带上当前主题的 token。
            .environment(\.designTokens, store.tokens)
        }
    }
}
