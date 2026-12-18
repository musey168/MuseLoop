import Foundation
import Combine
import MuseLoopKit

/// 界面上「从模板安装 profile」的数据源。
///
/// 流程照 CAO Web UI 2.5.5 的模板安装：读模板清单 → 读模板的配置字段 →
/// 按填的值渲染出 profile 文档（预览）→ 装进 CAO 的本地 store。
/// 每一步都走票 #9 的 CAOClient，失败时保留服务端给的原因。
@MainActor
final class ProfileTemplateInstallModel: ObservableObject {
    /// 所有可用模板。
    @Published private(set) var templates: [CAOProfileTemplate] = []
    /// 当前选中的模板名。
    @Published var selectedTemplateName: String = ""
    /// 当前模板的配置字段。
    @Published private(set) var schema: CAOProfileTemplateSchema?
    /// 用户填的配置值（按字段名存文本，提交时按类型转成 JSON 值）。
    @Published private(set) var configValues: [String: String] = [:]
    /// 渲染出来的 profile 文档（预览）。
    @Published private(set) var previewContent: String?
    /// 要装进去的 profile 名。
    @Published var profileName: String = ""
    /// 正在干活。
    @Published private(set) var isBusy = false
    /// 失败说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 装成功后的回执。
    @Published private(set) var installResult: CAOProfileInstallResult?
    /// 自动配置挑不出值的字段：字段名 → 人话原因。
    ///
    /// 票 #51 第 1 条：以前这些字段要么被填上「格式对但语义错」的假值
    /// （例如带假账号的 AWS 队列地址），要么悄悄留空。
    /// 现在挑不出语义安全的值就不给值，并把**原因**摆到界面上（逐字段）。
    @Published private(set) var fieldReasons: [String: String] = [:]
    /// 自动配置挑不出值的字段名（有先后顺序）。
    @Published private(set) var unresolvedFieldNames: [String] = []
    /// 值是「自动填的」而不是人敲的字段。
    ///
    /// 票 #51 第 1 条：自动填进去的值要是指向真实云账号的（例如 AWS 队列地址），
    /// 装出来的 profile 一跑就会真去连 AWS。装之前要把这类值换成看得见的占位说明。
    /// 人自己敲的值不动——那是用户自己的账号与资源。
    @Published private(set) var autoFilledFields: Set<String> = []
    /// 站点提供的一键安装项（票 #52 B12）：只读，来源是 ui-presets.json。
    @Published private(set) var siteInstalls: [CAOUIInstallPreset] = []
    /// 正在读站点安装项。
    @Published private(set) var isLoadingSiteInstalls = false
    /// 站点一键安装的结果说明（成功或失败都写在这里）。
    @Published private(set) var siteInstallMessage: String?
    /// 待确认的站点安装。
    ///
    /// 站点一键安装是**写操作**（会往 CAO 的本地 profile store 里写文件，
    /// source 还可能是一个 https 地址），所以先记下要装什么，
    /// 用户确认之后才真的发请求。
    @Published private(set) var pendingSiteInstall: CAOUIInstallPreset?
    /// 装成功后的回调：界面据此收起弹窗并刷新列表。
    var onInstalled: ((CAOProfileInstallResult) -> Void)?
    /// 站点一键装成功后的回调：外面据此刷新列表（弹窗不收起来）。
    var onSiteInstalled: ((CAOProfileInstallResult) -> Void)?

    private let store: CAOProfileStoreClient
    /// 站点安装项的来源。
    private let presetsClient: CAOUIPresetsClient

    init(
        store: CAOProfileStoreClient = CAOProfileStoreClient(),
        presetsClient: CAOUIPresetsClient = CAOUIPresetsClient()
    ) {
        self.store = store
        self.presetsClient = presetsClient
    }

