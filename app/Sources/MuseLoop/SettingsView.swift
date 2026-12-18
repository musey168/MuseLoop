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
                appearanceSection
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
            Text("设置")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(palette.color(for: .ink))
            Text("改 CAO 发现 agent、记忆与技能的目录。保存后 CAO 立刻按新配置工作。")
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

    // MARK: - 外观

    /// 明暗偏好与命名主题（票 #56 的设计底座）。
    private var appearanceSection: some View {
        AppearanceSection()
    }

    // MARK: - agent 目录

    private var agentSection: some View {
        section("agent 目录", "CAO 在这些目录里扫描 agent profile。停用的目录只是跳过扫描，不会被删掉。") {
            ForEach(model.providers, id: \.self) { provider in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(provider)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(palette.color(for: .ink))
                        .frame(width: 110, alignment: .leading)
                    TextField(
                        "目录绝对路径",
                        text: Binding(
                            get: { model.providerDirInputs[provider] ?? "" },
                            set: { model.providerDirInputs[provider] = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    Toggle(
                        "停用",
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
                title: "额外目录",
                dirs: model.agentDirs.extraDirs,
                input: $model.agentExtraDirInput,
                placeholder: "/path/to/agent-profiles",
                disabledDirs: model.agentDirs.disabledDirs,
                onToggleDisabled: { model.toggleDisabled($0) },
                onRemove: { model.removeAgentExtraDir($0) }
            )

            saveButton("保存 agent 目录") { model.saveAgentDirs() }
        }
    }

    // MARK: - 记忆目录

    private var memorySection: some View {
        section("记忆目录", "CAO 的记忆数据目录由 CAO 主目录决定（运行时改不了）；这里改的是记忆库目录与记忆开关。") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("记忆库目录")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .frame(width: 110, alignment: .leading)
                TextField("留空表示不用记忆库", text: $model.vaultRootInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("记忆数据目录")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .frame(width: 110, alignment: .leading)
                Text(model.memoryDirectory.memoryRoot)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
            }
            Toggle("记忆总开关", isOn: $model.memoryEnabledInput)
                .font(.system(size: 11))
            Toggle("workflow 自学习", isOn: $model.learningEnabledInput)
                .font(.system(size: 11))
            HStack(spacing: 8) {
                saveButton("保存记忆目录") { model.saveMemoryDirectory() }
                saveButton("保存记忆开关") { model.saveMemorySwitches() }
            }
        }
    }

    // MARK: - 技能目录

    private var skillSection: some View {
        section("技能目录", "CAO 从这些目录里加载技能。全局技能目录由服务端固定，只能看不能改。") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("全局技能目录")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(palette.color(for: .ink))
                    .frame(width: 110, alignment: .leading)
                Text(model.skillDirs.skillsDir)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(palette.color(for: .muted))
                    .textSelection(.enabled)
            }
            dirList(
                title: "额外目录",
                dirs: model.skillDirs.extraDirs,
                input: $model.skillExtraDirInput,
                placeholder: "/path/to/skills",
                onRemove: { model.removeSkillExtraDir($0) }
            )
            saveButton("保存技能目录") { model.saveSkillDirs() }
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
                Text("（没有）")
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
                        Toggle(
                            "停用",
                            isOn: Binding(
                                get: { disabledDirs.contains(dir) },
                                set: { _ in onToggleDisabled(dir) }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                    }
                    Button("移除") { onRemove(dir) }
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
            Text(model.isSaving ? "保存中…" : title)
                .font(.system(size: 11))
        }
        .disabled(model.isSaving)
    }
}
