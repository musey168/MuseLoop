import Foundation
import Combine
import MuseLoopKit

/// 界面上「新建 profile」的数据源。
///
/// 字段从服务端来：GET /agents/profiles/schema 给出 frontmatter 的全部字段
/// （名字、类型、说明、是否必填、允许取值），界面按它渲染，schema 变了界面跟着变。
/// schema 读不到时退回最小表单（名字、说明、正文），并说清为什么。
@MainActor
final class ProfileCreateModel: ObservableObject {
    /// 直接摆在一级区域的字段（其余进 Advanced 折叠区）。
    static let primaryFields: Set<String> = [
        "name", "description", "provider", "model", "tags", "capabilities"
    ]
    /// 有自己一节（参数区）的字段。
    static let sectionFields: Set<String> = ["params"]

    /// 服务端给的 schema。读不到就是 nil。
    @Published private(set) var schema: CAOProfileSchema?
    /// schema 读不到的原因（人话）。有值就是错误态。
    @Published private(set) var schemaErrorMessage: String?
    /// 正在读 schema。
    @Published private(set) var isLoadingSchema = false
    /// 字段名 → 界面上的文本。
    @Published private(set) var values: [String: String] = [:]
    /// 参数行。
    @Published var params: [CAOProfileParamRow] = []
    /// 正文（系统提示词）。
    @Published var body: String = ""
    /// Advanced 折叠区是否展开。
    @Published var isAdvancedExpanded = false
    /// 字段级错误：字段名 → 一句人话。
    @Published private(set) var fieldErrors: [String: String] = [:]
    /// 服务端给的校验结果（error 与 warning）。
    @Published private(set) var findings: [CAOProfileValidationMessage] = []
    /// 正在校验。
    @Published private(set) var isValidating = false
    /// 正在写。
    @Published private(set) var isCreating = false
    /// 失败说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 写成功后服务端回的 profile 名。
    @Published private(set) var createdName: String?
    /// 写成功后的回调：界面据此收起弹窗并刷新列表。
    var onCreated: ((String) -> Void)?

    private let schemaClient: CAOProfileSchemaClient
    private let editor: CAOProfileEditorClient
    private let store: CAOProfileStoreClient

    init(
        schemaClient: CAOProfileSchemaClient = CAOProfileSchemaClient(),
        editor: CAOProfileEditorClient = CAOProfileEditorClient(),
        store: CAOProfileStoreClient = CAOProfileStoreClient()
    ) {
        self.schemaClient = schemaClient
        self.editor = editor
        self.store = store
    }

    // MARK: - schema

