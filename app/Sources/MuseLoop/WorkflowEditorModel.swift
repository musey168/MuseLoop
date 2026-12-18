import Foundation
import Combine
import MuseLoopKit

/// workflow 编辑器的数据源。
///
/// 读 spec 走 CAOWorkflowEditorClient（票 #9 的 CAOTransport 是唯一 HTTP 出口）：
/// - 打开：GET /workflows/{name}，拿到 spec、原文与 content_hash；
/// - 校验：POST /workflows/validate，把生成的 YAML 送服务端校验（不落盘）；
/// - 保存：PUT /workflows/{name}，带上读到的 content_hash（别人改过就回 409，不覆盖）。
///
/// 界面改的是 draft（WorkflowDraft）：它能生成整份 YAML，
/// 所以「看 spec」与「保存」永远是同一份内容，不会对不上。
@MainActor
final class WorkflowEditorModel: ObservableObject {
    /// 编辑器的状态。空态、只读态、错误态都是明确的一态。
    enum State: Equatable {
        /// 还没打开任何 workflow。
        case idle
        /// 正在读 spec。
        case loading
        /// 可以改。
        case ready
        /// 这个 workflow 编辑器改不了（挡路的字段名）。
        case blocked([String])
        /// 读失败，带上人话原因。
        case failed(String)
    }

    /// 当前状态。
    @Published private(set) var state: State = .idle
    /// 正在编辑的内容。
    @Published var draft: WorkflowDraft = WorkflowDraft.newWorkflow()
    /// 读到的 spec（只读时也能看）。
    @Published private(set) var spec: CAOWorkflowSpecDocument?
    /// 本地校验的错，键是字段路径（步骤下标从 0 起）。
    @Published private(set) var fieldErrors: [String: String] = [:]
    /// 服务端校验的结果。
    @Published private(set) var validation: CAOWorkflowValidation?
    /// 正在校验。
    @Published private(set) var isValidating = false
    /// 正在保存。
    @Published private(set) var isSaving = false
    /// 最近一次动作结果（人话）。
    @Published private(set) var actionMessage: String?
    /// 最近一次动作失败的原因（人话）。
    @Published private(set) var actionErrorMessage: String?
    /// 读到的 content_hash：保存时带上去，服务端据此判断有没有被别人改过。
    @Published private(set) var contentHash: String = ""
    /// 这是不是一份还没建过的新 workflow。
    @Published private(set) var isNew = false

    private let editorClient: CAOWorkflowEditorClient

    init(editorClient: CAOWorkflowEditorClient = CAOWorkflowEditorClient()) {
        self.editorClient = editorClient
    }

    /// 能不能编辑（只读态与错误态不能）。
    var isEditable: Bool {
        state == .ready
    }

    /// 生成的 YAML：界面上的 spec 预览。
    var generatedSource: String {
        draft.yaml()
    }

    /// 当前 workflow 名（新建时是草稿里的名字）。
    var workflowName: String {
        spec?.name ?? draft.name
    }

    // MARK: - 打开

