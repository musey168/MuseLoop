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
///
/// **与 CAO Web UI 的一处有意差异（不是 bug）**：CAO Web UI 的 coerceInput
/// 对声明成 bool 的行是「只要不是 true 就当 false」（不报错），
/// 对声明成 int 的行是「能 parse 成整数就发数字，否则报 Must be a whole number」。
/// MuseLoop 这边更严：bool 行只认 true / false，其它值（空、yes、1 之类）直接标错并拦住启动；
/// int 行只认纯十进制整数（042、12abc 这类一律标错）。
/// 之所以更严：CAO 服务端会按声明的类型校验入参（类型不对回 400），
/// 在界面上先拦下来能少跑一次，报错也更直白。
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

    /// 两份入参是不是同一份（用来判断待批的计划还作不作数）。
    ///
    /// CAO 的计划绑定脚本与**解析后的入参**（服务端会回 plan_inputs_changed）：
    /// 入参一改，批准的就是旧入参的计划，所以界面要把那个计划作废。
    /// 值只有字符串、整数、布尔三种，比较时统一写成文本再比。
    public static func inputsMatch(_ lhs: [String: Any], _ rhs: [String: Any]) -> Bool {
        canonical(lhs) == canonical(rhs)
    }

    /// 入参的规范形式：键 → 值的文本。
    private static func canonical(_ payload: [String: Any]) -> [String: String] {
        var out: [String: String] = [:]
        for (key, value) in payload {
            if let flag = value as? Bool {
                out[key] = flag ? "true" : "false"
            } else if let number = value as? Int {
                out[key] = String(number)
            } else {
                out[key] = String(describing: value)
            }
        }
        return out
    }

    /// 入参的一行人话（给界面显示用）：token=TOKEN-A，count=3。
    public static func summary(of payload: [String: Any]) -> String {
        let canonicalForm = canonical(payload)
        return canonicalForm.keys.sorted().map { key in
            key + "=" + canonicalForm[key]!
        }.joined(separator: "，")
    }
}
