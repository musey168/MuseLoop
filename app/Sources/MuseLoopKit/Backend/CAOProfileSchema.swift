import Foundation

/// profile schema 里的一个字段（GET /agents/profiles/schema 的 properties 一项）。
///
/// 这一层只做「把服务端给的 JSON Schema 读成界面能渲染的形状」：
/// - 字段的类型、说明、是否必填、允许的取值、默认值都取服务端原文；
/// - 服务端没说的（没有 pattern、没有 enum）就是没有，界面不替它猜。
public struct CAOProfileSchemaField: Equatable, Sendable, Identifiable {
    /// 字段名（frontmatter 里的键）。
    public let name: String
    /// 字段类型：string / boolean / integer / number / array / object。
    public let type: String
    /// 字段说明（服务端原文）。
    public let description: String
    /// 是不是必填。
    public let required: Bool
    /// 允许的取值（schema.enum）。空表示自由填。
    public let enumValues: [String]
    /// 默认值（原文，界面按类型解释）。
    public let defaultValue: String?
    /// 值的形状约束（schema.pattern）。
    public let pattern: String?
    /// 数组的元素类型（schema.items.type）。
    public let itemsType: String?

    public var id: String { name }

    public init(
        name: String,
        type: String = "string",
        description: String = "",
        required: Bool = false,
        enumValues: [String] = [],
        defaultValue: String? = nil,
        pattern: String? = nil,
        itemsType: String? = nil
    ) {
        self.name = name
        self.type = type
        self.description = description
        self.required = required
        self.enumValues = enumValues
        self.defaultValue = defaultValue
        self.pattern = pattern
        self.itemsType = itemsType
    }

    /// 从 JSON Schema 的一个 property 解析。
    ///
    /// type 可能是字符串，也可能是 ["boolean", "null"] 这种联合类型：
    /// 这里取第一个不是 null 的那个，null 只是「可以不写」。
    public init?(name: String, schema: [String: Any], required: Bool) {
        guard !name.isEmpty else { return nil }
        let type = CAOProfileSchemaField.readType(schema["type"])
        let items = schema["items"] as? [String: Any]
        self.init(
            name: name,
            type: type,
            description: schema["description"] as? String ?? "",
            required: required,
            enumValues: (schema["enum"] as? [Any])?.compactMap { $0 as? String } ?? [],
            defaultValue: CAOProfileSchemaField.text(from: schema["default"]),
            pattern: schema["pattern"] as? String,
            itemsType: items.flatMap { $0["type"] as? String }
        )
    }

    /// 是不是布尔（界面上用开关）。
    public var isBoolean: Bool { type == "boolean" }
    /// 是不是数组（界面上按逗号分隔填）。
    public var isArray: Bool { type == "array" }
    /// 是不是对象（界面上填 JSON）。
    public var isObject: Bool { type == "object" }
    /// 是不是数字（界面上填数字）。
    public var isNumeric: Bool { type == "integer" || type == "number" }
    /// 是不是普通文本。
    public var isText: Bool { type == "string" }
    /// 有没有固定取值可选（界面上用下拉）。
    public var hasChoices: Bool { !enumValues.isEmpty }

    /// 把 schema 的 type 读成一个类型名。
    private static func readType(_ raw: Any?) -> String {
        if let text = raw as? String { return text }
        if let list = raw as? [Any] {
            for item in list {
                if let text = item as? String, text != "null" { return text }
            }
        }
        return "string"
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

/// profile 的 frontmatter schema（GET /agents/profiles/schema）。
public struct CAOProfileSchema: Equatable, Sendable {
    /// 字段列表。name 在最前面，其余按字母序 —— 顺序稳定，界面好预测。
    public let fields: [CAOProfileSchemaField]

    public init(fields: [CAOProfileSchemaField]) {
        self.fields = fields
    }

    /// 必填字段名。
    public var requiredFieldNames: Set<String> {
        Set(fields.filter { $0.required }.map { $0.name })
    }

    /// 按名字找字段。
    public func field(named name: String) -> CAOProfileSchemaField? {
        fields.first { $0.name == name }
    }
}

/// 读 CAO 的 profile schema。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOProfileSchemaClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// GET /agents/profiles/schema：新建/编辑表单要渲染的字段清单。
    public func fetchSchema() throws -> CAOProfileSchema {
        let path = "/agents/profiles/schema"
        let result = try client.get(path)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO profile schema GET " + client.url(for: path).absoluteString,
                usage: "GET /agents/profiles/schema 返回一个 JSON Schema 对象，里面有 properties 与 required",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let required = Set((object["required"] as? [Any])?.compactMap { $0 as? String } ?? [])
        let properties = object["properties"] as? [String: Any] ?? [:]
        var fields: [CAOProfileSchemaField] = []
        for key in properties.keys.sorted() {
            guard let schema = properties[key] as? [String: Any] else { continue }
            guard let field = CAOProfileSchemaField(
                name: key,
                schema: schema,
                required: required.contains(key)
            ) else { continue }
            fields.append(field)
        }
        // name 放最前面：它是存储名，表单第一项就是它。
        fields.sort { lhs, rhs in
            if lhs.name == "name" { return true }
            if rhs.name == "name" { return false }
            return lhs.name < rhs.name
        }
        return CAOProfileSchema(fields: fields)
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOProfileSchemaClient: Sendable {}
