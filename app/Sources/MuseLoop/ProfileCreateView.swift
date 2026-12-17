import SwiftUI
import MuseLoopKit

/// 新建 profile 的弹窗：填名字、说明与正文，App 按 CAO 的文档形状拼出 frontmatter。
struct ProfileCreateView: View {
    @ObservedObject var model: ProfileCreateModel
    private let palette: BrandPalette
    /// 建成功后的回调：外层据此刷新列表。
    var onCreated: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss

    init(
        model: ProfileCreateModel,
        palette: BrandPalette? = nil,
        onCreated: @escaping (String) -> Void = { _ in }
    ) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        self.onCreated = onCreated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("新建 profile")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            fieldRow(title: "profile 名") {
                TextField("字母、数字、下划线与短横线", text: $model.name)
                    .textFieldStyle(.roundedBorder)
            }
            if !model.name.isEmpty && !model.isNameValid {
                Text("这个名字 CAO 不认：只能用字母、数字、下划线与短横线，最长 64 个字符。")
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }

            fieldRow(title: "说明（可留空）") {
                TextField("一句话说明这个 profile 干什么", text: $model.description)
                    .textFieldStyle(.roundedBorder)
            }

            fieldRow(title: "正文（可留空）") {
                TextField("系统提示词", text: $model.prompt, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...8)
            }

            Text("要写进 CAO 的文档")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            ScrollView {
                Text(model.document)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(palette.color(for: .ink))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 140)
            .background(palette.color(for: .white))

            if let error = model.errorMessage {
                VStack(alignment: .leading, spacing: 2) {
                    Text("没建成")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(palette.color(for: .muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let created = model.createdName {
                Text("建好了：" + created)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .brandBlue))
            }

            Spacer()

            HStack {
                Button("取消") {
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
        .frame(width: 520)
        .background(palette.color(for: .canvas))
        .onAppear {
            // 建成功由模型回调：这时才收起弹窗并通知外层刷新列表。
            model.onCreated = { name in
                onCreated(name)
                dismiss()
            }
        }
    }

    /// 一行带标题的输入框。
    private func fieldRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(palette.color(for: .muted))
                .frame(width: 130, alignment: .leading)
            content()
        }
    }
}
