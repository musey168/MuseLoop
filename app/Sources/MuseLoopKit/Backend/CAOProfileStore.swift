import Foundation

/// CAO 的 profile 模板（GET /agents/profiles/templates 的一行）。
///
/// 模板名是 category/name 形式（例如 aws/stepfunction），CAO 用它做脚手架渲染。
public struct CAOProfileTemplate: Equatable, Sendable, Identifiable {
    /// 模板标识：category/name。
    public let name: String
    /// 一句话说明。
    public let description: String

    public var id: String { name }

    public init(name: String, description: String = "") {
        self.name = name
        self.description = description
    }

    /// 从一行 JSON 解析。缺 name 的行不算模板。
    public init?(json: [String: Any]) {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        self.init(name: name, description: json["description"] as? String ?? "")
    }
}

/// 模板配置里的一个字段（来自模板 JSON Schema 的 properties）。
///
/// 只把界面需要渲染的类型读出来；类型不在支持列表里的字段照样带出来，
/// 但界面只按字符串处理（CAO 侧的校验才是权威）。
public struct CAOProfileTemplateField: Equatable, Sendable, Identifiable {
    /// 字段名。
    public let name: String
    /// JSON Schema 里的类型（string / integer / boolean / array / object 等）。
    public let type: String
    /// 字段说明。
    public let description: String
    /// 是不是必填。
    public let required: Bool
    /// 默认值（原文，界面按类型解释）。
    public let defaultValue: String?
    /// 允许的取值（schema.enum）。
    public let enumValues: [String]
    /// 值的形状约束（schema.pattern）。有它就要按它挑值。
    public let pattern: String?

    public var id: String { name }

    public init(
        name: String,
        type: String = "string",
        description: String = "",
        required: Bool = false,
        defaultValue: String? = nil,
        enumValues: [String] = [],
        pattern: String? = nil
    ) {
        self.name = name
        self.type = type
        self.description = description
        self.required = required
        self.defaultValue = defaultValue
        self.enumValues = enumValues
        self.pattern = pattern
    }

    /// 从 JSON Schema 的一个 property 解析。
    public init?(name: String, schema: [String: Any], required: Bool) {
        self.init(
            name: name,
            type: schema["type"] as? String ?? "string",
            description: schema["description"] as? String ?? "",
            required: required,
            defaultValue: CAOProfileTemplateField.text(from: schema["default"]),
            enumValues: (schema["enum"] as? [Any])?.compactMap { $0 as? String } ?? [],
            pattern: schema["pattern"] as? String
        )
    }

    /// 把 schema 里的默认值翻成界面能显示的文本。
    private static func text(from value: Any?) -> String? {
        guard let value else { return nil }
        if let text = value as? String { return text }
        if let flag = value as? Bool { return flag ? "true" : "false" }
        if let number = value as? NSNumber { return number.stringValue }
        if JSONSerialization.isValidJSONObject(value) {
            let data = try? JSONSerialization.data(withJSONObject: value)
            return data.flatMap { String(data: $0, encoding: .utf8) }
        }
        return String(describing: value)
    }
}

/// 一个模板的配置 schema。
public struct CAOProfileTemplateSchema: Equatable, Sendable {
    /// 模板标识。
    public let template: String
    /// 字段（按字段名排序，稳定可预期）。
    public let fields: [CAOProfileTemplateField]

    public init(template: String, fields: [CAOProfileTemplateField]) {
        self.template = template
        self.fields = fields
    }

    /// 必填字段名。
    public var requiredFieldNames: Set<String> {
        Set(fields.filter { $0.required }.map { $0.name })
    }
}

/// 装 profile 的结果（POST /agents/profiles/install）。
public struct CAOProfileInstallResult: Equatable, Sendable {
    /// 装没装成。
    public let success: Bool
    /// 服务端给的一句话说明。
    public let message: String
    /// 装出来的 profile 名。
    public let agentName: String?
    /// CAO 上下文副本的路径。
    public let contextFile: String?
    /// provider 侧生成的 agent 文件路径。
    public let agentFile: String?
    /// 用到的 provider。
    public let provider: String?

    public init(
        success: Bool,
        message: String,
        agentName: String? = nil,
        contextFile: String? = nil,
        agentFile: String? = nil,
        provider: String? = nil
    ) {
        self.success = success
        self.message = message
        self.agentName = agentName
        self.contextFile = contextFile
        self.agentFile = agentFile
        self.provider = provider
    }

    /// 从响应体解析。
    public init?(json: [String: Any]) {
        guard let success = json["success"] as? Bool else { return nil }
        self.init(
            success: success,
            message: json["message"] as? String ?? "",
            agentName: json["agent_name"] as? String,
            contextFile: json["context_file"] as? String,
            agentFile: json["agent_file"] as? String,
            provider: json["provider"] as? String
        )
    }
}

/// 写 profile 的结果（POST /agents/profiles）。
public struct CAOProfileWriteResult: Equatable, Sendable {
    /// 写进去的 profile 名。
    public let name: String
    /// 不挡写入的提醒（校验警告）。
    public let warnings: [String]

