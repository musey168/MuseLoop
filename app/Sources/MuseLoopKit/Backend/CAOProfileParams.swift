import Foundation

/// profile 的一条参数声明（CAO 的 params 项）。
///
/// 字段与 CAO 的 ProfileParamDecl 一一对应：
/// - type：string / int / bool；
/// - required：每个用到这个 profile 的 workflow 步骤都必须给值；
/// - default：workflow 编辑器默认填的值；
/// - description：一行说明；
/// - enum：允许的取值。
public struct CAOProfileParamDecl: Equatable, Sendable {
    /// 参数类型：string / int / bool。
    public let type: String
    /// 是不是必填。
    public let required: Bool
    /// 默认值（按类型翻成文本；没有就是 nil）。
    public let defaultValue: String?
    /// 一行说明。
    public let description: String
    /// 允许的取值（按类型翻成文本）。
    public let enumValues: [String]

    public init(
        type: String = "string",
        required: Bool = false,
        defaultValue: String? = nil,
        description: String = "",
        enumValues: [String] = []
    ) {
        self.type = type
        self.required = required
        self.defaultValue = defaultValue
        self.description = description
        self.enumValues = enumValues
    }

    /// 从服务端返回的一条声明解析。读不出来的字段按缺省处理。
    public init?(json: [String: Any]) {
        let type = json["type"] as? String ?? "string"
        guard type == "string" || type == "int" || type == "bool" else { return nil }
        let required = json["required"] as? Bool ?? false
        var defaultValue: String?
        if let raw = json["default"] {
            defaultValue = CAOProfileParamDecl.text(from: raw)
            if defaultValue == nil { return nil }
        }
        let description = json["description"] as? String ?? ""
        var enumValues: [String] = []
        if let raw = json["enum"] as? [Any] {
            for item in raw {
                guard let text = CAOProfileParamDecl.text(from: item) else { return nil }
                enumValues.append(text)
            }
        }
        self.init(
            type: type,
            required: required,
            defaultValue: defaultValue,
            description: description,
            enumValues: enumValues
        )
    }

    /// 把一个 JSON 值翻成界面上的文本。类型对不上返回 nil。
    private static func text(from value: Any) -> String? {
        if let text = value as? String { return text }
        if let flag = value as? Bool { return flag ? "true" : "false" }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.doubleValue == number.doubleValue.rounded()
                ? String(number.intValue)
                : String(number.doubleValue)
        }
        return nil
    }
}

/// 界面上的一个参数行：所有值都按文本记，改完再由 App 拼回 YAML。
public struct CAOProfileParamRow: Equatable, Sendable, Identifiable {
    /// 参数名。
    public var name: String
    /// 类型：string / int / bool。
    public var type: String
    /// 是不是必填。
    public var required: Bool
    /// 默认值（空串表示没有）。
    public var defaultValue: String
    /// 允许的取值（逗号分隔的文本，空串表示没有）。
    public var allowedText: String
    /// 一行说明。
    public var description: String

    public var id: String {
        name + "|" + type + "|" + required.description + "|" + defaultValue + "|" + allowedText + "|" + description
    }

    public init(
        name: String = "",
        type: String = "string",
        required: Bool = false,
        defaultValue: String = "",
        allowedText: String = "",
        description: String = ""
    ) {
        self.name = name
        self.type = type
        self.required = required
        self.defaultValue = defaultValue
        self.allowedText = allowedText
        self.description = description
    }

