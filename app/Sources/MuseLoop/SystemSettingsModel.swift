import Foundation
import Combine
import MuseLoopKit

/// 系统页里三块可读写的内容：环境变量、配置、本地启动决定。
///
/// 数据源是真起 `cao` 子进程的操作层（`CAOSettingsOperations`、
/// `CAODecisionOperations`）。写操作落真盘，失败时退出码与 stderr 原文
/// 都摆到界面上，不吞错。
@MainActor
final class SystemSettingsModel: ObservableObject {
    /// 系统页里的三个分区。
    enum Pane: String, CaseIterable, Identifiable {
        /// 环境变量。
        case environment
        /// 配置。
        case configuration
        /// 本地启动决定。
        case decisions

        var id: String { self.rawValue }

        /// 分区上的中文名。
        var title: String {
            switch self {
            case .environment: return L10n.s("Environment variables")
            case .configuration: return L10n.s("Configuration")
            case .decisions: return L10n.s("Launch decision")
            }
        }
    }

    /// 一次动作的结果：读回来的新数据 + 命令原文。
    private enum Outcome: Sendable {
        case environment(items: [CAOEnvironmentVariable], message: String)
        case configuration(items: [CAOConfigEntry], message: String)
        case decisions(status: CAODecisionStatus, message: String)
    }

    /// 当前分区。
    @Published var pane: Pane = .environment

    // 环境变量
    /// 已读到的环境变量。
    @Published private(set) var environmentVariables: [CAOEnvironmentVariable] = []
    /// 待写的环境变量名。
    @Published var environmentKey: String = ""
    /// 待写的环境变量值。
    @Published var environmentValue: String = ""

    // 配置
    /// 已读到的配置项。
    @Published private(set) var configurationEntries: [CAOConfigEntry] = []
    /// 待写的配置键。
    @Published var configurationKey: String = ""
    /// 待写的配置值。
    @Published var configurationValue: String = ""

    // 本地启动决定
    /// 已读到的决策状态。
    @Published private(set) var decisionStatus: CAODecisionStatus?
    /// 待写的决策点。
    @Published var decisionPoint: String = CAODecisionOperations.points.first ?? "model.route"
    /// 待写的决策状态。
    @Published var decisionState: String = "shadow"

    // 运行态
    /// 是不是正在跑命令。
    @Published private(set) var isBusy = false
    /// 最近一次动作的结果说明。
    @Published private(set) var lastMessage: String?
    /// 最近一次动作的失败说明（带退出码与 stderr）。
    @Published private(set) var lastFailure: String?

    private let settings: CAOSettingsOperations
    private let decisions: CAODecisionOperations

    init(
        settings: CAOSettingsOperations = CAOSettingsOperations(),
        decisions: CAODecisionOperations = CAODecisionOperations()
    ) {
        self.settings = settings
        self.decisions = decisions
    }

    // MARK: - 读

    /// 读环境变量列表。
    func refreshEnvironment() {
        let settings = self.settings
        self.run {
            .environment(items: try settings.listEnvironmentVariables(), message: L10n.s("Read the environment variable"))
        }
    }

    /// 读配置列表。
    func refreshConfiguration() {
        let settings = self.settings
        self.run {
            .configuration(items: try settings.listConfiguration(), message: L10n.s("Read the configuration item"))
        }
    }

    /// 读本地启动决定状态。
    func refreshDecisions() {
        let decisions = self.decisions
        self.run {
            .decisions(status: try decisions.status(), message: L10n.s("Read the launch decision"))
        }
    }

    /// 按当前分区读一遍。
    func refreshCurrentPane() {
        switch self.pane {
        case .environment: self.refreshEnvironment()
        case .configuration: self.refreshConfiguration()
        case .decisions: self.refreshDecisions()
        }
    }

    // MARK: - 写

    /// 写一个环境变量。
    func setEnvironmentVariable() {
        let key = self.environmentKey.trimmingCharacters(in: .whitespaces)
        let value = self.environmentValue
        let settings = self.settings
        self.run {
            let result = try settings.setEnvironmentVariable(key: key, value: value)
            let items = try settings.listEnvironmentVariables()
            return .environment(
                items: items,
                message: Self.message(of: result)
            )
        }
    }

    /// 删一个环境变量。
    func unsetEnvironmentVariable(key: String) {
        let settings = self.settings
        self.run {
            let result = try settings.unsetEnvironmentVariable(key: key)
            let items = try settings.listEnvironmentVariables()
            return .environment(items: items, message: Self.message(of: result))
        }
    }

    /// 写一个配置项。
    func setConfiguration() {
        let key = self.configurationKey.trimmingCharacters(in: .whitespaces)
        let value = self.configurationValue
        let settings = self.settings
        self.run {
            let result = try settings.setConfiguration(key: key, value: value)
            let items = try settings.listConfiguration()
            return .configuration(items: items, message: Self.message(of: result))
        }
    }

    /// 设置一个决策点的状态。
    func applyDecision() {
        let point = self.decisionPoint
        let state = self.decisionState
        let decisions = self.decisions
        self.run {
            let result = try decisions.setPoint(point, state: state)
            let status = try decisions.status()
            return .decisions(status: status, message: Self.message(of: result))
        }
    }

    // MARK: - 内部实现

    /// 在后台线程跑一个动作，跑完回主线程更新界面。
    ///
    /// 动作抛错时把错误原样变成失败说明：CAO 命令行的错带退出码与 stderr，
    /// 校验错带中文原因，都不吞。
    private func run(_ work: @escaping @Sendable () throws -> Outcome) {
        self.isBusy = true
        self.lastMessage = nil
        self.lastFailure = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let outcome = try work()
                await self?.finish(outcome)
            } catch {
                await self?.fail(error)
            }
        }
    }

    /// 动作成功：更新数据与提示。
    private func finish(_ outcome: Outcome) {
        switch outcome {
        case .environment(let items, let message):
            self.environmentVariables = items
            self.lastMessage = message
        case .configuration(let items, let message):
            self.configurationEntries = items
            self.lastMessage = message
        case .decisions(let status, let message):
            self.decisionStatus = status
            self.lastMessage = message
        }
        self.isBusy = false
    }

    /// 动作失败：把错误原样摆出来。
    private func fail(_ error: Error) {
        self.lastFailure = Self.describe(error)
        self.isBusy = false
        Logger.shared.log(
            .error,
            "systempage.settings.failed",
            L10n.s("The write action on the system page failed: ") + Self.describe(error),
            fields: ["subject": "cao-cli"]
        )
    }

    /// 命令成功后给用户看的一句话：命令原文优先，空了就说「完成」。
    nonisolated private static func message(of result: CAOCLIResult) -> String {
        let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? L10n.s("Done") : text
    }

    /// 把错误翻成人话。
    nonisolated static func describe(_ error: Error) -> String {
        if let cliError = error as? CAOCLIError { return cliError.description }
        if let settingsError = error as? CAOSettingsError { return settingsError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