    /// 打开一个已存在的 workflow。
    func load(name: String) {
        state = .loading
        actionMessage = nil
        actionErrorMessage = nil
        validation = nil
        let client = editorClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let document = try client.fetchSpec(name: name)
                DispatchQueue.main.async {
                    self?.apply(document: document)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.state = .failed(Self.describe(error))
                    self?.logFailure(action: L10n.s("Open workflow"), error: error)
                }
            }
        }
    }

    /// 开始编辑一份新的 workflow。
    func loadNew() {
        state = .ready
        spec = nil
        isNew = true
        contentHash = ""
        validation = nil
        fieldErrors = [:]
        actionMessage = nil
        actionErrorMessage = nil
        draft = WorkflowDraft.newWorkflow()
        fieldErrors = draft.validationErrors()
    }

    /// 读到的 spec 落到编辑器上。
    private func apply(document: CAOWorkflowSpecDocument) {
        spec = document
        contentHash = document.contentHash
        isNew = false
        switch WorkflowDraft.load(from: document) {
        case .ready(let draft):
            self.draft = draft
            fieldErrors = draft.validationErrors()
            state = .ready
        case .blocked(let blocking):
            self.draft = WorkflowDraft(
                name: document.name,
                description: document.description,
                inputs: [],
                steps: []
            )
            fieldErrors = [:]
            state = .blocked(blocking)
        }
    }

    // MARK: - 编辑

    /// 改了草稿：重算本地错，清掉上一次的校验结论。
    func draftChanged() {
        fieldErrors = draft.validationErrors()
        validation = nil
    }

    /// 改第 index 个步骤。
    func updateStep(_ index: Int, _ change: @escaping (inout WorkflowDraftStep) -> Void) {
        draft.updateStep(at: index, change)
        draftChanged()
    }

    /// 改第 index 个输入。
    func updateInput(_ index: Int, _ change: @escaping (inout WorkflowDraftInput) -> Void) {
        draft.updateInput(at: index, change)
        draftChanged()
    }

    /// 加一个步骤。
    func addStep() {
        draft.addStep()
        draftChanged()
    }

    /// 删掉一个步骤。
    func removeStep(at index: Int) {
        draft.removeStep(at: index)
        draftChanged()
    }

    /// 把一个步骤往上或往下挪。
    func moveStep(at index: Int, offset: Int) {
        draft.moveStep(at: index, offset: offset)
        draftChanged()
    }

    /// 加一个输入。
    func addInput() {
        draft.addInput()
        draftChanged()
    }

    /// 删掉一个输入。
    func removeInput(at index: Int) {
        draft.removeInput(at: index)
        draftChanged()
    }

    // MARK: - 校验

    /// 把生成的 YAML 送去服务端校验（不落盘）。
    ///
    /// 本地有错就不发请求：先让界面把错显示在字段旁边。
    func validate() {
        guard isEditable else { return }
        fieldErrors = draft.validationErrors()
        guard fieldErrors.isEmpty else {
            validation = nil
            actionErrorMessage = L10n.s("Fix the highlighted fields before validating.")
            return
        }
        isValidating = true
        actionMessage = nil
        actionErrorMessage = nil
        let client = editorClient
        let source = draft.yaml()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try client.validate(source: source, tier: "yaml")
                DispatchQueue.main.async {
                    self?.isValidating = false
                    self?.validation = result
                    self?.actionMessage = result.isPass
                        ? L10n.s("Validation passed: ") + result.statusDisplayName
                        : L10n.s("Validation failed: ") + String(result.errors.count) + L10n.s(" problems")
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isValidating = false
                    self?.actionErrorMessage = Self.describe(error)
                    self?.logFailure(action: L10n.s("Validate workflow"), error: error)
                }
            }
        }
    }

    // MARK: - 保存

    /// 保存：先本地校验，再服务端校验，全过了才写。
    ///
    /// 已存在的 workflow 走 PUT（带 content_hash，别人改过就 409）；
    /// 新的走 POST。
    func save() {
        guard isEditable, !isSaving else { return }
        fieldErrors = draft.validationErrors()
        guard fieldErrors.isEmpty else {
            actionErrorMessage = L10n.s("Fix the highlighted fields before saving.")
            return
        }
        isSaving = true
        actionMessage = nil
        actionErrorMessage = nil
        let client = editorClient
        let source = draft.yaml()
        // 已存在的 workflow 用读到的名字（编辑器里名字是锁着的）；
        // 新建的用草稿里的名字。
        let name = isNew ? draft.name : (spec?.name ?? draft.name)
        let hash = contentHash
        let creating = isNew
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result: CAOWorkflowWriteResult
                if creating {
                    result = try client.create(name: name, source: source, tier: "yaml")
                } else {
                    result = try client.update(
                        name: name,
                        source: source,
                        expectedHash: hash,
                        tier: "yaml"
                    )
                }
                DispatchQueue.main.async {
                    self?.isSaving = false
                    self?.isNew = false
                    self?.contentHash = result.contentHash
                    self?.actionMessage = creating
                        ? L10n.s("Created workflow ") + result.name
                        : L10n.s("Saved workflow ") + result.name
                    Logger.shared.log(
                        .info,
                        "workflow.editor.saved",
                        self?.actionMessage ?? L10n.s("Saved workflow"),
                        fields: [
                            "subject": "cao-server",
                            "workflow": result.name,
                            "content_hash": String(result.contentHash.prefix(12))
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isSaving = false
                    self?.actionErrorMessage = Self.describeSave(error)
                    self?.logFailure(action: L10n.s("Save workflow"), error: error)
                }
            }
        }
    }

    // MARK: - 错误

    /// 保存失败的说法。409 分两种：别人改过了（要重新载入）与别的冲突。
    static func describeSave(_ error: Error) -> String {
        if let caoError = error as? CAOError {
            if caoError.statusCode == 409 {
                if caoError.detail.contains("changed on disk") {
                    return L10n.s("This workflow was changed after you opened it. Reload it before saving.")
                }
                return caoError.detail.isEmpty ? L10n.s("Save conflict: ") + caoError.description : caoError.detail
            }
            return caoError.description
        }
        if let operationError = error as? OperationError {
            return operationError.description
        }
        return String(describing: error)
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// 失败写日志。
    private func logFailure(action: String, error: Error) {
        Logger.shared.log(
            .error,
            "workflow.editor.failed",
            action + L10n.s("Failed: ") + Self.describe(error),
            fields: ["subject": "cao-server", "action": action]
        )
    }
}
