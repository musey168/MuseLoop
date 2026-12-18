import Foundation
import Combine
import MuseLoopKit

/// 界面上「memory 面板」的数据源：看、搜、导出长期记忆。
///
/// 读的是 CAO 的接口：GET /memory 取列表，POST /internal/memory/recall 做搜索，
/// GET /memory/export 导出归档。关系图是票 #26，本票不做。
@MainActor
final class MemoryPanelModel: ObservableObject {
    /// 列表里的 memory。
    @Published private(set) var entries: [CAOMemorySummary] = []
    /// 搜索命中的 memory（只在搜索模式里有值）。
    @Published private(set) var searchHits: [CAOMemorySummary] = []
    /// 正在读列表或搜索。
    @Published private(set) var isLoading = false
    /// 正在导出。
    @Published private(set) var isExporting = false
    /// 最近一次读失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 最近一次动作（导出）的结果说明。成功与失败都写这里。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的原因（人话）。有值就是失败。
    @Published private(set) var actionErrorMessage: String?
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 搜索框里的关键词。
    @Published var searchText: String = ""
    /// 作用域过滤（空 = 全部）。
    @Published var scopeFilter: String = ""
    /// 类型过滤（空 = 全部）。
    @Published var typeFilter: String = ""
    /// 导出前要不要让服务端脱敏（redact）。
    ///
    /// 服务端 GET /memory/export 真的收 redact 参数（2.5.5 的源码里
    /// `export_memories_endpoint` 把它一路传到 `export_bundle_to_tar`），
    /// 所以这个开关是真生效的，不是界面上的摆设。
    @Published var redactEnabled: Bool = true
    /// 待确认删除的记忆：界面上弹二次确认时用它。
    @Published private(set) var pendingDeletion: CAOMemorySummary?
    /// 正在删除。
    @Published private(set) var isDeleting = false

    private let memoryClient: CAOMemoryListClient

