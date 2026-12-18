import SwiftUI
import MuseLoopKit

/// 设置页：改 agent 目录、记忆目录、技能目录。
///
/// 三块分区各自独立保存：保存成功就用服务端返回的值刷新界面，
/// 保存失败把原因（本地校验的话或服务端原文）直接摆在上面。
struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    private let palette: BrandPalette

    init(model: SettingsModel, palette: BrandPalette? = nil) {
        self.model = model
        self.palette = palette ?? (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let message = model.message {
                    messageBanner(message)
                }
                agentSection
                memorySection
                skillSection
            }
            .padding(12)
        }
        .background(palette.color(for: .canvas))
        .onAppear {
            if model.state == .idle {
                model.load()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.s("Settings"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(L10n.s("Change the directories where CAO discovers agents, memory and skills. CAO works with the new configuration right after saving."))
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
        }
    }

    private func messageBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: model.messageIsError ? "exclamationmark.triangle" : "checkmark.circle")
                .foregroundColor(model.messageIsError ? palette.color(for: .ink) : palette.color(for: .brandBlue))
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .ink))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(palette.color(for: .white))
    }

    // MARK: - agent 目录

    private var agentSection: some View {
        section(L10n.s("Agent directories"), L10n.s("CAO scans agent profiles in these directories. A disabled directory is only skipped, never deleted.")) {
            ForEach(model.providers, id: \.self) { provider in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(provider)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .frame(width: 110, alignment: .leading)
                    TextField(L10n.s("Absolute directory path"),
                        text: Binding(
                            get: { model.providerDirInputs[provider] ?? "" },
                            set: { model.providerDirInputs[provider] = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    Toggle(L10n.s("Disable"),
                        isOn: Binding(
                            // 停用状态跟着「已保存的目录」走：输入框里还没保存的改动不算数。
                            get: { model.agentDirs.isDisabled(model.agentDirs.directory(for: provider)) },
                            set: { _ in model.toggleDisabled(model.agentDirs.directory(for: provider)) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                }
            }

            dirList(
                title: L10n.s("Extra directories"),
                dirs: model.agentDirs.extraDirs,
                input: $model.agentExtraDirInput,
                placeholder: "/path/to/agent-profiles",
                disabledDirs: model.agentDirs.disabledDirs,
                onToggleDisabled: { model.toggleDisabled($0) },
                onRemove: { model.removeAgentExtraDir($0) }
            )

            saveButton(L10n.s("Save agent directories")) { model.saveAgentDirs() }
        }
    }

    // MARK: - 记忆目录

    private var memorySection: some View {
        section(L10n.s("Memory directory"), L10n.s("CAO's memory data directory is decided by the CAO home directory (it cannot be changed at runtime); what you change here is the memory store directory and the memory switch.")) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L10n.s("Memory store directory"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .frame(width: 110, alignment: .leading)
                TextField(L10n.s("Empty means no memory store"), text: $model.vaultRootInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L10n.s("Memory data directory"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .frame(width: 110, alignment: .leading)
                Text(model.memoryDirectory.memoryRoot)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
            }
            Toggle(L10n.s("Master memory switch"), isOn: $model.memoryEnabledInput)
                .font(.system(size: 11))
            Toggle(L10n.s("Workflow self-learning"), isOn: $model.learningEnabledInput)
                .font(.system(size: 11))
            HStack(spacing: 8) {
                saveButton(L10n.s("Save the memory directory")) { model.saveMemoryDirectory() }
                saveButton(L10n.s("Save the memory switch")) { model.saveMemorySwitches() }
            }
        }
    }

    // MARK: - 技能目录

    private var skillSection: some View {
        section(L10n.s("Skill directories"), L10n.s("CAO loads skills from these directories. The global skill directory is fixed by the server and is read-only.")) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L10n.s("Global skill directory"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .frame(width: 110, alignment: .leading)
                Text(model.skillDirs.skillsDir)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
            }
            dirList(
                title: L10n.s("Extra directories"),
                dirs: model.skillDirs.extraDirs,
                input: $model.skillExtraDirInput,
                placeholder: "/path/to/skills",
                onRemove: { model.removeSkillExtraDir($0) }
            )
            saveButton(L10n.s("Save skill directories")) { model.saveSkillDirs() }
        }
    }

    // MARK: - 零件

    /// 一个分区。
    private func section<Content: View>(
        _ title: String,
        _ subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundColor(palette.color(for: .muted))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(palette.color(for: .white))
    }

    /// 目录列表（带一个输入框用来加目录）。
    private func dirList(
        title: String,
        dirs: [String],
        input: Binding<String>,
        placeholder: String,
        disabledDirs: [String]? = nil,
        onToggleDisabled: ((String) -> Void)? = nil,
        onRemove: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(palette.color(for: .muted))
            if dirs.isEmpty {
                Text(L10n.s(" (none)"))
                    .font(.system(size: 11))
                    .foregroundColor(palette.color(for: .muted))
            }
            ForEach(dirs, id: \.self) { dir in
                HStack(spacing: 8) {
                    Text(dir)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .textSelection(.enabled)
                    Spacer()
                    if let disabledDirs, let onToggleDisabled {
                        Toggle(L10n.s("Disable"),
                            isOn: Binding(
                                get: { disabledDirs.contains(dir) },
                                set: { _ in onToggleDisabled(dir) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                    }
                    Button(L10n.s("Remove #2")) { onRemove(dir) }
                        .font(.system(size: 11))
                }
            }
            TextField(placeholder, text: input)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
        }
    }

    /// 保存按钮。
    private func saveButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(model.isSaving ? L10n.s("Saving…") : title)
                .font(.system(size: 11))
        }
        .disabled(model.isSaving)
    }
}
