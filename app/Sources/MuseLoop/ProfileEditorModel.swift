import Foundation
import Combine
import MuseLoopKit

/// 界面上「编辑 profile」的数据源。
///
/// 一条原则：文档原文是唯一事实源。
/// - 职责说明与参数表都是原文的投影：改了它们，App 就把改动写回原文；
/// - 直接改原文时，职责说明与参数表从原文重新读（参数读服务端，App 不解析 YAML）；
/// - 校验走 CAO 的 POST /agents/profiles/validate，错误带 path，界面照 path 指到字段。
@MainActor
final class ProfileEditorModel: ObservableObject {
    /// 参数区的状态。
    enum ParamsMode: Equatable {
        /// 正在读。
        case reading
        /// 可以按行改。
        case editable
        /// 只能在原文里改（后面是人话原因）。
        case textOnly(String)
    }

    /// 被编辑的 profile 名。
    @Published private(set) var profileName: String
    /// 文档原文。保存时原样发给服务端。
    @Published private(set) var text: String = ""
    /// 职责说明（frontmatter 里的 description）。
    @Published var description: String = ""
    /// 参数行。
    @Published var rows: [CAOProfileParamRow] = []
    /// 参数区的状态。
    @Published private(set) var paramsMode: ParamsMode = .reading
    /// 校验结果（error 与 warning）。
    @Published private(set) var findings: [CAOProfileValidationMessage] = []
    /// 正在读原文。
    @Published private(set) var isLoading = false
    /// 正在校验。
    @Published private(set) var isValidating = false
    /// 正在保存。
    @Published private(set) var isSaving = false
    /// 失败说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 保存成功后的说明。
    @Published private(set) var savedMessage: String?
    /// 保存时服务端回的提醒（warning）。
    @Published private(set) var warnings: [String] = []
    /// 保存成功后的回调：外层据此刷新列表。
    var onSaved: ((String) -> Void)?

    private let editor: CAOProfileEditorClient
    private var pendingValidation: DispatchWorkItem?

    init(profileName: String, editor: CAOProfileEditorClient = CAOProfileEditorClient()) {
        self.profileName = profileName
        self.editor = editor
    }

