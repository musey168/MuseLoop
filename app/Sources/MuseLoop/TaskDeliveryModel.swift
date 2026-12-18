import Foundation
import Combine
import MuseLoopKit

/// 「给 conductor 发任务」界面的数据源。
///
/// 职责分两段：
/// 1. 把任务文字真的送进 conductor 的终端（MuseLoopKit 里的 CAOTaskDelivery）；
/// 2. 送出之后盯着这个 session 的 terminal 列表，看 conductor 派出来的新 worker
///    有没有出现、状态是什么。
///
/// 派活本身是 conductor 用它自己的 MCP 工具做的（assign / handoff），
/// App 不直接调这两个接口：App 只负责把任务送到 conductor 面前。
@MainActor
final class TaskDeliveryModel: ObservableObject {
    /// 任务文字（界面上的输入框内容）。
    @Published var taskText: String = ""
    /// 选中的目标 terminal id。
    @Published var selectedTerminalID: String = ""
    /// 可选的目标 terminal（按 session 分组展示）。
    @Published private(set) var terminals: [CAOTerminalSummary] = []
    /// 正在读列表。
    @Published private(set) var isLoading = false
    /// 正在发送。
    @Published private(set) var isSending = false
    /// 投递结果。
    @Published private(set) var result: CAOTaskDeliveryResult?
    /// 投递之后新出现的 worker（conductor 派出来的）。
    @Published private(set) var spawnedWorkers: [CAOTerminalSummary] = []
    /// 正在等 worker 出现。
    @Published private(set) var isWatching = false
    /// 提示词预设（票 #38）：常用的任务原文，一键填进任务输入框。
    @Published private(set) var presets: [PromptPreset] = []
    /// 站点只读预设（票 #52 B12）：部署方在 ui-presets.json 里给的提示词。
    /// 与本地预设并列显示，只读：不能改也不能删。
    @Published private(set) var sitePresets: [CAOUIPromptPreset] = []
    /// 正在读站点只读预设。
    @Published private(set) var isLoadingSitePresets = false

    private let listClient: CAOSessionListClient
    private let delivery: CAOTaskDelivery
    /// 预设存在 App 状态里（不进 CAO）。
    private let presetStore: PromptPresetStore
    /// 站点只读预设的来源。
    private let presetsClient: CAOUIPresetsClient

    init(
        listClient: CAOSessionListClient = CAOSessionListClient(),
        delivery: CAOTaskDelivery = CAOTaskDelivery(),
        presetStore: PromptPresetStore = PromptPresetStore(),
        presetsClient: CAOUIPresetsClient = CAOUIPresetsClient()
    ) {
        self.listClient = listClient
        self.delivery = delivery
        self.presetStore = presetStore
        self.presetsClient = presetsClient
    }

    /// 能不能发：有目标、有文字、不在发送中。
    var canSend: Bool {
        !isSending && !selectedTerminalID.isEmpty && !taskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 选中的目标 terminal。
    var selectedTerminal: CAOTerminalSummary? {
        terminals.first { $0.id == selectedTerminalID }
    }

    /// 读一遍 terminal 列表，并挑一个默认目标。
    ///
    /// 默认目标：profile 看着像 conductor 的那个（supervisor / conductor / orchestrator），
    /// 没有就取第一个。挑错了用户可以在界面上改。
    func load() {
        isLoading = true
        let client = listClient
        Task { [weak self] in
            do {
                let snapshot = try await Task.detached { try client.fetchSnapshot() }.value
                await MainActor.run { self?.apply(snapshot: snapshot) }
            } catch {
                await MainActor.run { self?.apply(error: error) }
            }
        }
    }

    /// 清掉上一次的发送结果（关掉界面时用）。
    func reset() {
        result = nil
        spawnedWorkers = []
        isWatching = false
    }

    // MARK: - 提示词预设（票 #38）

    /// 读一遍预设（App 状态）。
    func loadPresets() {
        presets = presetStore.load()
        loadSitePresets()
    }

    /// 读一遍站点只读预设。
    ///
    /// 读不到就当没有（不报错、不拦界面）：这个文件平时就不在服务端。
    /// 在后台线程读，界面不会被网络卡住。
    func loadSitePresets() {
        isLoadingSitePresets = true
        let client = self.presetsClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let presets = client.fetch().prompts
            DispatchQueue.main.async {
                self?.sitePresets = presets
                self?.isLoadingSitePresets = false
            }
        }
    }