    public init(name: String, warnings: [String] = []) {
        self.name = name
        self.warnings = warnings
    }

    /// 从响应体解析。
    public init?(json: [String: Any]) {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        let warnings = (json["warnings"] as? [[String: Any]] ?? []).compactMap { item in
            item["message"] as? String
        }
        self.init(name: name, warnings: warnings)
    }
}

/// profile 文档的读写规则。
///
/// 放这里是因为它属于「CAO 的契约」而不是界面逻辑：
/// - 名字的形状（CAO 用它当本地 store 的文件名）由服务端约束，客户端先挡一道；
/// - frontmatter 里的 name 必须与请求的 name 一致，模板渲染出来的名字要改写。
public enum CAOProfileDocument {
    /// profile 名的合法形状：[A-Za-z0-9_-]{1,64}（与 CAO 服务端一致）。
    public static let namePattern = "^[A-Za-z0-9_-]{1,64}$"

    /// 名字合不合法。
    public static func isValidName(_ name: String) -> Bool {
        name.range(of: namePattern, options: .regularExpression) != nil
    }

    /// 把 frontmatter 里的 name 改写成给定的名字。
    ///
    /// 只改 frontmatter 块里的第一行 name:，正文一个字都不动。
    /// 模板渲染出来的文档带的是模板自己的名字（如 sqs-monitor-agent），
    /// 而 CAO 要求 frontmatter 的 name 与要安装/新建的名字一致。
    ///
    /// 行尾按 CRLF / LF 都认：切分时保留每一行原来的行尾（
    /// CAOProfileDocumentText.split），所以改完的文档里 \r\n 仍是 \r\n，
    /// 不会像「按 .newlines 切再按 \n 拼」那样凭空多出一堆空行、
    /// 也把整篇文档的行尾改写成 LF。
    public static func rewritingName(_ content: String, to name: String) -> String {
        let lines = CAOProfileDocumentText.split(content)
        guard let frontmatter = CAOProfileDocumentText.frontmatter(of: lines) else {
            return content
        }
        var texts = lines.texts
        var eols = lines.eols
        var replaced = false
        for index in frontmatter.firstLine..<frontmatter.closingLine where !replaced {
            if isNameLine(lines.texts[index]) {
                texts[index] = "name: " + name
                replaced = true
            }
        }
        if !replaced {
            // frontmatter 里没有 name：插到 frontmatter 开头（name 该在的位置）。
            // 新行的行尾沿用原来那一行的行尾，CRLF 文档不会因此混进 LF。
            let eol = frontmatter.firstLine < eols.count
                ? eols[frontmatter.firstLine]
                : "\n"
            texts.insert("name: " + name, at: frontmatter.firstLine)
            eols.insert(eol, at: frontmatter.firstLine)
        }
        return CAOProfileDocumentText.join(CAOProfileDocumentText.Lines(texts: texts, eols: eols))
    }

    /// frontmatter 里的 name（读不到就是 nil）。
    ///
    /// 只在 frontmatter 块里找 name 键（照 CAO Web UI 的 extractFrontmatterName）：
    /// 正文中出现的 "name: ..." 不算数。值可以带单引号或双引号，都去掉。
    public static func frontmatterName(_ content: String) -> String? {
        let lines = CAOProfileDocumentText.split(content)
        guard let frontmatter = CAOProfileDocumentText.frontmatter(of: lines) else {
            return nil
        }
        for index in frontmatter.firstLine..<frontmatter.closingLine {
            let line = lines.texts[index]
            if isNameLine(line) {
                var value = String(line.dropFirst("name:".count))
                value = value.trimmingCharacters(in: .whitespaces)
                if value.count >= 2, isQuoted(value) {
                    value = String(value.dropFirst().dropLast())
                }
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                // name 后面没有值：不算（与 CAO 的 name:\s*["']?(.+) 一致）。
                if trimmed.isEmpty { return nil }
                return trimmed
            }
        }
        return nil
    }

    /// 这一行是不是 frontmatter 里的 name 键。
    ///
    /// 顶格（没有前导空白）、以 name: 开头就算；值的引号在读取时去掉。
    private static func isNameLine(_ line: String) -> Bool {
        CAOProfileDocumentText.isTopLevel(line) && line.hasPrefix("name:")
    }

    /// 值是不是带了一对引号（单引号或双引号）。
    private static func isQuoted(_ value: String) -> Bool {
        guard let first = value.first, let last = value.last, first == last else { return false }
        return first == "\"" || first == "'"
    }
}

