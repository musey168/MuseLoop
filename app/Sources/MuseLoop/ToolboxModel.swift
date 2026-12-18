import Foundation
import Combine
import MuseLoopKit

/// 界面上「执行与文件」页的数据源。
///
/// 两件事：
/// - 跑命令（herdr-core 的 machine.exec）：拿输出、退出码，输出太长时给出截断提示；
/// - 读写文件（herdr-core 的 file.read / file.write / file.edit）。
///
/// 失败时原因原样给界面：herdr-core 的错误分类（not_found / edit_failed / io …）
/// 由 HCError 翻译成人话。
@MainActor
final class ToolboxModel: ObservableObject {
    /// 界面上最多显示多少输出字符。
    let outputPolicy = HCOutputPolicy()

    // MARK: - 命令

    /// 最近一次跑命令的结果。
    @Published private(set) var lastResult: HCExecResult?
    /// 最近一次跑命令的提示（超时、截断）。
    @Published private(set) var execNotice: String?
    /// 最近一次跑命令失败的原因。
    @Published private(set) var execErrorMessage: String?
    /// 正在跑命令。
    @Published private(set) var isRunningCommand = false

    // MARK: - 文件

    /// 当前文件的内容（编辑器里的文字）。
    @Published private(set) var fileContent: String = ""
    /// 当前文件一共多少行。
    @Published private(set) var fileLineCount: Int = 0
    /// 最近一次文件操作成功的结果说明。
    @Published private(set) var fileMessage: String?
    /// 最近一次文件操作失败的原因。
    @Published private(set) var fileErrorMessage: String?
    /// 正在做文件操作。
    @Published private(set) var isWorkingWithFile = false

    private let client: HCClient

    init(client: HCClient = HCClient.fromEnvironment()) {
        self.client = client
    }

    // MARK: - 命令

    /// 跑一条命令。
    ///
    /// - Parameters:
    ///   - commandLine: 一整行 shell 命令。
    ///   - workingDirectory: 工作目录（空表示用 core 那台机器的默认目录）。
    ///   - machine: 在哪台 machine 上跑（空表示本机）。
    ///   - timeout: 超过多少秒掐掉（空表示用 hc 的默认 60 秒）。
    func runCommand(
        commandLine: String,
        workingDirectory: String,
        machine: String,
        timeout: Double?
    ) {
        let line = commandLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else {
            execErrorMessage = L10n.s("There is no command to run.")
            return
        }
        guard !isRunningCommand else { return }
        isRunningCommand = true
        execNotice = nil
        execErrorMessage = nil

        let request = HCExecRequest(
            line: line,
            cwd: workingDirectory.isEmpty ? nil : workingDirectory,
            machine: machine.isEmpty ? nil : machine,
            timeout: timeout
        )
        let client = self.client
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try client.exec(request)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isRunningCommand = false
                    self.lastResult = result
                    self.execNotice = result.timeoutNotice ?? result.truncationNotice
                    Logger.shared.log(
                        .info,
                        "exec.finished",
                        L10n.s("The command finished: exit code ") + Self.exitCodeText(result),
                        fields: [
                            "subject": "herdr-core",
                            "exit_code": Self.exitCodeText(result),
                            "truncated": result.truncated ? "1" : "0"
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isRunningCommand = false
                    let text = Self.describe(error)
                    self.execErrorMessage = text
                    Logger.shared.log(
                        .error,
                        "exec.failed",
                        L10n.s("The command failed: ") + text,
                        fields: ["subject": "herdr-core"]
                    )
                }
            }
        }
    }

    /// 界面上显示的输出（按上限截过）。
    var displayedOutput: String {
        outputPolicy.clip(lastResult?.standardOutput ?? "").text
    }

    /// 界面上显示的错误输出（按上限截过）。
    var displayedErrorOutput: String {
        outputPolicy.clip(lastResult?.standardError ?? "").text
    }

    /// 输出被显示层截断时的提示。
    var displayTruncationNotice: String? {
        guard let result = lastResult else { return nil }
        let outputNotice = outputPolicy.clip(result.standardOutput).notice
        let errorNotice = outputPolicy.clip(result.standardError).notice
        return outputNotice ?? errorNotice
    }

    // MARK: - 文件

    /// 读一个文件。
    func readFile(path: String) {
        let clean = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            fileErrorMessage = L10n.s("No file path was provided.")
            return
        }
        performFile(action: "read") { [client] in
            let result = try client.fileRead(path: clean)
            return FileAction(
                message: L10n.s("Read ") + clean + L10n.s("(") + String(result.lineCount) + L10n.s(" lines)"),
                content: result.text,
                lineCount: result.lineCount
            )
        }
    }

    /// 写一个文件（整体覆盖，缺目录会建）。
    func writeFile(path: String, content: String) {
        let clean = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            fileErrorMessage = L10n.s("No file path was provided.")
            return
        }
        performFile(action: "write") { [client] in
            let result = try client.fileWrite(path: clean, content: content)
            return FileAction(message: L10n.s("Wrote ") + result.path + L10n.s("(") + result.bytes.formatted(.number) + L10n.s(" bytes)"))
        }
    }

    /// 改一个文件里的一段文字（old 必须唯一命中）。
    func editFile(path: String, old: String, new: String) {
        let clean = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            fileErrorMessage = L10n.s("No file path was provided.")
            return
        }
        guard !old.isEmpty else {
            fileErrorMessage = L10n.s("No original text to replace was given.")
            return
        }
        performFile(action: "edit") { [client] in
            let result = try client.fileEdit(path: clean, edits: [HCFileEdit(old: old, new: new)])
            return FileAction(message: L10n.s("Changed ") + result.path + L10n.s("(") + result.bytes.formatted(.number) + L10n.s(" bytes)"))
        }
    }

    // MARK: - 内部实现

    /// 一次文件操作的结果：给界面看的话，外加可能带回来的文件内容。
    private struct FileAction {
        let message: String
        var content: String?
        var lineCount: Int?
    }

    /// 跑一个文件操作：成功给结果说明，失败把原因写进 fileErrorMessage。
    private func performFile(action: String, work: @escaping () throws -> FileAction) {
        guard !isWorkingWithFile else { return }
        isWorkingWithFile = true
        fileMessage = nil
        fileErrorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try work()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isWorkingWithFile = false
                    self.fileMessage = result.message
                    if let content = result.content, let lineCount = result.lineCount {
                        self.applyFileContent(content, lineCount: lineCount)
                    }
                    Logger.shared.log(
                        .info,
                        "file." + action + ".done",
                        result.message,
                        fields: ["subject": "herdr-core", "action": action]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isWorkingWithFile = false
                    let text = Self.describe(error)
                    self.fileErrorMessage = text
                    Logger.shared.log(
                        .error,
                        "file." + action + ".failed",
                        L10n.s("The file operation failed: ") + text,
                        fields: ["subject": "herdr-core", "action": action]
                    )
                }
            }
        }
    }

    /// 把读到的内容放到编辑器里（行数也跟着更新）。
    private func applyFileContent(_ text: String, lineCount: Int) {
        fileContent = text
        fileLineCount = lineCount
    }

    /// 退出码的显示文本。
    static func exitCodeText(_ result: HCExecResult) -> String {
        if result.timedOut { return L10n.s("Timed out") }
        if let code = result.exitCode { return String(code) }
        if let signal = result.signal { return L10n.s("Signal ") + String(signal) }
        return L10n.s("Unknown")
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let rpcError = error as? HCRPCError { return rpcError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
