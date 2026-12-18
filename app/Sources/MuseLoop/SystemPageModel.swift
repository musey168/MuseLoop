import Foundation
import Combine
import MuseLoopKit

/// 界面上「系统页」的状态。
///
/// 系统页承载 CAO 命令行独有能力：这些能力在 cao-server 里没有 HTTP 路由，
/// 只能起 cao 子进程跑。状态有四态，每一态都明确，不靠「什么都不画」表达。
enum SystemPageState: Equatable {
    /// 还没跑过命令。
    case idle
    /// 正在跑。
    case running
    /// 跑完了，命令成功。
    case succeeded
    /// 跑完了，命令失败：带着退出码与 stderr 原文。
    case failed(String)

    /// 失败时的说明（成功时为空）。
    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// 界面上「系统页」的数据源。
///
/// 只做一件事：把 cao 子进程的结果与解析结果摆到界面上。
/// 命令跑失败时，退出码与 stderr 原文都保留下来给界面显示，不在这里被吞掉。
@MainActor
final class SystemPageModel: ObservableObject {
    /// 页面上列出的命令。
    @Published private(set) var commands: [CAOCLICommand]
    /// 当前选中的命令。
    @Published private(set) var selectedCommandID: String
    /// 当前状态。
    @Published private(set) var state: SystemPageState = .idle
    /// 最近一次执行结果。
    @Published private(set) var result: CAOCLIResult?
    /// 最近一次输出的解析结果。
    @Published private(set) var parsed: CAOCLIOutputParser.Parsed?

    private let runner: CAOCLIRunner

    init(
        commands: [CAOCLICommand] = CAOCLICommandCatalog.systemPageCommands,
        runner: CAOCLIRunner = CAOCLIRunner()
    ) {
        self.commands = commands
        self.selectedCommandID = commands.first?.id ?? ""
        self.runner = runner
    }

    /// 当前选中的命令。
    var selectedCommand: CAOCLICommand? {
        self.commands.first { $0.id == self.selectedCommandID }
    }

    /// 选中一条命令（不自动跑，避免用户一选中就产生副作用）。
    func select(_ command: CAOCLICommand) {
        self.selectedCommandID = command.id
    }

    /// 跑当前选中的命令。
    func runSelected() {
        guard let command = self.selectedCommand else { return }
        self.run(command)
    }

    /// 跑一条命令。子进程在后台线程起，界面不会被卡住。
    func run(_ command: CAOCLICommand) {
        self.state = .running
        self.result = nil
        self.parsed = nil

        let runner = self.runner
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome: Result<CAOCLIResult, Error>
            do {
                outcome = .success(try runner.run(command))
            } catch {
                outcome = .failure(error)
            }
            DispatchQueue.main.async {
                self?.apply(command: command, outcome: outcome)
            }
        }
    }

    /// 跑完之后的处理：成功给结果与解析结果，失败把退出码与 stderr 摆出来。
    private func apply(command: CAOCLICommand, outcome: Result<CAOCLIResult, Error>) {
        switch outcome {
        case .success(let result):
            self.result = result
            self.parsed = CAOCLIOutputParser.parse(result.stdout)
            if result.succeeded {
                self.state = .succeeded
            } else {
                // 命令跑了但失败：退出码与 stderr 一并显示。
                self.state = .failed(result.failureSummary)
                Logger.shared.log(
                    .error,
                    "systempage.command.failed",
                    L10n.s("The command on the system page failed: ") + command.displayCommand,
                    fields: [
                        "subject": "cao-cli",
                        "command": command.displayCommand,
                        "exit_code": String(result.exitCode),
                        "stderr_bytes": String(result.stderr.utf8.count)
                    ]
                )
            }
        case .failure(let error):
            let message = Self.describe(error)
            self.state = .failed(message)
            if let operationError = error as? OperationError {
                Logger.shared.failure(operationError, event: "systempage.command.failed", fields: ["subject": "cao-cli"])
            } else {
                Logger.shared.log(
                    .error,
                    "systempage.command.failed",
                    L10n.s("The command on the system page cannot run: ") + message,
                    fields: ["subject": "cao-cli"]
                )
            }
        }
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let cliError = error as? CAOCLIError { return cliError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
