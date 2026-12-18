import SwiftUI
import MuseLoopKit

/// 执行与文件页：跑命令、读写文件。
///
/// 命令走 herdr-core 的 machine.exec，文件走 file.read / file.write / file.edit。
/// 输出太长时界面顶部会有一条截断提示，不会悄悄把内容吞掉。
struct ToolboxView: View {
    @ObservedObject var model: ToolboxModel

    // 命令
    @State private var commandLine: String = ""
    @State private var workingDirectory: String = ""
    @State private var machine: String = ""
    @State private var timeoutText: String = ""

    // 文件
    @State private var filePath: String = ""
    @State private var editOld: String = ""
    @State private var editNew: String = ""
    @State private var editedContent: String = ""

    private let palette: BrandPalette

    init(model: ToolboxModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            commandPanel
            commandResult
            filePanel
        }
        .padding(12)
        .background(palette.color(for: .canvas))
        .onChange(of: model.fileContent) { newValue in
            // 读回来的内容直接进编辑器，接着就能改或存。
            editedContent = newValue
        }
    }

    // MARK: - 命令

    private var commandPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L10n.s("Run command"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                Button(L10n.s("Run")) {
                    model.runCommand(
                        commandLine: commandLine,
                        workingDirectory: workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines),
                        machine: machine.trimmingCharacters(in: .whitespacesAndNewlines),
                        timeout: Double(timeoutText.trimmingCharacters(in: .whitespacesAndNewlines))
                    )
                }
                .font(.system(size: 12))
                .disabled(model.isRunningCommand || commandLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            field(L10n.s("Command"), text: $commandLine, placeholder: "ls -la /tmp")
            HStack(spacing: 6) {
                field(L10n.s("Working directory (optional)"), text: $workingDirectory, placeholder: "/tmp")
                field(L10n.s("machine (optional)"), text: $machine, placeholder: L10n.s("Empty means this machine"))
                field(L10n.s("Timeout in seconds (optional)"), text: $timeoutText, placeholder: "60")
            }
            if model.isRunningCommand {
                Text(L10n.s("Running…"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            if let error = model.execErrorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .background(palette.color(for: .white))
    }

    @ViewBuilder
    private var commandResult: some View {
        if let result = model.lastResult {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(L10n.s("Exit code ") + ToolboxModel.exitCodeText(result))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(result.durationMilliseconds.formatted(.number) + L10n.s(" ms"))
                        .font(.system(size: 10))
                        .foregroundColor(palette.color(for: .muted))
                    Spacer()
                }
                // 截断与超时提示：两类都要说出来，不能悄悄吞掉。
                if let notice = model.execNotice {
                    Text(notice)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .brandBlue))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let notice = model.displayTruncationNotice {
                    Text(notice)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .brandBlue))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !model.displayedOutput.isEmpty {
                    outputBlock(L10n.s("Output"), model.displayedOutput)
                }
                if !model.displayedErrorOutput.isEmpty {
                    outputBlock(L10n.s("Error output"), model.displayedErrorOutput)
                }
            }
            .padding(8)
            .background(palette.color(for: .white))
        }
    }

    private func outputBlock(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            ScrollView {
                Text(text)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
        }
    }

    // MARK: - 文件

    private var filePanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L10n.s("File"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                Button(L10n.s("Read #3")) {
                    model.readFile(path: filePath.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                .font(.system(size: 12))
                .disabled(model.isWorkingWithFile || filePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.s("Save")) {
                    model.writeFile(
                        path: filePath.trimmingCharacters(in: .whitespacesAndNewlines),
                        content: editedContent
                    )
                }
                .font(.system(size: 12))
                .disabled(model.isWorkingWithFile || filePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(L10n.s("Replace")) {
                    model.editFile(
                        path: filePath.trimmingCharacters(in: .whitespacesAndNewlines),
                        old: editOld,
                        new: editNew
                    )
                }
                .font(.system(size: 12))
                .disabled(model.isWorkingWithFile || filePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            field(L10n.s("Path"), text: $filePath, placeholder: "/tmp/notes.txt")
            HStack(spacing: 6) {
                field(L10n.s("Replaced text"), text: $editOld, placeholder: "old")
                field(L10n.s("New text"), text: $editNew, placeholder: "new")
            }
            Text(L10n.s("File content (") + String(model.fileLineCount) + L10n.s(" lines)"))
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            TextEditor(text: $editedContent)
                .font(.system(size: 11, design: .monospaced))
                .frame(minHeight: 110)
                .border(Color.gray.opacity(0.3))
            if let message = model.fileMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }
            if let error = model.fileErrorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .background(palette.color(for: .white))
    }

    /// 一个带占位提示的输入框。
    private func field(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(palette.color(for: .muted))
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
        }
        .frame(maxWidth: .infinity)
    }
}