    /// 把一条预设填进任务输入框。
    ///
    /// 内容原样填入：多行、引号、中文都不改写（这里只赋值，不 trim、不转义）。
    func insertPreset(_ preset: PromptPreset) {
        taskText = preset.text
        Logger.shared.log(
            .info,
            "prompt_preset.insert",
            L10n.s("The prompt preset was filled into the task input"),
            fields: ["subject": "prompt-preset", "chars": String(preset.text.count)]
        )
    }

    /// 把一条站点只读预设填进任务输入框。
    ///
    /// 内容和本地预设一样原样填入：多行、引号、中文都不改写。
    func insertSitePreset(_ preset: CAOUIPromptPreset) {
        taskText = preset.text
        Logger.shared.log(
            .info,
            "prompt_preset.insert_site",
            L10n.s("The site read-only preset was filled into the task input"),
            fields: ["subject": "prompt-preset-site", "chars": String(preset.text.count)]
        )
    }

    /// 把当前任务文字存成预设。
    ///
    /// 名字为空或任务文字为空就不存（返回 nil）。同名预设被覆盖（和 CAO Web UI 一致）。
    /// 存进去的文字是原样的：只是拿它判空，不改内容。
    @discardableResult
    func savePreset(label: String) -> PromptPreset? {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        guard !taskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let preset = presetStore.save(label: name, text: taskText) else { return nil }
        presets = presetStore.load()
        Logger.shared.log(
            .info,
            "prompt_preset.saved",
            L10n.s("Stored a prompt preset"),
            fields: ["subject": "prompt-preset", "count": String(presets.count)]
        )
        return preset
    }

    /// 删掉一条预设。
    func deletePreset(id: String) {
        guard presetStore.delete(id: id) else { return }
        presets = presetStore.load()
        Logger.shared.log(
            .info,
            "prompt_preset.deleted",
            L10n.s("Deleted a prompt preset"),
            fields: ["subject": "prompt-preset", "count": String(presets.count)]
        )
    }

    /// 把任务送进选中的 terminal。
    ///
    /// 送完盯一会儿这个 session：conductor 派出来的 worker 会作为新 terminal 出现。
    func send() {
        guard canSend else { return }
        let targetID = selectedTerminalID
        let text = taskText
        isSending = true
        result = nil
        spawnedWorkers = []
        let delivery = self.delivery
        let listClient = self.listClient

        Task { [weak self] in
            // 送出之前先记下现在有哪些 terminal：之后多出来的就是新 worker。
            let before = (try? await Task.detached { try listClient.fetchSnapshot() }.value)?.terminals ?? []
            let knownIDs = Set(before.map { $0.id })
            let outcome = await delivery.deliver(task: text, toTerminalID: targetID)
            await MainActor.run {
                guard let self else { return }
                self.isSending = false
                self.result = outcome
                if outcome.succeeded {
                    self.taskText = ""
                    self.isWatching = true
                    self.watchForWorkers(knownIDs: knownIDs, listClient: listClient)
                }
            }
        }
    }

    /// 盯住 terminal 列表，等 conductor 派出来的 worker 出现。
    ///
    /// 看的是全量列表（界面上也是全量列表）：送出之前记下有哪些 terminal，
    /// 之后多出来的就是新 worker。
    private func watchForWorkers(knownIDs: Set<String>, listClient: CAOSessionListClient) {
        let deadline = Date().addingTimeInterval(120)
        Task { [weak self] in
            while Date() < deadline {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self else { return }
                let snapshot = try? await Task.detached { try listClient.fetchSnapshot() }.value
                let spawned = (snapshot?.terminals ?? []).filter { !knownIDs.contains($0.id) }
                if !spawned.isEmpty {
                    await MainActor.run {
                        self.spawnedWorkers = spawned
                        self.isWatching = false
                    }
                    return
                }
                if Task.isCancelled { return }
            }
            await MainActor.run { self?.isWatching = false }
        }
    }

    /// 读到列表：填目标列表、挑默认目标。
    private func apply(snapshot: CAOSessionListSnapshot) {
        isLoading = false
        terminals = snapshot.terminals
        if terminals.isEmpty {
            Logger.shared.log(
                .warn,
                "task.delivery.no_terminal",
                L10n.s("CAO has no terminal at all, so no task can be sent")
            )
            return
        }
        if !terminals.contains(where: { $0.id == selectedTerminalID }) {
            let preferred = terminals.first { CAOTaskDelivery.looksLikeConductor(profile: $0.agentProfile) }
            selectedTerminalID = (preferred ?? terminals[0]).id
        }
    }

    /// 读失败：把原因留在界面上。
    private func apply(error: Error) {
        isLoading = false
        Logger.shared.log(
            .error,
            "task.delivery.list_failed",
            L10n.s("Failed to read the terminal list: ") + String(describing: error),
            fields: ["subject": "cao-server"]
        )
    }
}
