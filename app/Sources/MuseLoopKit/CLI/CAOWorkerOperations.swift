import Foundation

/// fleet 里的一个 worker（`cao worker list --json` 的一条）。
public struct CAOWorkerSummary: Sendable, Equatable, Identifiable {
    /// worker 标识。
    public let workerID: String
    /// 租约状态。
    public let state: String
    /// worker 里的 profile。
    public let agentProfile: String?
    /// worker 里的 provider。
    public let provider: String?
    /// 租约存活秒数（原文）。
    public let ageSeconds: String?
    /// 租约结束的原因（没有就空）。
    public let reason: String?

    public var id: String { self.workerID }

    public init(
        workerID: String,
        state: String,
        agentProfile: String? = nil,
        provider: String? = nil,
        ageSeconds: String? = nil,
        reason: String? = nil
    ) {
        self.workerID = workerID
        self.state = state
        self.agentProfile = agentProfile
        self.provider = provider
        self.ageSeconds = ageSeconds
        self.reason = reason
    }
}

/// 系统页里「fleet 与 worker」的操作层。
///
/// 这些能力走 fleet broker（远端多节点 worker），没有本机 HTTP 路由，
/// 只能起 `cao worker` / `cao fleet` 子进程。
/// broker 没配时命令会失败，失败原因（退出码与 stderr）原样带回来。
public struct CAOWorkerOperations: Sendable {
    /// 子进程运行器。
    public var runner: CAOCLIRunner

    public init(runner: CAOCLIRunner = CAOCLIRunner()) {
        self.runner = runner
    }

    // MARK: - fleet

    /// fleet 总体状态（只读）。
    public func fleetStatus() throws -> CAOCLIResult {
        try self.runner.runChecked(
            CAOCLICommand(
                id: "fleet.status",
                title: "fleet 状态",
                subtitle: "cao fleet status",
                arguments: ["fleet", "status"]
            )
        )
    }

    /// fleet 状态（JSON 形态，界面按结构化条目显示）。
    public func fleetStatusJSON() throws -> CAOCLIResult {
        try self.runner.runChecked(
            CAOCLICommand(
                id: "fleet.status.json",
                title: "fleet 状态",
                subtitle: "cao fleet status --json",
                arguments: ["fleet", "status", "--json"]
            )
        )
    }

    /// 释放 fleet 里的全部 worker。危险操作：没有确认就不发命令。
    @discardableResult
    public func shutdownFleet(confirmed: Bool) throws -> CAOCLIResult {
        let plan = self.fleetShutdownPlan()
        try CAOSystemOperations.requireConfirmation(plan, confirmed: confirmed)
        return try self.runner.runChecked(plan.command)
    }

    /// 释放 fleet 全部 worker 的计划。
    public func fleetShutdownPlan() -> CAOOperationPlan {
        CAOOperationPlan(
            command: CAOCLICommand(
                id: "fleet.shutdown",
                title: "释放 fleet 全部 worker",
                subtitle: "cao fleet shutdown --yes",
                arguments: ["fleet", "shutdown", "--yes"],
                isReadOnly: false
            ),
            risk: .destructive,
            warning: "释放 fleet 里的全部 worker：这些 worker 与它们跑的 session 会被删掉，不可恢复。"
        )
    }

    // MARK: - worker

    /// worker 列表（只读）。
    public func listWorkers(includeSettled: Bool = false) throws -> [CAOWorkerSummary] {
        var arguments = ["worker", "list", "--json"]
        if includeSettled { arguments.append("--all") }
        let result = try self.runner.runChecked(
            CAOCLICommand(
                id: "worker.list",
                title: "fleet 里的 worker",
                subtitle: "cao " + arguments.joined(separator: " "),
                arguments: arguments
            )
        )
        return try Self.parseWorkers(result.stdout)
    }

    /// 单个 worker 的状态（只读）。
    public func workerStatus(workerID: String) throws -> CAOCLIResult {
        try self.runner.runChecked(
            CAOCLICommand(
                id: "worker.status",
                title: "worker 状态",
                subtitle: "cao worker status " + workerID,
                arguments: ["worker", "status", workerID]
            )
        )
    }

    /// worker 里的 session 与 terminal（只读）。
    public func workerSessions(workerID: String) throws -> CAOCLIResult {
        try self.runner.runChecked(
            CAOCLICommand(
                id: "worker.sessions",
                title: "worker 里的 session",
                subtitle: "cao worker sessions " + workerID,
                arguments: ["worker", "sessions", workerID]
            )
        )
    }

    /// worker 的容器日志（只读）。
    public func workerLogs(workerID: String, tailLines: Int = 200) throws -> CAOCLIResult {
        try self.runner.runChecked(
            CAOCLICommand(
                id: "worker.logs",
                title: "worker 日志",
                subtitle: "cao worker logs " + workerID,
                arguments: ["worker", "logs", workerID, "-n", String(tailLines)]
            )
        )
    }

    /// 给 worker 的 agent 发消息并等它回话。
    @discardableResult
    public func send(workerID: String, message: String, timeout: Int = 300) throws -> CAOCLIResult {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw CAOOperationError.invalidArgument("给 worker 发消息的内容不能为空")
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "worker.send",
                title: "给 worker 发消息",
                subtitle: "cao worker send " + workerID,
                arguments: ["worker", "send", workerID, text, "--timeout", String(timeout)],
                isReadOnly: false
            )
        )
    }

    /// 释放一个 worker。危险操作：没有确认就不发命令。
    @discardableResult
    public func release(workerID: String, confirmed: Bool) throws -> CAOCLIResult {
        let plan = self.releasePlan(workerID: workerID)
        try CAOSystemOperations.requireConfirmation(plan, confirmed: confirmed)
        return try self.runner.runChecked(plan.command)
    }

    /// 释放一个 worker 的计划。
    public func releasePlan(workerID: String) -> CAOOperationPlan {
        CAOOperationPlan(
            command: CAOCLICommand(
                id: "worker.release",
                title: "释放 worker",
                subtitle: "cao worker release " + workerID,
                arguments: ["worker", "release", workerID],
                isReadOnly: false
            ),
            risk: .destructive,
            warning: "释放 worker「" + workerID + "」：它与它跑的 session 会被删掉，不可恢复。"
        )
    }

    // MARK: - 解析

    /// 解析 `cao worker list --json` 的输出。
    ///
    /// 输出是 JSON 数组；解析不了就抛错并说清原因，不编条目。
    public static func parseWorkers(_ stdout: String) throws -> [CAOWorkerSummary] {
        let text = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let array = object as? [Any] else {
            throw CAOOperationError.invalidArgument("worker 列表的输出不是 JSON 数组")
        }
        var items: [CAOWorkerSummary] = []
        for element in array {
            guard let dictionary = element as? [String: Any] else { continue }
            let workerID = (dictionary["worker_id"] as? String) ?? ""
            guard !workerID.isEmpty else { continue }
            items.append(
                CAOWorkerSummary(
                    workerID: workerID,
                    state: (dictionary["state"] as? String) ?? "unknown",
                    agentProfile: dictionary["agent_profile"] as? String,
                    provider: dictionary["provider"] as? String,
                    ageSeconds: dictionary["age_seconds"].map { String(describing: $0) },
                    reason: dictionary["reason"] as? String
                )
            )
        }
        return items
    }
}