/// profile 的模板安装与新建。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOProfileStoreClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// GET /agents/profiles/templates：所有可用的模板。
    public func fetchTemplates() throws -> [CAOProfileTemplate] {
        let result = try client.get("/agents/profiles/templates")
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO 模板列表 GET " + client.url(for: "/agents/profiles/templates").absoluteString,
                usage: "GET /agents/profiles/templates 返回一个 JSON 数组，每行有 name 与 description",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOProfileTemplate(json: $0) }
    }

    /// GET /agents/profiles/templates/{category}/{name}/schema：模板的配置字段。
    public func fetchTemplateSchema(template: String) throws -> CAOProfileTemplateSchema {
        let path = "/agents/profiles/templates/" + Self.templatePath(template) + "/schema"
        let result = try client.get(path)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO 模板 schema GET " + client.url(for: path).absoluteString,
                usage: "模板 schema 是一个 JSON Schema 对象，里面有 properties 与 required",
                nextStep: "先用 GET /agents/profiles/templates 核对模板名，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let required = Set((object["required"] as? [Any])?.compactMap { $0 as? String } ?? [])
        let properties = object["properties"] as? [String: Any] ?? [:]
        let fields = properties.keys.sorted().compactMap { key -> CAOProfileTemplateField? in
            guard let schema = properties[key] as? [String: Any] else { return nil }
            return CAOProfileTemplateField(name: key, schema: schema, required: required.contains(key))
        }
        return CAOProfileTemplateSchema(template: template, fields: fields)
    }

    /// POST /agents/profiles/templates/preview：按配置渲染出一份 profile 文档。
    public func previewTemplate(template: String, config: [String: Any]) throws -> String {
        let path = "/agents/profiles/templates/preview"
        let result = try client.post(path, json: ["template": template, "config": config])
        guard let object = result.jsonObject, let content = object["content"] as? String else {
            throw OperationError(
                location: "CAO 模板预览 POST " + client.url(for: path).absoluteString,
                usage: "模板预览返回 {template, content}，content 是渲染出来的 profile 文档",
                nextStep: "核对模板名与必填配置项，修正后重试",
                cause: "响应正文里没有 content：" + String(result.text.prefix(200))
            )
        }
        return content
    }

    /// POST /agents/profiles/install：把一份 profile 文档装到 CAO 的本地 store。
    public func installProfile(name: String, content: String) throws -> CAOProfileInstallResult {
        let path = "/agents/profiles/install"
        let result = try client.post(path, json: ["source": name, "content": content])
        guard let object = result.jsonObject, let parsed = CAOProfileInstallResult(json: object) else {
            throw OperationError(
                location: "CAO 安装 profile POST " + client.url(for: path).absoluteString,
                usage: "安装接口返回 {success, message, agent_name}",
                nextStep: "按回执里的失败原因核对文档内容，修正后重试",
                cause: "响应正文不是安装结果：" + String(result.text.prefix(200))
            )
        }
        return parsed
    }

    /// POST /agents/profiles/install：按名字或 https:// URL 装一个内置 profile。
    ///
    /// 与上面的 installProfile(name:content:) 是两条不同的路：
    /// 这一条**不带 content**，所以服务端走「按名字或 URL 取」的分支，
    /// 能装站点预设里给的 https:// 地址；带 content 的那条会被服务端的
    /// 名字校验挡掉 URL 形态的 source。
    public func installProfile(source: String, provider: String? = nil) throws -> CAOProfileInstallResult {
        let path = "/agents/profiles/install"
        var payload: [String: Any] = ["source": source]
        if let provider, !provider.isEmpty {
            payload["provider"] = provider
        }
        let result = try client.post(path, json: payload)
        guard let object = result.jsonObject, let parsed = CAOProfileInstallResult(json: object) else {
            throw OperationError(
                location: "CAO 安装 profile POST " + client.url(for: path).absoluteString,
                usage: "安装接口返回 {success, message, agent_name}",
                nextStep: "按回执里的失败原因核对 profile 名或 https 地址，修正后重试",
                cause: "响应正文不是安装结果：" + String(result.text.prefix(200))
            )
        }
        return parsed
    }

    /// POST /agents/profiles：新建一个 profile（文档自己给）。
    public func createProfile(name: String, content: String) throws -> CAOProfileWriteResult {
        let path = "/agents/profiles"
        let result = try client.post(path, json: ["name": name, "content": content])
        guard let object = result.jsonObject, let parsed = CAOProfileWriteResult(json: object) else {
            throw OperationError(
                location: "CAO 新建 profile POST " + client.url(for: path).absoluteString,
                usage: "新建接口返回 {name, warnings}",
                nextStep: "核对 profile 名与文档，修正后重试",
                cause: "响应正文不是写入结果：" + String(result.text.prefix(200))
            )
        }
        return parsed
    }

    /// 模板名转成路由里的两段（category/name）。
    ///
    /// 名字本身已经是 [A-Za-z0-9_-] 的安全形状（CAO 的模板标识约定），
    /// 这里不再做百分号编码：CAOClient 自己拼 URL，再编码一次会变成 %25。
    private static func templatePath(_ template: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        let segments = template.split(separator: "/").map { segment -> String in
            String(segment.unicodeScalars.filter { allowed.contains($0) })
        }
        return segments.joined(separator: "/")
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOProfileStoreClient: Sendable {}
