import SwiftUI

// MARK: - 对话框

/// 对话框与确认框。
///
/// 容器用 `--popover` + 1px `--border` + 圆角 14px + 浮层投影；
/// 头部 24/24/16 内边距，底部动作区 `--secondary` 底 + 顶部 1px 边框，按钮右对齐。
public struct Dialog: View {
    @Environment(\.designTokens) private var tokens
    private let title: String
    private let message: String
    private let icon: String?
    private let isDestructive: Bool
    private let confirmTitle: String
    private let cancelTitle: String
    private let onConfirm: () -> Void
    private let onCancel: () -> Void

    public init(
        title: String,
        message: String,
        icon: String? = nil,
        isDestructive: Bool = false,
        confirmTitle: String = "确认",
        cancelTitle: String = "取消",
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.icon = icon
        self.isDestructive = isDestructive
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 头部
            HStack(alignment: .top, spacing: DesignTokens.Spacing.s3) {
                if let icon {
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.radius, style: .continuous)
                        .fill(
                            isDestructive
                                ? Color(designHex: tokens.dangerSurface)
                                : Color(designHex: tokens.secondary)
                        )
                        .frame(width: 40, height: 40)
                        .overlay(
                            Image(systemName: icon)
                                .font(.system(size: 18))
                                .foregroundColor(
                                    isDestructive
                                        ? Color(designHex: tokens.destructive)
                                        : Color(designHex: tokens.foreground)
                                )
                        )
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.s1) {
                    Text(title)
                        .font(DesignTokens.Typography.font(.titleLarge))
                        .tracking(DesignTokens.Typography.tracking(.titleLarge))
                        .foregroundColor(Color(designHex: tokens.foreground))
                    Text(message)
                        .font(DesignTokens.Typography.font(.bodySmall))
                        .tracking(DesignTokens.Typography.tracking(.bodySmall))
                        .foregroundColor(Color(designHex: tokens.foreground))
                }
                Spacer(minLength: 0)
            }
            .padding(.top, DesignTokens.Spacing.s6)
            .padding(.horizontal, DesignTokens.Spacing.s6)
            .padding(.bottom, DesignTokens.Spacing.s4)

            // 底部动作区
            HStack(spacing: DesignTokens.Spacing.s3) {
                Spacer(minLength: 0)
                SecondaryButton(cancelTitle, action: onCancel)
                if isDestructive {
                    DangerButton(confirmTitle, action: onConfirm)
                } else {
                    PrimaryButton(confirmTitle, action: onConfirm)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.s6)
            .padding(.vertical, DesignTokens.Spacing.s4)
            .background(Color(designHex: tokens.secondary))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color(designHex: tokens.border))
                    .frame(height: 1)
            }
        }
        .frame(width: 480)
        .background(Color(designHex: tokens.popover))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusDialog, style: .continuous)
                .strokeBorder(Color(designHex: tokens.border), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusDialog, style: .continuous))
        .shadow(color: DesignTokens.Shadow.popover, radius: 12, x: 0, y: 4)
    }
}

// MARK: - Snackbar

/// Snackbar。三种类型，3 秒后自动消失由调用方控制。
public struct Snackbar: View {
    /// 类型。
    public enum Kind {
        case success
        case error
        case info
    }

    @Environment(\.designTokens) private var tokens
    private let message: String
    private let kind: Kind

    public init(_ message: String, kind: Kind = .info) {
        self.message = message
        self.kind = kind
    }

    private var accent: String {
        switch kind {
        case .success: return tokens.statusReady
        case .error: return tokens.destructive
        case .info: return tokens.statusWorking
        }
    }

    private var icon: String {
        switch kind {
        case .success: return "checkmark.circle.fill"
        case .error: return "xmark.circle.fill"
        case .info: return "info.circle.fill"
        }
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.s2) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(Color(designHex: accent))
            Text(message)
                .font(DesignTokens.Typography.font(.body))
                .tracking(DesignTokens.Typography.tracking(.body))
                .foregroundColor(Color(designHex: tokens.foreground))
                .lineLimit(2)
        }
        .padding(.horizontal, DesignTokens.Spacing.s4)
        .padding(.vertical, DesignTokens.Spacing.s3)
        .background(Color(designHex: tokens.card))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous)
                .strokeBorder(Color(designHex: tokens.border), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous))
        .shadow(color: DesignTokens.Shadow.popover, radius: 12, x: 0, y: 4)
    }
}