    /// 必填但还没填的配置字段名。
    var missingRequiredFields: [String] {
        guard let schema else { return [] }
        return schema.requiredFieldNames
            .filter { (configValues[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted()
    }

    /// 现在能不能预览。
    var canPreview: Bool {
        !selectedTemplateName.isEmpty && !isBusy
    }

    /// 现在能不能装。
    ///
    /// 票 #51 第 1 条：必填字段没填就不许装——
    /// 装一个缺字段的 profile，出来的文档是半截的，跑起来才出错（静默）。
    var canInstall: Bool {
        (previewContent?.isEmpty == false)
            && missingRequiredFields.isEmpty
            && CAOProfileDocument.isValidName(profileName.trimmingCharacters(in: .whitespaces))
            && !isBusy
    }

    /// 清掉上一次的状态：重新打开弹窗时用，别把上次的预览装到这次的名字上。
    func reset() {
        selectedTemplateName = ""
        schema = nil
        configValues = [:]
        previewContent = nil
        profileName = ""
        errorMessage = nil
        installResult = nil
        fieldReasons = [:]
        unresolvedFieldNames = []
        autoFilledFields = []
        siteInstallMessage = nil
        pendingSiteInstall = nil
    }

    /// 读模板清单。
    func loadTemplates() {
        loadSiteInstalls()
        isBusy = true
        errorMessage = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let templates = try store.fetchTemplates()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.templates = templates
                    self.isBusy = false
                    if self.selectedTemplateName.isEmpty, let first = templates.first {
                        self.selectTemplate(first.name)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 读站点提供的一键安装项。
    ///
    /// 读不到就当没有（不报错、不拦界面）：这个文件平时就不在服务端。
    func loadSiteInstalls() {
        isLoadingSiteInstalls = true
        let client = self.presetsClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let installs = client.fetch().installs
            DispatchQueue.main.async {
                self?.siteInstalls = installs
                self?.isLoadingSiteInstalls = false
            }
        }
    }

    /// 请求装一个站点预设：只记下要装什么，不发请求。
    ///
    /// 界面在确认框里按下「确认安装」之后才调 confirmSiteInstall()。
    func requestSiteInstall(_ preset: CAOUIInstallPreset) {
        pendingSiteInstall = preset
    }

    /// 取消这次安装。
    func cancelSiteInstall() {
        pendingSiteInstall = nil
    }

    /// 确认之后真的装。
    func confirmSiteInstall() {
        guard let preset = pendingSiteInstall else { return }
        pendingSiteInstall = nil
        installSitePreset(preset)
    }

    /// 按站点给的名字或 https:// URL 装一个 profile。
    ///
    /// 这一条不带文档，走 CAO 的「按名字或 URL 取」分支；
    /// 装不装得成由服务端说了算，失败时把服务端给的原因原样摆出来。
    ///
    /// 这是执行口：界面上的路径是 requestSiteInstall → 用户确认 → confirmSiteInstall。
    func installSitePreset(_ preset: CAOUIInstallPreset) {
        isBusy = true
        siteInstallMessage = nil
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try store.installProfile(source: preset.source, provider: preset.provider)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isBusy = false
                    if result.success {
                        self.siteInstallMessage = L10n.s("Installed: ") + (result.message.isEmpty ? preset.label : result.message)
                        self.onSiteInstalled?(result)
                        Logger.shared.log(
                            .info,
                            "profile.site.installed",
                            L10n.s("Installed profile from the site preset ") + preset.source,
                            fields: [
                                "subject": "cao-server",
                                "source": preset.source,
                                "provider": result.provider ?? ""
                            ]
                        )
                    } else {
                        self.siteInstallMessage = L10n.s("Install failed: ") + (result.message.isEmpty ? L10n.s("The server did not explain why") : result.message)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isBusy = false
                    self.siteInstallMessage = L10n.s("Install failed: ") + ProfileListModel.describe(error)
                    Logger.shared.log(
                        .error,
                        "profile.site.failed",
                        L10n.s("Installing the profile from the site preset failed"),
                        fields: [
                            "subject": "cao-server",
                            "source": preset.source,
                            "cause": self.siteInstallMessage ?? ""
                        ]
                    )
                }
            }
        }
    }

    /// 选一个模板：读它的配置字段，并把默认值填进去。
    func selectTemplate(_ name: String) {
        selectedTemplateName = name
        schema = nil
        configValues = [:]
        previewContent = nil
        errorMessage = nil
        guard !name.isEmpty else { return }
        isBusy = true
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let schema = try store.fetchTemplateSchema(template: name)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.schema = schema
                    // 票 #51 第 1 条：只填模板自己声明的值（枚举、默认值），
                    // 而且默认值要过安全关——指向具体云账号的默认值不填。
                    // 挑不出语义安全的值就留空，并说明原因，不许悄悄充数。
                    let plan = CAOProfileConfigFiller.plan(for: schema)
                    var seeded: [String: String] = [:]
                    for planned in plan.fields {
                        guard planned.source == .defaultValue, let value = planned.value else { continue }
                        seeded[planned.field] = Self.text(for: value)
                    }
                    // 逐字段给原因：界面上要看得见「为什么这个字段是空的」。
                    var reasons: [String: String] = [:]
                    var names: [String] = []
                    for field in plan.unresolvedFields {
                        reasons[field.field] = field.reason ?? L10n.s("Auto configuration does not invent values for you — it needs your real ones")
                        names.append(field.field)
                    }
                    self.fieldReasons = reasons
                    self.unresolvedFieldNames = names
                    self.configValues = seeded
                    self.autoFilledFields = Set(seeded.keys)
                    self.isBusy = false
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 改一个配置值。
    func setValue(_ field: String, to value: String) {
        configValues[field] = value
        // 人敲的值不再算「自动填的」。
        autoFilledFields.remove(field)
        previewContent = nil
    }

    /// 自动填一批配置值（自检与自动检查用）。
    ///
    /// 与人敲的值分开记：自动填的、又是账号类字段的值，装之前会被换成占位说明。
    func fillAutomatically(with values: [String: String]) {
        for (field, value) in values {
            configValues[field] = value
            autoFilledFields.insert(field)
        }
        previewContent = nil
    }

    /// 按当前配置渲染出 profile 文档。
    func preview() {
        guard !selectedTemplateName.isEmpty else { return }
        isBusy = true
        errorMessage = nil
        let store = self.store
        let template = selectedTemplateName
        let config = configPayload()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let content = try store.previewTemplate(template: template, config: config)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.previewContent = content
                    self.isBusy = false
                    // 没手动改过名字时，跟随模板渲染出来的名字。
                    if self.profileName.trimmingCharacters(in: .whitespaces).isEmpty,
                       let rendered = CAOProfileDocument.frontmatterName(content) {
                        self.profileName = rendered
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 装进 CAO 的本地 store。
    func install() {
        guard let content = previewContent else { return }
        let name = profileName.trimmingCharacters(in: .whitespaces)
        guard CAOProfileDocument.isValidName(name) else {
            errorMessage = L10n.s("Invalid profile name: only letters, digits, underscores and hyphens are allowed, up to 64 characters")
            return
        }
        // 票 #51 第 1 条：必填字段没填就不许装。
        // 装一个缺字段的 profile 出来是半截文档，跑起来才出错（静默）。
        let missing = self.missingRequiredFields
        if !missing.isEmpty {
            errorMessage = L10n.s("Required fields are still empty: ") + missing.joined(separator: L10n.s(", "))
            return
        }
        isBusy = true
        errorMessage = nil
        let store = self.store
        // 模板渲染出来的 frontmatter 带的是模板自己的名字，
        // CAO 要求它与要安装的名字一致，所以这里改写 frontmatter 里的 name。
        let document = CAOProfileDocument.rewritingName(
            self.neutralizingAutoFilledValues(in: content),
            to: name
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try store.installProfile(name: name, content: document)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isBusy = false
                    if result.success {
                        self.installResult = result
                        self.onInstalled?(result)
                        Logger.shared.log(
                            .info,
                            "profile.template.installed",
                            L10n.s("Installed profile from template ") + name,
                            fields: [
                                "subject": "cao-server",
                                "profile": name,
                                "provider": result.provider ?? ""
                            ]
                        )
                    } else {
                        self.errorMessage = result.message.isEmpty ? L10n.s("The server did not explain why the install failed") : result.message
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 失败：保留服务端给的原因。
    private func apply(error: Error) {
        self.isBusy = false
        self.errorMessage = ProfileListModel.describe(error)
        Logger.shared.log(
            .error,
            "profile.template.failed",
            L10n.s("Template installation failed: ") + (self.errorMessage ?? ""),
            fields: ["subject": "cao-server", "template": self.selectedTemplateName]
        )
    }

    /// 把「自动填的、指向真实云账号」的值换成看得见的占位说明。
    ///
    /// 只动自动填的值：用户自己敲的队列地址、账号不能动。
    /// 判据是值本身安不安全（带真实主机名或 12 位账号数字就算不安全），
    /// 不是「字段有没有被挑不出来」——模板的枚举值里带账号时同样要中和。
    private func neutralizingAutoFilledValues(in document: String) -> String {
        var result = document
        for field in self.autoFilledFields {
            guard let raw = self.configValues[field], !raw.isEmpty else { continue }
            guard !CAOProfileConfigFiller.isSemanticallySafe(raw) else { continue }
            result = result.replacingOccurrences(
                of: raw,
                with: L10n.s("<<put your own ") + field + ">>"
            )
        }
        return result
    }

    /// 按字段类型把文本转成 JSON 值，提交给模板预览接口。
    private func configPayload() -> [String: Any] {
        var payload: [String: Any] = [:]
        for field in schema?.fields ?? [] {
            let raw = (configValues[field.name] ?? "").trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { continue }
            switch field.type {
            case "integer", "number":
                if let number = Double(raw) {
                    payload[field.name] = field.type == "integer" ? Int(number) : number
                }
            case "boolean":
                payload[field.name] = (raw == "true" || raw == "1" || raw == "是")
            case "array", "object":
                if let data = raw.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: data) {
                    payload[field.name] = parsed
                }
            default:
                payload[field.name] = raw
            }
        }
        return payload
    }

    /// 把 JSON 值转成能回填到输入框的文本。
    private static func text(for value: Any) -> String {
        switch value {
        case let text as String:
            return text
        case let flag as Bool:
            return flag ? "true" : "false"
        case let number as Int:
            return String(number)
        case let number as Double:
            return String(number)
        default:
            return String(describing: value)
        }
    }
}
