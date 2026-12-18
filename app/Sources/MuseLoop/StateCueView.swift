import SwiftUI
import MuseLoopKit

/// 状态展示的共用组件（票 #52 B6）。
///
/// 三通道一次给全：
/// - **图标**：SF Symbol，形状本身就能区分状态；
/// - **文案**：看得见的字；
/// - **朗读短语**：屏幕阅读器读出来的整句（`.accessibilityLabel`），
///   鼠标悬停时也以提示气泡显示，看不见屏幕阅读器的人也拿得到。
///
/// 颜色是第四个冗余通道，由状态的分类决定，永远不是唯一线索。
/// 会话列表、workflow 列表、运行详情三处都用这一个组件，不各写一遍。
struct StateCueView: View {
    /// 状态的语义（三通道）。
    let cue: StateCue
    /// 品牌配色。
    let palette: BrandPalette
    /// 展示形态：图标（默认）或纯文本字形。
    /// 纯文本形态用来证明「图标渲染不出来时，语义一样不丢」。
    var style: Style = .icon

    /// 状态展示的两种形态。
    enum Style {
        /// 画 SF Symbol 图标。
        case icon
        /// 只写字形（纯文本）。
        case glyph
    }

    var body: some View {
        HStack(spacing: 3) {
            if style == .icon {
                Image(systemName: cue.icon)
                    .font(.system(size: 10, weight: .semibold))
                    // 图标对屏幕阅读器是重复信息，朗读通道另有整句。
                    .accessibilityHidden(true)
            } else {
                Text(cue.glyph)
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(cue.label)
                .font(.system(size: 11, weight: .semibold))
        }
        // 颜色通道：冗余的一层，去掉也不影响读懂状态。
        .foregroundColor(palette.color(for: cue.kind.tintRole))
        // 鼠标悬停也给整句短语：不是屏幕阅读器的人也拿得到第三通道。
        .help(cue.accessibilityPhrase)
        // 朗读通道：整块合成一个元素，读出来是完整的一句。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cue.accessibilityPhrase)
    }
}
