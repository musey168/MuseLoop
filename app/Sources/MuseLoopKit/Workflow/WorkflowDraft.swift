import Foundation

/// 编辑器里的一个输入声明。
public struct WorkflowDraftInput: Equatable, Sendable, Identifiable {
    /// 输入名。
    public var name: String
    /// 类型：string / int / bool / path。
    public var type: String
    /// 是否必填。
    public var required: Bool
    /// 默认值（文本）。nil 表示没设。
    public var defaultValue: String?

    public var id: String { name }

    public init(name: String = "", type: String = "string", required: Bool = false, defaultValue: String? = nil) {
        self.name = name
        self.type = type
        self.required = required
        self.defaultValue = defaultValue
    }
}

/// 编辑器里的一个步骤参数。
public struct WorkflowDraftParam: Equatable, Sendable, Identifiable {
    /// 参数名。
    public var key: String
    /// 参数值。
    public var value: String

    public var id: String { key + "\u{0}" + value }

    public init(key: String = "", value: String = "") {
        self.key = key
        self.value = value
    }
}

/// 编辑器里的一个步骤。
public struct WorkflowDraftStep: Equatable, Sendable, Identifiable {
    /// 步骤标识。
    public var id: String
    /// 用哪个 provider。
    public var provider: String
    /// 用哪个 profile。
    public var agent: String
    /// 给这个 profile 的指令。
    public var prompt: String
    /// 怎么把步骤交给 agent。
    public var call: String
    /// 步骤参数。
    public var params: [WorkflowDraftParam]
    /// 失败后重试几次（文本，没设就是空串）。
    public var retries: String
    /// 失败后怎么办（空串表示没设）。
    public var onFailure: String

    public var identifier: String { id }

    public init(
        id: String = "",
        provider: String = "",
        agent: String = "",
        prompt: String = "",
        call: String = "handoff",
        params: [WorkflowDraftParam] = [],
        retries: String = "",
        onFailure: String = ""
    ) {
        self.id = id
        self.provider = provider
        self.agent = agent
        self.prompt = prompt
        self.call = call
        self.params = params
        self.retries = retries
        self.onFailure = onFailure
    }
}

/// 编辑器里的一份 workflow 草稿。
///
/// 这是「可视化编辑」的中枢：界面改的是它，
/// 它能生成整份 YAML 文件（重新生成，所以文件里的注释不会保留），
/// 也能先在本地挑出明显的错（名字、步骤 id、参数等）。
/// 服务端始终是权威：保存前会拿生成的 YAML 去服务端校验。
public struct WorkflowDraft: Equatable, Sendable {
    /// workflow 名。
    public var name: String
    /// 说明。
    public var description: String
    /// 输入声明。
    public var inputs: [WorkflowDraftInput]
    /// 步骤。
    public var steps: [WorkflowDraftStep]

    public init(
        name: String = "",
        description: String = "",
        inputs: [WorkflowDraftInput] = [],
        steps: [WorkflowDraftStep] = []
    ) {
        self.name = name
        self.description = description
        self.inputs = inputs
        self.steps = steps
    }

    /// 可用的 call 类型。
    public static let callTypes = ["handoff", "assign", "send_message"]
    /// 可用的输入类型。
    public static let inputTypes = ["string", "int", "bool", "path"]
    /// 可用的 on_failure 取值。
    public static let onFailureTypes = ["halt", "continue"]

    /// workflow 名的合法写法（与服务端一致）。
    public static let namePattern = "^[A-Za-z0-9_-]{1,64}$"
    /// 参数名的合法写法（与服务端一致）。
    public static let paramKeyPattern = "^[A-Za-z][A-Za-z0-9_.-]{0,63}$"
    /// 一个步骤最多几个参数（与服务端一致）。
    public static let maxParams = 32
    /// 一个参数值最多几个字符（与服务端一致）。
    public static let maxParamValueChars = 512

    /// 一份空的新 workflow：一个空步骤。
    public static func newWorkflow() -> WorkflowDraft {
        WorkflowDraft(steps: [WorkflowDraftStep(id: "step-1")])
    }

