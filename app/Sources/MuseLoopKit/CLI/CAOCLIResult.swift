import Foundation

/// 一次 `cao` 子进程执行的结果。
///
/// 约定：退出码、标准输出、标准错误三样都原样留着。
/// 命令失败时 stderr 与退出码必须能被界面看到，不允许在这里被吞掉。
public struct CAOCLIResult: Sendable, Equatable {
    /// 跑的是哪条命令。
    public let command: CAOCLICommand
    /// 进程退出码。信号终止时是系统给的负值。
    public let exitCode: Int32
    /// 标准输出原文。
    public let stdout: String
    /// 标准错误原文。
    public let stderr: String
    /// 跑了多久（秒）。
    public let duration: TimeInterval

    public init(
        command: CAOCLICommand,
        exitCode: Int32,
        stdout: String,
        stderr: String,
        duration: TimeInterval
    ) {
        self.command = command
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.duration = duration
    }

    /// 命令是不是成功跑完了（退出码 0）。
    public var succeeded: Bool {
        self.exitCode == 0
    }

    /// 失败时给人看的一句话：退出码 + stderr 摘要。
    /// stderr 为空时退回 stdout 摘要，再空就说清楚没有输出。
    public var failureSummary: String {
        let detail = self.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? self.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            : self.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = detail.isEmpty ? "（命令没有输出任何信息）" : detail
        return self.command.displayCommand + " 失败（退出码 " + String(self.exitCode) + "）：\n" + text
    }
}
