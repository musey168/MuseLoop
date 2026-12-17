import Foundation

/// `cao` 命令跑失败时抛出的错误。
///
/// 关键点：退出码与 stderr 一并带着，调用方不需要再猜哪里错了。
/// `operationError` 是同一件事的日志版本：四件套齐全，可以直接写进日志。
public struct CAOCLIError: Error, CustomStringConvertible, Sendable {
    /// 跑的是哪条命令。
    public let command: CAOCLICommand
    /// 进程退出码。
    public let exitCode: Int32
    /// 标准输出原文（失败时也可能有一部分输出，仍然留着）。
    public let stdout: String
    /// 标准错误原文。
    public let stderr: String
    /// 同一件事的 OperationError 版本。
    public let operationError: OperationError

    public init(command: CAOCLICommand, exitCode: Int32, stdout: String, stderr: String) {
        self.command = command
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        let stderrText = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let cause = "退出码 " + String(exitCode)
            + (stderrText.isEmpty ? "，stderr 为空" : "，stderr：" + stderrText)
        self.operationError = OperationError(
            location: command.displayCommand,
            usage: "命令在终端里能跑通时退出码为 0；失败时 stderr 会有原因",
            nextStep: "按 stderr 的说明修正后再跑一次；若命令本身不存在，用 cao --help 看可用命令",
            cause: cause
        )
    }

    public var description: String {
        let stderrText = self.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let stdoutText = self.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        // 失败原因不一定在 stderr：cao 有些命令把理由打到 stdout
        // （例如 "error: Terminal deadbeef not found"）。stderr 为空时用 stdout 兜底，
        // 两边都有就都摆出来——失败原因不许被吞掉。
        var detail = stderrText
        if !stdoutText.isEmpty && !stderrText.contains(stdoutText) {
            detail = detail.isEmpty ? stdoutText : detail + "\n" + stdoutText
        }
        if detail.isEmpty {
            detail = "（命令没有输出任何信息）"
        }
        return self.command.displayCommand + " 失败（退出码 " + String(self.exitCode) + "）：" + detail
    }
}
