import Foundation
import MuseLoopKit

/// 票 #51（静默失败专项）第 1、3 条的 App 自检：无界面跑一遍。
///
/// 做什么：
/// 1. 第 1 条：读真实 cao-server 上的模板与 schema，跑一遍自动配置方案，
///    看有没有被填出「格式对但语义错」的值（例如带假账号的 AWS 队列地址），
///    以及挑不出值时有没有给出原因。
/// 2. 第 3 条：用真实的 `cao env list` 输出形态（含提示行）走一遍解析器，
///    看提示行会不会变成假的环境变量。
///
/// 不 mock：第 1 条连真实服务端；服务端不在场就显式说「跳过」，不假兜底。
enum SilentFailure51aSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍。
    static func run() -> Summary {
        var payload: [String: Any] = [:]
        var succeeded = true

        // 1. 第 1 条：自动配置不许填假账号。
        let client = CAOClient.fromEnvironment()
        do {
            _ = try client.health()
            let store = CAOProfileStoreClient(client: client)
            let templates = try store.fetchTemplates()
            var problems: [String] = []
            var notices: [String] = []
            var reasons: [String: String] = [:]
            for template in templates {
                let schema = try store.fetchTemplateSchema(template: template.name)
                let plan = CAOProfileConfigFiller.plan(for: schema)
                for (field, value) in plan.values {
                    let text = String(describing: value)
                    if !CAOProfileConfigFiller.isSemanticallySafe(text) {
                        problems.append(template.name + " 的 " + field + " 填了 " + text)
                    }
                }
                for field in plan.unresolvedFields where (field.reason ?? "").isEmpty {
                    problems.append(template.name + " 的 " + field.field + " 挑不出值却没有原因（静默）")
                }
                for field in plan.unresolvedFields {
                    reasons[field.field] = field.reason ?? ""
                }
                if let notice = plan.unresolvedNotice {
                    notices.append(template.name + "：" + notice)
                }
                if let notice = plan.placeholderNotice {
                    notices.append(template.name + "：" + notice)
                }
            }
            payload["templates"] = templates.count
            payload["problems"] = problems
            payload["notices"] = notices
            payload["fieldReasons"] = reasons
            if !problems.isEmpty {
                succeeded = false
            }
        } catch {
            succeeded = false
            payload["skipped"] = "cao-server 不在场：" + String(describing: error)
        }

        // 2. 第 3 条：环境变量列表只认真正的 KEY=VALUE。
        let stdout = [
            "warning: x=1",
            "No env vars set in /Users/demo/.cao/settings.json",
            "API_KEY=secret-value",
            "OTHER=2",
            "EMPTY=",
            "=novalue",
            "1BAD=1",
            "not a pair"
        ].joined(separator: "\n")
        let items = CAOSettingsOperations.parseEnvironmentList(stdout)
        let keys = items.map { $0.key }
        payload["envKeys"] = keys
        let envOK = keys == ["API_KEY", "OTHER", "EMPTY"]
        payload["envListParsed"] = envOK
        if !envOK {
            succeeded = false
            payload["envError"] = "提示行被当成了环境变量：" + keys.joined(separator: "、")
        }

        payload["passed"] = succeeded
        return Summary(json: Self.jsonText(payload), succeeded: succeeded)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
