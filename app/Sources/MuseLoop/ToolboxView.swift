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
                Text("执行命令")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                Button("执行") {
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
            field("命令", text: $commandLine, placeholder: "ls -la /tmp")
            HStack(spacing: 6) {
                field("工作目录（可选）", text: $workingDirectory, placeholder: "/tmp")
                field("machine（可选）", text: $machine, placeholder: "留空就是本机")
                field("超时秒数（可选）", text: $timeoutText, placeholder: "60")
            }
            if model.isRunningCommand {
                Text("正在跑…")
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
                    Text("退出码 " + ToolboxModel.exitCodeText(result))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(String(result.durationMilliseconds) + " 毫秒")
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
                    outputBlock("输出", model.displayedOutput)
                }
                if !model.displayedErrorOutput.isEmpty {
                    outputBlock("错误输出", model.displayedErrorOutput)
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
                Text("文件")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Spacer()
                Button("读取") {
                    model.readFile(path: filePath.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                .font(.system(size: 12))
                .disabled(model.isWorkingWithFile || filePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("保存") {
                    model.writeFile(
                        path: filePath.trimmingCharacters(in: .whitespacesAndNewlines),
                        content: editedContent
                    )
                }
                .font(.system(size: 12))
                .disabled(model.isWorkingWithFile || filePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("替换") {
                    model.editFile(
                        path: filePath.trimmingCharacters(in: .whitespacesAndNewlines),
                        old: editOld,
                        new: editNew
                    )
                }
                .font(.system(size: 12))
                .disabled(model.isWorkingWithFile || filePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            field("路径", text: $filePath, placeholder: "/tmp/notes.txt")
            HStack(spacing: 6) {
                field("替换的原文", text: $editOld, placeholder: "old")
                field("换上的新文", text: $editNew, placeholder: "new")
            }
            Text("文件内容（" + String(model.fileLineCount) + " 行）")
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
