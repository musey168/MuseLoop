import Foundation

/// 一个 workflow 的输入声明（spec 的 inputs 里的一项）。
public struct CAOWorkflowInputDecl: Equatable, Sendable, Identifiable {
    /// 输入名。
    public let name: String
    /// 类型：string / int / bool / path。
    public let type: String
    /// 是否必填。
    public let required: Bool
    /// 默认值（按原文写成文本）。没有就是 nil。
    public let defaultValue: String?

    public var id: String { name }

    public init(name: String, type: String, required: Bool, defaultValue: String? = nil) {
        self.name = name
        self.type = type
        self.required = required
        self.defaultValue = defaultValue
    }
}

/// spec 里的一个步骤。
public struct CAOWorkflowSpecStep: Equatable, Sendable {
    /// 步骤标识。
    public let id: String
    /// 用哪个 provider（codex 等）。
    public let provider: String
    /// 用哪个 profile。
    public let agent: String
    /// 给这个 profile 的指令。
    public let prompt: String
    /// 怎么把步骤交给 agent：handoff / assign / send_message。
    public let call: String
    /// 步骤参数（键值对）。
    public let params: [WorkflowParamEntry]
    /// 失败后重试几次（额外尝试次数）。没有就是 nil。
    public let retries: Int?
    /// 失败后怎么办：halt / continue。没有就是 nil。
    public let onFailure: String?
    /// 编辑器表示不了的字段名（非空才记）。这些字段存在时这个步骤不可编辑。
    public let blockingFields: [String]

    public init(
        id: String,
        provider: String,
        agent: String,
        prompt: String,
        call: String,
        params: [WorkflowParamEntry],
        retries: Int?,
        onFailure: String?,
        blockingFields: [String]
    ) {
        self.id = id
        self.provider = provider
        self.agent = agent
        self.prompt = prompt
        self.call = call
        self.params = params
        self.retries = retries
        self.onFailure = onFailure
        self.blockingFields = blockingFields
    }
}

/// 步骤参数的一对键值。
public struct WorkflowParamEntry: Equatable, Sendable {
    /// 参数名。
    public let key: String
    /// 参数值（文本）。
    public let value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// GET /workflows/{name} 返回的 spec 文档。
///
/// 声明式（YAML）workflow 的正文里有 name、description、mode、inputs、steps，
/// 另外还有 path、source、content_hash（文件字节的 sha256），
/// 编辑器靠 content_hash 做乐观并发：保存时带上读到的那个值，
/// 别人在你打开之后改过这个文件，服务端会回 409 而不是覆盖。
public struct CAOWorkflowSpecDocument: Equatable, Sendable {
    /// workflow 名。
    public let name: String
    /// 说明。
    public let description: String
    /// 形态：sequential / parallel / pipeline / loop（脚本型是 script）。
    public let mode: String
    /// 输入声明。
    public let inputs: [CAOWorkflowInputDecl]
    /// 步骤。
    public let steps: [CAOWorkflowSpecStep]
    /// spec 文件在本机的路径。
    public let path: String
    /// spec 文件的原文。
    public let source: String
    /// 文件字节的 sha256。
    public let contentHash: String

    public init(
        name: String,
        description: String,
        mode: String,
        inputs: [CAOWorkflowInputDecl],
        steps: [CAOWorkflowSpecStep],
        path: String,
        source: String,
        contentHash: String
    ) {
        self.name = name
        self.description = description
        self.mode = mode
        self.inputs = inputs
        self.steps = steps
        self.path = path
        self.source = source
        self.contentHash = contentHash
    }

    /// 是不是脚本型（Python）workflow。脚本型不在编辑器里改。
    public var isScript: Bool {
        mode == "script" || path.hasSuffix(".py")
    }

