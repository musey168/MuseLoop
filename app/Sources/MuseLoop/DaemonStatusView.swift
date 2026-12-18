import SwiftUI
import MuseLoopKit

/// daemon 状态面板：显示两个 daemon 的健康状态，出问题时能一键重新拉起。
///
/// 配色只用品牌素材包里的几个角色（brandBlue / ink / muted / canvas），
/// 语义靠文案和字重区分，不在代码里另造颜色。
struct DaemonStatusView: View {
    @ObservedObject var model: DaemonStatusModel
    private let palette: BrandPalette

    init(model: DaemonStatusModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("daemon")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                if model.isWorking {
                    Text(L10n.s("Working…"))
                        .font(.system(size: 12))
                        .foregroundColor(palette.color(for: .muted))
                }
            }

            if let alert = model.alertMessage {
                Text(alert)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
            }

            if let message = model.lastActionMessage {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }

            ForEach(model.states, id: \.id) { state in
                HStack(spacing: 8) {
                    Circle()
                        .fill(color(for: state.status))
                        .frame(width: 8, height: 8)
                    Text(state.displayName)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                    Text(state.status == .healthy ? L10n.s("Running") : L10n.s("Stopped"))
                        .font(.system(size: 12, weight: state.status == .healthy ? .regular : .semibold))
                        .foregroundColor(palette.color(for: state.status == .healthy ? .muted : .ink))
                    Spacer()
                    if state.status != .healthy {
                        Button(L10n.s("Start again")) {
                            model.restart(state.id)
                        }
                        .font(.system(size: 12))
                        .disabled(model.isWorking)
                    }
                }
            }
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private func color(for status: DaemonStatus) -> Color {
        switch status {
        case .healthy: return palette.color(for: .brandBlue)
        case .unhealthy: return palette.color(for: .ink)
        case .unknown: return palette.color(for: .muted)
        }
    }
}