    // MARK: - 从 spec 载入

    /// 载入一份 spec 文档。
    ///
    /// 编辑器只能表示 id、provider、agent、prompt、call、params、retries、on_failure。
    /// 文件里写了别的字段，重新生成整份文件就会把它弄丢，
    /// 所以这种情况返回 blocked，并把挡路的字段名报给人。
    public static func load(from document: CAOWorkflowSpecDocument) -> WorkflowDraftLoad {
        var blocking: [String] = []
        if document.isScript {
            blocking.append("脚本型 workflow（请直接编辑 .py 文件）")
        }
        if document.mode != "sequential" {
            blocking.append("mode: " + document.mode)
        }
        for input in document.inputs {
            if !inputTypes.contains(input.type) {
                blocking.append("input '" + input.name + "': type " + input.type)
            }
        }
        var steps: [WorkflowDraftStep] = []
        for (index, step) in document.steps.enumerated() {
            let label = "step '" + (step.id.isEmpty ? String(index + 1) : step.id) + "'"
            for field in step.blockingFields {
                blocking.append(label + ": " + field)
            }
            if !callTypes.contains(step.call) {
                blocking.append(label + ": call " + step.call)
            }
            if let onFailure = step.onFailure, !onFailureTypes.contains(onFailure) {
                blocking.append(label + ": on_failure " + onFailure)
            }
            steps.append(
                WorkflowDraftStep(
                    id: step.id,
                    provider: step.provider,
                    agent: step.agent,
                    prompt: step.prompt,
                    call: step.call,
                    params: step.params.map { WorkflowDraftParam(key: $0.key, value: $0.value) },
                    retries: step.retries.map { String($0) } ?? "",
                    onFailure: step.onFailure ?? ""
                )
            )
        }
        guard blocking.isEmpty else {
            return .blocked(blocking)
        }
        return .ready(
            WorkflowDraft(
                name: document.name,
                description: document.description,
                inputs: document.inputs.map {
                    WorkflowDraftInput(
                        name: $0.name,
                        type: $0.type,
                        required: $0.required,
                        defaultValue: $0.defaultValue
                    )
                },
                steps: steps
            )
        )
    }

    // MARK: - 编辑动作

    /// 加一个步骤，标识取没被占用的第一个 step-N。
    public mutating func addStep() {
        steps.append(WorkflowDraftStep(id: nextStepID()))
    }

    /// 删掉第 index 个步骤。
    public mutating func removeStep(at index: Int) {
        guard steps.indices.contains(index) else { return }
        steps.remove(at: index)
    }

    /// 把第 index 个步骤往上挪一位。
    public mutating func moveStep(at index: Int, offset: Int) {
        let target = index + offset
        guard steps.indices.contains(index), steps.indices.contains(target) else { return }
        let step = steps.remove(at: index)
        steps.insert(step, at: target)
    }

    /// 改第 index 个步骤的某几个字段。
    public mutating func updateStep(at index: Int, _ change: (inout WorkflowDraftStep) -> Void) {
        guard steps.indices.contains(index) else { return }
        change(&steps[index])
    }

    /// 改第 index 个输入的某几个字段。
    public mutating func updateInput(at index: Int, _ change: (inout WorkflowDraftInput) -> Void) {
        guard inputs.indices.contains(index) else { return }
        change(&inputs[index])
    }

    /// 加一个输入。
    public mutating func addInput() {
        inputs.append(WorkflowDraftInput())
    }

    /// 删掉第 index 个输入。
    public mutating func removeInput(at index: Int) {
        guard inputs.indices.contains(index) else { return }
        inputs.remove(at: index)
    }

    /// 还没被占用的第一个 step-N 标识。
    public func nextStepID() -> String {
        let used = Set(steps.map { $0.id })
        var n = steps.count + 1
        while used.contains("step-" + String(n)) { n += 1 }
        return "step-" + String(n)
    }

    // MARK: - 生成 YAML