    /// 读 schema。读不到就退回最小表单，并把原因说清。
    func loadSchema() {
        guard schema == nil else { return }
        isLoadingSchema = true
        schemaErrorMessage = nil
        let client = self.schemaClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let schema = try client.fetchSchema()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isLoadingSchema = false
                    self.schema = schema
                    self.seedDefaults(schema: schema)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isLoadingSchema = false
                    self.schema = nil
                    self.schemaErrorMessage = ProfileListModel.describe(error)
                    Logger.shared.log(
                        .error,
                        "profile.create.schema.failed",
                        L10n.s("Failed to read the profile schema: ") + (self.schemaErrorMessage ?? ""),
                        fields: ["subject": "cao-server"]
                    )
                }
            }
        }
    }

    /// 把 schema 里的默认值填进去（用户没动过的字段）。
    private func seedDefaults(schema: CAOProfileSchema) {
        var seeded = values
        for field in schema.fields {
            guard let fallback = field.defaultValue, seeded[field.name] == nil else { continue }
            seeded[field.name] = fallback
        }
        values = seeded
    }

    /// 字段是否有一级区域（其余进 Advanced）。
    func isPrimary(_ field: CAOProfileSchemaField) -> Bool {
        ProfileCreateModel.primaryFields.contains(field.name)
    }

    /// 字段是不是有自己一节（params）。
    func isSection(_ field: CAOProfileSchemaField) -> Bool {
        ProfileCreateModel.sectionFields.contains(field.name)
    }

    /// 一级区域的字段。
    ///
    /// 用 effectiveFields 而不是 schema.fields：schema 读不到时退回的最小表单
    /// 也要有字段可渲染（名字与说明），不能一片空白。
    var primarySchemaFields: [CAOProfileSchemaField] {
        effectiveFields.filter { isPrimary($0) && !isSection($0) }
    }

    /// Advanced 折叠区里的字段。
    var advancedSchemaFields: [CAOProfileSchemaField] {
        effectiveFields.filter { !isPrimary($0) && !isSection($0) }
    }

    /// schema 里有没有 params 这一节。
    var hasParamsSection: Bool {
        (schema?.fields ?? []).contains { $0.name == "params" }
    }

    /// 字段清单：schema 读不到时退回最小表单（名字、说明）。
    var effectiveFields: [CAOProfileSchemaField] {
        if let schema { return schema.fields }
        return [
            CAOProfileSchemaField(name: "name", type: "string", description: L10n.s("Profile name"), required: true),
            CAOProfileSchemaField(name: "description", type: "string", description: L10n.s("One-line description"))
        ]
    }

    // MARK: - 取值

    /// profile 名。
    var name: String {
        get { values["name"] ?? "" }
        set { values["name"] = newValue }
    }

    /// 一句话说明。
    var description: String {
        get { values["description"] ?? "" }
        set { values["description"] = newValue }
    }

    /// 改一个字段的值。
    func setValue(_ field: String, to value: String) {
        values[field] = value
        // 改过就清掉这个字段上一次的错，别让旧的红框留在已经改对的字段上。
        if fieldErrors[field] != nil {
            var errors = fieldErrors
            errors.removeValue(forKey: field)
            fieldErrors = errors
        }
    }

    /// 名字合不合法（与 CAO 服务端的规则一致）。
    var isNameValid: Bool {
        CAOProfileDocument.isValidName(name.trimmingCharacters(in: .whitespaces))
    }

    /// 必填但还没填的字段名。
    var missingRequiredFields: [String] {
        effectiveFields
            .filter { $0.required }
            .filter { (values[$0.name] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.name }
    }

    /// 参数行有没有错。
    var paramsHaveErrors: Bool {
        CAOProfileParams.hasErrors(params)
    }

    /// 从正文里的 ${...} 占位符提出来的参数建议。
    var paramSuggestions: CAOProfileParamSuggestions.Result {
        CAOProfileParamSuggestions.suggest(text: body, rows: params)
    }

    /// 把一条建议加进参数表（必填的 string 参数）。
    func addSuggestedParam(_ name: String) {
        let lower = name.lowercased()
        guard CAOProfileParams.isValidName(lower) else { return }
        guard !params.contains(where: { $0.name.lowercased() == lower }) else { return }
        params.append(CAOProfileParamRow(name: lower, type: "string", required: true))
    }

    /// 现在能不能建。
    var canCreate: Bool {
        isNameValid && !isCreating && !isValidating && !isLoadingSchema
            && missingRequiredFields.isEmpty && !paramsHaveErrors
    }

    /// 清掉上一次的状态：重新打开弹窗时用。
    func reset() {
        values = [:]
        params = []
        body = ""
        isAdvancedExpanded = false
        fieldErrors = [:]
        findings = []
        errorMessage = nil
        createdName = nil
        schema = nil
        schemaErrorMessage = nil
    }

    // MARK: - 文档

    /// 拼出来的 profile 文档（界面上给用户看清楚要写进去什么）。
    ///
    /// 拼不出来（某个字段的值形状不对）时给 nil，界面照 fieldErrors 标红。
    var document: String? {
        try? buildDocument()
    }

    /// 拼文档。哪个字段的值形状不对，就抛哪个字段的错。
    private func buildDocument() throws -> String {
        try CAOProfileFrontmatter.document(
            name: name.trimmingCharacters(in: .whitespaces),
            fields: effectiveFields,
            values: values,
            params: params,
            body: body
        )
    }

    // MARK: - 建

    /// 校验并建。
    ///
    /// 先用服务端的校验接口验一遍文档：错的按字段标出来（path 的第一段就是字段名），
    /// 通过了才真的写。写的是本地 store。
    func create() {
        guard !isLoadingSchema else {
            errorMessage = L10n.s("Still reading the schema — fill this in once it is done.")
            return
        }
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard CAOProfileDocument.isValidName(trimmedName) else {
            fieldErrors = ["name": L10n.s("Only letters, digits, underscores and hyphens are allowed, up to 64 characters")]
            errorMessage = L10n.s("Invalid profile name: only letters, digits, underscores and hyphens are allowed, up to 64 characters")
            return
        }
        guard missingRequiredFields.isEmpty else {
            var errors = fieldErrors
            for field in missingRequiredFields {
                errors[field] = L10n.s("Required, still empty")
            }
            fieldErrors = errors
            errorMessage = L10n.s("Required fields are still empty: ") + missingRequiredFields.joined(separator: L10n.s(", "))
            return
        }
        guard CAOProfileParams.hasErrors(params) == false else {
            errorMessage = L10n.s("Some parameters are wrong; fix the highlighted ones before creating")
            return
        }
        let content: String
        do {
            content = try buildDocument()
        } catch let fieldError as CAOProfileFrontmatter.FieldError {
            fieldErrors = [fieldError.field: fieldError.reason]
            errorMessage = L10n.s("“") + fieldError.field + L10n.s("” has an invalid value: ") + fieldError.reason
            return
        } catch {
            errorMessage = L10n.s("The document cannot be assembled: ") + ProfileListModel.describe(error)
            return
        }

        isCreating = true
        isValidating = true
        errorMessage = nil
        fieldErrors = [:]
        findings = []
        let editor = self.editor
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let check = try editor.validate(content: content)
                guard check.valid else {
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.isCreating = false
                        self.isValidating = false
                        self.findings = check.messages
                        self.fieldErrors = Self.errorsByField(check.messages)
                        self.errorMessage = L10n.s("The validation failed — fix the highlighted fields before saving.")
                    }
                    return
                }
                let result = try store.createProfile(name: trimmedName, content: content)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isCreating = false
                    self.isValidating = false
                    self.findings = check.messages
                    self.createdName = result.name
                    self.onCreated?(result.name)
                    Logger.shared.log(
                        .info,
                        "profile.created",
                        L10n.s("Created profile ") + result.name,
                        fields: [
                            "subject": "cao-server",
                            "profile": result.name,
                            "warnings": String(result.warnings.count)
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isCreating = false
                    self.isValidating = false
                    let message = ProfileListModel.describe(error)
                    self.errorMessage = message
                    if let error = error as? CAOError {
                        let extra = CAOProfileEditorClient.findings(from: error)
                        if !extra.isEmpty {
                            self.findings = extra
                            self.fieldErrors = Self.errorsByField(extra)
                        }
                    }
                    Logger.shared.log(
                        .error,
                        "profile.create.failed",
                        L10n.s("Failed to create the profile: ") + message,
                        fields: ["subject": "cao-server"]
                    )
                }
            }
        }
    }

    /// 校验结果按字段归位：path 的第一段就是 frontmatter 里的键。
    static func errorsByField(_ messages: [CAOProfileValidationMessage]) -> [String: String] {
        var errors: [String: String] = [:]
        for message in messages where message.isError {
            guard let path = message.path, !path.isEmpty else { continue }
            let field = path.split(separator: ".").first.map(String.init) ?? path
            if errors[field] == nil {
                errors[field] = message.message
            }
        }
        return errors
    }
}
