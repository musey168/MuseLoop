import Foundation

/// 按 schema 把界面上的字段值拼成 profile 文档。
///
/// 拼法照 CAO Web UI 2.5.5 的 buildFrontmatter：每个值用 JSON 写法放在冒号后面
/// （`key: "text"` / `key: ["a","b"]` / `key: {"k":1}` / `key: true`）。
/// YAML 认 JSON 的流式写法，所以不用引一个 YAML 库，也不会把带冒号的说明写坏。
public enum CAOProfileFrontmatter {
    /// 拼出来的一行 frontmatter 字段。
    public struct Entry: Equatable, Sendable {
        /// 字段名。
        public let key: String
        /// 字段的 JSON 值（编码成文本）。
        public let json: String

        public init(key: String, json: String) {
            self.key = key
            self.json = json
        }
    }

    /// 一个字段的值转不成 JSON 时的错误（界面照字段标红）。
    public struct FieldError: Error, Equatable, Sendable, CustomStringConvertible {
        /// 错在哪个字段。
        public let field: String
        /// 人话说明。
        public let reason: String

        public init(field: String, reason: String) {
            self.field = field
            self.reason = reason
        }

        public var description: String { field + "：" + reason }
    }

    /// 把字段值转成 frontmatter 的一行。空值不出现在结果里。
    ///
    /// - Parameters:
    ///   - field: 字段定义（类型决定怎么解释文本）。
    ///   - text: 界面上的文本。
    public static func entry(for field: CAOProfileSchemaField, text: String) throws -> Entry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if field.isBoolean {
            let lowered = trimmed.lowercased()
            let flag: Bool
            switch lowered {
            case "true", "是", "1": flag = true
            case "false", "否", "0": flag = false
            default:
                throw FieldError(field: field.name, reason: "只能是 true 或 false")
            }
            return Entry(key: field.name, json: flag ? "true" : "false")
        }
        if field.isNumeric {
            guard let number = Double(trimmed), number.isFinite else {
                throw FieldError(field: field.name, reason: "要填一个数字")
            }
            let text = number == number.rounded() ? String(Int(number)) : String(number)
            return Entry(key: field.name, json: text)
        }
        if field.isArray {
            let items = trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !items.isEmpty else { return nil }
            let encoded = items.map { jsonString($0) }.joined(separator: ",")
            return Entry(key: field.name, json: "[" + encoded + "]")
        }
        if field.isObject {
            guard let data = trimmed.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data),
                  parsed is [String: Any] else {
                throw FieldError(field: field.name, reason: "要填一段 JSON 对象")
            }
            let encoded = try jsonText(parsed)
            return Entry(key: field.name, json: encoded)
        }
        return Entry(key: field.name, json: jsonString(trimmed))
    }

    /// 拼一份 profile 文档：frontmatter + 正文。
    ///
    /// - Parameters:
    ///   - name: profile 名（存储名，frontmatter 里必须是它）。
    ///   - fields: schema 字段定义。
    ///   - values: 字段名 → 界面上的文本。
    ///   - params: 参数行（写成一个 params 块）。
    ///   - body: 正文（系统提示词）。
    public static func document(
        name: String,
        fields: [CAOProfileSchemaField],
        values: [String: String],
        params: [CAOProfileParamRow],
        body: String
    ) throws -> String {
        var lines: [String] = ["---", "name: " + name]
        for field in fields where field.name != "name" {
            guard let entry = try entry(for: field, text: values[field.name] ?? "") else { continue }
            lines.append(entry.key + ": " + entry.json)
        }
        let paramsBlock = CAOProfileParams.writeBlock(params)
        if !paramsBlock.isEmpty {
            lines.append(paramsBlock.trimmingCharacters(in: .newlines))
        }
        lines.append("---")
        let prompt = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = lines.joined(separator: "\n") + "\n" + (prompt.isEmpty ? "" : "\n" + prompt + "\n")
        return text
    }

    /// 一个字符串的 JSON 写法（带引号，特殊字符转义）。
    private static func jsonString(_ text: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [text], options: [])
        guard let data, let encoded = String(data: data, encoding: .utf8) else {
            return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\") + "\""
        }
        // data 是 ["text"]，去掉外层的方括号与引号即得这个字符串的 JSON 写法。
        let trimmed = encoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("["), trimmed.hasSuffix("]") else { return "\"\"" }
        return String(trimmed.dropFirst().dropLast())
    }

    /// 一个 JSON 值的紧凑写法。
    private static func jsonText(_ value: Any) throws -> String {
        guard JSONSerialization.isValidJSONObject(value) else {
            throw FieldError(field: "", reason: "这个值编不成 JSON")
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        guard let text = String(data: data, encoding: .utf8) else {
            throw FieldError(field: "", reason: "这个值编不成 JSON 文本")
        }
        return text
    }
}