    /// 生成整份 YAML 文件的内容。
    ///
    /// 键名照常写，字符串一律写成双引号标量（JSON 的双引号写法在 YAML 里也成立），
    /// 整数与布尔值裸露写：服务端要按声明的类型读默认值，写成字符串会被判错。
    public func yaml() -> String {
        var lines: [String] = []
        lines.append("name: " + Self.quote(name))
        lines.append("description: " + Self.quote(description))
        lines.append("mode: \"sequential\"")

        if inputs.isEmpty {
            lines.append("inputs: {}")
        } else {
            lines.append("inputs:")
            for input in inputs {
                lines.append("  " + input.name + ":")
                lines.append("    type: " + Self.quote(input.type))
                if input.required {
                    lines.append("    required: true")
                }
                if let value = input.defaultValue {
                    lines.append("    default: " + Self.scalar(value, type: input.type))
                }
            }
        }

        if steps.isEmpty {
            lines.append("steps: []")
        } else {
            lines.append("steps:")
            for step in steps {
                lines.append("  - id: " + Self.quote(step.id))
                lines.append("    provider: " + Self.quote(step.provider))
                lines.append("    agent: " + Self.quote(step.agent))
                lines.append("    call: " + Self.quote(step.call))
                let params = step.params.filter { !$0.key.isEmpty }
                if !params.isEmpty {
                    lines.append("    params:")
                    for param in params {
                        lines.append("      " + param.key + ": " + Self.quote(param.value))
                    }
                }
                lines.append("    prompt: " + Self.quote(step.prompt))
                if !step.retries.trimmingCharacters(in: .whitespaces).isEmpty {
                    lines.append("    retries: " + Self.scalar(step.retries, type: "int"))
                }
                if !step.onFailure.isEmpty {
                    lines.append("    on_failure: " + Self.quote(step.onFailure))
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - 本地校验

    /// 本地挑出明显的错，键是字段路径。
    ///
    /// 这些规则照抄服务端（名字、步骤 id、参数名与参数值、重试次数），
    /// 让错显示在对应字段旁边，而不是等服务端回 400。
    /// 服务端仍然是权威：它会再检查一遍。
    public func validationErrors() -> [String: String] {
        var errors: [String: String] = [:]
        if !Self.isValidName(name) {
            errors["name"] = "填 1 到 64 个字母、数字、下划线或连字符。"
        }
        for (index, input) in inputs.enumerated() {
            let at = "inputs." + String(index)
            if !Self.isValidName(input.name) {
                errors[at + ".name"] = "填 1 到 64 个字母、数字、下划线或连字符。"
            }
            if let value = input.defaultValue {
                if input.type == "int", Self.intText(value) == nil {
                    errors[at + ".default"] = "默认值要是整数。"
                }
                if input.type == "bool", value != "true", value != "false" {
                    errors[at + ".default"] = "默认值要是 true 或 false。"
                }
            }
        }
        if steps.isEmpty {
            errors["steps"] = "至少要有一个步骤。"
        }
        var seenStepIDs: Set<String> = []
        var repeatedStepIDs: Set<Int> = []
        for (index, step) in steps.enumerated() where !step.id.isEmpty {
            if !seenStepIDs.insert(step.id).inserted {
                repeatedStepIDs.insert(index)
            }
        }
        for (index, step) in steps.enumerated() {
            let at = "steps." + String(index)
            if !Self.isValidName(step.id) {
                errors[at + ".id"] = "填 1 到 64 个字母、数字、下划线或连字符。"
            } else if repeatedStepIDs.contains(index) {
                errors[at + ".id"] = "另一个步骤用了这个标识。"
            }
            if step.provider.trimmingCharacters(in: .whitespaces).isEmpty {
                errors[at + ".provider"] = "选一个 provider。"
            }
            if step.agent.trimmingCharacters(in: .whitespaces).isEmpty {
                errors[at + ".agent"] = "选一个 profile。"
            }
            if step.prompt.trimmingCharacters(in: .whitespaces).isEmpty {
                errors[at + ".prompt"] = "写一句指令。"
            }
            let retries = step.retries.trimmingCharacters(in: .whitespaces)
            if !retries.isEmpty {
                if let number = Self.intText(retries), number >= 0 {
                    // 合法：不用报错。
                } else {
                    errors[at + ".retries"] = "填 0 或更大的整数。"
                }
            }
            if step.params.count > Self.maxParams {
                errors[at + ".params"] = "一个步骤最多 " + String(Self.maxParams) + " 个参数。"
            }
            var seenParamKeys: Set<String> = []
            for (paramIndex, param) in step.params.enumerated() {
                let atParam = at + ".params." + String(paramIndex)
                if param.key.isEmpty {
                    errors[atParam + ".key"] = "填参数名，或删掉这一行。"
                } else if !Self.isValidParamKey(param.key) {
                    errors[atParam + ".key"] = "字母开头，之后最多 63 个字母、数字、下划线、点或连字符。"
                } else if !seenParamKeys.insert(param.key).inserted {
                    errors[atParam + ".key"] = "另一个参数用了这个名字。"
                }
                if let message = Self.paramValueError(param.value) {
                    errors[atParam + ".value"] = message
                }
            }
        }
        return errors
    }

    /// 某个字段路径上的错（没有就是 nil）。
    public func error(at path: String) -> String? {
        validationErrors()[path]
    }

    // MARK: - 规则细节

    /// 名字是否合法（workflow 名与步骤 id 同一条规则）。
    public static func isValidName(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 64 else { return false }
        return value.allSatisfy { character in
            character.isASCII
                && (character.isLetter || character.isNumber || character == "_" || character == "-")
        }
    }

    /// 参数名是否合法。
    public static func isValidParamKey(_ value: String) -> Bool {
        guard let first = value.first, first.isASCII, first.isLetter else { return false }
        guard value.count <= 64 else { return false }
        let rest = value.dropFirst()
        return rest.allSatisfy { character in
            character.isASCII
                && (character.isLetter || character.isNumber || character == "_" || character == "." || character == "-")
        }
    }

    /// 一段文本是不是整数（可带正负号）。
    public static func intText(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        var digits = Substring(trimmed)
        if digits.hasPrefix("-") || digits.hasPrefix("+") {
            digits = digits.dropFirst()
        }
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(trimmed)
    }

    /// 参数值的通用错（没有就是 nil）。
    public static func paramValueError(_ value: String) -> String? {
        if value.contains(where: { $0.isNewline }) {
            return "参数值不能有换行。"
        }
        if value.count > maxParamValueChars {
            return "参数值最多 " + String(maxParamValueChars) + " 个字符。"
        }
        if value.contains("{{") || value.contains("}}") {
            return "参数值在 workflow 写死，不能用 {{...}} 占位。"
        }
        return nil
    }

    /// 一个字符串写成 YAML 里的双引号标量。
    ///
    /// 用 JSON 的双引号写法：YAML 的双引号标量认同一批转义。
    /// 控制字符转成 \uXXXX，其余原样（UTF-8 直接写进文件）。
    public static func quote(_ value: String) -> String {
        var out = "\""
        for character in value.unicodeScalars {
            switch character {
            case "\"":
                out += "\\\""
            case "\\":
                out += "\\\\"
            case "\n":
                out += "\\n"
            case "\r":
                out += "\\r"
            case "\t":
                out += "\\t"
            default:
                if character.value < 0x20 {
                    out += "\\u" + String(format: "%04x", character.value)
                } else {
                    out.unicodeScalars.append(character)
                }
            }
        }
        return out + "\""
    }

    /// 一个值按声明的类型写成 YAML 标量。
    ///
    /// 整型与布尔型要裸露写（服务端按声明的类型读默认值），
    /// 写不成对应类型时就退回字符串。
    public static func scalar(_ value: String, type: String) -> String {
        switch type {
        case "int":
            if let number = intText(value) { return String(number) }
            return quote(value)
        case "bool":
            if value == "true" || value == "false" { return value }
            return quote(value)
        default:
            return quote(value)
        }
    }
}

/// 载入一份 spec 的结果。
public enum WorkflowDraftLoad: Equatable, Sendable {
    /// 载入成功，编辑器可以改。
    case ready(WorkflowDraft)
    /// 这个 workflow 编辑器改不了：挡路的字段名。
    case blocked([String])
}