    /// 读原文，然后按原文刷新职责说明、参数与校验结果。
    func load() {
        isLoading = true
        errorMessage = nil
        let editor = self.editor
        let name = profileName
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let content = try editor.fetchSource(name: name)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isLoading = false
                    self.apply(text: content)
                    self.validateNow()
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isLoading = false
                    self.errorMessage = ProfileListModel.describe(error)
                    Logger.shared.log(
                        .error,
                        "profile.editor.load.failed",
                        L10n.s("Failed to read the profile source text: ") + (self.errorMessage ?? ""),
                        fields: ["subject": "cao-server", "profile": name]
                    )
                }
            }
        }
    }

    /// 职责说明改了：写回原文。
    func applyDescription() {
        switch CAOProfileDescription.set(description, in: text) {
        case .applied(let updated):
            apply(text: updated)
            scheduleValidation()
        case .refused(let reason):
            errorMessage = reason
        }
    }

    /// 参数表改了：写回原文。
    func applyRows() {
        switch CAOProfileParams.splice(text, rows: rows) {
        case .applied(let updated):
            // 写回的内容与原文一样就别再动它，避免与服务端读回的参数来回改写。
            guard updated != text else { return }
            apply(text: updated)
            scheduleValidation()
        case .refused(let reason):
            paramsMode = .textOnly(reason)
            errorMessage = reason
        }
    }

    /// 原文改了：职责说明跟着改，参数与校验稍后重新读。
    func applyText(_ newText: String) {
        apply(text: newText)
        scheduleValidation()
    }

    /// 现在能不能存。
    var canSave: Bool {
        !isSaving && !isLoading && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 有没有挡保存的错。
    var hasBlockingErrors: Bool {
        findings.contains { $0.isError }
    }

    /// 保存。
    ///
    /// 存之前先校验：error 级别的错挡保存，warning 存完显示出来。
    func save() {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        savedMessage = nil
        let editor = self.editor
        let name = profileName
        let content = text
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let check = try editor.validate(content: content)
                guard check.valid else {
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.isSaving = false
                        self.findings = check.messages
                        self.errorMessage = L10n.s("The validation failed — fix the errors highlighted below before saving.")
                    }
                    return
                }
                let result = try editor.replaceProfile(name: name, content: content)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSaving = false
                    self.findings = check.messages
                    self.warnings = result.warnings
                    self.savedMessage = L10n.s("Saved ") + result.name
                    Logger.shared.log(
                        .info,
                        "profile.editor.saved",
                        L10n.s("Saved profile ") + result.name,
                        fields: [
                            "subject": "cao-server",
                            "profile": result.name,
                            "warnings": String(result.warnings.count)
                        ]
                    )
                    self.onSaved?(result.name)
                }
            } catch let error as CAOError {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSaving = false
                    self.errorMessage = ProfileListModel.describe(error)
                    let extra = CAOProfileEditorClient.findings(from: error)
                    if !extra.isEmpty { self.findings = extra }
                    Logger.shared.log(
                        .error,
                        "profile.editor.save.failed",
                        L10n.s("Failed to save the profile: ") + (self.errorMessage ?? ""),
                        fields: ["subject": "cao-server", "profile": name]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSaving = false
                    self.errorMessage = ProfileListModel.describe(error)
                }
            }
        }
    }

    // MARK: - 内部实现

    /// 换一份原文，并把职责说明同步过去。
    private func apply(text: String) {
        self.text = text
        if let current = CAOProfileDescription.read(in: text) {
            self.description = current
        }
    }

    /// 稍后校验（改一个字就发一次请求太吵）。
    private func scheduleValidation() {
        pendingValidation?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.validateNow()
        }
        pendingValidation = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// 立刻校验一次，并把参数表按服务端的读数刷新。
    func validateNow() {
        pendingValidation?.cancel()
        let content = text
        isValidating = true
        let editor = self.editor
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try editor.validate(content: content)
                DispatchQueue.main.async {
                    guard let self else { return }
                    // 读回来时原文已经变了：这份结果是旧的，丢掉。
                    guard self.text == content else {
                        self.isValidating = false
                        return
                    }
                    self.isValidating = false
                    self.apply(result: result)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isValidating = false
                    self.errorMessage = ProfileListModel.describe(error)
                }
            }
        }
    }

    /// 把一次校验结果落到界面上。
    private func apply(result: CAOProfileValidationResult) {
        findings = result.messages
        let paramErrors = result.messages.contains { finding in
            finding.isError && (finding.path ?? "").hasPrefix("params")
        }
        if let decls = result.params {
            if let fresh = CAOProfileParams.rows(from: decls) {
                rows = merge(current: rows, fresh: fresh)
                paramsMode = .editable
            } else {
                paramsMode = .textOnly(L10n.s("Some values the server read cannot be expressed here and can only be changed in the original text"))
            }
        } else if paramErrors {
            paramsMode = .textOnly(L10n.s("The parameter block itself is wrong; fix it using the validation result below"))
        } else {
            rows = []
            paramsMode = .editable
        }
    }

    /// 保留用户排的行序，新出现的参数排在后面。
    private func merge(current: [CAOProfileParamRow], fresh: [CAOProfileParamRow]) -> [CAOProfileParamRow] {
        guard !current.isEmpty else { return fresh }
        var byName: [String: CAOProfileParamRow] = [:]
        for row in fresh { byName[row.name] = row }
        var merged: [CAOProfileParamRow] = []
        var used: Set<String> = []
        for row in current {
            guard let updated = byName[row.name] else { continue }
            merged.append(updated)
            used.insert(row.name)
        }
        for row in fresh where !used.contains(row.name) {
            merged.append(row)
        }
        return merged
    }
}
