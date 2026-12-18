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
                Text("服务端健康")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if let health = model.state.health, !health.version.isEmpty {
                    Text("v" + health.version)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
                Spacer()
                Button(model.state == .loading ? "探测中…" : "重新探测") {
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
                Text("正在探 cao-server…")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                Text("还没探过。点「重新探测」读一次 cao-server 的 /health。")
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
                infoRow("终端后端", health.terminalBackend)
            }
            if !health.service.isEmpty {
                infoRow("服务", health.service)
            }
            infoRow("provider 初始化超时", String(health.providerInitTimeout) + " 秒")
            if health.components.isEmpty {
                Text("服务端没有返回组件清单。")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                Text("组件")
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
            Text("读不到 cao-server 的健康状态")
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
