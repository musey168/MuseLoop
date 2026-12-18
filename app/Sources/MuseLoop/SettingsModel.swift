import Foundation
import Combine
import MuseLoopKit

/// 设置页的状态机。
enum SettingsPageState: Equatable {
    /// 还没读。
    case idle
    /// 正在读。
    case loading
    /// 读到了。
    case loaded
    /// 读失败：带着人话说明。
    case failed(String)

    /// 失败时的说明。
    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// 设置页的数据源：改 agent 目录、记忆目录、技能目录。
///
/// 约定：
/// - 读回来的值与服务端一致（不做本地猜测），保存后用服务端返回的值刷新界面；
/// - 错误分两种：本地校验（路径不合法）与服务端拒绝（服务端原文照抄），都在界面上说清楚；
/// - 草稿（输入框里的内容）与已保存值分开，用户改到一半不保存不会影响 CAO。
@MainActor
final class SettingsModel: ObservableObject {
    /// 当前状态。
    @Published private(set) var state: SettingsPageState = .idle
    /// 已保存的 agent 目录设置。
    @Published private(set) var agentDirs = CAOAgentDirsSettings(providerDirs: [:], extraDirs: [], disabledDirs: [])
    /// 已保存的技能目录设置。
    @Published private(set) var skillDirs = CAOSkillDirsSettings(skillsDir: "", extraDirs: [])
    /// 已保存的记忆开关。
    @Published private(set) var memory = CAOMemorySettings(enabled: false, learningEnabled: false, settingsReadable: true)
    /// 已保存的记忆目录设置。
    @Published private(set) var memoryDirectory = CAOMemoryDirectorySettings(vaultRoot: "", vaultEnabled: false, managedFolder: "memory", memoryRoot: "")

    /// 每个 provider 的目录草稿。
    @Published var providerDirInputs: [String: String] = [:]
    /// agent 额外目录草稿（输入框里正在打的那一个）。
    @Published var agentExtraDirInput: String = ""
    /// 技能额外目录草稿。
    @Published var skillExtraDirInput: String = ""
    /// 记忆库目录草稿。
    @Published var vaultRootInput: String = ""
    /// 记忆总开关草稿。
    @Published var memoryEnabledInput: Bool = false
    /// 自学习开关草稿。
    @Published var learningEnabledInput: Bool = false

    /// 最近一次操作的提示（成功或失败）。
    @Published private(set) var message: String?
    /// 最近一次操作是失败的吗。
    @Published private(set) var messageIsError: Bool = false
    /// 正在保存（界面上禁用按钮）。
    @Published private(set) var isSaving: Bool = false

    private let settings: CAOSettingsClient

    init(settings: CAOSettingsClient = CAOSettingsClient()) {
        self.settings = settings
    }

    /// provider 名按字典序排好的列表。
    var providers: [String] {
        self.agentDirs.sortedProviders
    }

