import Foundation
import MuseLoopKit

/// 票 #51（静默失败专项）的第 1、3 条。
///
/// 1. profile 自动配置不能挑出「格式对但语义错」的值：
///    例如 AWS 模板的队列地址被填成 `https://sqs.us-east-1.amazonaws.com/123456789012/demo`，
///    格式能过服务端校验，装出来的 profile 一跑却会带着假账号真去连 AWS。
///    现在的口径是：挑不出语义上安全的值就不给值，并说明原因（不许静默充数）。
/// 3. `cao env list` 的输出解析只认真正的 `KEY=VALUE`：
///    「warning: x=1」这类提示行以前会凭空多出一条假的环境变量。
///
/// 约定：真链路，不 mock。
/// - 第 1 条的纯逻辑部分用真实的模板字段形状做夹具；
/// - 第 1 条的现场部分读真实 cao-server 的模板与 schema（服务端不在场就显式 skip）；
/// - 第 3 条用真实的命令行输出格式做夹具（解析器是纯函数）。
enum SilentFailure51aChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("自动配置挑不出语义安全的值时必须说明原因，不许填假账号") {
            try checkAutoConfigRefusesFakeAccount()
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
        } else {
            runner.check("服务端真实模板的自动配置里没有假账号，也没有静默挑不出值") {
                try checkLiveTemplatesHaveNoFakeAccount(client: client)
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
        // 拒绝掉的那份值要留个记录：不然以后没人知道当初拒绝的是什么。
        try require(
            plan.refusedProbeValue != nil,
            "拒绝掉的假账号值没有留记录（拒绝过什么要看得见）"
        )
        // 三、旧行为会填的值现在必须被判定为不安全（否则以后有人把它放回候选池又会出事）。
        try require(
            !CAOProfileConfigFiller.isSemanticallySafe("https://sqs.us-east-1.amazonaws.com/123456789012/demo"),
            "带真实服务端与假账号的队列地址必须被判定为不安全"
        )
        try require(
            CAOProfileConfigFiller.isSemanticallySafe("demo"),
            "普通示例值必须被判定为安全"
        )
        print("      · 队列地址这类账号字段不再被自动填值，原因写明了：" + reason)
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
