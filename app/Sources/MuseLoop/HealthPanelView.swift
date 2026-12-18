import SwiftUI
import MuseLoopKit

/// 系统页里的只读 health 面板（票 #52 B1）。
///
/// 口径照 CAO Web UI 2.5.5 的 HealthCard：服务端版本、终端后端、逐组件探针。
/// 组件状态按三类显示：正常 / 未安装（不是故障，中性色）/ 其它（原文）。
/// 读不到的时候显示原因与下一步，不显示空白。
struct HealthPanelView: View {
    /// 数据源。
    @ObservedObject var model: HealthPanelModel
    /// 配色。
    private let palette: BrandPalette

    init(model: HealthPanelModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L10n.s("Server health"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if let health = model.state.health, !health.version.isEmpty {
                    Text("v" + health.version)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
                Spacer()
                Button(model.state == .loading ? L10n.s("Probing…") : L10n.s("Re-probe")) {
                    model.refresh()
                }
                .font(.system(size: 12))
                .disabled(model.state == .loading)
            }

            if let failure = model.state.failureMessage {
                failurePane(failure)
            } else if let health = model.state.health {
                healthPane(health)
            } else if model.state == .loading {
                Text(L10n.s("Probing cao-server…"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                Text(L10n.s("Not probed yet. Press Re-probe to read cao-server's /health once."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 探到了：逐组件摆出来。
    private func healthPane(_ health: CAOHealth) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !health.terminalBackend.isEmpty {
                infoRow(L10n.s("Terminal backend"), health.terminalBackend)
            }
            if !health.service.isEmpty {
                infoRow(L10n.s("Service"), health.service)
            }
            infoRow(L10n.s("Provider initialization timed out"), String(health.providerInitTimeout) + L10n.s(" s"))
            if health.components.isEmpty {
                Text(L10n.s("The server returned no component list."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                Text(L10n.s("Components"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(CAOHealthProbe.components(of: health)) { item in
                        HStack(spacing: 6) {
                            Text(item.name)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .ink))
                            Text(item.state.displayLabel)
                                .font(.system(size: 11))
                                .foregroundColor(color(for: item.state))
                        }
                    }
                }
            }
        }
    }

    /// 探失败：原因与下一步都在，不空白。
    private func failurePane(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Cannot read the health of cao-server"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(palette.color(for: .white))
    }

    /// 一行「标签: 值」。
    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(palette.color(for: .muted))
                .textSelection(.enabled)
        }
    }

    /// 组件状态的颜色：正常用品牌蓝，未安装用中性灰，其它用主色（品牌包里没有红色）。
    private func color(for state: CAOHealthComponentState) -> Color {
        switch state {
        case .ok: return palette.color(for: .brandBlue)
        case .unavailable: return palette.color(for: .muted)
        case .other: return palette.color(for: .ink)
        }
    }
}
