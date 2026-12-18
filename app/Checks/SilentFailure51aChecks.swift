import Foundation
import MuseLoopKit

/// 票 #51（静默失败专项）的第 1、3 条。
///
/// 1. profile 自动配置不能挑出「格式对但语义错」的值：
///    例如 AWS 模板的队列地址被填成 `https://sqs.us-east-1.amazonaws.com/123456789012/demo`，
///    格式能过服务端校验，装出来的 profile 一跑却会带着假账号真去连 AWS。
///    现在的口径是：挑不出语义上安全的值就不给值，并说明原因（不许静默充数）；
///    实在要用的探测值，装进 profile 之前必须被换成看得见的占位说明。
/// 3. `cao env list` 的输出解析只认真正的 `KEY=VALUE`：
///    「warning: x=1」这类提示行以前会凭空多出一条假的环境变量。
///
/// 约定：真链路，不 mock。
/// - 纯逻辑部分用真实的模板字段形状做夹具；
/// - 现场部分读真实 cao-server 的模板与 schema（服务端不在场就显式 skip）。
enum SilentFailure51aChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("自动配置挑不出语义安全的值时必须说明原因，不许填假账号") {
            try checkAutoConfigRefusesFakeAccount()
        }
        runner.check("模板自带的默认值或枚举值带真实账号时，自动配置不许用它") {
            try checkTemplateSuppliedAccountValues()
        }
        runner.check("环境变量列表只认真正的 KEY=VALUE，提示行不能变成变量") {
            try checkEnvironmentListParsing()
        }

        // 现场那部分要连真实 cao-server：不在场就显式 skip，不假兜底。
        let client = CAOClient.fromEnvironment()
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }
        if let serverDown {
            runner.skip("服务端真实模板的自动配置里没有假账号，也没有静默挑不出值", serverDown)
            runner.skip("装出来的 profile 原文里不许留着假账号", serverDown)
        } else {
            runner.check("服务端真实模板的自动配置里没有假账号，也没有静默挑不出值") {
                try checkLiveTemplatesHaveNoFakeAccount(client: client)
            }
            // 「选模板」这一步上移到 run(_:)：这条断言的前提是
            // 「服务端存在带账号类字段的模板」，前提不成立时它无法被证伪，
            // 硬报 FAIL 是把环境差异误报成缺陷 —— 显式 SKIP 并写清原因。
            do {
                if let target = try selectTargetTemplate(client: client) {
                    runner.check("装出来的 profile 原文里不许留着假账号") {
                        try checkInstalledProfileHasNoFakeAccount(client: client, target: target)
                    }
                } else {
                    runner.skip(
                        "装出来的 profile 原文里不许留着假账号",
                        "服务端没有带账号类字段的模板，这条断言在本机无法成立"
                    )
                }
            } catch {
                // 读服务端模板本身出错是真问题，照常报失败。
                runner.check("装出来的 profile 原文里不许留着假账号") {
                    throw error
                }
            }
        }
    }

    // MARK: - 第 1 条：自动配置不许填假账号

    /// 账号类字段（AWS 队列地址、状态机 ARN）不许被自动填成「格式对但语义错」的值。
    ///
    /// 走真实形状：字段的 pattern、说明、必填标记都按 CAO 服务端真实 schema 的写法来。
    private static func checkAutoConfigRefusesFakeAccount() throws {
        let queueField = CAOProfileTemplateField(
            name: "queue_url",
            type: "string",
            description: "Full SQS queue URL",
            required: true,
            pattern: "^https://sqs\\.[a-z0-9-]+\\.amazonaws\\.com/[0-9]+/[a-zA-Z0-9_.-]+$"
        )
        let plan = CAOProfileConfigFiller.plan(for: queueField)

        // 一、不许给值。
        try require(
            plan.value == nil,
            "自动配置给队列地址填了 " + String(describing: plan.value)
                + "（这类值带着假账号，装出来的 profile 一跑就会真去连 AWS）"
        )
        // 二、不许静默：必须说清楚为什么不填。
        let reason = plan.reason ?? ""
        try require(!reason.isEmpty, "挑不出值时必须说明原因，不许静默充数")
        try require(
            reason.contains("不替你编"),
            "原因要写明「自动配置不替你编」，实际写的是：" + reason
        )
        // 三、拒绝掉的那份值要留个记录：不然以后没人知道当初拒绝的是什么。
        try require(
            plan.refusedProbeValue != nil,
            "拒绝掉的假账号值没有留记录（拒绝过什么要看得见）"
        )
        // 四、旧行为会填的值现在必须被判定为不安全（否则以后有人把它放回候选池又会出事）。
        try require(
            !CAOProfileConfigFiller.isSemanticallySafe("https://sqs.us-east-1.amazonaws.com/123456789012/demo"),
            "带真实服务端与假账号的队列地址必须被判定为不安全"
        )
        try require(
            CAOProfileConfigFiller.isSemanticallySafe("demo"),
            "普通示例值必须被判定为安全"
        )
        // 五、光是 12 位账号数字（不带 ARN、不带 URL）也算不安全。
        try require(
            !CAOProfileConfigFiller.isSemanticallySafe("123456789012"),
            "12 位账号数字必须被判定为不安全"
        )
        print("      · 队列地址这类账号字段不再被自动填值，原因写明了：" + reason)
    }

    /// 模板自己给的默认值或枚举值里带真实账号时，自动配置不许拿它充数。
    private static func checkTemplateSuppliedAccountValues() throws {
        // 分支一：默认值本身就是带真实账号的队列地址。
        let defaultField = CAOProfileTemplateField(
            name: "queue_url",
            type: "string",
            description: "Full SQS queue URL",
            required: true,
            defaultValue: "https://sqs.us-east-1.amazonaws.com/123456789012/demo",
            pattern: "^https://sqs\\.[a-z0-9-]+\\.amazonaws\\.com/[0-9]+/[a-zA-Z0-9_.-]+$"
        )
        let defaultPlan = CAOProfileConfigFiller.plan(for: defaultField)
        try require(
            defaultPlan.value == nil,
            "模板自带的默认值带真实账号，自动配置不该用它，实际填了 " + String(describing: defaultPlan.value)
        )
        try require(
            !(defaultPlan.reason ?? "").isEmpty,
            "默认值带真实账号时必须说明原因，不许静默"
        )

        // 分支二：枚举值里带真实账号。
        let enumField = CAOProfileTemplateField(
            name: "queue_arn",
            type: "string",
            description: "SQS queue ARN",
            required: true,
            enumValues: ["arn:aws:sqs:us-east-1:123456789012:demo"]
        )
        let enumPlan = CAOProfileConfigFiller.plan(for: enumField)
        try require(
            enumPlan.value == nil,
            "模板的枚举值带真实账号，自动配置不该用它，实际填了 " + String(describing: enumPlan.value)
        )
        try require(
            !(enumPlan.reason ?? "").isEmpty,
            "枚举值带真实账号时必须说明原因，不许静默"
        )

        // 这两种情况下，探测值即便带账号，装进 profile 之前也要被中和掉。
        for field in [defaultField, enumField] {
            let probe = CAOProfileConfigFiller.probeValue(for: field)
            guard let probe else { continue }
            let text = String(describing: probe)
            let rendered = "QUEUE=\"" + text + "\""
            let neutralized = CAOProfileConfigFiller.neutralizingAccountBoundValues(
                in: rendered,
                probeConfig: [field.name: probe]
            )
            try require(
                !neutralized.contains("123456789012"),
                field.name + " 的探测值带着假账号，装之前没被中和：" + neutralized
            )
        }
        print("      · 默认值/枚举值里带真实账号时，自动配置既不填值也会给原因，装之前还会被中和")
    }

    /// 真实服务端上的每个模板：自动配置里不许有假账号，挑不出值也要说原因。
    private static func checkLiveTemplatesHaveNoFakeAccount(client: CAOClient) throws {
        let store = CAOProfileStoreClient(client: client)
        let templates = try store.fetchTemplates()
        try require(!templates.isEmpty, "服务端没有读到任何模板")

        var problems: [String] = []
        for template in templates {
            let schema = try store.fetchTemplateSchema(template: template.name)
            let plan = CAOProfileConfigFiller.plan(for: schema)
            for (field, value) in plan.values {
                let text = String(describing: value)
                guard CAOProfileConfigFiller.isSemanticallySafe(text) else {
                    problems.append(template.name + " 的 " + field + " 填了 " + text + "（假账号/真实端点）")
                    continue
                }
            }
            for field in plan.unresolvedFields {
                guard !(field.reason ?? "").isEmpty else {
                    problems.append(template.name + " 的 " + field.field + " 挑不出值却没有说明原因（静默）")
                    continue
                }
            }
        }
        try require(
            problems.isEmpty,
            "自动配置里有不该出现的值：" + problems.joined(separator: "；")
        )
        print("      · " + String(templates.count) + " 个真实模板的自动配置里没有假账号，挑不出值的都带了原因")
    }

    /// 端到端：真装一个模板，把装进去的原文读回来，里面不许留着假账号。
    ///
    /// 走真实链路：真的读模板、真的渲染、真的装进 CAO、真的读回文件，完了真删。
    ///
    /// 模板是调用方（run(_:)）挑好的：只有带账号类字段的模板才带得出假账号。
    private static func checkInstalledProfileHasNoFakeAccount(
        client: CAOClient,
        target: TargetTemplate
    ) throws {
        let store = CAOProfileStoreClient(client: client)
        let targetTemplate = target.name
        let targetConfig = target.config

        // 把探测配置里的账号换成醒目的号（999999999999）：
        // 这样能分清「账号是从我们自动填的配置值来的」还是「模板正文自己写的」。
        // 断言只针对前者——模板正文里自带的示例账号不是我们填的。
        let distinctiveConfig = Self.distinctiveAccountConfig(targetConfig)
        let content = try store.previewTemplate(template: targetTemplate, config: distinctiveConfig)
        // 前提：原始渲染里确实出现了那个醒目账号，否则下面的断言等于没验。
        try require(
            content.contains(Self.distinctiveAccount),
            "原始渲染里没有出现测试账号 " + Self.distinctiveAccount + "，这条断言等于没验（模板可能没把账号渲染进正文）"
        )
        let name = "museloop-t51a-" + String(UUID().uuidString.prefix(8).lowercased())
        let document = CAOProfileDocument.rewritingName(
            CAOProfileConfigFiller.neutralizingAccountBoundValues(
                in: content,
                probeConfig: distinctiveConfig
            ),
            to: name
        )
        let result = try store.installProfile(name: name, content: document)
        defer {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))
            for path in [result.contextFile, result.agentFile] {
                guard let path, !path.isEmpty else { continue }
                try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            }
        }
        try require(result.success, "装模板失败：" + result.message)

        // 读回装进去的原文（contextFile 是 CAO 存的那份原文，agentFile 是 provider 侧那份）。
        var readBack = ""
        var readFrom: [String] = []
        for path in [result.contextFile, result.agentFile] {
            guard let path, !path.isEmpty else { continue }
            if let text = try? String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8) {
                readBack += text + "\n"
                readFrom.append(path)
            }
        }
        try require(!readBack.isEmpty, "装完读不回 profile 原文（agentFile/contextFile 都没读到）")
        try require(
            !readBack.contains(Self.distinctiveAccount),
            "装进去的 profile 原文里还留着自动配置带来的账号 " + Self.distinctiveAccount
                + "（模板正文把它又拼了一次，例如 IAM 那段按账号段拼 ARN）"
        )
        print("      · 装了 " + targetTemplate + " 并读回原文（" + String(readBack.count) + " 字符，"
            + readFrom.joined(separator: "、") + "），里面没有假账号")
    }

    /// 一个带账号类字段的模板：模板名 + 它的探测配置。
    struct TargetTemplate {
        /// 模板名。
        var name = ""
        /// 探测配置（值里可能有带假账号的地址与 ARN，只用来验 schema，不会被安装）。
        var config: [String: Any] = [:]
    }

    /// 挑一个带账号类字段的模板：只有它才带得出假账号。
    ///
    /// 一个都挑不出来时返回 nil —— 那是「前提不成立」（服务端没有这类模板），
    /// 不是缺陷；调用方据此显式 skip。
    private static func selectTargetTemplate(client: CAOClient) throws -> TargetTemplate? {
        let store = CAOProfileStoreClient(client: client)
        let templates = try store.fetchTemplates()
        for template in templates {
            let schema = try store.fetchTemplateSchema(template: template.name)
            guard let config = CAOProfileConfigFiller.probeConfig(for: schema) else { continue }
            let hasAccountBound = config.contains { _, value in
                !CAOProfileConfigFiller.isSemanticallySafe(String(describing: value))
            }
            if hasAccountBound {
                return TargetTemplate(name: template.name, config: config)
            }
        }
        return nil
    }

    /// 断言用的醒目账号：它只出现在「我们自动填的配置值」带来的地方。
    private static let distinctiveAccount = "999999999999"

    /// 把探测配置里那些「不安全值」里的账号换成醒目账号。
    ///
    /// 值本身的形状不变（12 位数字，pattern 照样匹配），只是账号换了——
    /// 这样读回原文时就能分清账号是从配置值来的，还是模板正文自带的。
    private static func distinctiveAccountConfig(_ config: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (field, value) in config {
            let text = String(describing: value)
            guard !CAOProfileConfigFiller.isSemanticallySafe(text) else {
                result[field] = value
                continue
            }
            var replaced = text
            for account in CAOProfileConfigFiller.accountIdentifiers(in: text) {
                replaced = replaced.replacingOccurrences(of: account, with: Self.distinctiveAccount)
            }
            result[field] = replaced
        }
        return result
    }

    // MARK: - 第 3 条：环境变量列表解析

    /// 只有真正的 `KEY=VALUE` 才算一条环境变量。
    ///
    /// 走真实形状：下面是 `cao env list` 真实的输出形态（含提示行与警告行）。
    private static func checkEnvironmentListParsing() throws {
        let stdout = [
            "warning: x=1",
            "No env vars set in /Users/demo/.cao/settings.json",
            "API_KEY=secret-value",
            "OTHER=2",
            "EMPTY=",
            "=novalue",
            "1BAD=1",
            "not a pair",
            "SPACED = 1"
        ].joined(separator: "\n")

        let items = CAOSettingsOperations.parseEnvironmentList(stdout)
        let keys = items.map { $0.key }
        try require(
            !keys.contains("warning: x"),
            "提示行被当成了环境变量：" + keys.joined(separator: "、")
        )
        try require(
            !keys.contains("x"),
            "提示行里的 x 被当成了环境变量"
        )
        try require(
            keys == ["API_KEY", "OTHER", "EMPTY"],
            "只应认出真正的 KEY=VALUE，实际认出：" + keys.joined(separator: "、")
        )
        try requireEqual(items[0].value, "secret-value", "API_KEY 的值")
        try requireEqual(items[2].value, "", "EMPTY 的值")
        print("      · 提示行没被当成环境变量，真正的 KEY=VALUE 都认出来了：" + keys.joined(separator: "、"))
    }
}
