import Foundation

/// 自动配置里一个值的来源。
///
/// 区分来源是为了让「值是谁定的」看得见：
/// - 模板自己说的（枚举、默认值）：语义安全，直接用；
/// - 我们凑的（候选池）：格式对但语义不一定对，落地前必须改，界面上要标出来；
/// - 挑不出来的：不给值，并说明为什么。
public enum CAOProfileConfigSource: String, Sendable {
    /// 模板自己列出的枚举值。
    case enumValue = "enum"
    /// 模板自己给的默认值。
    case defaultValue = "default"
    /// 我们凑出来的占位值：格式对，语义不一定对，落地前必须改。
    case placeholder = "placeholder"
}

/// 一个字段的自动配置结果。
public struct CAOProfileConfigFieldPlan {
    /// 字段名。
    public let field: String
    /// 字段说明（模板自带的）。
    public let description: String
    /// 填上的值。nil 表示挑不出安全的值。
    public let value: Any?
    /// 值的来源。挑不出值时是 nil。
    public let source: CAOProfileConfigSource?
    /// 挑不出安全值时的人话原因（不许静默）。
    public let reason: String?
    /// 我们拒绝使用的那份合成值（只在「schema 探测」与「把渲染结果里的假账号换成占位说明」时用）。
    public let refusedProbeValue: String?

    public init(
        field: String,
        description: String,
        value: Any?,
        source: CAOProfileConfigSource?,
        reason: String?,
        refusedProbeValue: String? = nil
    ) {
        self.field = field
        self.description = description
        self.value = value
        self.source = source
        self.reason = reason
        self.refusedProbeValue = refusedProbeValue
    }

    /// 这个值是不是占位值（落地前必须改）。
    public var isPlaceholder: Bool { self.source == .placeholder }
}

/// 一个模板的自动配置方案。
///
/// 约定（票 #51 第 1 条）：
/// - 挑不出**语义上安全**的值时，不许拿假值充数：字段进 `unresolvedFields`，并带人话原因；
/// - 凑出来的占位值进 `placeholderFields`，界面上要标「落地前必须改」；
/// - 模板自己声明的值（枚举、默认值）才是可以放心用的。
public struct CAOProfileConfigPlan {
    /// 模板标识。
    public let template: String
    /// 每个字段的结果（按 schema 里的顺序）。
    public let fields: [CAOProfileConfigFieldPlan]
    /// 必填字段名（从 schema 来）。
    public let requiredFields: Set<String>

    public init(
        template: String,
        fields: [CAOProfileConfigFieldPlan],
        requiredFields: Set<String>
    ) {
        self.template = template
        self.fields = fields
        self.requiredFields = requiredFields
    }

    /// 能自动填上的值。
    public var values: [String: Any] {
        var result: [String: Any] = [:]
        for field in self.fields {
            if let value = field.value { result[field.field] = value }
        }
        return result
    }

    /// 凑出来的占位值：落地前必须改。
    public var placeholderFields: [CAOProfileConfigFieldPlan] {
        self.fields.filter { $0.isPlaceholder }
    }

    /// 挑不出安全值的字段：自动配置不替用户编。
    public var unresolvedFields: [CAOProfileConfigFieldPlan] {
        self.fields.filter { $0.value == nil }
    }

    /// 必填里还没值的字段名。
    public var unresolvedRequiredFieldNames: [String] {
        self.unresolvedFields
            .map { $0.field }
            .filter { self.requiredFields.contains($0) }
    }

    /// 占位值提示（人话）。没有占位值时是 nil。
    public var placeholderNotice: String? {
        let names = self.placeholderFields.map { $0.field }
        guard !names.isEmpty else { return nil }
        return "这些字段填的是占位值（格式对、语义不一定对），落地前必须改：" + names.joined(separator: "、")
    }

    /// 挑不出值的提示（人话）。没有这类字段时是 nil。
    public var unresolvedNotice: String? {
        let parts = self.unresolvedFields.map { field -> String in
            field.description.isEmpty ? field.field : field.field + "（" + field.description + "）"
        }
        guard !parts.isEmpty else { return nil }
        return "这些字段自动配置不替你编，要你自己的真实值：" + parts.joined(separator: "、")
    }
}

