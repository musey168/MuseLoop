import Foundation
import Combine
import MuseLoopKit

/// 界面上「profile 列表」的数据源。
///
/// 列表读的是票 #18 的 CAOAgentCatalog（GET /agents/profiles）：名字、说明、角色与来源
/// 都是 CAO 给的原文，App 不猜。空态与错误态都是明确的一态。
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

    private let catalog: CAOAgentCatalogClient

    init(catalog: CAOAgentCatalogClient = CAOAgentCatalogClient()) {
        self.catalog = catalog
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: ProfileListState {
        ProfileListState.resolve(profiles: profiles, errorMessage: errorMessage, isLoading: isLoading)
    }

    /// 按来源分组：本地可写的排前面，其余按字母序。
    /// 分组只为展示，顺序不代表优先级。
    var groupedProfiles: [(source: String, profiles: [CAOAgentProfile])] {
        let order = ["local", "built-in", "custom"]
        let groups = Dictionary(grouping: profiles) { profile in
            profile.source.isEmpty ? "未知" : profile.source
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
                    self?.apply(profiles: profiles)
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
            "读到 CAO profile 列表",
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
                "读取 CAO profile 列表失败：" + message,
                fields: ["subject": "cao-server"]
            )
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
