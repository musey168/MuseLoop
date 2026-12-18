import Foundation
import Combine
import MuseLoopKit

/// profile 页的四个动作：克隆、导出、导入、删除。
///
/// 危险的那一个（删除）要二次确认，确认框里写清后果，并列出引用它的 workflow。
/// 其余三个都不改别人的东西：克隆建新 profile，导出写文件，导入建新 profile。
@MainActor
final class ProfileActionsModel: ObservableObject {
    /// 正在做的动作（动作名）。空串就是没在做。
    @Published private(set) var busyAction: String = ""
    /// 最近一次成功的结果说明。
    @Published private(set) var message: String?
    /// 最近一次失败的原因（人话）。
    @Published private(set) var errorMessage: String?
    /// 正在等第二次确认删除的 profile（只有本地 store 里的才有）。
    @Published private(set) var pendingDeleteName: String?
    /// 引用着待删 profile 的 workflow 名。
    @Published private(set) var referencedWorkflows: [String] = []
    /// 引用着待删 profile 的 flow 名（flow 的 agent_profile 也用这个 profile）。
    @Published private(set) var referencedFlows: [String] = []
    /// 删除确认框里人键入的名字（CAO 的 ConfirmModal 要求键对名字才放行）。
    @Published var deleteConfirmationInput: String = ""
    /// 正在查引用。
    @Published private(set) var isCheckingReferences = false

    /// 某个动作真做完之后的回调：界面据此刷新列表。
    var onChanged: (() -> Void)?

    private let lifecycle: CAOProfileLifecycleClient

    init(lifecycle: CAOProfileLifecycleClient = CAOProfileLifecycleClient()) {
        self.lifecycle = lifecycle
    }

    /// 清掉上一次的状态。
    func reset() {
        busyAction = ""
        message = nil
        errorMessage = nil
        pendingDeleteName = nil
        referencedWorkflows = []
        referencedFlows = []
        deleteConfirmationInput = ""
    }

    /// 克隆：把一个 profile 复制成新名字的新 profile。
    func clone(sourceName: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            errorMessage = L10n.s("Give the cloned profile a new name.")
            return
        }
        busyAction = "clone"
        message = nil
        errorMessage = nil
        let lifecycle = self.lifecycle
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try lifecycle.cloneProfile(sourceName: sourceName, newName: trimmed)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.message = L10n.s("Cloned: ") + result.name
                    Logger.shared.log(
                        .info,
                        "profile.cloned",
                        L10n.s("Cloned profile ") + sourceName + " → " + result.name,
                        fields: ["subject": "cao-server", "profile": result.name]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.errorMessage = ProfileListModel.describe(error)
                    Logger.shared.log(
                        .error,
                        "profile.clone.failed",
                        L10n.s("Failed to clone the profile: ") + (self.errorMessage ?? ""),
                        fields: ["subject": "cao-server", "profile": sourceName]
                    )
                }
            }
        }
    }

    /// 导出：把一个 profile 的原文写成一个 .md 文件。
    func export(name: String, to fileURL: URL) {
        busyAction = "export"
        message = nil
        errorMessage = nil
        let lifecycle = self.lifecycle
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let written = try lifecycle.exportProfile(name: name, to: fileURL)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.message = L10n.s("Exported to ") + written.path
                    Logger.shared.log(
                        .info,
                        "profile.exported",
                        L10n.s("Exported profile ") + name,
                        fields: ["subject": "cao-server", "profile": name, "path": written.path]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.errorMessage = ProfileListModel.describe(error)
                    Logger.shared.log(
                        .error,
                        "profile.export.failed",
                        L10n.s("Failed to export the profile: ") + (self.errorMessage ?? ""),
                        fields: ["subject": "cao-server", "profile": name]
                    )
                }
            }
        }
    }

    /// 导入：从一个 .md 文件建一个新 profile。
    func importProfile(from fileURL: URL) {
        busyAction = "import"
        message = nil
        errorMessage = nil
        let lifecycle = self.lifecycle
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try lifecycle.importProfile(from: fileURL)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.message = L10n.s("Imported: ") + result.name
                    Logger.shared.log(
                        .info,
                        "profile.imported",
                        L10n.s("Imported profile ") + result.name,
                        fields: ["subject": "cao-server", "profile": result.name]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.errorMessage = ProfileListModel.describe(error)
                    Logger.shared.log(
                        .error,
                        "profile.import.failed",
                        L10n.s("The imported profile failed: ") + (self.errorMessage ?? ""),
                        fields: ["subject": "cao-server"]
                    )
                }
            }
        }
    }

    /// 删除的第一步：查引用，把待删对象摆出来，等用户确认。
    ///
    /// 只认本地 store 里的 profile：内置的给的是「克隆成自己的副本」，服务端也只认本地 store。
    func requestDelete(name: String, isLocal: Bool) {
        guard isLocal else {
            errorMessage = L10n.s("Built-in profiles cannot be deleted (the server only knows the local store). Clone it to make your own copy.")
            return
        }
        pendingDeleteName = name
        referencedWorkflows = []
        referencedFlows = []
        deleteConfirmationInput = ""
        isCheckingReferences = true
        message = nil
        errorMessage = nil
        let lifecycle = self.lifecycle
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let workflowHits = (try? lifecycle.workflowsReferencing(profileName: name)) ?? []
            let flowHits = (try? lifecycle.flowsReferencing(profileName: name)) ?? []
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCheckingReferences = false
                self.referencedWorkflows = workflowHits
                self.referencedFlows = flowHits
            }
        }
    }

    /// 取消待删。
    func cancelDelete() {
        pendingDeleteName = nil
        referencedWorkflows = []
        referencedFlows = []
        deleteConfirmationInput = ""
    }

    /// 删除确认框里键入的名字对上了吗（CAO 的 ConfirmModal 的口径）。
    ///
    /// CAO 的删除 profile 确认框要求键入 profile 名才让点「Delete」；
    /// MuseLoop 照这个口径：键对了才放行。
    func canConfirmDelete(name: String) -> Bool {
        deleteConfirmationInput == name
    }

    /// 删除的第二步：真删。
    func confirmDelete(name: String) {
        busyAction = "delete"
        message = nil
        errorMessage = nil
        let lifecycle = self.lifecycle
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try lifecycle.deleteProfile(name: name)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.pendingDeleteName = nil
                    self.referencedWorkflows = []
                    self.referencedFlows = []
                    self.deleteConfirmationInput = ""
                    self.message = L10n.s("Deleted  #3") + name
                    self.onChanged?()
                    Logger.shared.log(
                        .info,
                        "profile.deleted",
                        L10n.s("Deleted profile  #2") + name,
                        fields: ["subject": "cao-server", "profile": name]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busyAction = ""
                    self.errorMessage = ProfileListModel.describe(error)
                    Logger.shared.log(
                        .error,
                        "profile.delete.failed",
                        L10n.s("Failed to delete the profile: ") + (self.errorMessage ?? ""),
                        fields: ["subject": "cao-server", "profile": name]
                    )
                }
            }
        }
    }
}