/// 给模板生成一组能通过它自己 schema 的示例配置值。
///
/// 用途是「真跑一遍」的自动检查与自检：CAO 的模板 schema 里必填字段常常带 pattern
/// （例如 SQS 队列地址），随手填一个值会被服务端拒掉。这里的做法是：
/// 1. 有 enum 就取第一个取值（模板自己说的，语义安全）；
/// 2. 有默认值就用默认值（模板自己说的，语义安全）；
/// 3. 都没有时，从候选值池里挑第一个能匹配 pattern、并且**语义安全**的值（占位值，落地前必须改）；
/// 4. 挑不出来就记成「未解决」，并说明原因——不许拿假值充数。
///
/// 票 #51 第 1 条：以前第 3 步会挑到「格式对但语义错」的值，
/// 例如 AWS 模板的队列地址填成 `https://sqs.us-east-1.amazonaws.com/123456789012/demo`。
/// 那个值带着假账号，装出来的 profile 一跑就会真去连 AWS。
/// 现在这类值不再作为自动配置给出：字段会进 `unresolvedFields`，并给出人话原因。
public enum CAOProfileConfigFiller {
    /// 候选值池：只放**语义安全**的示例值。
    ///
    /// 「语义安全」的判据见 `isSemanticallySafe(_:)`：
    /// 不带云账号数字、不是指向真实服务端的地址。
    public static let candidates: [String] = [
        "demo",
        "sample",
        "test-agent",
        "us-east-1",
        "cn-north-1",
        "https://example.com/demo",
        "arn:aws:s3:::demo-bucket",
        "demo-table",
        "demo-bucket",
        "demo-queue",
        "10",
        "300",
        "true",
        "false"
    ]

    /// 探测用的候选值池：**只用于向服务端验 schema**，绝不用于安装或运行。
    ///
    /// 里面的值刻意包含带账号的地址与 ARN：schema 校验只关心形状，
    /// 但这份配置一旦被装进 profile 就会带着假账号去连真实服务端。
    public static let probeCandidates: [String] = candidates + [
        "https://sqs.us-east-1.amazonaws.com/123456789012/demo",
        "https://example.com/123456789012/demo",
        "arn:aws:states:us-east-1:123456789012:stateMachine:demo",
        "arn:aws:sqs:us-east-1:123456789012:demo"
    ]

    /// 文档域名：指向这些主机的地址不算「真实服务端」。
    public static let documentationHosts: Set<String> = [
        "example.com",
        "www.example.com",
        "example.org",
        "www.example.org",
        "localhost",
        "127.0.0.1"
    ]

    /// 账号数字（12 位）的匹配。
    private static let accountIdentifierPattern = try? NSRegularExpression(pattern: "[0-9]{12}")

    /// 一个值是不是**语义上安全**：不指向任何真实云账号或真实服务端。
    ///
    /// 判据：
    /// - 带 12 位账号数字的一律不安全（哪怕它只是一个数字字符串，或混在普通文本里）；
    /// - 是 URL 的，主机还必须是文档域名（example.com 之类）；指向 amazonaws.com 这类真实服务端的地址不安全；
    /// - 其它文本安全（名字、区域、普通数字这类不会自己跑去连谁）。
    public static func isSemanticallySafe(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // 账号数字：任何形态都不安全。
        if self.containsAccountIdentifier(text) { return false }
        if let host = self.host(of: text) {
            return self.documentationHosts.contains(host.lowercased())
        }
        return true
    }

