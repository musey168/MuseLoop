import SwiftUI
import MuseLoopKit

/// flow 列表：能看到所有 flow，能启用、能停用、能立即运行一次。
///
/// 结构照票 #27 的 workflow 面板：一行一个 flow，右侧三个动作按钮。
/// 空态、错误态、动作失败都是明确的一态，失败原因原样显示。
struct FlowListView: View {
    @ObservedObject var model: FlowListModel
    /// 新建 flow 的表单是不是展开着。
    @State private var showCreatePanel = false
    /// 正在等第二次确认的 flow 名。
    @State private var pendingDelete: String?
    private let palette: BrandPalette

    init(model: FlowListModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    /// 新建表单里的常量（下拉里的「自定义 cron」这一项用它当占位值）。
    enum FlowCreateView {
        /// 选中「自定义 cron」时用的占位值。它不是合法 cron，所以不会和预设撞上。
        static let customCronTag = "__custom__"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            actionBanner
            filterBar
            createPanel
            content
        }
        .padding(12)
        .background(palette.color(for: .canvas))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.s("flow (scheduled job)"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text(L10n.s("Updated  #2") + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button(showCreatePanel ? L10n.s("Collapse create") : L10n.s("New")) {
                // 打开新建表单前先把 profile 与 provider 清单读一遍（下拉里的选项）。
                model.refreshCatalog()
                showCreatePanel.toggle()
            }
            .font(.system(size: 12))
            Button(L10n.s("Refresh")) {
                model.refresh()
            }
            .font(.system(size: 12))
            .disabled(model.isLoading)
        }
    }

    /// 过滤下拉：按 provider、按来源（票 #52 的 B11）。
    ///
    /// 过滤在前端做：flow 列表一次就全取回来了，不给服务端加参数。
    private var filterBar: some View {
        HStack(spacing: 8) {
            Text(L10n.s("Filter"))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Picker("provider", selection: $model.providerFilter) {
                Text(L10n.s("All providers")).tag("")
                ForEach(model.availableProviders, id: \.self) { provider in
                    Text(provider).tag(provider)
                }
            }
            .font(.system(size: 11))
            .frame(width: 150)
            Picker(L10n.s("Source"), selection: $model.sourceFilter) {
                ForEach(CAOFlowSourceFilter.allCases, id: \.self) { source in
                    Text(source.displayName).tag(source)
                }
            }
            .font(.system(size: 11))
            .frame(width: 140)
            if model.filter.isActive {
                Text(L10n.s("Filtered ") + String(model.filteredFlows.count) + " / " + String(model.flows.count))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                Button(L10n.s("Clear filter")) {
                    model.providerFilter = ""
                    model.sourceFilter = .all
                }
                .font(.system(size: 10))
            }
            Spacer()
        }
    }

    /// 新建 flow 的表单：名字、时间表（预设或自定义）、profile、provider、提示词。
    @ViewBuilder
    private var createPanel: some View {
        if showCreatePanel {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.s("New flow"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                field(L10n.s("Name")) {
                    TextField(L10n.s("e.g. daily-review"), text: $model.createDraft.name)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                }
                field(L10n.s("Schedule")) {
                    HStack(spacing: 6) {
                        Picker(L10n.s("Schedule"), selection: $model.createDraft.selectedPresetCron) {
                            ForEach(CAOFlowSchedulePresets.all) { preset in
                                Text(preset.label).tag(preset.cron)
                            }
                            Text(L10n.s("Custom cron")).tag(FlowCreateView.customCronTag)
                        }
                        .font(.system(size: 11))
                        .frame(width: 150)
                        .onChange(of: model.createDraft.selectedPresetCron) { newValue in
                            if newValue == FlowCreateView.customCronTag {
                                model.createDraft.selectCustom()
                            } else {
                                model.createDraft.select(preset: newValue)
                            }
                        }
                        if model.createDraft.isCustomSchedule {
                            TextField("*/30 * * * *", text: $model.createDraft.schedule)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                        } else {
                            Text(model.createDraft.effectiveSchedule)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(palette.color(for: .muted))
                        }
                    }
                }
                field("profile") {
                    if model.profileOptions.isEmpty {
                        TextField(L10n.s("e.g. reviewer"), text: $model.createDraft.agentProfile)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    } else {
                        Picker("profile", selection: $model.createDraft.agentProfile) {
                            Text(L10n.s("Pick a profile")).tag("")
                            ForEach(model.profileOptions, id: \.self) { profile in
                                Text(profile).tag(profile)
                            }
                        }
                        .font(.system(size: 11))
                        .frame(width: 150)
                    }
                }
                field("provider") {
                    HStack(spacing: 6) {
                        if model.providerOptions.isEmpty {
                            TextField(L10n.s("Empty uses the server default"), text: $model.createDraft.provider)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                        } else {
                            Picker("provider", selection: $model.createDraft.provider) {
                                Text(L10n.s("Server default (no provider given)")).tag("")
                                // 未安装的 provider 也列出来（标「（未安装）」），
                                // 与 CAO Web UI 的做法一致：那里的 CustomSelect 也是把
                                // 所有 provider 都列出来，未安装的标一个「Not installed」
                                // 的副标题。区别只在 CAO 把未安装的那几个置成 disabled
                                // （点不动），MuseLoop 的 Picker 没法逐项置灰，所以保留可选
                                // ——选了它建出来的 flow 跑起来时会因为 provider 没装而失败。
                                ForEach(model.providerOptions, id: \.self) { provider in
                                    Text(
                                        model.installedProviderOptions.contains(provider)
                                            ? provider
                                            : provider + L10n.s(" (not installed)")
                                    )
                                    .tag(provider)
                                }
                            }
                            .font(.system(size: 11))
                            .frame(width: 200)
                            .onChange(of: model.createDraft.provider) { _ in
                                // 人选过就不再自动挑默认值（哪怕选的是「服务端默认」）。
                                model.createDraft.providerChosen = true
                            }
                        }
                    }
                }
                field(L10n.s("Prompt")) {
                    TextField(L10n.s("What this flow makes the agent do"), text: $model.createDraft.promptTemplate)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                }
                if let problem = model.createDraft.validationMessage {
                    Text(problem)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                }
                HStack(spacing: 6) {
                    Button(model.isCreating ? L10n.s("Creating…") : L10n.s("Create")) {
                        model.createFlow()
                    }
                    .font(.system(size: 12))
                    .disabled(model.isCreating)
                    Button(L10n.s("Cancel")) {
                        model.createDraft = FlowCreateDraft()
                        showCreatePanel = false
                    }
                    .font(.system(size: 12))
                }
            }
            .padding(8)
        }
    }

    /// 一行表单（左边是字段名，右边是控件）。
    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .frame(width: 52, alignment: .leading)
            content()
        }
    }

    /// 动作结果与失败原因：失败时必须看得到原因。
    @ViewBuilder
    private var actionBanner: some View {
        if let message = model.actionMessage {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .brandBlue))
        }
        if let error = model.actionErrorMessage {
            Text(error)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            Text(L10n.s("List not loaded yet"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text(L10n.s("Reading CAO's flow list…"))
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("No flow yet"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(L10n.s("The cao-server is up but it has no flow at all. Create a flow, then press Refresh."))
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.s("Cannot read CAO's flow list"))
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
        case .loaded(let flows):
            VStack(alignment: .leading, spacing: 6) {
                Text(model.filter.isActive
                     ? L10n.s("Filtered ") + String(model.filteredFlows.count) + L10n.s(" / total ") + String(flows.count) + L10n.s(" flows")
                     : L10n.s("total ") + String(flows.count) + L10n.s(" flows"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if model.filteredFlows.isEmpty {
                    Text(L10n.s("No flow matches the filter"))
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                }
                ForEach(model.filteredFlows) { flow in
                    flowRow(flow)
                }
            }
        }
    }

    private func flowRow(_ flow: CAOFlow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(flow.name)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                Text(flow.enabledDisplayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: flow.enabled ? .brandBlue : .muted))
                Text(flow.schedule)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                Text(flow.agentProfile + "/" + flow.provider)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                Spacer()
                toggleButton(flow)
                runButton(flow)
                deleteButton(flow)
            }
            HStack(spacing: 6) {
                Text(L10n.s("Last run ") + (flow.lastRun ?? "—"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                Text(L10n.s("Next run ") + (flow.nextRun ?? "—"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .padding(.vertical, 2)
    }

    /// 启用与停用：同一个按钮，按当前状态切换。
    private func toggleButton(_ flow: CAOFlow) -> some View {
        let isBusy = model.actingFlowName == flow.name
        return Button(flow.enabled ? L10n.s("Disable") : L10n.s("Enable")) {
            if flow.enabled {
                model.disable(flowName: flow.name)
            } else {
                model.enable(flowName: flow.name)
            }
        }
        .font(.system(size: 11))
        .disabled(model.actingFlowName != nil || isBusy)
    }

    /// 立即运行：会真起一个 agent 流程，所以按钮上写清楚。
    private func runButton(_ flow: CAOFlow) -> some View {
        let isBusy = model.actingFlowName == flow.name
        return Button(isBusy ? L10n.s("Running… #3") : L10n.s("Run Now")) {
            model.runNow(flowName: flow.name)
        }
        .font(.system(size: 11))
        .disabled(model.actingFlowName != nil || isBusy)
    }

    /// 删除：第一次点是「删除…」，再点一次才真删。
    ///
    /// 删 flow 会连它的定时任务一起停掉（CAO 的 DELETE /flows 只删数据库登记，
    /// 定义文件 `<name>.flow.md` 还留在磁盘上），所以确认前把后果写准确。
    private func deleteButton(_ flow: CAOFlow) -> some View {
        let isDeleting = model.deletingFlowName == flow.name
        return VStack(alignment: .trailing, spacing: 2) {
            Button(pendingDelete == flow.name ? L10n.s("Confirm Delete") : L10n.s("Delete…")) {
                if pendingDelete == flow.name {
                    pendingDelete = nil
                    model.deleteFlow(flowName: flow.name)
                } else {
                    pendingDelete = flow.name
                }
            }
            .font(.system(size: 11))
            .disabled(isDeleting)
            if pendingDelete == flow.name {
                Text(L10n.s("Deleted ") + flow.name + L10n.s(" also stops its scheduled jobs; the definition file stays on disk and can be restored by hand if needed"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 时间只显示到分秒。
    static func timeText(_ date: Date) -> String {
        // 时间按系统区域格式化，不写死 HH:mm:ss。
        date.formatted(date: .omitted, time: .standard)
    }
}
