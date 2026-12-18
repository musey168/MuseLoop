import SwiftUI
import MuseLoopKit

/// 保活开关：一个 terminal 的 keep。
///
/// keep 是 herdr-core 的能力（terminal.keep）：进程被信号打死这类「丢失」后，
/// 同一个 terminal 会原地重启一个 shell；正常退出或显式 kill 是终态，不会恢复。
struct KeepSwitch: View {
    /// 数据源。
    @StateObject private var model: KeepModel
    private let palette: BrandPalette

    init(target: KeepModel.Target, initialKeep: Bool = false, palette: BrandPalette? = nil) {
        _model = StateObject(wrappedValue: KeepModel(target: target, initialKeep: initialKeep))
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        HStack(spacing: 4) {
            Toggle(L10n.s("Keepalive"), isOn: Binding(
                get: { model.isOn },
                set: { model.setKeep($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11))
            .disabled(model.isWorking)
            .onAppear { model.refresh() }
            if let message = model.errorMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
