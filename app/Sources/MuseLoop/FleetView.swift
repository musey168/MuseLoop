import SwiftUI
import MuseLoopKit

/// fleet 概况与 worker 列表：CAO 多节点 worker 的只读视图。
///
/// 结构照 CAO Web UI 2.5.5 的 fleet 部分（FleetStatusCard + FleetWorkers）：
/// 上半是概况（broker、活着的 worker 数、待清理数、租约状态分布），
/// 下半是 worker 列表。接口不可用时显示服务端自己的说明，不显示空白。
struct FleetView: View {
    @ObservedObject var model: FleetModel
    private let palette: BrandPalette

    init(model: FleetModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        // 只在看这一页的时候才轮询：fleet 用得少，不必一直打扰 cao-server。
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Fleet overview and workers"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text(L10n.s("Updated  #2") + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Toggle(L10n.s("Include settled leases"), isOn: $model.includeSettled)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            Button(L10n.s("Refresh")) {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("The fleet has not been read yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading the fleet overview and worker list…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read the fleet"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.s("Retry")) {
                    model.refresh()
                }
                .font(.system(size: 12))
            }
        case .loaded(let snapshot):
            VStack(alignment: .leading, spacing: 10) {
                overviewSection(status: snapshot.status)
                workerSection(workers: snapshot.workers, includeSettled: snapshot.includeSettled)
            }
        }
    }

    /// fleet 概况：broker、活着的 worker 数、待清理数、租约状态分布。
    private func overviewSection(status: CAOFleetStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(L10n.s("Overview"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(status.broker.isEmpty ? L10n.s("The broker address is unknown") : status.broker)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack(spacing: 6) {
                Text(L10n.plural(status.live, "%d live worker", "%d live workers"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(status.cleanupPending.formatted(.number) + L10n.s(" pending cleanup"))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
            if status.states.isEmpty {
                Text(L10n.s("Lease status distribution: the server gave no status at all"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                // 状态分布按个数从多到少排，个数多的在前。
                ForEach(status.states.sorted(by: { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }), id: \.key) { entry in
                    Text(entry.key + L10n.s(": ") + String(entry.value))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
        }
    }

    /// worker 列表：一个 worker 一行。
    private func workerSection(workers: [CAOFleetWorker], includeSettled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Worker list"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if workers.isEmpty {
                // fleet 真的存在但没有 worker：这是明确的一态，不是空白。
                Text(includeSettled
                     ? L10n.s("The fleet has no worker at all (settled leases included).")
                     : L10n.s("The fleet has no live worker. Tick “include settled leases” to see workers that already finished."))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                ForEach(workers) { worker in
                    workerRow(worker)
                }
            }
        }
    }

    private func workerRow(_ worker: CAOFleetWorker) -> some View {
        HStack(spacing: 6) {
            Text(worker.workerID)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(palette.color(for: .ink))
            Text(worker.cleanupPending ? worker.state + L10n.s(" (pending cleanup)") : worker.state)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Text(worker.agentProfile ?? L10n.s("Unknown profile"))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Text(worker.provider ?? L10n.s("Unknown provider"))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            if !worker.ageText.isEmpty {
                Text(worker.ageText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let reason = worker.reason, !reason.isEmpty {
                Text(reason)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
            }
            Spacer()
        }
    }

    /// 时间只显示到分秒，够看出「刚刚还在动」。
    static func timeText(_ date: Date) -> String {
        // 时间按系统区域格式化，不写死 HH:mm:ss。
        date.formatted(date: .omitted, time: .standard)
    }
}
