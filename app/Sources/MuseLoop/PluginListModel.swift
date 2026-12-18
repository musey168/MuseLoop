import Foundation
import Combine
import MuseLoopKit

/// 界面上「插件管理」的数据源。
///
/// 读的是 CAO 的 GET /plugins，校验走 POST /plugins/validate，
/// 删除走 DELETE /plugins/{name}。三个动作的失败原因都原样显示，不做翻译。
@MainActor
final class PluginListModel: ObservableObject {
    /// 最近一次读到的列表。
    @Published private(set) var listing: CAOPluginListing?
    /// 最近一次读失败的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 最近一次成功读完的时间。
    @Published private(set) var lastUpdated: Date?
    /// 最近一次动作（校验、删除）的结果说明。成功与失败都写这里。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的原因（人话）。有值就是失败。
    @Published private(set) var actionErrorMessage: String?
    /// 最近一次校验的报告。
    @Published private(set) var validationReport: CAOPluginValidationReport?
    /// 正在校验。
    @Published private(set) var isValidating = false
    /// 校验用的来源（本机目录或 git 仓库地址）。
    @Published var sourceText: String = ""
    /// 等用户确认删除的插件名。非空时界面弹确认。
    @Published private(set) var pendingDeleteName: String?
    /// 删除时是否连数据目录一起删。
    @Published var purgeData: Bool = false
    /// 正在删除的插件名。
    @Published private(set) var deletingName: String?

    private let pluginClient: CAOPluginClient

    init(pluginClient: CAOPluginClient = CAOPluginClient()) {
        self.pluginClient = pluginClient
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    var state: CAOPluginListState {
        CAOPluginListState.resolve(
            listing: listing,
            errorMessage: errorMessage,
            isLoading: isLoading
        )
    }

    /// 已装插件。
    var plugins: [CAOInstalledPlugin] {
        listing?.plugins ?? []
    }

    /// CAO 随响应带回来的不可信内容警告原文。
    var untrustedContentWarning: String {
        listing?.untrustedContentWarning ?? ""
    }

    /// 等确认删除的那个插件。
    var pendingDeletePlugin: CAOInstalledPlugin? {
        guard let pendingDeleteName else { return nil }
        return plugins.first { $0.name == pendingDeleteName }
    }

    /// 重新读一遍已装插件。
    func refresh() {
        isLoading = true
        let client = pluginClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let listing = try client.fetchPlugins()
                DispatchQueue.main.async {
                    self?.apply(listing: listing)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 校验来源框里的插件来源。成功时报告写进 validationReport。
    func validate() {
        guard !isValidating else { return }
        isValidating = true
        actionMessage = nil
        actionErrorMessage = nil
        validationReport = nil
        let client = pluginClient
        let source = sourceText
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let report = try client.validate(source: source)
                DispatchQueue.main.async {
                    self?.isValidating = false
                    self?.validationReport = report
                    self?.actionMessage = report.summaryText
                    Logger.shared.log(
                        .info,
                        "plugin.validate.done",
                        L10n.s("Validate plugin source: ") + report.summaryText,
                        fields: [
                            "subject": "cao-server",
                            "loadable": report.loadable ? "true" : "false",
                            "findings": String(report.findings.count)
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isValidating = false
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Validate plugin"), error: error)
                }
            }
        }
    }

    /// 点「删除…」：先记下要删谁，等用户确认。
    func requestDelete(name: String) {
        pendingDeleteName = name
        purgeData = false
        actionMessage = nil
        actionErrorMessage = nil
    }

    /// 取消删除。
    func cancelDelete() {
        pendingDeleteName = nil
        purgeData = false
    }

    /// 确认删除：真删，然后重读列表。
    func confirmDelete() {
        guard let name = pendingDeleteName, deletingName == nil else { return }
        deletingName = name
        actionMessage = nil
        actionErrorMessage = nil
        let client = pluginClient
        let purge = purgeData
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let outcome = try client.uninstall(name: name, purgeData: purge)
                DispatchQueue.main.async {
                    self?.deletingName = nil
                    self?.pendingDeleteName = nil
                    self?.purgeData = false
                    self?.actionMessage = outcome.removed
                        ? L10n.s("Deleted plugin  #2") + outcome.name
                        : L10n.s("Plugin ") + outcome.name + L10n.s(" was not deleted")
                    self?.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    self?.deletingName = nil
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Delete plugin"), error: error)
                }
            }
        }
    }

    /// 读到新列表。
    private func apply(listing: CAOPluginListing) {
        self.listing = listing
        self.errorMessage = nil
        self.isLoading = false
        self.lastUpdated = Date()
        Logger.shared.log(
            .info,
            "plugin.list.refreshed",
            L10n.s("Read the list of installed CAO plugins"),
            fields: [
                "subject": "cao-server",
                "plugins": String(listing.plugins.count)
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
                event: "plugin.list.failed",
                fields: ["subject": "cao-server"]
            )
        } else if let caoError = error as? CAOError {
            Logger.shared.failure(
                caoError.operationError,
                event: "plugin.list.failed",
                fields: ["subject": "cao-server", "status_code": String(caoError.statusCode ?? -1)]
            )
        } else {
            Logger.shared.log(
                .error,
                "plugin.list.failed",
                L10n.s("Failed to read the CAO plugin list: ") + message,
                fields: ["subject": "cao-server"]
            )
        }
    }

    /// 动作失败：把原因写进日志（界面上给 actionErrorMessage）。
    private func logFailure(action: String, error: Error) {
        Logger.shared.log(
            .error,
            "plugin.action.failed",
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
}