    /// 从 GET /workflows/{name} 的正文解析。缺 name 时这份文档不算。
    public init?(json: [String: Any]) {
        let name = json["name"] as? String ?? ""
        guard !name.isEmpty else { return nil }

        var inputs: [CAOWorkflowInputDecl] = []
        if let raw = json["inputs"] as? [String: Any] {
            for key in raw.keys.sorted() {
                let decl = raw[key] as? [String: Any] ?? [:]
                var defaultText: String? = nil
                if let value = decl["default"], !(value is NSNull) {
                    defaultText = Self.text(of: value)
                }
                inputs.append(
                    CAOWorkflowInputDecl(
                        name: key,
                        type: decl["type"] as? String ?? "string",
                        required: decl["required"] as? Bool ?? false,
                        defaultValue: defaultText
                    )
                )
            }
        }

        var steps: [CAOWorkflowSpecStep] = []
        for raw in (json["steps"] as? [[String: Any]]) ?? [] {
            var params: [WorkflowParamEntry] = []
            if let rawParams = raw["params"] as? [String: Any] {
                for key in rawParams.keys.sorted() {
                    params.append(WorkflowParamEntry(key: key, value: Self.text(of: rawParams[key] ?? "")))
                }
            }
            steps.append(
                CAOWorkflowSpecStep(
                    id: raw["id"] as? String ?? "",
                    provider: raw["provider"] as? String ?? "",
                    agent: raw["agent"] as? String ?? "",
                    prompt: raw["prompt"] as? String ?? "",
                    call: raw["call"] as? String ?? "handoff",
                    params: params,
                    retries: raw["retries"] as? Int,
                    onFailure: raw["on_failure"] as? String,
                    blockingFields: Self.blockingFields(in: raw)
                )
            )
        }

        self.init(
            name: name,
            description: json["description"] as? String ?? "",
            mode: json["mode"] as? String ?? "sequential",
            inputs: inputs,
            steps: steps,
            path: json["path"] as? String ?? "",
            source: json["source"] as? String ?? "",
            contentHash: json["content_hash"] as? String ?? ""
        )
    }

    /// 编辑器表示不了的步骤字段名（只看有值的）。
    ///
    /// 编辑器只能改 id、provider、agent、prompt、call、params、retries、on_failure。
    /// 文件里写了别的字段，重新生成整份文件就会把它弄丢，
    /// 所以这样的 workflow 只读打开，并把这些字段名报给人。
    private static func blockingFields(in raw: [String: Any]) -> [String] {
        let editable: Set<String> = [
            "id", "provider", "agent", "prompt", "call", "params", "retries", "on_failure"
        ]
        var out: [String] = []
        for key in raw.keys.sorted() {
            guard !editable.contains(key) else { continue }
            guard let value = raw[key] else { continue }
            if value is NSNull { continue }
            if let text = value as? String, text.isEmpty { continue }
            out.append(key)
        }
        return out
    }

    /// 一个 JSON 值写成文本（数字、布尔都按原文）。
    private static func text(of value: Any) -> String {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        if value is NSNull { return "" }
        return String(describing: value)
    }
}

/// 校验结果（POST /workflows/validate 的返回）。
public struct CAOWorkflowValidation: Equatable, Sendable {
    /// 结论：pass / pass_reserved / fail。
    public let status: String
    /// 出错原因。status 是 fail 时有值。
    public let errors: [String]
    /// 还没建成的构造的说明。status 是 pass_reserved 时有值。
    public let reservedNotes: [String]

    public init(status: String, errors: [String], reservedNotes: [String]) {
        self.status = status
        self.errors = errors
        self.reservedNotes = reservedNotes
    }

    /// 从校验接口的正文解析。
    public init?(json: [String: Any]) {
        guard let status = json["status"] as? String else { return nil }
        self.init(
            status: status,
            errors: json["errors"] as? [String] ?? [],
            reservedNotes: json["reserved_notes"] as? [String] ?? []
        )
    }

    /// 能不能通过（fail 不通过，其余算通过）。
    public var isPass: Bool {
        status != "fail"
    }

    /// 结论的中文说法。
    public var statusDisplayName: String {
        switch status {
        case "pass": return "通过"
        case "pass_reserved": return "通过（含未建成的构造）"
        case "fail": return "不通过"
        default: return status
        }
    }
}

/// 保存结果（POST /workflows 与 PUT /workflows/{name} 的返回）。
public struct CAOWorkflowWriteResult: Equatable, Sendable {
    /// workflow 名。
    public let name: String
    /// spec 文件落地的路径。
    public let path: String
    /// 写完之后文件字节的 sha256。下次保存要带它。
    public let contentHash: String
    /// 校验结论（声明式 workflow 有，脚本型没有）。
    public let status: String?
    /// 未建成的构造的说明。
    public let reservedNotes: [String]

    public init(name: String, path: String, contentHash: String, status: String? = nil, reservedNotes: [String] = []) {
        self.name = name
        self.path = path
        self.contentHash = contentHash
        self.status = status
        self.reservedNotes = reservedNotes
    }

    /// 从保存接口的正文解析。
    public init?(json: [String: Any]) {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        self.init(
            name: name,
            path: json["path"] as? String ?? "",
            contentHash: json["content_hash"] as? String ?? "",
            status: json["status"] as? String,
            reservedNotes: json["reserved_notes"] as? [String] ?? []
        )
    }
}
