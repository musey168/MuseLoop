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
            Text("flow（定时流程）")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            if let lastUpdated = model.lastUpdated {
                Text("更新于 " + Self.timeText(lastUpdated))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            Spacer()
            Button(showCreatePanel ? "收起新建" : "新建") {
                // 打开新建表单前先把 profile 与 provider 清单读一遍（下拉里的选项）。
                model.refreshCatalog()
                showCreatePanel.toggle()
            }
            .font(.system(size: 12))
            Button("刷新") {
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
            Text("筛选")
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            Picker("provider", selection: $model.providerFilter) {
                Text("全部 provider").tag("")
                ForEach(model.availableProviders, id: \.self) { provider in
                    Text(provider).tag(provider)
                }
            }
            .font(.system(size: 11))
            .frame(width: 150)
            Picker("来源", selection: $model.sourceFilter) {
                ForEach(CAOFlowSourceFilter.allCases, id: \.self) { source in
                    Text(source.displayName).tag(source)
                }
            }
            .font(.system(size: 11))
            .frame(width: 140)
            if model.filter.isActive {
                Text("筛出 " + String(model.filteredFlows.count) + " / " + String(model.flows.count))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                Button("清掉筛选") {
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
                Text("新建 flow")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                field("名字") {
                    TextField("例如 daily-review", text: $model.createDraft.name)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                }
                field("时间表") {
                    HStack(spacing: 6) {
                        Picker("时间表", selection: $model.createDraft.selectedPresetCron) {
                            ForEach(CAOFlowSchedulePresets.all) { preset in
                                Text(preset.label).tag(preset.cron)
                            }
                            Text("自定义 cron").tag(FlowCreateView.customCronTag)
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
                        TextField("例如 reviewer", text: $model.createDraft.agentProfile)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    } else {
                        Picker("profile", selection: $model.createDraft.agentProfile) {
                            Text("选一个 profile").tag("")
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
                            TextField("留空用服务端默认", text: $model.createDraft.provider)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                        } else {
                            Picker("provider", selection: $model.createDraft.provider) {
                                Text("服务端默认（不传 provider）").tag("")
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
                                            : provider + "（未安装）"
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
                field("提示词") {
                    TextField("这个 flow 让 agent 做什么", text: $model.createDraft.promptTemplate)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                }
                if let problem = model.createDraft.validationMessage {
                    Text(problem)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .ink))
                }
                HStack(spacing: 6) {
                    Button(model.isCreating ? "创建中…" : "创建") {
                        model.createFlow()
                    }
                    .font(.system(size: 12))
                    .disabled(model.isCreating)
                    Button("取消") {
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
            Text("还没读列表")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .loading:
            Text("正在读 CAO 的 flow 列表…")
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Text("还没有 flow")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text("cao-server 起来了，但它一个 flow 都没有。建一个 flow 后点刷新。")
                    .font(.system(size: 12))
                    .foregroundColor(palette.color(for: .muted))
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text("读不到 CAO 的 flow 列表")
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
        case .loaded(let flows):
            VStack(alignment: .leading, spacing: 6) {
                Text(model.filter.isActive
                     ? "筛出 " + String(model.filteredFlows.count) + " / 共 " + String(flows.count) + " 个 flow"
                     : "共 " + String(flows.count) + " 个 flow")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                if model.filteredFlows.isEmpty {
                    Text("没有符合筛选条件的 flow")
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
                Text("上次运行 " + (flow.lastRun ?? "—"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
                Text("下次运行 " + (flow.nextRun ?? "—"))
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .muted))
            }
        }
        .padding(.vertical, 2)
    }

    /// 启用与停用：同一个按钮，按当前状态切换。
    private func toggleButton(_ flow: CAOFlow) -> some View {
        let isBusy = model.actingFlowName == flow.name
        return Button(flow.enabled ? "停用" : "启用") {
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
        return Button(isBusy ? "运行中…" : "立即运行") {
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
            Button(pendingDelete == flow.name ? "确认删除" : "删除…") {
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
                Text("删掉 " + flow.name + " 会停掉它的定时任务；定义文件还在磁盘上，需要的话可以手工改回来")
                    .font(.system(size: 10))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 时间只显示到分秒。
    static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
