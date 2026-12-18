import Foundation
import Combine
import MuseLoopKit

/// 系统页里「shell 编排」分区的状态。
///
/// 数据源是真起 `cao agent` 子进程：在终端里直接编排别的 agent
///（派活、交接、发消息、查状态、查回执、中断）。
/// 删 terminal 是危险操作：先落到 `pendingOperation` 等用户确认。
@MainActor
final class ShellOrchestrationModel: ObservableObject {
    /// 一个待确认的危险操作。
    struct PendingOperation: Identifiable, Equatable {
        /// 确认后要跑的那条命令的说明。
        let plan: CAOOperationPlan
        /// 要删掉的 terminal ID。
        let terminalID: String

        var id: String { self.plan.command.id }
    }

    /// 要用的 profile 名。
    @Published var profile: String = ""
    /// 任务内容。
    @Published var message: String = ""
    /// 要操作的 terminal ID。
    @Published var terminalID: String = ""
    /// 交接等待的秒数。
    @Published var timeoutSeconds: Int = 600
    /// 命令输出原文。
    @Published private(set) var output: String = ""
    /// 待确认的危险操作。
    @Published private(set) var pendingOperation: PendingOperation?
    /// 是不是正在跑命令。
    @Published private(set) var isBusy = false
    /// 最近一次成功的结果说明。
    @Published private(set) var lastMessage: String?
    /// 最近一次失败的说明（带退出码与 stderr）。
    @Published private(set) var lastFailure: String?

    private let operations: CAOAgentOperations

    init(operations: CAOAgentOperations = CAOAgentOperations()) {
        self.operations = operations
    }

    // MARK: - 派活与交接

    /// 派活：把任务交给一个 worker，不等它做完。
    func assign() {
        let profile = self.profile
        let message = self.message
        let operations = self.operations
        self.run {
            let result = try operations.assign(profile: profile, message: message)
            return Outcome(message: Self.message(of: result), output: result.stdout)
        }
    }

    /// 交接：把任务交给一个 worker 并等它做完。
    func handoff() {
        let profile = self.profile
        let message = self.message
        let timeout = self.timeoutSeconds
        let operations = self.operations
        self.run {
            let result = try operations.handoff(profile: profile, message: message, timeout: timeout)
            return Outcome(message: Self.message(of: result), output: result.stdout)
        }
    }

    // MARK: - 消息与状态

    /// 给一个 terminal 的 inbox 发消息。
    func sendMessage() {
        let terminalID = self.terminalID
        let message = self.message
        let operations = self.operations
        self.run {
            let result = try operations.sendMessage(to: terminalID, message: message)
            return Outcome(message: Self.message(of: result), output: result.stdout)
        }
    }

    /// 查一个 terminal 的状态。
    func loadStatus() {
        let terminalID = self.terminalID
        let operations = self.operations
        self.run {
            let result = try operations.status(terminalID: terminalID)
            return Outcome(message: Self.message(of: result), output: result.stdout)
        }
    }

    /// 看一个 terminal 最近一次回复。
    func loadResult() {
        let terminalID = self.terminalID
        let operations = self.operations
        self.run {
            let result = try operations.result(terminalID: terminalID)
            return Outcome(message: Self.message(of: result), output: result.stdout)
        }
    }

    /// 中断一个 terminal 当前这一轮。
    func cancel() {
        let terminalID = self.terminalID
        let operations = self.operations
        self.run {
            let result = try operations.cancel(terminalID: terminalID)
            return Outcome(message: Self.message(of: result), output: result.stdout)
        }
    }

    // MARK: - 危险操作

    /// 请求删掉一个 terminal：只生成计划，等用户确认，不发命令。
    func requestDelete() {
        let terminalID = self.terminalID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !terminalID.isEmpty else {
            self.lastFailure = L10n.s("Enter the terminal ID first")
            return
        }
        self.pendingOperation = PendingOperation(
            plan: self.operations.deletePlan(terminalID: terminalID),
            terminalID: terminalID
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
            let result = try operations.delete(terminalID: pending.terminalID, confirmed: true)
            return Outcome(message: Self.message(of: result), output: result.stdout)
        }
    }

    // MARK: - 内部实现

    /// 一次动作的结果。
    private struct Outcome {
        let message: String
        let output: String
    }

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

    private func finish(_ outcome: Outcome) {
        self.output = outcome.output
        self.lastMessage = outcome.message
        self.isBusy = false
    }

    private func fail(_ error: Error) {
        self.lastFailure = Self.describe(error)
        self.isBusy = false
        Logger.shared.log(
            .error,
            "systempage.orchestration.failed",
            L10n.s("The shell orchestration action on the system page failed: ") + Self.describe(error),
            fields: ["subject": "cao-cli"]
        )
    }

    nonisolated private static func message(of result: CAOCLIResult) -> String {
        let text = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? L10n.s("Done") : text
    }

    nonisolated static func describe(_ error: Error) -> String {
        if let cliError = error as? CAOCLIError { return cliError.description }
        if let operationError = error as? CAOOperationError { return operationError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
