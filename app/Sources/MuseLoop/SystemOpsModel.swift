import Foundation
import Combine
import MuseLoopKit

/// 系统页里「信息」与「运维」两块的状态。
///
/// 数据源是真起 `cao` 子进程的操作层（`CAOSystemOperations`）。
/// 关停、初始化、更新是危险操作：先落到 `pendingOperation` 里等用户确认，
/// 确认之后才真的发命令。
@MainActor
final class SystemOpsModel: ObservableObject {
    /// 关停的范围。
    enum ShutdownTarget: String, CaseIterable, Identifiable {
        /// 全部 CAO session。
        case all
        /// 指定的 CAO session。
        case session

        var id: String { self.rawValue }

        var title: String {
            switch self {
            case .all: return L10n.s("All sessions")
            case .session: return L10n.s("Specify session")
            }
        }
    }

    /// 一个待确认的危险操作。
    struct PendingOperation: Identifiable, Equatable {
        /// 确认后要跑的那条命令的说明。
        let plan: CAOOperationPlan
        /// 具体是哪件事。
        let kind: Kind

        enum Kind: Equatable {
            case shutdown(CAOShutdownScope)
            case initializeDatabase
            case update
        }

        var id: String { self.plan.command.id }
    }

    // MARK: - 状态

    /// 读到的编排信息。
    @Published private(set) var info: CAOInfo?
    /// 关停范围（全部 / 指定）。
    @Published var shutdownTarget: ShutdownTarget = .all
    /// 指定 session 的名字。
    @Published var shutdownSessionName: String = ""
    /// 待确认的危险操作：界面上弹确认框。
    @Published private(set) var pendingOperation: PendingOperation?
    /// 是不是正在跑命令。
    @Published private(set) var isBusy = false
    /// 最近一次成功的结果说明。
    @Published private(set) var lastMessage: String?
    /// 最近一次失败的说明（带退出码与 stderr）。
    @Published private(set) var lastFailure: String?

    private let operations: CAOSystemOperations

    init(operations: CAOSystemOperations = CAOSystemOperations()) {
        self.operations = operations
    }

    // MARK: - 信息

    /// 读当前编排信息。
    func refreshInfo() {
        let operations = self.operations
        self.run {
            let info = try operations.info()
            return (message: L10n.s("Read the orchestration info"), failure: nil, info: info)
        }
    }

    // MARK: - 危险操作

    /// 请求关停：只生成计划，等用户确认，不发命令。
    func requestShutdown() {
        let scope: CAOShutdownScope
        switch self.shutdownTarget {
        case .all:
            scope = .all
        case .session:
            let name = self.shutdownSessionName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                self.lastFailure = L10n.s("Fill in the CAO session name before specifying a session")
                return
            }
            scope = .session(name)
        }
        self.pendingOperation = PendingOperation(
            plan: self.operations.shutdownPlan(scope: scope),
            kind: .shutdown(scope)
        )
    }

    /// 请求初始化：只生成计划，等用户确认，不发命令。
    func requestInitialize() {
        self.pendingOperation = PendingOperation(
            plan: self.operations.initializePlan(),
            kind: .initializeDatabase
        )
    }

    /// 请求更新：只生成计划，等用户确认，不发命令。
    func requestUpdate() {
        self.pendingOperation = PendingOperation(
            plan: self.operations.updatePlan(),
            kind: .update
        )
    }

    /// 取消待确认的操作。
    func cancelPending() {
        self.pendingOperation = nil
    }

    /// 确认待确认的操作：真的发命令。
    func confirmPending() {
        guard let pending = self.pendingOperation else { return }
        self.pendingOperation = nil
        let operations = self.operations
        self.run {
            let result: CAOCLIResult
            switch pending.kind {
            case .shutdown(let scope):
                result = try operations.shutdown(scope: scope, confirmed: true)
            case .initializeDatabase:
                result = try operations.initializeDatabase(confirmed: true)
            case .update:
                result = try operations.update(confirmed: true)
            }
            return (message: Self.message(of: result), failure: nil, info: nil)
        }
    }

    // MARK: - 内部实现

    /// 在后台线程跑一个动作，跑完回主线程更新界面。
    private func run(_ work: @escaping @Sendable () throws -> (message: String, failure: String?, info: CAOInfo?)) {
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

    private func finish(_ outcome: (message: String, failure: String?, info: CAOInfo?)) {
        if let info = outcome.info {
            self.info = info
        }
        self.lastMessage = outcome.message
        self.lastFailure = outcome.failure
        self.isBusy = false
    }

    private func fail(_ error: Error) {
        self.lastFailure = Self.describe(error)
        self.isBusy = false
        Logger.shared.log(
            .error,
            "systempage.ops.failed",
            L10n.s("The operations action on the system page failed: ") + Self.describe(error),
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
        if let operationError = error as? CAOOperationError { return operationError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