    /// URL 里的主机名（不是 URL 时是 nil）。
    private static func host(of text: String) -> String? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return nil }
        guard scheme == "http" || scheme == "https" else { return nil }
        return url.host
    }

    /// 文本里有没有 12 位的账号数字。
    private static func containsAccountIdentifier(_ text: String) -> Bool {
        guard let pattern = self.accountIdentifierPattern else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return pattern.firstMatch(in: text, options: [], range: range) != nil
    }

    /// 文本里的 12 位账号数字（可能有多个，按出现顺序）。
    ///
    /// 中和时要用：模板正文常把配置值里的账号**再拼一次**
    /// （例如 IAM 那段写 `queue_url.split('/')[3]`），
    /// 只替换整个配置值，派生出来的账号会漏掉。
    public static func accountIdentifiers(in text: String) -> [String] {
        guard let pattern = self.accountIdentifierPattern else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var found: [String] = []
        var cursor = range.location
        while cursor < range.length {
            let searchRange = NSRange(location: cursor, length: range.length - cursor)
            guard let match = pattern.firstMatch(
                in: text,
                options: [],
                range: searchRange
            ) else { break }
            found.append((text as NSString).substring(with: match.range))
            cursor = match.range.location + match.range.length
        }
        return found
    }

    /// 给一个模板的 schema 配出一组值（只给语义安全的值）。
    ///
    /// - Returns: 字段名到值的映射；挑不出必填字段的值时返回 nil。
    public static func config(for schema: CAOProfileTemplateSchema) -> [String: Any]? {
        let plan = self.plan(for: schema)
        guard plan.unresolvedRequiredFieldNames.isEmpty else { return nil }
        return plan.values
    }

    /// 给一个模板的 schema 出一份方案：哪些能填、哪些是占位值、哪些挑不出来。
    public static func plan(for schema: CAOProfileTemplateSchema) -> CAOProfileConfigPlan {
        var plans: [CAOProfileConfigFieldPlan] = []
        for field in schema.fields {
            plans.append(self.plan(for: field))
        }
        return CAOProfileConfigPlan(
            template: schema.template,
            fields: plans,
            requiredFields: schema.requiredFieldNames
        )
    }

    /// 单个字段的方案。
    public static func plan(for field: CAOProfileTemplateField) -> CAOProfileConfigFieldPlan {
        // 一、模板给了枚举：形状由枚举定死了，不能拿别的值去凑。
        if !field.enumValues.isEmpty {
            for enumValue in field.enumValues {
                guard self.matches(enumValue, field: field) else { continue }
                guard self.isSemanticallySafe(enumValue) else { continue }
                return CAOProfileConfigFieldPlan(
                    field: field.name,
                    description: field.description,
                    value: self.typed(enumValue, as: field.type),
                    source: .enumValue,
                    reason: nil
                )
            }
            // 枚举值都指向真实资源：不给值，并说清楚。
            let offending = field.enumValues.first { !self.isSemanticallySafe($0) } ?? field.enumValues[0]
            return CAOProfileConfigFieldPlan(
                field: field.name,
                description: field.description,
                value: nil,
                source: nil,
                reason: "模板给的枚举值 " + offending + " 指向具体的云账号/服务端，自动配置不替你用它",
                refusedProbeValue: offending
            )
        }

        // 二、模板自己说的：默认值。语义安全，直接用。
        if let defaultValue = field.defaultValue, self.matches(defaultValue, field: field) {
            if self.isSemanticallySafe(defaultValue) {
                return CAOProfileConfigFieldPlan(
                    field: field.name,
                    description: field.description,
                    value: self.typed(defaultValue, as: field.type),
                    source: .defaultValue,
                    reason: nil
                )
            }
            // 模板自带的默认值也指向真实资源：不用它，也不静默。
            return CAOProfileConfigFieldPlan(
                field: field.name,
                description: field.description,
                value: nil,
                source: nil,
                reason: "模板自带的默认值指向具体的云账号/服务端，自动配置不替你用它",
                refusedProbeValue: defaultValue
            )
        }

        // 二、候选池：只挑语义安全的。
        var refused: String?
        for candidate in self.candidates {
            guard self.matches(candidate, field: field) else { continue }
            guard self.isSemanticallySafe(candidate) else {
                refused = candidate
                continue
            }
            return CAOProfileConfigFieldPlan(
                field: field.name,
                description: field.description,
                value: self.typed(candidate, as: field.type),
                source: .placeholder,
                reason: nil
            )
        }

        // 三、挑不出来：给原因，不给假值。
        //
        // 有「格式对但不安全」的候选（带账号的地址/ARN）时，说明这个字段要的是
        // 用户自己的真实资源，理由要写成这样，别让人以为是工具挑不出来。
        if refused == nil {
            for candidate in self.probeCandidates {
                guard self.matches(candidate, field: field) else { continue }
                guard !self.isSemanticallySafe(candidate) else { continue }
                refused = candidate
                break
            }
        }
        let reason: String
        if refused != nil {
            reason = "这个字段要你自己的真实资源（例如自己云账号里的队列地址），自动配置不替你编"
        } else if let pattern = field.pattern {
            reason = "挑不出符合格式要求（" + pattern + "）的示例值，自动配置不替你编"
        } else {
            reason = "挑不出合适的示例值，自动配置不替你编"
        }
        return CAOProfileConfigFieldPlan(
            field: field.name,
            description: field.description,
            value: nil,
            source: nil,
            reason: reason,
            refusedProbeValue: refused
        )
    }

    /// 探测用配置：形状完整、可以发给服务端验 schema。
    ///
    /// **只用于问服务端「这份 schema 收不收」**，绝不用于安装或运行：
    /// 值里可能有带账号的地址与 ARN，装进 profile 就等于带着假账号去连真实服务端。
    public static func probeConfig(for schema: CAOProfileTemplateSchema) -> [String: Any]? {
        var config: [String: Any] = [:]
        for field in schema.fields {
            guard let value = self.probeValue(for: field) else { return nil }
            config[field.name] = value
        }
        return config
    }

    /// 探测用的单个字段值（按 enum → 默认值 → 探测候选池的顺序找）。
    ///
    /// 优先挑**语义安全**的值；实在挑不出来时（模板给的枚举/默认值本身就是
    /// 带账号的值），才用那份「形状对但带账号」的值——
    /// 它只发给服务端验 schema，装进 profile 之前会被中和掉。
    public static func probeValue(for field: CAOProfileTemplateField) -> Any? {
        // enum 字段：枚举值才是服务端认的形状。
        // 优先取语义安全的；都不安全时也取一个（只用于验 schema，装之前会中和）。
        if !field.enumValues.isEmpty {
            for enumValue in field.enumValues where self.isSemanticallySafe(enumValue) {
                return self.typed(enumValue, as: field.type)
            }
            return self.typed(field.enumValues[0], as: field.type)
        }
        if let defaultValue = field.defaultValue, self.matches(defaultValue, field: field) {
            // 默认值形状是对的，优先用它。
            // 默认值本身带账号时它仍然可以用作探测值（只发给服务端验 schema，装之前会中和）。
            return self.typed(defaultValue, as: field.type)
        }
        for candidate in self.probeCandidates {
            guard self.matches(candidate, field: field) else { continue }
            guard self.isSemanticallySafe(candidate) else { continue }
            return self.typed(candidate, as: field.type)
        }
        // 都不安全：给一份形状对的值（只用于验 schema，装之前会中和）。
        for candidate in self.probeCandidates {
            guard self.matches(candidate, field: field) else { continue }
            return self.typed(candidate, as: field.type)
        }
        return nil
    }

    /// 把渲染好的文档里那些「指向真实云账号」的值换成看得见的占位说明。
    ///
    /// 用在「真装一个模板看看装得进装不进」的检查与自检里：
    /// 装进去的 profile 带着假账号，一跑就会真去连 AWS。
    /// 换成占位说明之后，装进去的东西既跑不起来（连不成），又看得出这是占位。
    ///
    /// 判据是**探测值本身安不安全**，不是「字段有没有被挑不出来」：
    /// 模板的枚举值或默认值里就带真实账号时，那个值同样要中和。
    ///
    /// - Parameters:
    ///   - document: 服务端渲染出来的 profile 文档。
    ///   - probeConfig: 渲染时用的那份配置：用来知道文档里被写进去的是哪个值。
    public static func neutralizingAccountBoundValues(
        in document: String,
        probeConfig: [String: Any]
    ) -> String {
        var result = document
        for (field, probe) in probeConfig {
            let text = String(describing: probe)
            guard !text.isEmpty else { continue }
            guard !self.isSemanticallySafe(text) else { continue }
            // 先换掉整个值。
            result = result.replacingOccurrences(
                of: text,
                with: "<<这里要填你自己的 " + field + ">>"
            )
            // 再换掉它里面的账号数字：模板正文会把配置值里的账号**再拼一次**
            // （例如 IAM 那段用 queue_url 里的账号段），只换整值会漏掉这些派生写法。
            for account in self.accountIdentifiers(in: text) {
                result = result.replacingOccurrences(of: account, with: "<<你的账号>>")
            }
        }
        return result
    }

    /// 候选值合不合这个字段的规矩（pattern 与类型）。
    private static func matches(_ candidate: String, field: CAOProfileTemplateField) -> Bool {
        switch field.type {
        case "integer", "number":
            return Double(candidate) != nil
        case "boolean":
            return candidate == "true" || candidate == "false"
        default:
            break
        }
        // 有 pattern 就要按 pattern 挑值：随手填的候选值多半不合服务端的要求。
        //
        // 票 #48：必须整个字符串都符合 pattern。只匹配上一段是不够的：
        // pattern 是 "arn" 时 "not-an-arn" 也「匹配得上」，
        // 挑出来的值到了服务端会被拒（静默算错）。
        if let pattern = field.pattern {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
            let range = NSRange(candidate.startIndex..<candidate.endIndex, in: candidate)
            guard let match = regex.firstMatch(in: candidate, options: [], range: range) else { return false }
            return match.range == range
        }
        return true
    }

    /// 把文本按字段类型转成 JSON 值。
    private static func typed(_ value: String, as type: String) -> Any {
        switch type {
        case "integer":
            return Int(value) ?? value
        case "number":
            return Double(value) ?? value
        case "boolean":
            return value == "true"
        default:
            return value
        }
    }
}
