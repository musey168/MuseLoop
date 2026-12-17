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
            Text("fleet 概况与 worker")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Toggle("包含已结算的租约", isOn: $model.includeSettled)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            Button("刷新") {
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
            Text("还没读 fleet")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读 fleet 概况与 worker 列表…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到 fleet")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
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
                Text("概况")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(status.broker.isEmpty ? "broker 地址未知" : status.broker)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack(spacing: 6) {
                Text(String(status.live) + " 个活着的 worker")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(String(status.cleanupPending) + " 个待清理")
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
            if status.states.isEmpty {
                Text("租约状态分布：服务端没有给出任何状态")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            } else {
                // 状态分布按个数从多到少排，个数多的在前。
                ForEach(status.states.sorted(by: { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }), id: \.key) { entry in
                    Text(entry.key + "：" + String(entry.value))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .muted))
                }
            }
        }
    }

    /// worker 列表：一个 worker 一行。
    private func workerSection(workers: [CAOFleetWorker], includeSettled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("worker 列表")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if workers.isEmpty {
                // fleet 真的存在但没有 worker：这是明确的一态，不是空白。
                Text(includeSettled
                     ? "fleet 里一个 worker 都没有（连已结算的租约也算上了）。"
                     : "fleet 里没有活着的 worker。勾上「包含已结算的租约」能看到已经结束的 worker。")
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
            Text(worker.cleanupPending ? worker.state + "（待清理）" : worker.state)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            Text(worker.agentProfile ?? "未知 profile")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Text(worker.provider ?? "未知 provider")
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
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
