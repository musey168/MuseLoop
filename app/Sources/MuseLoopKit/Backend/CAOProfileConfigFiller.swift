import Foundation

/// 给模板生成一组能通过它自己 schema 的示例配置值。
///
/// 用途是「真跑一遍」的自动检查与自检：CAO 的模板 schema 里必填字段常常带 pattern
/// （例如 SQS 队列地址），随手填一个值会被服务端拒掉。这里的做法是：
/// 1. 有 enum 就取第一个取值；
/// 2. 有默认值就用默认值；
/// 3. 都没有时，从候选值池里挑第一个能匹配 pattern 的；
/// 4. 挑不出来就返回 nil（调用方据此说明这模板跑不了）。
public enum CAOProfileConfigFiller {
    /// 候选值池：覆盖常见的名字、区域、地址、ARN、数字与布尔。
    ///
    /// 票 #48：池子里要能凑出模板 schema 里那些带 pattern 的字段
    /// （例如 Step Functions 的状态机 ARN）。凑不出来时以前是「这个模板配不出来」
    /// 然后被悄悄跳过——用户以为模板都能装，实际有一个装不了。
    public static let candidates: [String] = [
        "demo",
        "sample",
        "test-agent",
        "us-east-1",
        "cn-north-1",
        "https://sqs.us-east-1.amazonaws.com/123456789012/demo",
        "https://example.com/123456789012/demo",
        "arn:aws:states:us-east-1:123456789012:stateMachine:demo",
        "arn:aws:sqs:us-east-1:123456789012:demo",
        "arn:aws:s3:::demo-bucket",
        "demo-table",
        "demo-bucket",
        "demo-queue",
        "10",
        "300",
        "true",
        "false"
    ]

    /// 给一个模板的 schema 配出一组值。
    ///
    /// - Returns: 字段名到值的映射；配不出来时返回 nil。
    public static func config(for schema: CAOProfileTemplateSchema) -> [String: Any]? {
        var config: [String: Any] = [:]
        for field in schema.fields {
            guard let value = value(for: field) else { return nil }
            config[field.name] = value
        }
        return config
    }

    /// 单个字段的值（按 enum → 默认值 → 候选池的顺序找）。
    public static func value(for field: CAOProfileTemplateField) -> Any? {
        if let first = field.enumValues.first {
            return typed(first, as: field.type)
        }
        if let defaultValue = field.defaultValue, matches(defaultValue, field: field) {
            return typed(defaultValue, as: field.type)
        }
        for candidate in candidates {
            guard matches(candidate, field: field) else { continue }
            return typed(candidate, as: field.type)
        }
        return nil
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
