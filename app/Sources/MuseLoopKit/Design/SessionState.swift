import SwiftUI

/// 会话状态词表。
///
/// 固定六态（补充约束第 1 条）：等你 / 待你看 / 失败 / 运行中 / 后台 / 空闲。
/// 颜色只落在状态点上，不给整行染色；颜色取当前主题派生的状态色。
public enum SessionState: String, CaseIterable, Identifiable, Sendable {
    /// 等你（蓝）。
    case waitingForYou
    /// 待你看（绿）。
    case readyToReview
    /// 失败（红）。
    case failed
    /// 运行中（橙）。
    case running
    /// 后台（紫）。
    case background
    /// 空闲（灰点灰字）。
    case idle

    public var id: String { rawValue }

    /// 状态文案（圆点 + 文案两件套，文案必带）。
    public var label: String {
        switch self {
        case .waitingForYou: return "等你"
        case .readyToReview: return "待你看"
        case .failed: return "失败"
        case .running: return "运行中"
        case .background: return "后台"
        case .idle: return "空闲"
        }
    }

    /// 状态在当前主题下的颜色（token 值，不是写死的色）。
    public func color(in tokens: ThemeTokens) -> Color {
        switch self {
        case .waitingForYou: return Color(designHex: tokens.statusWorking)
        case .readyToReview: return Color(designHex: tokens.statusReady)
        case .failed: return Color(designHex: tokens.destructive)
        case .running: return Color(designHex: tokens.statusNeedsYou)
        case .background: return Color(designHex: tokens.statusMerged)
        case .idle: return Color(designHex: tokens.mutedForeground)
        }
    }

    /// 状态颜色在 token 里的原始值（检查用）。
    public func colorHex(in tokens: ThemeTokens) -> String {
        switch self {
        case .waitingForYou: return tokens.statusWorking
        case .readyToReview: return tokens.statusReady
        case .failed: return tokens.destructive
        case .running: return tokens.statusNeedsYou
        case .background: return tokens.statusMerged
        case .idle: return tokens.mutedForeground
        }
    }
}
