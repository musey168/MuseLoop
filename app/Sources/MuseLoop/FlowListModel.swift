import Foundation
import Combine
import MuseLoopKit

/// 新建 flow 时填的一页表单。
///
/// 时间表既可以选预设也可以自己写 cron，所以这里记着「是不是自定义」：
/// 选了预设就跟着预设走，改成自定义才用下面手写的文本。
struct FlowCreateDraft: Equatable {
    /// flow 名（会变成文件名，所以只认字母、数字、下划线与短横线）。
    var name: String = ""
    /// 手写的 cron 表达式（自定义模式下用）。
    var schedule: String = CAOFlowSchedulePresets.all[2].cron
    /// 预设下拉当前选中的 cron。
    var selectedPresetCron: String = CAOFlowSchedulePresets.all[2].cron
    /// 是不是自定义 cron。
    var isCustomSchedule: Bool = false
    /// 用的 profile 名。
    var agentProfile: String = ""
    /// 用的 provider 名。空就是服务端默认。
    var provider: String = ""
    /// 人是不是自己选过 provider。选过就不再自动挑默认值。
    var providerChosen: Bool = false
    /// 提示词正文。
    var promptTemplate: String = ""

    /// 当前该用的 cron 表达式（预设模式下取预设，自定义模式下取手写的）。
    var effectiveSchedule: String {
        isCustomSchedule ? schedule : selectedPresetCron
    }

    /// 换成某个预设：cron 用预设的，自定义模式关掉。
    mutating func select(preset cron: String) {
        isCustomSchedule = false
        selectedPresetCron = cron
    }

    /// 改成自定义 cron：手写的文本生效。
    mutating func selectCustom() {
        isCustomSchedule = true
    }

    /// 填得对不对。不对就说明缺什么、为什么。
    var validationMessage: String? {
        let bareName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if bareName.isEmpty {
            return L10n.s("Give the flow a name first")
        }
        // 名字的规则与服务端同一套（CAOFlowName）：只认 ASCII 字母数字与 _ -。
        if !bareName.unicodeScalars.allSatisfy({ CAOFlowName.allowedCharacters.contains($0) }) {
            return L10n.s("Flow names accept only A-Z, a-z, 0-9, _ and - (the CAO rule is ^[A-Za-z0-9_-]{1,64}$)")
        }
        if bareName.count > CAOFlowName.maxLength {
            return L10n.s("A flow name is at most 64 characters (the CAO rule is 1 to 64)")
        }
        if !CAOFlowSchedulePresets.isValidCronExpression(effectiveSchedule) {
            return L10n.s("The schedule must be a five-part cron expression (for example 0 9 * * *)")
        }
        if agentProfile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return L10n.s("Enter a profile name")
        }
        if promptTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return L10n.s("Describe what this flow should make the agent do")
        }
        return nil
    }
}

/// 界面上「flow 列表」的数据源。
///
/// 读的是 CAO 的接口：GET /flows 拿所有 flow；启用、停用、立即运行各有各的路由。
@MainActor
final class FlowListModel: ObservableObject {
    /// 最近一次读到的 flow 列表。
    @Published private(set) var flows: [CAOFlow] = []
    /// 最近一次读失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 最近一次动作（启用/停用/立即运行）的结果说明。成功与失败都写这里。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的原因（人话）。有值就是失败。
    @Published private(set) var actionErrorMessage: String?
    /// 正在操作的那个 flow 名。非空表示这个 flow 正在被操作。
    @Published private(set) var actingFlowName: String?
    /// 最近一次立即运行的 flow 名。
    @Published private(set) var lastRunFlowName: String?
    /// 新建 flow 的表单。
    @Published var createDraft = FlowCreateDraft()
    /// 正在新建 flow。
    @Published private(set) var isCreating = false
    /// 正在删除的 flow 名。非空表示这个 flow 正在被删。
    @Published private(set) var deletingFlowName: String?
    /// 按 provider 过滤。空串表示不按 provider 筛。
    @Published var providerFilter: String = ""
    /// 按来源过滤。
    @Published var sourceFilter: CAOFlowSourceFilter = .all

    private let flowClient: CAOFlowListClient
    private var timer: Timer?
    /// profile 名 → profile 来源（built-in / local）。用来算 flow 的来源。
    private var profileSources: [String: String] = [:]
    /// CAO 装着的 provider（新建 flow 时选）。
    private var providers: [CAOProvider] = []
    /// CAO 装着的 profile 名（新建 flow 的 profile 下拉用）。
    private var profileNames: [String] = []
    /// 上次读 profile 与 provider 清单的时间（用来少读几遍）。
    private var lastCatalogFetch: Date?