    init(memoryClient: CAOMemoryListClient = CAOMemoryListClient()) {
        self.memoryClient = memoryClient
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: CAOMemoryListState {
        CAOMemoryListState.resolve(
            entryCount: isSearchMode ? searchHits.count : entries.count,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 当前是不是搜索模式（搜索框有内容）。
    var isSearchMode: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 列表当前显示的那批记忆。
    ///
    /// 搜索模式是搜索命中，否则是全部条目。
    /// 关系图的节点就用这一批，所以图上的节点与列表里看到的完全一致。
    var displayedEntries: [CAOMemorySummary] {
        isSearchMode ? searchHits : entries
    }

    /// 列表里出现的所有作用域（去重、排序）。给过滤下拉用。
    var availableScopes: [String] {
        Array(Set(entries.map { $0.scope })).sorted()
    }

    /// 可导出的作用域与归属组合。
    ///
    /// 服务端规定：project 必须带 scope_id；global 不带 scope_id。
    /// 所以这里从真实列表里把 (scope, scope_id) 组合去重出来给界面选。
    var exportTargets: [(scope: String, scopeID: String?)] {
        var seen = Set<String>()
        var targets: [(scope: String, scopeID: String?)] = []
        for entry in entries {
            let marker = entry.scope + "|" + (entry.scopeID ?? "")
            if seen.contains(marker) { continue }
            seen.insert(marker)
            targets.append((entry.scope, entry.scopeID))
        }
        return targets
    }

    /// 重新读一遍列表（按当前作用域与类型过滤）。
    func refresh() {
        load { client in
            try client.listMemories(
                scope: self.scopeFilter.isEmpty ? nil : self.scopeFilter,
                memoryType: self.typeFilter.isEmpty ? nil : self.typeFilter
            )
        }
    }

    /// 按搜索框里的关键词做一次搜索。
    ///
    /// 先按当前过滤条件重读一遍 CAO 的记忆，再按关键词过滤（口径与 CAO Web UI 一致：
    /// 键名包含关键词就算命中），这样搜索结果一定与 CAO 的真实数据对得上。
    /// 空关键词不搜索（回列表）。
    func search() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchHits = []
            refresh()
            return
        }
        isLoading = true
        errorMessage = nil
        let client = memoryClient
        let scope = scopeFilter.isEmpty ? nil : scopeFilter
        let type = typeFilter.isEmpty ? nil : typeFilter
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let entries = try client.listMemories(scope: scope, memoryType: type)
                let hits = client.filter(entries, query: query)
                DispatchQueue.main.async {
                    self?.apply(entries: entries)
                    self?.applySearch(hits: hits)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 导出选中的作用域到本地文件。
    ///
    /// - Parameters:
    ///   - scope: 作用域（global / project）。
    ///   - scopeID: 作用域内的归属（project 必填）。
    ///   - url: 写到哪儿。
    ///   - redact: 导出前要不要脱敏。nil 表示用界面上的开关（redactEnabled）。
    func export(scope: String, scopeID: String?, to url: URL, redact: Bool? = nil) {
        guard !isExporting else { return }
        isExporting = true
        actionMessage = nil
        actionErrorMessage = nil
        let shouldRedact = redact ?? redactEnabled
        let client = memoryClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try client.export(scope: scope, scopeID: scopeID, redact: shouldRedact)
                try result.data.write(to: url, options: .atomic)
                DispatchQueue.main.async {
                    self?.isExporting = false
                    self?.actionMessage = L10n.s("Exported ") + result.filename + L10n.s("(") + result.data.count.formatted(.number) + L10n.s(" bytes")
                        + (shouldRedact ? L10n.s(", redacted according to the server redact parameters") : L10n.s(", not redacted")) + L10n.s(") to ") + url.path
                    Logger.shared.log(
                        .info,
                        "memory.export.done",
                        L10n.s("Export memory archive"),
                        fields: [
                            "subject": "cao-server",
                            "scope": result.scope,
                            "bytes": String(result.data.count),
                            "redact": shouldRedact ? "true" : "false"
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isExporting = false
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Export memory"), error: error)
                }
            }
        }
    }

    // MARK: - 删除记忆

    /// 选中一条记忆，等用户确认（界面上弹二次确认）。
    ///
    /// 删除是不可逆的，所以这里只「记住要删哪一条」，不真的删。
    func requestDeletion(of entry: CAOMemorySummary) {
        pendingDeletion = entry
    }

    /// 取消删除。
    func cancelDeletion() {
        pendingDeletion = nil
    }

    /// 确认删除：真的去服务端删这一条。
    ///
    /// 删成功后列表里这一条要消失；删失败时原因原样给出来，
    /// 列表保持原样（不假装删掉了）。
    func confirmDeletion() {
        guard let entry = pendingDeletion else { return }
        pendingDeletion = nil
        isDeleting = true
        actionMessage = nil
        actionErrorMessage = nil
        let client = memoryClient
        let key = entry.key
        let scope = entry.scope
        let scopeID = entry.scopeID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try client.deleteMemory(key: key, scope: scope, scopeID: scopeID)
                DispatchQueue.main.async {
                    self?.isDeleting = false
                    self?.removeEntry(key: key, scope: scope, scopeID: scopeID)
                    self?.actionMessage = L10n.s("Deleted memory ") + key + L10n.s("(") + scope + L10n.s("). The deletion cannot be undone.")
                    Logger.shared.log(
                        .info,
                        "memory.delete.done",
                        L10n.s("Delete memory"),
                        fields: [
                            "subject": "cao-server",
                            "key": key,
                            "scope": scope,
                            "action": result.action
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isDeleting = false
                    self?.actionErrorMessage = L10n.s("Cannot delete ") + key + L10n.s(": ") + Self.describe(error)
                    self?.logFailure(action: L10n.s("Delete memory"), error: error)
                }
            }
        }
    }

    /// 把删掉的那一条从列表与搜索结果里去掉。
    private func removeEntry(key: String, scope: String, scopeID: String?) {
        let matches: (CAOMemorySummary) -> Bool = { entry in
            entry.key == key && entry.scope == scope && entry.scopeID == scopeID
        }
        entries.removeAll(where: matches)
        searchHits.removeAll(where: matches)
    }

    /// 读列表的公共流程：后台读，回主线程落地。
    private func load(_ work: @escaping (CAOMemoryListClient) throws -> [CAOMemorySummary]) {
        isLoading = true
        errorMessage = nil
        let client = memoryClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let entries = try work(client)
                DispatchQueue.main.async {
                    self?.apply(entries: entries)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 读到新列表。
    private func apply(entries: [CAOMemorySummary]) {
        self.entries = entries
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "memory.list.refreshed",
            L10n.s("Read the CAO memory list"),
            fields: [
                "subject": "cao-server",
                "count": String(entries.count)
            ]
        )
    }

    /// 读到搜索结果。
    private func applySearch(hits: [CAOMemorySummary]) {
        self.searchHits = hits
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "memory.search.done",
            L10n.s("Found in CAO memory"),
            fields: [
                "subject": "cao-server",
                "query": searchText.trimmingCharacters(in: .whitespacesAndNewlines),
                "count": String(hits.count)
            ]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        isLoading = false
        let message = Self.describe(error)
        self.errorMessage = message
        if let operationError = error as? OperationError {
            Logger.shared.failure(
                operationError,
                event: "memory.list.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "memory.list.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "memory.list.failed",
                L10n.s("Failed to read the CAO memory list: ") + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 动作失败：把原因写进日志（界面上给 actionErrorMessage）。
    private func logFailure(action: String, error: Error) {
        let message = Self.describe(error)
        Logger.shared.log(
            .error,
            "memory.action.failed",
            action + L10n.s("Failed: ") + message,
            fields: ["subject": "cao-server", "action": action]
        )
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
