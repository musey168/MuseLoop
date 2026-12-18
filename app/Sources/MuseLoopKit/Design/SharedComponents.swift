import SwiftUI

/// 界面用的 token。共享组件全部从这里取色，组件里不写死颜色。
private struct DesignTokensKey: EnvironmentKey {
    static let defaultValue = ThemeTokens.derive(
        palette: ThemeCatalog.defaultTheme.dark,
        mode: .dark,
        themeID: ThemeCatalog.defaultThemeID
    )
}

public extension EnvironmentValues {
    /// 当前主题派生出来的 token。
    var designTokens: ThemeTokens {
        get { self[DesignTokensKey.self] }
        set { self[DesignTokensKey.self] = newValue }
    }
}

// MARK: - 卡片

/// 卡片。底色 `--card`，1px `--border`，圆角 10px，内边距 16px。
public struct Card<Content: View>: View {
    @Environment(\.designTokens) private var tokens
    private let title: String?
    private let icon: String?
    private let trailing: AnyView?
    private let content: Content

    public init(
        title: String? = nil,
        icon: String? = nil,
        trailing: AnyView? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.icon = icon
        self.trailing = trailing
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s2) {
            if title != nil || icon != nil || trailing != nil {
                HStack(spacing: DesignTokens.Spacing.s2) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 15))
                            .foregroundColor(Color(designHex: tokens.mutedForeground))
                    }
                    if let title {
                        Text(title)
                            .font(DesignTokens.Typography.font(.title))
                            .tracking(DesignTokens.Typography.tracking(.title))
                            .foregroundColor(Color(designHex: tokens.cardForeground))
                    }
                    Spacer(minLength: 0)
                    if let trailing {
                        trailing
                    }
                }
            }
            content
        }
        .padding(DesignTokens.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(designHex: tokens.card))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.radius, style: .continuous)
                .strokeBorder(Color(designHex: tokens.border), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radius, style: .continuous))
    }
}

// MARK: - 状态胶囊

/// 状态胶囊。结构固定为「圆点 + 文案」，颜色只落在状态点上。
public struct StatusPill: View {
    /// 胶囊底色风格。
    public enum Style {
        /// 透明底 + 次级文字（补充约束第 6 条）。
        case plain
        /// 状态色 18% 弱底 + 状态色文字（`docs/DESIGN.md` 6.3）。
        case tinted
    }

    @Environment(\.designTokens) private var tokens
    private let state: SessionState
    private let style: Style

    public init(_ state: SessionState, style: Style = .plain) {
        self.state = state
        self.style = style
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.s1) {
            Circle()
                .fill(state.color(in: tokens))
                .frame(width: 8, height: 8)
            Text(state.label)
                .font(DesignTokens.Typography.font(.caption))
                .tracking(DesignTokens.Typography.tracking(.caption))
                .foregroundColor(
                    style == .tinted
                        ? state.color(in: tokens)
                        : Color(designHex: tokens.mutedForeground)
                )
        }
        .padding(.horizontal, DesignTokens.Spacing.s2)
        .frame(height: 20)
        .background(
            style == .tinted
                ? Color(designHex: ThemeColor.withAlpha(state.colorHex(in: tokens), 0.18))
                : Color.clear
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9999, style: .continuous)
                .strokeBorder(Color(designHex: tokens.border), lineWidth: 1)
        )
    }
}

// MARK: - 按钮

/// 按钮的内部实现。四种按钮共用它，保证高度、圆角、字距、焦点环一致。
private struct DesignButtonCore: View {
    enum Kind {
        case primary
        case secondary
        case danger
        case ghost
    }

    @Environment(\.designTokens) private var tokens
    @FocusState private var isFocused: Bool
    let kind: Kind
    let title: String
    let icon: String?
    let isEnabled: Bool
    let action: () -> Void

    private var fill: Color {
        switch kind {
        case .primary: return Color(designHex: tokens.primary)
        case .secondary: return Color(designHex: tokens.secondary)
        case .danger: return Color(designHex: tokens.destructive)
        case .ghost: return Color.clear
        }
    }

    private var label: Color {
        switch kind {
        case .primary: return Color(designHex: tokens.primaryForeground)
        case .secondary: return Color(designHex: tokens.foreground)
        case .danger: return Color(designHex: tokens.destructiveForeground)
        case .ghost: return Color(designHex: tokens.foreground)
        }
    }

    private var hasBorder: Bool {
        kind == .secondary
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.Spacing.s1) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 14))
                }
                Text(title)
                    .font(DesignTokens.Typography.font(.button))
                    .tracking(DesignTokens.Typography.tracking(.button))
            }
            .foregroundColor(label)
            .padding(.horizontal, DesignTokens.Spacing.s3)
            .frame(height: DesignTokens.ControlSize.form)
            .background(fill)
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous)
                    .strokeBorder(
                        hasBorder ? Color(designHex: tokens.border) : Color.clear,
                        lineWidth: 1
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous)
                    .strokeBorder(Color(designHex: tokens.ring), lineWidth: DesignTokens.FocusRing.width)
                    .opacity(isFocused ? 1 : 0)
            )
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .opacity(isEnabled ? 1 : 0.40)
        .disabled(!isEnabled)
    }
}

/// 主按钮。一屏之内只允许一个彩色主操作。
public struct PrimaryButton: View {
    private let title: String
    private let icon: String?
    private let isEnabled: Bool
    private let action: () -> Void

    public init(_ title: String, icon: String? = nil, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        DesignButtonCore(kind: .primary, title: title, icon: icon, isEnabled: isEnabled, action: action)
    }
}

/// 次按钮。
public struct SecondaryButton: View {
    private let title: String
    private let icon: String?
    private let isEnabled: Bool
    private let action: () -> Void

    public init(_ title: String, icon: String? = nil, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        DesignButtonCore(kind: .secondary, title: title, icon: icon, isEnabled: isEnabled, action: action)
    }
}

/// 危险按钮。文案要写成动词短语。
public struct DangerButton: View {
    private let title: String
    private let icon: String?
    private let isEnabled: Bool
    private let action: () -> Void

    public init(_ title: String, icon: String? = nil, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        DesignButtonCore(kind: .danger, title: title, icon: icon, isEnabled: isEnabled, action: action)
    }
}

/// 幽灵按钮。透明底，无边框。
public struct GhostButton: View {
    private let title: String
    private let icon: String?
    private let isEnabled: Bool
    private let action: () -> Void

    public init(_ title: String, icon: String? = nil, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        DesignButtonCore(kind: .ghost, title: title, icon: icon, isEnabled: isEnabled, action: action)
    }
}
