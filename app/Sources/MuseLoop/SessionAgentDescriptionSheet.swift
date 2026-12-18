import SwiftUI
import MuseLoopKit

/// 改单个 agent 的描述（CAO 的 AgentDescription）。
///
/// 界面上要说清两件事：
/// 1. 这个描述说的是**这个 agent 实例**（这个 terminal 现在在干什么）；
/// 2. 它跟 profile 的职责说明（这个角色是干什么的）是两回事，别混。
struct SessionAgentDescriptionSheet: View {
    /// 要改描述的 terminal。
    let terminal: CAOTerminalSummary
    /// 保存失败的说明（人话）。
    let errorMessage: String?
    /// 点保存（nil 表示清空描述）。
    let onSave: (String?) -> Void
    /// 点取消。
    let onCancel: () -> Void

    @State private var draft: String
    @FocusState private var isEditing: Bool

    private let palette: BrandPalette

    init(
        terminal: CAOTerminalSummary,
        errorMessage: String?,
        onSave: @escaping (String?) -> Void,
        onCancel: @escaping () -> Void,
        palette: BrandPalette? = nil
    ) {
        self.terminal = terminal
        self.errorMessage = errorMessage
        self.onSave = onSave
        self.onCancel = onCancel
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        _draft = State(initialValue: terminal.description ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.s("Change agent description"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))

            HStack(spacing: 6) {
                Text(terminal.agentProfile)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                Text(String(terminal.id.prefix(8)))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                Text(L10n.s("profile: ") + terminal.agentProfile)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }

            Text(L10n.s("This is a note about this agent instance (what it is doing now), not the responsibility description of the profile")
                + L10n.s(" (what this role is responsible for). They are separate fields in CAO."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
                .fixedSize(horizontal: false, vertical: true)

            TextField(L10n.s("One-line description"), text: $draft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...3)
                .focused($isEditing)
                .onSubmit(save)

            HStack(spacing: 6) {
                Text(String(CAOAgentDescription.length(of: CAOAgentDescription.normalize(draft)))
                    + " / " + String(CAOAgentDescription.maxLength))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
                if overLimit {
                    Text(L10n.s("Exceeded ") + String(CAOAgentDescription.maxLength) + L10n.s(" characters, cannot be saved"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.color(for: .ink))
                }
                Spacer()
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .ink))
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Spacer()
                Button(L10n.s("Cancel")) {
                    onCancel()
                }
                .font(.system(size: 12))
                Button(L10n.s("Save")) {
                    save()
                }
                .font(.system(size: 12, weight: .semibold))
                .disabled(overLimit)
            }
        }
        .padding(16)
        .frame(width: 460)
        .background(palette.color(for: .canvas))
        .onAppear { isEditing = true }
    }

    /// 归一化之后是不是超长。
    private var overLimit: Bool {
        CAOAgentDescription.length(of: CAOAgentDescription.normalize(draft)) > CAOAgentDescription.maxLength
    }

    /// 保存：空的一律当「清空描述」（服务端用 null 表示清空）。
    private func save() {
        guard !overLimit else { return }
        onSave(CAOAgentDescription.normalize(draft))
    }
}
