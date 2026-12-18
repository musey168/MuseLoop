import Foundation

/// 启动表单里的一行输入（票 #52 的 B10）。
///
/// 一行就是「输入名 + 输入值」，外加从 workflow 声明里带来的类型、
/// 是否必填与默认值。类型与默认值只是提示，真正的校验在服务端
/// （CAO 按 spec.inputs 校验，类型不对回 400）。
public struct CAOWorkflowInputRow: Equatable, Sendable, Identifiable {
    /// 行标识：编辑时用来认出同一行。
    public let id: String
    /// 输入名（提交时用的键）。
    public var key: String
    /// 输入值（界面上的文本）。
    public var value: String
    /// 声明的类型：string / int / bool / path。空表示这条没在声明里。
    public var type: String
    /// 是否必填。
    public var required: Bool
    /// 声明里的默认值（原文文本）。没有就是 nil。
    public var defaultValue: String?

    public init(
        id: String,
        key: String,
        value: String = "",
        type: String = "",
        required: Bool = false,
        defaultValue: String? = nil
    ) {
        self.id = id
        self.key = key
        self.value = value
        self.type = type
        self.required = required
        self.defaultValue = defaultValue
    }

    /// 类型的中文说法（界面上的小字）。
    public var typeDisplayName: String {
        switch type {
        case "int": return "整数"
        case "bool": return "布尔"
        case "path": return "路径"
        case "string": return "文本"
        default: return "文本"
        }
    }
}

/// 启动表单的构造与取值。
///
/// 值的类型换算照 CAO 命令行的规则（cli/commands/workflow.py 的 _coerce）：
/// 声明成 int 的行要发 JSON 数字，声明成 bool 的行要发 JSON 布尔，
/// 发成字符串服务端会回 400。发不出去的行在界面上直接标红，不让用户白跑一次。
public enum CAOWorkflowInputForm {
    /// 从 workflow 声明的 inputs 生成表单行。
    ///
    /// 必填的排在前面，默认值填进去（没有默认值就留空）。
    public static func rows(from decls: [CAOWorkflowInputDecl]) -> [CAOWorkflowInputRow] {
        let rows = decls.map { decl in
            CAOWorkflowInputRow(
                id: "declared:" + decl.name,
                key: decl.name,
                value: decl.defaultValue ?? "",
                type: decl.type,
                required: decl.required,
                defaultValue: decl.defaultValue
            )
        }
        let sorted = rows.sorted { lhs, rhs in
            if lhs.required != rhs.required { return lhs.required && !rhs.required }
            return lhs.key < rhs.key
        }
        return sorted
    }

    /// 一行换算成服务端要的样子。
    ///
    /// 返回值：值（可以没有：空值不提交，让服务端用默认值），
    /// 以及错误说明（这一行填错了，界面标红并拦住启动）。
    public static func coerce(_ row: CAOWorkflowInputRow) -> (value: Any?, error: String?) {
        let text = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch row.type {
        case "bool":
            let low = text.lowercased()
            if low == "true" { return (true, nil) }
            if low == "false" || low.isEmpty { return (false, nil) }
            return (nil, "只能是 true 或 false")
        case "int":
            if text.isEmpty { return (nil, nil) }
            guard let number = Int(text), String(number) == text || text.hasPrefix("+") else {
                return (nil, "必须是整数")
            }
            return (number, nil)
        case "string", "path":
            return (row.value, nil)
        default:
            // 声明之外的行：跟 CLI 一样猜——true/false 当布尔，纯整数当数字，其余当文本。
            let low = text.lowercased()
            if low == "true" { return (true, nil) }
            if low == "false" { return (false, nil) }
            if !text.isEmpty, let number = Int(text) { return (number, nil) }
            return (row.value, nil)
        }
    }

    /// 表单里所有填错的行（每行一句人话）。
    public static func errors(in rows: [CAOWorkflowInputRow]) -> [String] {
        rows.enumerated().compactMap { index, row in
            let (_, error) = coerce(row)
            guard let error else { return nil }
            let name = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            return (name.isEmpty ? "第 " + String(index + 1) + " 行" : name) + "：" + error
        }
    }

    /// 表单换算成提交给服务端的入参。
    ///
    /// 只有键名非空、且换算不出错的行才进 payload。
    public static func payload(from rows: [CAOWorkflowInputRow]) -> [String: Any] {
        var payload: [String: Any] = [:]
        for row in rows {
            let key = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            let (value, error) = coerce(row)
            guard error == nil, let value else { continue }
            payload[key] = value
        }
        return payload
    }
}
