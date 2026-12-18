import Foundation
import Combine
import MuseLoopKit

/// 系统页里「fleet」分区（远端多节点 worker）的状态。
///
/// 数据源是真起 `cao worker` / `cao fleet` 子进程。
/// fleet broker 没配时命令会失败：退出码与 stderr 原文都摆到界面上，不吞错。
/// 释放 worker 是危险操作：先落到 `pendingOperation` 等用户确认。
@MainActor
final class FleetWorkerModel: ObservableObject {
    /// 一个待确认的危险操作。
    struct PendingOperation: Identifiable, Equatable {
        /// 确认后要跑的那条命令的说明。
        let plan: CAOOperationPlan
        /// 是释放一个 worker，还是释放整个 fleet。
        let kind: Kind

        enum Kind: Equatable {
            case releaseWorker(String)
            case shutdownFleet
        }

        var id: String { self.plan.command.id }
    }

    /// fleet 总体状态原文。
    @Published private(set) var fleetStatusText: String = ""
    /// worker 列表。
    @Published private(set) var workers: [CAOWorkerSummary] = []
    /// 要看的 worker ID。
    @Published var workerID: String = ""
    /// 要发给 worker 的消息。
    @Published var message: String = ""
    /// 详情原文（状态 / session / 日志）。
    @Published private(set) var detail: String = ""
    /// 待确认的危险操作。
    @Published private(set) var pendingOperation: PendingOperation?
    /// 是不是正在跑命令。
    @Published private(set) var isBusy = false
    /// 最近一次成功的结果说明。
    @Published private(set) var lastMessage: String?
    /// 最近一次失败的说明（带退出码与 stderr）。
    @Published private(set) var lastFailure: String?

    private let operations: CAOWorkerOperations

    init(operations: CAOWorkerOperations = CAOWorkerOperations()) {
        self.operations = operations
    }

    // MARK: - 读

    /// 读 fleet 总体状态。
    func refreshFleetStatus() {
        let operations = self.operations
        self.run {
            let result = try operations.fleetStatus()
            return Outcome(message: Self.message(of: result), detail: result.stdout, fleetStatus: result.stdout)
        }
    }

    /// 读 worker 列表。
    func refreshWorkers() {
        let operations = self.operations
        self.run {
            let workers = try operations.listWorkers()
            return Outcome(
                message: L10n.s("Read  #2") + L10n.plural(workers.count, "%d worker", "%d workers"),
                detail: nil,
                workers: workers
            )
        }
    }

    /// 读一个 worker 的状态。
    func loadWorkerStatus() {
        let workerID = self.workerID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workerID.isEmpty else {
            self.lastFailure = L10n.s("Enter a worker ID first")
            return
        }
        let operations = self.operations
        self.run {
            let result = try operations.workerStatus(workerID: workerID)
            return Outcome(message: L10n.s("Read the worker status"), detail: result.stdout, fleetStatus: nil)
        }
    }

    /// 读一个 worker 里的 session 与 terminal。
    func loadWorkerSessions() {
        let workerID = self.workerID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workerID.isEmpty else {
            self.lastFailure = L10n.s("Enter a worker ID first")
            return
        }
        let operations = self.operations
        self.run {
            let result = try operations.workerSessions(workerID: workerID)
            return Outcome(message: L10n.s("Read the session inside the worker"), detail: result.stdout, fleetStatus: nil)
        }
    }

    /// 读一个 worker 的容器日志。
    func loadWorkerLogs() {
        let workerID = self.workerID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workerID.isEmpty else {
            self.lastFailure = L10n.s("Enter a worker ID first")
            return
        }
        let operations = self.operations
        self.run {
            let result = try operations.workerLogs(workerID: workerID)
            return Outcome(message: L10n.s("Read the worker log"), detail: result.stdout, fleetStatus: nil)
        }
    }

    // MARK: - 写

    /// 给一个 worker 的 agent 发消息并等它回话。
    func sendMessage() {
        let workerID = self.workerID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workerID.isEmpty else {
            self.lastFailure = L10n.s("Enter a worker ID first")
            return
        }
        let message = self.message
        let operations = self.operations
        self.run {
            let result = try operations.send(workerID: workerID, message: message)
            return Outcome(message: Self.message(of: result), detail: result.stdout, fleetStatus: nil)
        }
    }

    /// 请求释放一个 worker：只生成计划，等用户确认，不发命令。
    func requestReleaseWorker() {
        let workerID = self.workerID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !workerID.isEmpty else {
            self.lastFailure = L10n.s("Enter a worker ID first")
            return
        }
        self.pendingOperation = PendingOperation(
            plan: self.operations.releasePlan(workerID: workerID),
            kind: .releaseWorker(workerID)
        )
    }

    /// 请求释放 fleet 里的全部 worker：只生成计划，等用户确认，不发命令。
    func requestShutdownFleet() {
        self.pendingOperation = PendingOperation(
            plan: self.operations.fleetShutdownPlan(),
            kind: .shutdownFleet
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
            case .releaseWorker(let workerID):
                result = try operations.release(workerID: workerID, confirmed: true)
            case .shutdownFleet:
                result = try operations.shutdownFleet(confirmed: true)
            }
            return Outcome(message: Self.message(of: result), detail: result.stdout, fleetStatus: nil)
        }
    }

    // MARK: - 内部实现

    /// 一次动作的结果。
    private struct Outcome {
        let message: String
        let detail: String?
        let workers: [CAOWorkerSummary]?
        let fleetStatus: String?

        init(
            message: String,
            detail: String?,
            workers: [CAOWorkerSummary]? = nil,
            fleetStatus: String? = nil
        ) {
            self.message = message
            self.detail = detail
            self.workers = workers
            self.fleetStatus = fleetStatus
        }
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
        if let workers = outcome.workers {
            self.workers = workers
        }
        if let fleetStatus = outcome.fleetStatus {
            self.fleetStatusText = fleetStatus
        }
        if let detail = outcome.detail {
            self.detail = detail
        }
        self.lastMessage = outcome.message
        self.isBusy = false
    }

    private func fail(_ error: Error) {
        self.lastFailure = Self.describe(error)
        self.isBusy = false
        Logger.shared.log(
            .error,
            "systempage.fleet.failed",
            L10n.s("The fleet action on the system page failed: ") + Self.describe(error),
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
