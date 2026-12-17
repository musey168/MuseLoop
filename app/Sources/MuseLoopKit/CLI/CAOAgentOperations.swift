import Foundation

/// 系统页里「shell 编排」的操作层。
///
/// 这组能力是 `cao agent`：从命令行直接编排别的 agent
/// （派活、交接、发消息、查状态、查回执、中断）。
/// 没有 HTTP 路由，只能起子进程；命令失败时退出码与 stderr 原文带回来。
public struct CAOAgentOperations: Sendable {
    /// 子进程运行器。
    public var runner: CAOCLIRunner

    public init(runner: CAOCLIRunner = CAOCLIRunner()) {
        self.runner = runner
    }

    // MARK: - 派活与交接

    /// 派活：把任务交给一个 worker，不等它做完。
    @discardableResult
    public func assign(
        profile: String,
        message: String,
        workingDirectory: String? = nil,
        useWorktree: Bool = false
    ) throws -> CAOCLIResult {
        let name = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw CAOOperationError.invalidArgument("派活要先选一个 profile")
        }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw CAOOperationError.invalidArgument("派活的任务内容不能为空")
        }
        var arguments = ["agent", "assign", name, text]
        if let directory = workingDirectory, !directory.isEmpty {
            arguments.append(contentsOf: ["--working-directory", directory])
        }
        if useWorktree {
            arguments.append("--use-worktree")
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "agent.assign",
                title: "派活",
                subtitle: "cao " + arguments.joined(separator: " "),
                arguments: arguments,
                isReadOnly: false
            )
        )
    }

    /// 交接：把任务交给一个 worker 并等它做完。
    @discardableResult
    public func handoff(
        profile: String,
        message: String,
        timeout: Int = 600,
        noWait: Bool = false,
        workingDirectory: String? = nil,
        useWorktree: Bool = false
    ) throws -> CAOCLIResult {
        let name = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw CAOOperationError.invalidArgument("交接要先选一个 profile")
        }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw CAOOperationError.invalidArgument("交接的任务内容不能为空")
        }
        var arguments = ["agent", "handoff", name, text, "--timeout", String(timeout)]
        if noWait { arguments.append("--no-wait") }
        if let directory = workingDirectory, !directory.isEmpty {
            arguments.append(contentsOf: ["--working-directory", directory])
        }
        if useWorktree {
            arguments.append("--use-worktree")
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "agent.handoff",
                title: "交接",
                subtitle: "cao " + arguments.joined(separator: " "),
                arguments: arguments,
                isReadOnly: false
            )
        )
    }

    // MARK: - 消息与状态

    /// 给另一个 terminal 的 inbox 发消息。
    @discardableResult
    public func sendMessage(to terminalID: String, message: String) throws -> CAOCLIResult {
        let target = terminalID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            throw CAOOperationError.invalidArgument("发消息要先填收信的 terminal ID")
        }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw CAOOperationError.invalidArgument("消息内容不能为空")
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "agent.send-message",
                title: "给 terminal 发消息",
                subtitle: "cao agent send-message --to " + target,
                arguments: ["agent", "send-message", "--to", target, text],
                isReadOnly: false
            )
        )
    }

    /// 查一个 terminal 当前的状态（只读）。
    public func status(terminalID: String) throws -> CAOCLIResult {
        let target = terminalID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            throw CAOOperationError.invalidArgument("查状态要先填 terminal ID")
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "agent.status",
                title: "terminal 状态",
                subtitle: "cao agent status " + target,
                arguments: ["agent", "status", target]
            )
        )
    }

    /// 看一个 terminal 最近一次回复（只读）。
    public func result(terminalID: String) throws -> CAOCLIResult {
        let target = terminalID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            throw CAOOperationError.invalidArgument("查回执要先填 terminal ID")
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "agent.result",
                title: "terminal 回执",
                subtitle: "cao agent result " + target,
                arguments: ["agent", "result", target]
            )
        )
    }

    /// 中断一个 terminal 当前这一轮（协作式，terminal 还在）。
    @discardableResult
    public func cancel(terminalID: String) throws -> CAOCLIResult {
        let target = terminalID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else {
            throw CAOOperationError.invalidArgument("中断要先填 terminal ID")
        }
        return try self.runner.runChecked(
            CAOCLICommand(
                id: "agent.cancel",
                title: "中断 terminal",
                subtitle: "cao agent cancel " + target,
                arguments: ["agent", "cancel", target],
                isReadOnly: false
            )
        )
    }

    /// 删掉一个 terminal。危险操作：没有确认就不发命令。
    @discardableResult
    public func delete(terminalID: String, confirmed: Bool) throws -> CAOCLIResult {
        let plan = self.deletePlan(terminalID: terminalID)
        try CAOSystemOperations.requireConfirmation(plan, confirmed: confirmed)
        return try self.runner.runChecked(plan.command)
    }

    /// 删掉一个 terminal 的计划。
    public func deletePlan(terminalID: String) -> CAOOperationPlan {
        CAOOperationPlan(
            command: CAOCLICommand(
                id: "agent.delete",
                title: "删掉 terminal",
                subtitle: "cao agent cancel --delete " + terminalID,
                arguments: ["agent", "cancel", "--delete", terminalID],
                isReadOnly: false
            ),
            risk: .destructive,
            warning: "删掉 terminal「" + terminalID + "」：它会被彻底释放，不能再恢复。"
        )
    }
}
