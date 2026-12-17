import SwiftUI
import MuseLoopKit

/// 第一版的空壳界面：品牌配色 + 吉祥物 + 一句说明 + daemon 状态面板。
/// 界面结构后续按 CAO Web UI 2.5.5 的复刻清单逐块替换，这一版先把视觉基线立住。
struct WelcomeView: View {
    @ObservedObject var daemonModel: DaemonStatusModel
    private let palette: BrandPalette

    init(daemonModel: DaemonStatusModel, palette: BrandPalette? = nil) {
        self.daemonModel = daemonModel
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(spacing: 16) {
            Image("mascot-cutout", bundle: MuseLoopResources.bundle)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: 220)

            Text("MuseLoop")
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            Text("用原生界面驱动 CAO 编排多智能体")
                .font(.system(size: 14))
                .foregroundColor(palette.color(for: .muted))

            DaemonStatusView(model: daemonModel, palette: palette)
        }
        .frame(minWidth: 520, minHeight: 420)
        .padding(32)
        .background(palette.color(for: .canvas))
        .task {
            // 首次进入窗口时：没在跑的 daemon 自动拉起来，然后开始定时探活。
            daemonModel.bootstrap()
        }
    }
}
