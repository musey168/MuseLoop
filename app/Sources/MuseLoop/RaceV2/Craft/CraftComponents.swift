import SwiftUI
import AppKit

/// 按钮三档 + 紧凑档（调研 R3：Notion 规格）。
///
/// - primary：唯一强调色实心，一屏只能有一个
/// - ghost：淡底中性
/// - text：透明底
/// - compact：radius 4、padding 5×10，用在行内与检视器里
///
/// 四态：hover 提亮 4%、按下压暗 4% + scale 0.97（120ms ease-out）、禁用走禁用色。
struct CraftButton: View {
    enum Style { case primary, ghost, text, compact }

    let title: String
    var systemImage: String? = nil
    var style: Style = .ghost
    var isEnabled: Bool = true
    var action: () -> Void

    @Environment(\.raceTheme) private var theme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: Craft.Metric.icon, weight: .medium))
                }
                Text(title)
                    .font(Craft.Font.button)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minHeight: height)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(CraftPressStyle())
        .disabled(!isEnabled)
        .onHover { hovering in
            withAnimation(Craft.hover) { isHovering = hovering }
        }
        .help(isEnabled ? title : title + "（当前不可用）")
    }

    private var height: CGFloat {
        switch style {
        case .compact: return Craft.Metric.controlSmall
        case .primary, .ghost, .text: return Craft.Metric.controlMedium
        }
    }

    private var radius: CGFloat {
        style == .compact ? Craft.Metric.compactRadius : Craft.Metric.buttonRadius
    }

    private var horizontalPadding: CGFloat { style == .compact ? 10 : 15 }
    private var verticalPadding: CGFloat { style == .compact ? 5 : 6 }

    private var foreground: Color {
        switch style {
        case .primary: return theme.primaryForeground
        case .ghost, .text, .compact: return theme.foreground
        }
    }

    private var background: Color {
        guard isEnabled else { return theme.element.opacity(0.5) }
        switch style {
        case .primary:
            return isHovering ? theme.hover(theme.accent) : theme.accent
        case .ghost:
            return isHovering ? theme.hover(theme.element) : theme.element
        case .text:
            return isHovering ? theme.element.opacity(0.6) : .clear
        case .compact:
            return isHovering ? theme.hover(theme.element) : theme.element
        }
    }

    private var border: Color {
        style == .primary ? .clear : theme.border
    }
}

/// 按下反馈：scale 0.97、120ms ease-out（调研 R4 第 1 条）。
struct CraftPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Craft.press, value: configuration.isPressed)
    }
}

/// 图标按钮：命中区扩到 ≥44×44（调研 R4 第 10 条），避免点击落空。
struct CraftIconButton: View {
    let systemImage: String
    let help: String
    var isEnabled: Bool = true
    var action: () -> Void

    @Environment(\.raceTheme) private var theme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: Craft.Metric.icon, weight: .medium))
                .foregroundStyle(isEnabled ? theme.foreground : theme.passive)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: Craft.Metric.compactRadius, style: .continuous)
                        .fill(isHovering && isEnabled ? theme.hover(theme.element) : .clear)
                )
                // 视觉 28×28，命中区 44×44。
                .frame(width: Craft.Metric.hitTarget, height: Craft.Metric.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(CraftPressStyle())
        .disabled(!isEnabled)
        .onHover { hovering in
            withAnimation(Craft.hover) { isHovering = hovering }
        }
        .help(isEnabled ? help : help + "（当前不可用）")
    }
}

/// 状态胶囊：radius 9999、padding 2–4 × 8–12、12px medium；颜色只表示状态语义。
struct CraftPill: View {
    let text: String
    let color: Color
    var filled: Bool = false

    @Environment(\.raceTheme) private var theme

    var body: some View {
        Text(text)
            .font(Craft.Font.pill)
            .foregroundStyle(filled ? Color.white : color)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(filled ? color : color.opacity(0.12))
            )
    }
}

/// 列表行容器：行高 40、12px 内距、选中态 = 更亮一档表面 + 左侧 2px 强调条、
/// 行间 1px 发丝线（不是每行独立描边）。
struct CraftRow<Content: View>: View {
    var isSelected: Bool = false
    var showsSeparator: Bool = true
    @ViewBuilder var content: () -> Content

    @Environment(\.raceTheme) private var theme
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            content()
        }
        .frame(minHeight: Craft.Metric.rowHeight)
        .padding(.horizontal, Craft.Metric.rowPadding)
        .padding(.vertical, 6)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: 2)
            }
        }
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle()
                    .fill(theme.border)
                    .frame(height: 1)
            }
        }
        .onHover { hovering in
            withAnimation(Craft.hover) { isHovering = hovering }
        }
    }

    private var rowBackground: Color {
        if isSelected { return theme.hover(theme.element) }
        return isHovering ? theme.element.opacity(0.6) : .clear
    }
}

/// 输入框：浅底 + 1px 边 + 聚焦提亮边框；radius 7、padding 12×8。
struct CraftTextField: View {
    let placeholder: String
    @Binding var text: String
    var systemImage: String? = "magnifyingglass"

    @Environment(\.raceTheme) private var theme
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: Craft.Metric.icon, weight: .regular))
                    .foregroundStyle(theme.passive)
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(Craft.Font.rowBody)
                .foregroundStyle(theme.foreground)
                .focused($isFocused)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.passive)
                }
                .buttonStyle(.plain)
                .help("清空")
            }
        }
        .padding(.horizontal, Craft.Metric.inputPaddingX)
        .padding(.vertical, Craft.Metric.inputPaddingY)
        .background(
            RoundedRectangle(cornerRadius: Craft.Metric.inputRadius, style: .continuous)
                .fill(theme.element.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Craft.Metric.inputRadius, style: .continuous)
                .strokeBorder(isFocused ? theme.mutedForeground : theme.border, lineWidth: 1)
        )
        .animation(Craft.hover, value: isFocused)
    }
}

/// 空态四件套：图标 + 标题 + 一句说明 + 一个动作。
struct CraftEmptyState: View {
    let symbol: String
    let title: String
    let detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    @Environment(\.raceTheme) private var theme

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(theme.passive)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.foreground)
            Text(detail)
                .font(Craft.Font.rowBody)
                .foregroundStyle(theme.mutedForeground)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            if let actionTitle, let action {
                CraftButton(title: actionTitle, systemImage: "arrow.clockwise", style: .ghost, action: action)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}

/// 主题从环境里取（外壳注入），组件本身不持有主题。
private struct RaceThemeKey: EnvironmentKey {
    static let defaultValue: RaceTheme = RaceTheme(themeID: "orchestrate", mode: .light)
}

extension EnvironmentValues {
    var raceTheme: RaceTheme {
        get { self[RaceThemeKey.self] }
        set { self[RaceThemeKey.self] = newValue }
    }
}
