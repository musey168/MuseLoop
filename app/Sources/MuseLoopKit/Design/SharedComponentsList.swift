import SwiftUI

// MARK: - 列表行

/// 列表行。解剖固定为：状态点 + 名字/profile + 一行活动摘要 + 已运行时长 +
/// 「等了你多久」+ 行尾产物标记（补充约束第 9 条）。
///
/// 行之间用容器级分隔线，不给每行画框；颜色只落在状态点上，不给整行染色。
public struct ListRow: View {
    @Environment(\.designTokens) private var tokens
    @State private var isHovered = false

    private let state: SessionState
    private let title: String
    private let profile: String?
    private let activity: String?
    private let duration: String?
    private let waiting: String?
    private let artifact: String?
    private let isSelected: Bool

    public init(
        state: SessionState,
        title: String,
        profile: String? = nil,
        activity: String? = nil,
        duration: String? = nil,
        waiting: String? = nil,
        artifact: String? = nil,
        isSelected: Bool = false
    ) {
        self.state = state
        self.title = title
        self.profile = profile
        self.activity = activity
        self.duration = duration
        self.waiting = waiting
        self.artifact = artifact
        self.isSelected = isSelected
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.s3) {
            // 状态点：颜色只落在点上。
            Circle()
                .fill(state.color(in: tokens))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DesignTokens.Typography.font(.body))
                    .tracking(DesignTokens.Typography.tracking(.body))
                    .foregroundColor(Color(designHex: tokens.foreground))
                    .lineLimit(1)
                if let profile {
                    Text(profile)
                        .font(DesignTokens.Typography.font(.monoSmall))
                        .tracking(DesignTokens.Typography.tracking(.monoSmall))
                        .foregroundColor(Color(designHex: tokens.mutedForeground))
                        .lineLimit(1)
                }
                if let activity {
                    Text(activity)
                        .font(DesignTokens.Typography.font(.caption))
                        .tracking(DesignTokens.Typography.tracking(.caption))
                        .foregroundColor(Color(designHex: tokens.mutedForeground))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: DesignTokens.Spacing.s2)

            if let duration {
                Text(duration)
                    .font(DesignTokens.Typography.font(.monoSmall))
                    .tracking(DesignTokens.Typography.tracking(.monoSmall))
                    .foregroundColor(Color(designHex: tokens.mutedForeground))
                    .monospacedDigit()
            }

            if let waiting {
                Text(waiting)
                    .font(DesignTokens.Typography.font(.caption))
                    .tracking(DesignTokens.Typography.tracking(.caption))
                    .foregroundColor(Color(designHex: tokens.mutedForeground))
            }

            if let artifact {
                Badge(text: artifact)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.s3)
        .padding(.vertical, DesignTokens.Spacing.s2)
        .frame(minHeight: DesignTokens.LineHeight.listRowDouble, alignment: .center)
        .background(
            (isHovered || isSelected)
                ? Color(designHex: tokens.secondary)
                : Color.clear
        )
        .overlay(alignment: .leading) {
            // 选中态：左边框 2px 强调色。
            if isSelected {
                Rectangle()
                    .fill(Color(designHex: tokens.ring))
                    .frame(width: DesignTokens.FocusRing.width)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

// MARK: - 空态

/// 空态。结构化组件：标题 + 一句说明 + 一个可点的下一步。
public struct EmptyState: View {
    @Environment(\.designTokens) private var tokens
    private let icon: String
    private let title: String
    private let message: String
    private let action: AnyView?

    public init(icon: String, title: String, message: String, action: AnyView? = nil) {
        self.icon = icon
        self.title = title
        self.message = message
        self.action = action
    }

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.s3) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundColor(Color(designHex: tokens.mutedForeground))
            Text(title)
                .font(DesignTokens.Typography.font(.title))
                .tracking(DesignTokens.Typography.tracking(.title))
                .foregroundColor(Color(designHex: tokens.foreground))
            Text(message)
                .font(DesignTokens.Typography.font(.bodySmall))
                .tracking(DesignTokens.Typography.tracking(.bodySmall))
                .foregroundColor(Color(designHex: tokens.mutedForeground))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let action {
                action
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.Spacing.s12)
    }
}

// MARK: - 错误态

/// 错误态。危险弱底 + 边框，写清出了什么问题，右上角给「重试」。
public struct ErrorState: View {
    @Environment(\.designTokens) private var tokens
    private let title: String
    private let message: String
    private let statusCode: String?
    private let onRetry: (() -> Void)?

    public init(title: String, message: String, statusCode: String? = nil, onRetry: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.statusCode = statusCode
        self.onRetry = onRetry
    }

    public var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.s2) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16))
                .foregroundColor(Color(designHex: tokens.destructive))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DesignTokens.Typography.font(.body).weight(.semibold))
                    .tracking(DesignTokens.Typography.tracking(.body))
                    .foregroundColor(Color(designHex: tokens.destructive))
                Text(message)
                    .font(DesignTokens.Typography.font(.caption))
                    .tracking(DesignTokens.Typography.tracking(.caption))
                    .foregroundColor(Color(designHex: tokens.foreground))
                if let statusCode {
                    Text(statusCode)
                        .font(DesignTokens.Typography.font(.monoSmall))
                        .tracking(DesignTokens.Typography.tracking(.monoSmall))
                        .foregroundColor(Color(designHex: tokens.mutedForeground))
                }
            }
            Spacer(minLength: DesignTokens.Spacing.s2)
            if let onRetry {
                SecondaryButton("重试", action: onRetry)
            }
        }
        .padding(DesignTokens.Spacing.s3)
        .background(Color(designHex: tokens.dangerSurface))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous)
                .strokeBorder(Color(designHex: tokens.border), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusControl, style: .continuous))
    }
}

// MARK: - 载入态

/// 载入态。骨架屏，形状与真实内容一致，1.5s 呼吸动画。
public struct LoadingState: View {
    @Environment(\.designTokens) private var tokens
    @State private var isBright = false
    private let rowCount: Int

    public init(rowCount: Int = 3) {
        self.rowCount = rowCount
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s2) {
            ForEach(0..<max(1, rowCount), id: \.self) { index in
                HStack(spacing: DesignTokens.Spacing.s3) {
                    RoundedRectangle(cornerRadius: 9999, style: .continuous)
                        .fill(Color(designHex: tokens.secondary))
                        .frame(width: 8, height: 8)
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusMd, style: .continuous)
                        .fill(Color(designHex: tokens.secondary))
                        .frame(height: 10)
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .trailing) {
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.radiusMd, style: .continuous)
                                .fill(Color(designHex: tokens.secondary))
                                .frame(width: index == 0 ? 120 : 80, height: 10)
                        }
                }
                .opacity(isBright ? 1 : 0.5)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                isBright = true
            }
        }
    }
}