    /// 自动刷新间隔。flow 的启用状态与上次运行时间会自己变，定时重读才看得出变化。
    private let refreshInterval: TimeInterval

    init(
        flowClient: CAOFlowListClient = CAOFlowListClient(),
        refreshInterval: TimeInterval = 5
    ) {
        self.flowClient = flowClient
        self.refreshInterval = refreshInterval
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: CAOFlowListState {
        CAOFlowListState.resolve(
            flows: flows.isEmpty && lastUpdated == nil ? nil : flows,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 当前过滤条件。
    var filter: CAOFlowFilter {
        CAOFlowFilter(provider: providerFilter, source: sourceFilter)
    }

    /// 过滤之后要显示的 flow。
    var filteredFlows: [CAOFlow] {
        filter.apply(to: flows, profileSources: profileSources)
    }

    /// 列表里出现过的 provider（去重、排序）：过滤下拉的选项。
    var availableProviders: [String] {
        var seen: Set<String> = []
        var out: [String] = []
        for flow in flows where !flow.provider.isEmpty {
            if seen.insert(flow.provider).inserted {
                out.append(flow.provider)
            }
        }
        return out.sorted()
    }

    /// CAO 里装着的 provider（新建 flow 的下拉用）。
    var providerOptions: [String] {
        providers.map(\.name)
    }

    /// 装好的 provider（CAO Web UI 默认选第一个装好的那个）。
    var installedProviderOptions: [String] {
        providers.filter { $0.installed }.map(\.name)
    }

    /// CAO 装着的 profile 名（新建 flow 的 profile 下拉用）。
    var profileOptions: [String] {
        profileNames.sorted()
    }

    /// 某个 flow 的来源（它用的 profile 是内置还是本地）。
    func source(of flow: CAOFlow) -> CAOFlowSourceFilter {
        CAOFlowSourceFilter.classify(profileSource: profileSources[flow.agentProfile])
    }

    /// 进入界面时调用：先读一次，然后开始定时刷新。
    func start() {
        refresh()
        refreshCatalog()
        startTimer()
    }

    /// 读 profile 与 provider 清单：算 flow 的来源要用 profile 的来源，
    /// 新建 flow 的 provider 下拉也要用它。
    ///
    /// 清单变化很慢，所以最多 60 秒读一次，不跟着 5 秒一次的列表刷新跑。
    func refreshCatalog() {
        if let last = lastCatalogFetch, Date().timeIntervalSince(last) < 60 {
            return
        }
        lastCatalogFetch = Date()
        let client = flowClient
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let info = Self.fetchCatalogInfo(client: client)
            DispatchQueue.main.async {
                self?.profileSources = info.profileSources
                self?.providers = info.providers
                self?.profileNames = info.profileNames
                self?.defaultProviderIfUnchosen()
            }
        }
    }

    /// 没选过 provider 时，默认挑第一个装好的那个。
    ///
    /// 与 CAO Web UI 一致：新建表单默认选第一个已安装的 provider。
    /// 人自己选过（哪怕选的是「服务端默认」）就不再改。
    private func defaultProviderIfUnchosen() {
        guard !createDraft.providerChosen else { return }
        guard createDraft.provider.isEmpty else { return }
        createDraft.provider = installedProviderOptions.first ?? ""
    }

    /// 停止定时刷新。
    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 手动刷新：重新读一遍 CAO。
    func refresh() {
        isLoading = true
        let client = flowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let flows = try client.fetchFlows()
                DispatchQueue.main.async {
                    self?.apply(flows: flows)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 新建一个 flow：走界面上的那个动作，成功后刷新列表。
    func createFlow() {
        guard !isCreating else { return }
        if let problem = createDraft.validationMessage {
            actionMessage = nil
            actionErrorMessage = problem
            return
        }
        isCreating = true
        actionMessage = nil
        actionErrorMessage = nil
        let client = flowClient
        let draft = createDraft
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let flow = try client.createFlow(
                    name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    schedule: draft.effectiveSchedule.trimmingCharacters(in: .whitespacesAndNewlines),
                    agentProfile: draft.agentProfile.trimmingCharacters(in: .whitespacesAndNewlines),
                    provider: draft.provider.trimmingCharacters(in: .whitespacesAndNewlines),
                    promptTemplate: draft.promptTemplate
                )
                DispatchQueue.main.async {
                    self?.isCreating = false
                    self?.actionMessage = L10n.s("Created flow ") + flow.name
                    self?.createDraft = FlowCreateDraft()
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isCreating = false
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("New flow"), error: error)
                }
            }
        }
    }

    /// 删掉一个 flow：CAO 会停掉它的定时任务。
    func deleteFlow(flowName: String) {
        guard deletingFlowName == nil else { return }
        deletingFlowName = flowName
        actionMessage = nil
        actionErrorMessage = nil
        let client = flowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try client.deleteFlow(name: flowName)
                DispatchQueue.main.async {
                    self?.deletingFlowName = nil
                    self?.actionMessage = L10n.s("Deleted flow ") + flowName + L10n.s(" (the scheduled job was stopped too)")
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.deletingFlowName = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Delete flow"), error: error)
                }
            }
        }
    }

    /// 启用一个 flow。
    func enable(flowName: String) {
        perform(flowName: flowName, action: L10n.s("Enable")) { client in
            try client.enableFlow(name: flowName)
            return L10n.s("Enabled ") + flowName
        }
    }

    /// 停用一个 flow。
    func disable(flowName: String) {
        perform(flowName: flowName, action: L10n.s("Disable")) { client in
            try client.disableFlow(name: flowName)
            return L10n.s("Disabled ") + flowName
        }
    }

    /// 立即运行一个 flow。
    ///
    /// 这一步会真起一个 agent 流程（CAO 建一个 cao-flow-&lt;name&gt; 的 CAO session），
    /// 所以要等服务端把 provider 初始化完，可能要等几十秒。
    func runNow(flowName: String) {
        perform(flowName: flowName, action: L10n.s("Run Now")) { client in
            let executed = try client.runFlow(name: flowName)
            return executed ? L10n.s("Ran now ") + flowName : L10n.s("CAO says it did not really run this (executed=false): ") + flowName
        }
    }

    /// 跑一个动作，成功后刷新列表，失败时原因原样显示。
    private func perform(
        flowName: String,
        action: String,
        _ body: @escaping (CAOFlowListClient) throws -> String
    ) {
        guard actingFlowName == nil else { return }
        actingFlowName = flowName
        actionMessage = nil
        actionErrorMessage = nil
        let client = flowClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let message = try body(client)
                DispatchQueue.main.async {
                    self?.actingFlowName = nil
                    if action == L10n.s("Run Now") {
                        self?.lastRunFlowName = flowName
                    }
                    self?.actionMessage = message
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.actingFlowName = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: action, error: error)
                }
            }
        }
    }

    /// 读到新的列表。
    private func apply(flows: [CAOFlow]) {
        self.flows = flows
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "flow.list.refreshed",
            L10n.s("Read the CAO flow list"),
            fields: [
                "subject": "cao-server",
                "flows": String(flows.count)
            ]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        self.isLoading = false
        let message = Self.describe(error)
        self.errorMessage = message
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "flow.list.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "flow.list.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "flow.list.failed",
                L10n.s("Failed to read the CAO flow list: ") + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 动作失败：把原因写进日志（界面上给 actionErrorMessage）。
    private func logFailure(action: String, error: Error) {
        Logger.shared.log(
            .error,
            "flow.action.failed",
            action + L10n.s("Failed: ") + Self.describe(error),
            fields: ["subject": "cao-server", "action": action]
        )
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    private func startTimer() {
        stop()
        let timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        timer.tolerance = 1
        self.timer = timer
    }

    /// 读一次 profile 清单，取每个 profile 的来源。
    ///
    /// 读不到不算失败：来源筛只是界面上的一层过滤，
    /// profile 清单读不到时所有 flow 归到「来源未知」，不假装它是内置还是本地。
    nonisolated private static func fetchCatalogInfo(
        client: CAOFlowListClient
    ) -> (
        profileSources: [String: String],
        profileNames: [String],
        providers: [CAOProvider]
    ) {
        let catalog = CAOAgentCatalogClient(client: client.client)
        guard let profiles = try? catalog.fetchProfiles() else {
            return ([:], [], [])
        }
        var out: [String: String] = [:]
        for profile in profiles {
            out[profile.name] = profile.source
        }
        return (out, profiles.map(\.name), (try? catalog.fetchProviders()) ?? [])
    }
}
