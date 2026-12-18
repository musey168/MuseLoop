import Foundation
import Combine
import MuseLoopKit

/// 界面上「profile 列表」的数据源。
///
/// 列表读的是票 #18 的 CAOAgentCatalog（GET /agents/profiles）：名字、说明、角色与来源
/// 都是 CAO 给的原文，App 不猜。空态与错误态都是明确的一态。
///
/// 过滤在前端做（票 #52 的 B11）：列表一次性取全，筛选只切本地这份数据，
/// 不为每次点筛选再问一次服务端。provider 还要额外读一遍每个 profile 的详情，
/// 所以那是取全之后的一次补充读取，补完就一直用。
@MainActor
final class ProfileListModel: ObservableObject {
    /// 最近一次读到的 profile。
    @Published private(set) var profiles: [CAOAgentProfile] = []
    /// 最近一次失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 按 provider 筛（空串 = 不筛）。
    @Published var providerFilter: String = ""
    /// 按来源筛（空串 = 不筛）。
    @Published var sourceFilter: String = ""
    /// profile 名 → 它自己的 provider（没写就是空串）。
    @Published private(set) var providerByName: [String: String] = [:]
    /// 正在补读 provider。
    @Published private(set) var isLoadingProviders = false
    /// 补读 provider 失败的原因（人话）。有值就是错误态。
    @Published private(set) var providerErrorMessage: String?

    private let catalog: CAOAgentCatalogClient
    private let lifecycle: CAOProfileLifecycleClient

    init(
        catalog: CAOAgentCatalogClient = CAOAgentCatalogClient(),
        lifecycle: CAOProfileLifecycleClient = CAOProfileLifecycleClient()
    ) {
        self.catalog = catalog
        self.lifecycle = lifecycle
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: ProfileListState {
        ProfileListState.resolve(profiles: profiles, errorMessage: errorMessage, isLoading: isLoading)
    }

    /// 筛完之后的 profile。
    var filteredProfiles: [CAOAgentProfile] {
        profiles.filter { profile in
            if !sourceFilter.isEmpty, profile.source != sourceFilter { return false }
            if !providerFilter.isEmpty {
                let provider = providerByName[profile.name] ?? ""
                if provider != providerFilter { return false }
            }
            return true
        }
    }

    /// 可选的来源（从列表里取，排序稳定）。
    var availableSources: [String] {
        Array(Set(profiles.map { $0.source.isEmpty ? L10n.s("Unknown") : $0.source })).sorted()
    }

    /// 可选的 provider（从补读结果里取，排序稳定）。
    var availableProviders: [String] {
        Array(Set(providerByName.values)).sorted()
    }

    /// provider 的显示名：没写 provider 的说「跟着终端走」。
    static func providerDisplayName(_ provider: String) -> String {
        provider.isEmpty ? L10n.s("Follows the terminal") : provider
    }

    /// 按来源分组：本地可写的排前面，其余按字母序。
    /// 分组只为展示，顺序不代表优先级。
    var groupedProfiles: [(source: String, profiles: [CAOAgentProfile])] {
        let order = ["local", "built-in", "custom"]
        let groups = Dictionary(grouping: filteredProfiles) { profile in
            profile.source.isEmpty ? L10n.s("Unknown") : profile.source
        }
        let names = groups.keys.sorted { lhs, rhs in
            let left = order.firstIndex(of: lhs) ?? Int.max
            let right = order.firstIndex(of: rhs) ?? Int.max
            return left == right ? lhs < rhs : left < right
        }
        return names.map { name in
            (source: name, profiles: groups[name] ?? [])
        }
    }

    /// 手动刷新：重新读一遍 CAO。
    func refresh() {
        isLoading = true
        let catalog = self.catalog
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let profiles = try catalog.fetchProfiles()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.apply(profiles: profiles)
                    self.loadProviders(for: profiles)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 读到新列表。
    private func apply(profiles: [CAOAgentProfile]) {
        self.profiles = profiles
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "profile.list.refreshed",
            L10n.s("Read the CAO profile list"),
            fields: [
                "subject": "cao-server",
                "profiles": String(profiles.count)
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
                event: "profile.list.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "profile.list.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "profile.list.failed",
                L10n.s("Failed to read the CAO profile list: ") + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 补读每个 profile 自己的 provider（列表接口不带这个字段）。
    ///
    /// 读不到的那个记成空串：界面上说「跟着终端走」，不假装它有 provider。
    /// 已经读过的直接用缓存：刷新列表不该把 provider 重读一遍。
    private func loadProviders(for profiles: [CAOAgentProfile]) {
        guard !profiles.isEmpty else {
            providerByName = [:]
            return
        }
        let cached = providerByName
        let names = profiles.map { $0.name }.filter { cached[$0] == nil }
        guard !names.isEmpty else {
            // 全是缓存：把列表里没出现过的那些丢掉。
            var kept: [String: String] = [:]
            for profile in profiles { kept[profile.name] = cached[profile.name] ?? "" }
            providerByName = kept
            return
        }
        isLoadingProviders = true
        providerErrorMessage = nil
        let lifecycle = self.lifecycle
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let index = (try? lifecycle.fetchProviderIndex(names: names))
                ?? CAOProfileLifecycleClient.ProviderIndex(providers: [:], failed: names)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingProviders = false
                var merged = cached
                merged.merge(index.providers) { _, new in new }
                for profile in profiles where merged[profile.name] == nil {
                    merged[profile.name] = ""
                }
                self.providerByName = merged
                if !index.failed.isEmpty {
                    self.providerErrorMessage = L10n.s(" has ") + String(index.failed.count)
                        + L10n.s(" profiles have no provider yet; in the provider filter they count as “follows the terminal”.")
                }
            }
        }
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

/// profile 列表的界面状态。
enum ProfileListState: Equatable {
    /// 还没读过。
    case idle
    /// 正在读。
    case loading
    /// 一个 profile 都没有。
    case empty
    /// 读失败，带上人话错误说明。
    case failed(String)
    /// 读到了。
    case loaded

    /// 从「列表 + 错误 + 是否在加载」推出界面状态。
    static func resolve(profiles: [CAOAgentProfile], errorMessage: String?, isLoading: Bool) -> ProfileListState {
        if let errorMessage, !errorMessage.isEmpty {
            return .failed(errorMessage)
        }
        if profiles.isEmpty {
            return isLoading ? .loading : .empty
        }
        return .loaded
    }
}