/// Snackbar 的摆放位：固定右下角，距右 16px、距下 16px。
public struct SnackbarHost<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(DesignTokens.Spacing.s4)
    }
}

// MARK: - 徽章

/// 徽章与计数。高 18px，内边距 0 6px，圆角 9999px，字号 12px/500。
public struct Badge: View {
    /// 底色档。只有中性、强调两档；状态用状态胶囊。
    public enum Kind {
        case neutral
        case primary
    }

    @Environment(\.designTokens) private var tokens
    private let text: String
    private let kind: Kind

    public init(text: String, kind: Kind = .neutral) {
        self.text = text
        self.kind = kind
    }

    /// 计数徽章。超过 99 显示 `99+`。
    public init(count: Int, kind: Kind = .neutral) {
        self.text = count > 99 ? "99+" : String(count)
        self.kind = kind
    }

    public var body: some View {
        Text(text)
            .font(DesignTokens.Typography.font(.caption).weight(.medium))
            .tracking(DesignTokens.Typography.tracking(.caption))
            .foregroundColor(
                kind == .primary
                    ? Color(designHex: tokens.primaryForeground)
                    : Color(designHex: tokens.mutedForeground)
            )
            .padding(.horizontal, DesignTokens.Spacing.s2)
            .frame(height: 18)
            .background(
                kind == .primary
                    ? Color(designHex: tokens.primary)
                    : Color(designHex: tokens.secondary)
            )
            .clipShape(Capsule(style: .continuous))
    }
}

// MARK: - Tooltip

/// Tooltip。延迟 400ms 出现，移开 100ms 消失。
public struct Tooltip: View {
    @Environment(\.designTokens) private var tokens
    @State private var isVisible = false
    @State private var hoverTask: Task<Void, Never>?

    private let text: String
    private let shortcut: String?
    private let isForcedVisible: Bool

    public init(text: String, shortcut: String? = nil, isForcedVisible: Bool = false) {
        self.text = text
        self.shortcut = shortcut
        self.isForcedVisible = isForcedVisible
    }

    public var body: some View {
        Group {
            if isForcedVisible || isVisible {
                HStack(spacing: DesignTokens.Spacing.s1) {
                    Text(text)
                        .font(DesignTokens.Typography.font(.caption))
                        .tracking(DesignTokens.Typography.tracking(.caption))
                        .foregroundColor(Color(designHex: tokens.foreground))
                    if let shortcut {
                        Text(shortcut)
                            .font(DesignTokens.Typography.font(.monoSmall))
                            .tracking(DesignTokens.Typography.tracking(.monoSmall))
                            .foregroundColor(Color(designHex: tokens.mutedForeground))
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.s2)
                .padding(.vertical, DesignTokens.Spacing.s1)
                .frame(maxWidth: 240)
                .background(Color(designHex: tokens.popover))
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusOverlay, style: .continuous)
                        .strokeBorder(Color(designHex: tokens.border), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusOverlay, style: .continuous))
                .shadow(color: DesignTokens.Shadow.popover, radius: 12, x: 0, y: 4)
            }
        }
        .onHover { hovering in
            hoverTask?.cancel()
            if hovering {
                hoverTask = Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if !Task.isCancelled { isVisible = true }
                }
            } else {
                hoverTask = Task {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    if !Task.isCancelled { isVisible = false }
                }
            }
        }
    }
}

// MARK: - 分区标题

/// 分区标题。大写分区标签用 `micro` 字阶 + 0.2px 字距。
public struct SectionHeader: View {
    @Environment(\.designTokens) private var tokens
    private let title: String
    private let count: Int?
    private let trailing: AnyView?

    public init(title: String, count: Int? = nil, trailing: AnyView? = nil) {
        self.title = title
        self.count = count
        self.trailing = trailing
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.s2) {
            Text(title.uppercased())
                .font(DesignTokens.Typography.font(.micro))
                .tracking(DesignTokens.Typography.tracking(.micro))
                .foregroundColor(Color(designHex: tokens.mutedForeground))
            if let count {
                Text(String(count))
                    .font(DesignTokens.Typography.font(.monoSmall))
                    .tracking(DesignTokens.Typography.tracking(.monoSmall))
                    .foregroundColor(Color(designHex: tokens.mutedForeground))
            }
            Spacer(minLength: 0)
            if let trailing {
                trailing
            }
        }
    }
}
