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
    /// 装成功后的回调：界面据此收起弹窗并刷新列表。
    var onInstalled: ((CAOProfileInstallResult) -> Void)?

    private let store: CAOProfileStoreClient

    init(store: CAOProfileStoreClient = CAOProfileStoreClient()) {
        self.store = store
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
    var canInstall: Bool {
        (previewContent?.isEmpty == false)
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
    }

    /// 读模板清单。
    func loadTemplates() {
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
                    var seeded: [String: String] = [:]
                    for field in schema.fields {
                        if let value = field.defaultValue {
                            seeded[field.name] = value
                        }
                    }
                    self.configValues = seeded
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
            errorMessage = "profile 名不合规：只能用字母、数字、下划线与短横线，最长 64 个字符"
            return
        }
        isBusy = true
        errorMessage = nil
        let store = self.store
        // 模板渲染出来的 frontmatter 带的是模板自己的名字，
        // CAO 要求它与要安装的名字一致，所以这里改写 frontmatter 里的 name。
        let document = CAOProfileDocument.rewritingName(content, to: name)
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
                            "从模板装了 profile " + name,
                            fields: [
                                "subject": "cao-server",
                                "profile": name,
                                "provider": result.provider ?? ""
                            ]
                        )
                    } else {
                        self.errorMessage = result.message.isEmpty ? "服务端没说清楚为什么没装成" : result.message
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
            "模板安装失败：" + (self.errorMessage ?? ""),
            fields: ["subject": "cao-server", "template": self.selectedTemplateName]
        )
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
}