    /// 读一遍全部设置。
    func load() {
        self.state = .loading
        self.message = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let agentDirs = try self?.settings.fetchAgentDirs()
                let skillDirs = try self?.settings.fetchSkillDirs()
                let memory = try self?.settings.fetchMemory()
                let memoryDirectory = try self?.settings.fetchMemoryDirectory()
                DispatchQueue.main.async {
                    guard let self else { return }
                    guard let agentDirs, let skillDirs, let memory, let memoryDirectory else { return }
                    self.apply(agentDirs: agentDirs, skillDirs: skillDirs, memory: memory, memoryDirectory: memoryDirectory)
                    self.state = .loaded
                }
            } catch {
                DispatchQueue.main.async {
                    self?.state = .failed(CAODirectorySettingsError.describe(error))
                }
            }
        }
    }

    /// 把读到的值填进界面（草稿也一起重置）。
    private func apply(
        agentDirs: CAOAgentDirsSettings,
        skillDirs: CAOSkillDirsSettings,
        memory: CAOMemorySettings,
        memoryDirectory: CAOMemoryDirectorySettings
    ) {
        self.agentDirs = agentDirs
        self.skillDirs = skillDirs
        self.memory = memory
        self.memoryDirectory = memoryDirectory
        self.providerDirInputs = agentDirs.providerDirs
        self.agentExtraDirInput = ""
        self.skillExtraDirInput = ""
        self.vaultRootInput = memoryDirectory.vaultRoot
        self.memoryEnabledInput = memory.enabled
        self.learningEnabledInput = memory.learningEnabled
    }

    // MARK: - agent 目录

    /// 保存 agent 目录：provider 目录、额外目录、停用目录一次写入。
    func saveAgentDirs() {
        // 本地先校验一遍：路径不合法就别去打扰服务端。
        var providerDirs: [String: String] = [:]
        for provider in self.providers {
            let path = (self.providerDirInputs[provider] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let validation = CAOSettingsClient.validateDirectory(path, label: provider + L10n.s(" agent directories"))
            guard validation.isValid else {
                self.showError(validation.message)
                return
            }
            providerDirs[provider] = path
        }
        var extraDirs = self.agentDirs.extraDirs
        let candidate = self.agentExtraDirInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !candidate.isEmpty {
            let validation = CAOSettingsClient.validateDirectory(candidate, label: L10n.s("Extra agent directories"))
            guard validation.isValid else {
                self.showError(validation.message)
                return
            }
            if !extraDirs.contains(candidate) {
                extraDirs.append(candidate)
            }
        }
        self.perform(L10n.s("Agent directories")) { [weak self] in
            guard let self else { return }
            let updated = try self.settings.updateAgentDirs(
                providerDirs: providerDirs,
                extraDirs: extraDirs,
                disabledDirs: self.agentDirs.disabledDirs
            )
            self.agentDirs = updated
            self.providerDirInputs = updated.providerDirs
            self.agentExtraDirInput = ""
        }
    }

    /// 切换某个目录的停用状态（停用的目录 CAO 扫描时会跳过）。
    func toggleDisabled(_ directory: String) {
        var disabled = self.agentDirs.disabledDirs
        if let index = disabled.firstIndex(of: directory) {
            disabled.remove(at: index)
        } else {
            disabled.append(directory)
        }
        self.perform(L10n.s("Agent directory disabled state")) { [weak self] in
            guard let self else { return }
            let updated = try self.settings.updateAgentDirs(disabledDirs: disabled)
            self.agentDirs = updated
            self.providerDirInputs = updated.providerDirs
        }
    }

    /// 删掉一个额外 agent 目录。
    func removeAgentExtraDir(_ directory: String) {
        let extraDirs = self.agentDirs.extraDirs.filter { $0 != directory }
        // 删掉额外目录时，它对应的停用记录也要一起清掉（与 CAO 的行为一致）。
        let disabled = self.agentDirs.disabledDirs.filter { $0 != directory }
        self.perform(L10n.s("Extra agent directories")) { [weak self] in
            guard let self else { return }
            let updated = try self.settings.updateAgentDirs(extraDirs: extraDirs, disabledDirs: disabled)
            self.agentDirs = updated
            self.providerDirInputs = updated.providerDirs
        }
    }

    // MARK: - 技能目录

    /// 保存技能目录（只改额外目录；全局技能目录由服务端固定）。
    func saveSkillDirs() {
        var extraDirs = self.skillDirs.extraDirs
        let candidate = self.skillExtraDirInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !candidate.isEmpty {
            let validation = CAOSettingsClient.validateDirectory(candidate, label: L10n.s("Extra skill directories"))
            guard validation.isValid else {
                self.showError(validation.message)
                return
            }
            if !extraDirs.contains(candidate) {
                extraDirs.append(candidate)
            }
        }
        self.perform(L10n.s("Skill directories")) { [weak self] in
            guard let self else { return }
            let updated = try self.settings.updateSkillDirs(extraDirs: extraDirs)
            self.skillDirs = updated
            self.skillExtraDirInput = ""
        }
    }

    /// 删掉一个额外技能目录。
    func removeSkillExtraDir(_ directory: String) {
        let extraDirs = self.skillDirs.extraDirs.filter { $0 != directory }
        self.perform(L10n.s("Extra skill directories")) { [weak self] in
            guard let self else { return }
            let updated = try self.settings.updateSkillDirs(extraDirs: extraDirs)
            self.skillDirs = updated
        }
    }

    // MARK: - 记忆目录

    /// 保存记忆库目录。
    func saveMemoryDirectory() {
        let candidate = self.vaultRootInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !candidate.isEmpty {
            let validation = CAOSettingsClient.validateMemoryRoot(
                candidate,
                caoHome: self.settings.settingsFile.homeDirectory,
                memoryRoot: self.memoryDirectory.memoryRoot
            )
            guard validation.isValid else {
                self.showError(validation.message)
                return
            }
        }
        self.perform(L10n.s("Memory directory")) { [weak self] in
            guard let self else { return }
            let updated = try self.settings.updateMemoryDirectory(
                vaultRoot: candidate,
                vaultEnabled: !candidate.isEmpty
            )
            self.memoryDirectory = updated
            self.vaultRootInput = updated.vaultRoot
        }
    }

    /// 保存记忆开关（总开关与自学习开关）。
    func saveMemorySwitches() {
        self.perform(L10n.s("Memory switch")) { [weak self] in
            guard let self else { return }
            let updated = try self.settings.updateMemory(
                enabled: self.memoryEnabledInput,
                learningEnabled: self.learningEnabledInput
            )
            self.memory = updated
            self.memoryEnabledInput = updated.enabled
            self.learningEnabledInput = updated.learningEnabled
        }
    }

    // MARK: - 内部实现

    /// 跑一次保存：成功刷新界面并给一句提示，失败把原因摆出来。
    private func perform(_ label: String, _ body: @escaping () throws -> Void) {
        self.isSaving = true
        self.message = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try body()
                DispatchQueue.main.async {
                    self?.isSaving = false
                    self?.showSuccess(label + L10n.s("Saved (already effective in CAO)"))
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isSaving = false
                    self?.showError(label + L10n.s("The save did not succeed: ") + CAODirectorySettingsError.describe(error))
                }
            }
        }
    }

    /// 成功提示。
    private func showSuccess(_ text: String) {
        self.message = text
        self.messageIsError = false
        Logger.shared.log(.info, "settings.saved", text, fields: ["subject": "settings"])
    }

    /// 失败提示（原文保留）。
    private func showError(_ text: String) {
        self.message = text
        self.messageIsError = true
        Logger.shared.log(.error, "settings.failed", text, fields: ["subject": "settings"])
    }
}
