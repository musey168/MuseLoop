import SwiftUI
import MuseLoopKit

/// 新建 CAO session 的界面：选 profile、provider、模型，填 session 名与工作目录。
///
/// 结构照 CAO Web UI 2.5.5 的建会话表单，但只留本票要的三项选择与两个可选输入。
struct NewSessionView: View {
    @ObservedObject var model: NewSessionModel
    /// 建成功后的回调：外层据此刷新列表。
    var onCreated: (CAOCreatedSession) -> Void = { _ in }

    private let palette: BrandPalette
    @Environment(\.dismiss) private var dismiss

    init(model: NewSessionModel, palette: BrandPalette? = nil, onCreated: @escaping (CAOCreatedSession) -> Void = { _ in }) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.onCreated = onCreated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("新建 CAO session")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            pickerRow(title: "Profile") {
                Picker("", selection: $model.selectedProfile) {
                    ForEach(model.profiles) { profile in
                        Text(profile.name).tag(profile.name)
                    }
                }
                .labelsHidden()
            }

            pickerRow(title: "Provider") {
                Picker("", selection: $model.selectedProvider) {
                    ForEach(model.providers) { provider in
                        Text(provider.name + (provider.installed ? "" : "（未安装）")).tag(provider.name)
                    }
                }
                .labelsHidden()
            }

            pickerRow(title: "模型") {
                Picker("", selection: $model.selectedModel) {
                    ForEach(model.modelOptions, id: \.self) { option in
                        Text(option.isEmpty ? "用 provider 默认" : option).tag(option)
                    }
                }
                .labelsHidden()
            }

            fieldRow(title: "其他模型名（可留空）") {
                TextField("留空就用 profile 或 provider 的默认模型", text: $model.customModel)
                    .textFieldStyle(.roundedBorder)
            }

            fieldRow(title: "session 名（可留空）") {
                TextField("留空由 CAO 生成", text: $model.sessionName)
                    .textFieldStyle(.roundedBorder)
            }

            fieldRow(title: "工作目录（可留空）") {
                TextField("留空沿用 CAO 默认", text: $model.workingDirectory)
                    .textFieldStyle(.roundedBorder)
            }

            if let error = model.errorMessage {
                VStack(alignment: .leading, spacing: 2) {
                    Text("建不出来")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let created = model.createdSession {
                Text("建好了：session " + created.sessionName + "，terminal " + String(created.terminalID.prefix(8)))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }

            Spacer()

            HStack {
                Button("取消") {
                    model.reset()
                    dismiss()
                }
                .font(.system(size: 12))
                Spacer()
                Button(model.isCreating ? "正在建…" : "建") {
                    model.create()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(!model.canCreate)
            }
        }
        .padding(14)
        .frame(width: 460)
        .background(palette.color(for: .canvas))
        .onAppear {
            model.load()
        }
        .onChange(of: model.selectedProfile) { _ in
            model.refreshModelOptions()
        }
    }

    /// 一行带标题的选择控件。
    private func pickerRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
                .frame(width: 110, alignment: .leading)
            content()
        }
    }

    /// 一行带标题的输入框。
    private func fieldRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
                .frame(width: 110, alignment: .leading)
            content()
        }
    }
}