    /// 允许的取值（按逗号切，空白去掉，空项丢掉）。
    public var allowedValues: [String] {
        allowedText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

/// 一行的错误：哪个字段错了，错在哪。
public struct CAOProfileParamRowErrors: Equatable, Sendable {
    /// 参数名的错误。
    public var name: String?
    /// 默认值的错误。
    public var defaultValue: String?
    /// 允许取值的错误。
    public var allowed: String?
    /// 说明的错误。
    public var description: String?

    public init(
        name: String? = nil,
        defaultValue: String? = nil,
        allowed: String? = nil,
        description: String? = nil
    ) {
        self.name = name
        self.defaultValue = defaultValue
        self.allowed = allowed
        self.description = description
    }

    /// 这行有没有错。
    public var isEmpty: Bool {
        name == nil && defaultValue == nil && allowed == nil && description == nil
    }
}

/// profile 的参数（params 块）：从文档里定位、按行改写、写出 YAML。
///
/// 规则照 CAO 服务端的 schema（agent_profile.schema.json 的 params 部分）：
/// 客户端先挡一道，服务端仍然说了算。
public enum CAOProfileParams {
    /// 一个 profile 最多声明多少个参数。
    public static let maxRows = 32
    /// 参数名的合法形状：字母开头，后面最多 63 个字母数字或 _ . -。
    public static let namePattern = "^[A-Za-z][A-Za-z0-9_.-]{0,63}$"
    /// 允许的取值最多多少个。
    public static let maxAllowedValues = 32
    /// 说明最多多少个字符。
    public static let maxDescriptionLength = 200
    /// 取值文本最多多少个字符。
    public static let maxValueLength = 512
    /// 参数名的提示语。
    public static let nameHint = "以字母开头，之后最多 63 个字母、数字、_ . 或 -"

    /// 参数类型。
    public enum ParamType: String, CaseIterable, Sendable {
        case string
        case int
        case bool
    }

    /// 参数名合不合法。
    public static func isValidName(_ name: String) -> Bool {
        name.range(of: namePattern, options: .regularExpression) != nil
    }

    /// 服务端读到的参数声明变成界面上的行。
    ///
    /// 返回 nil 表示有值界面表达不了（例如取值里带逗号），此时参数区只能留在文本里改。
    public static func rows(from decls: [String: CAOProfileParamDecl]) -> [CAOProfileParamRow]? {
        guard decls.count <= maxRows else { return nil }
        var rows: [CAOProfileParamRow] = []
        for name in decls.keys.sorted() {
            let decl = decls[name]!
            guard isValidName(name) else { return nil }
            guard decl.enumValues.count <= maxAllowedValues else { return nil }
            for value in decl.enumValues {
                guard !value.isEmpty, value == value.trimmingCharacters(in: .whitespaces), !value.contains(",") else {
                    return nil
                }
            }
            if let defaultValue = decl.defaultValue, defaultValue.isEmpty { return nil }
            rows.append(
                CAOProfileParamRow(
                    name: name,
                    type: decl.type,
                    required: decl.required,
                    defaultValue: decl.defaultValue ?? "",
                    allowedText: decl.enumValues.joined(separator: ", "),
                    description: decl.description
                )
            )
        }
        return rows
    }

    /// 每一行的错误。顺序与行顺序一致。
    ///
    /// 规则与服务端一致：必填不能有默认值、bool 不能有允许取值、
    /// 默认值必须是允许取值之一、取值不能重复、说明一行且不超过 200 字、
    /// 取值与默认值里不能有占位符。
    public static func rowErrors(_ rows: [CAOProfileParamRow]) -> [CAOProfileParamRowErrors] {
        var seen: Set<String> = []
        return rows.map { row in
            var errors = CAOProfileParamRowErrors()

            if row.name.isEmpty {
                errors.name = "填一个参数名"
            } else if !isValidName(row.name) {
                errors.name = nameHint
            } else if seen.contains(row.name) {
                errors.name = "已经有同名参数了"
            }
            seen.insert(row.name)

            let allowed = row.allowedValues
            if !allowed.isEmpty {
                if row.type == ParamType.bool.rawValue {
                    errors.allowed = "bool 参数不能有允许取值"
                } else if allowed.count > maxAllowedValues {
                    errors.allowed = "允许取值最多 \(maxAllowedValues) 个"
                } else {
                    var problem: String?
                    for value in allowed {
                        if value.contains("\n") || value.contains("\r") {
                            problem = "一个取值写一行"
                        } else if value.count > maxValueLength {
                            problem = "一个取值最多 \(maxValueLength) 个字符"
                        } else if hasPlaceholder(value) {
                            problem = "允许取值里不能有占位符"
                        } else if row.type == ParamType.int.rawValue && !isInteger(value) {
                            problem = "int 的允许取值要是整数"
                        }
                        if problem != nil { break }
                    }
                    if problem == nil, Set(allowed.map(canonical)).count != allowed.count {
                        problem = "允许取值不能重复"
                    }
                    errors.allowed = problem
                }
            }

            if !row.defaultValue.isEmpty {
                if row.required {
                    errors.defaultValue = "必填参数不能有默认值"
                } else if let problem = defaultProblem(type: row.type, value: row.defaultValue) {
                    errors.defaultValue = problem
                } else if !allowed.isEmpty
                    && !allowed.contains(where: { canonical($0) == canonical(row.defaultValue) }) {
                    errors.defaultValue = "默认值要用允许取值里的一个"
                }
            }

            if row.description.contains("\n") || row.description.contains("\r") {
                errors.description = "说明写一行"
            } else if row.description.count > maxDescriptionLength {
                errors.description = "说明最多 \(maxDescriptionLength) 个字符"
            }

            return errors
        }
    }

    /// 有没有哪一行有错（或者行数超了）。
    public static func hasErrors(_ rows: [CAOProfileParamRow]) -> Bool {
        if rows.count > maxRows { return true }
        return rowErrors(rows).contains { !$0.isEmpty }
    }

    /// 把参数写成一个 params 块（YAML 文本）。没有行就是空串。
    ///
    /// 布局照 CAO web 端编辑器：params 下面每个参数占两格缩进，
    /// 说明、类型、必填、允许取值、默认值各占一行，
    /// 什么都没有的参数写成一个空映射。
    public static func writeBlock(_ rows: [CAOProfileParamRow], eol: String = "\n") -> String {
        guard !rows.isEmpty else { return "" }
        var lines: [String] = ["params:"]
        for row in rows {
            var fields: [String] = []
            if !row.description.isEmpty {
                fields.append("description: " + CAOProfileDocumentText.quoted(row.description))
            }
            if row.type != ParamType.string.rawValue {
                fields.append("type: " + row.type)
            }
            if row.required {
                fields.append("required: true")
            }
            let allowed = row.allowedValues
            if !allowed.isEmpty {
                fields.append(
                    "enum: [" + allowed.map { scalar(type: row.type, value: $0) }.joined(separator: ", ") + "]"
                )
            }
            if !row.defaultValue.isEmpty {
                fields.append("default: " + scalar(type: row.type, value: row.defaultValue))
            }
            if fields.isEmpty {
                lines.append("  " + paramKey(row.name) + ": {}")
            } else {
                lines.append("  " + paramKey(row.name) + ":")
                lines.append(contentsOf: fields.map { "    " + $0 })
            }
        }
        return lines.map { $0 + eol }.joined()
    }

    /// 把文档里的 params 块换成这些行。
    ///
    /// 块外的字节一个都不动。文档里没有 params 块时，块插在 frontmatter 末尾。
    /// 遇到读不懂的写法（锚点、跨行值、重复键）就拒绝，文档原样返回。
    public static func splice(_ text: String, rows: [CAOProfileParamRow]) -> CAOProfileTextEdit {
        var lines = CAOProfileDocumentText.split(text)
        guard let frontmatter = CAOProfileDocumentText.frontmatter(of: lines) else {
            return .refused("这份文档没有 frontmatter，参数只能直接改文本")
        }

        // 找 params 键。只认顶格的裸键。
        var keyLine: Int?
        for index in frontmatter.firstLine..<frontmatter.closingLine {
            let line = lines.texts[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 顶格但不是裸键的写法：引号键、锚点或标签键，读不出 params 在哪，就不改。
            if CAOProfileDocumentText.isTopLevel(line), trimmed.contains("params") {
                if trimmed.hasPrefix("\"") || trimmed.hasPrefix("'") {
                    return .refused("params 键被加了引号，参数只能直接改文本")
                }
                if let first = trimmed.first, "&*!?".contains(first) {
                    return .refused("params 键用了锚点或标签，参数只能直接改文本")
                }
            }
            guard CAOProfileDocumentText.isBareKeyLine(line, key: "params") else { continue }
            if keyLine != nil {
                return .refused("frontmatter 里有多个 params，改不了")
            }
            keyLine = index
        }

        guard let keyLine else {
            guard !rows.isEmpty else { return .applied(text) }
            let eol = frontmatter.closingLine < lines.eols.count ? lines.eols[frontmatter.closingLine] : "\n"
            let block = writeBlock(rows, eol: eol)
            lines.texts.insert(block, at: frontmatter.closingLine)
            lines.eols.insert(eol, at: frontmatter.closingLine)
            return .applied(CAOProfileDocumentText.join(lines))
        }

        // params 那一行后面只能跟注释，不能跟行内值。
        let paramsLine = lines.texts[keyLine]
        let rest = String(paramsLine.dropFirst("params:".count)).trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty && !rest.hasPrefix("#") {
            return .refused("params 这一行写了行内值，参数只能直接改文本")
        }

        // 块的结束位置：下一个顶格的、非空非注释的行之前；末尾的空行与注释留在块外。
        var end = keyLine + 1
        while end < frontmatter.closingLine {
            let line = lines.texts[end]
            if CAOProfileDocumentText.isTopLevel(line) && !CAOProfileDocumentText.isBlankOrComment(line) {
                break
            }
            end += 1
        }
        while end > keyLine + 1 && CAOProfileDocumentText.isBlankOrComment(lines.texts[end - 1]) {
            end -= 1
        }

        // 块里每行都要读得懂：有锚点、值跨行都不改。
        for index in keyLine..<end {
            let line = lines.texts[index]
            if CAOProfileDocumentText.containsAnchor(line) {
                return .refused("params 块里用了锚点，参数只能直接改文本")
            }
            if CAOProfileDocumentText.leavesValueOpen(line) {
                return .refused("params 块里有跨行的值，参数只能直接改文本")
            }
        }

        let eol = lines.eols[keyLine].isEmpty ? "\n" : lines.eols[keyLine]
        let block = writeBlock(rows, eol: eol)
        if block.isEmpty {
            // 没有参数了：把块删掉（包括 params 那一行）。
            lines.texts.removeSubrange(keyLine..<end)
            lines.eols.removeSubrange(keyLine..<end)
        } else {
            var replacement = block.components(separatedBy: eol)
            if let last = replacement.last, last.isEmpty {
                replacement.removeLast()
            }
            lines.texts.replaceSubrange(keyLine..<end, with: replacement)
            lines.eols.replaceSubrange(keyLine..<end, with: Array(repeating: eol, count: replacement.count))
        }
        return .applied(CAOProfileDocumentText.join(lines))
    }

    // MARK: - 内部实现

    /// 参数名作为 YAML 的键：不合法的名字加引号。
    private static func paramKey(_ name: String) -> String {
        isValidName(name) ? name : CAOProfileDocumentText.quoted(name)
    }

    /// 一个取值按类型写成 YAML 标量：int 与 bool 裸写，其它加引号。
    private static func scalar(type: String, value: String) -> String {
        if type == ParamType.int.rawValue && isInteger(value) {
            return canonical(value)
        }
        if type == ParamType.bool.rawValue && (value == "true" || value == "false") {
            return value
        }
        return CAOProfileDocumentText.quoted(value)
    }

    /// 默认值的错误说明。
    private static func defaultProblem(type: String, value: String) -> String? {
        if value.contains("\n") || value.contains("\r") {
            return "默认值写一行"
        }
        if value.count > maxValueLength {
            return "默认值最多 \(maxValueLength) 个字符"
        }
        if hasPlaceholder(value) {
            return "默认值里不能有占位符"
        }
        if type == ParamType.int.rawValue && !isInteger(value) {
            return "int 的默认值要是整数"
        }
        if type == ParamType.bool.rawValue && value != "true" && value != "false" {
            return "bool 的默认值只能是 true 或 false"
        }
        return nil
    }

    /// 文本里有没有占位符。
    private static func hasPlaceholder(_ value: String) -> Bool {
        guard let start = value.range(of: "{{") else { return false }
        return value.range(of: "}}", range: start.upperBound..<value.endIndex) != nil
    }

    /// 是不是整数（最多 18 位，可带负号，不带前导零）。
    private static func isInteger(_ value: String) -> Bool {
        var digits = value
        if digits.hasPrefix("-") { digits.removeFirst() }
        guard !digits.isEmpty, digits.count <= 18 else { return false }
        guard digits.allSatisfy({ $0.isNumber }) else { return false }
        if digits.count > 1 && digits.hasPrefix("0") { return false }
        return true
    }

    /// 整数的规范写法：去掉前导零与 -0。
    private static func canonical(_ value: String) -> String {
        var digits = value
        var negative = false
        if digits.hasPrefix("-") {
            negative = true
            digits.removeFirst()
        }
        while digits.count > 1 && digits.hasPrefix("0") { digits.removeFirst() }
        if negative && digits != "0" { return "-" + digits }
        return digits
    }
}
