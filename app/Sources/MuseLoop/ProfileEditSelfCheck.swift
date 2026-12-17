import Foundation
import MuseLoopKit

/// profile 编辑页的自检：用界面上的那个数据源真跑一遍，报真实结果。
///
/// 跑四件事：
/// 1. 真建一个带职责说明与参数的 profile（临时名带进程号）；
/// 2. 用编辑模型打开它，读出职责说明与参数；
/// 3. 改职责说明与参数，校验一次（故意改错，看错误有没有指到字段上），
///    再改回来存回去；
/// 4. 真的再读一遍原文与列表，确认改动生效，然后真实删掉这个 profile。
///
/// 不 mock：全部走 CAOClient。
@MainActor
enum ProfileEditSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍。
    static func run() -> Summary {
        var payload: [String: Any] = [:]
        var succeeded = true
        let client = CAOClient.fromEnvironment()
        let store = CAOProfileStoreClient(client: client)
        let editor = CAOProfileEditorClient(client: client)
        let name = temporaryName("edit")

        // 先热一下 HTTP 客户端：第一次建连接可能要几十秒（这台机器上尤其慢），
        // 不然后面的等待会误判成超时。
        _ = try? client.health()

        let created = document(name: name)
        do {
            _ = try store.createProfile(name: name, content: created)
        } catch {
            payload["createError"] = ProfileListModel.describe(error)
            return Summary(json: jsonText(payload), succeeded: false)
        }

        // 1. 用界面上的模型打开它。
        let model = ProfileEditorModel(profileName: name, editor: editor)
        model.load()
        wait(timeout: 90) { model.isLoading || model.isValidating }
        payload["opened"] = [
            "description": model.description,
            "loadError": model.errorMessage ?? "",
            "rows": model.rows.map { row -> [String: Any] in
                ["name": row.name, "type": row.type, "required": row.required]
            },
            "paramsMode": modeName(model.paramsMode),
            "findings": model.findings.map { $0.severity + " " + ($0.path ?? "") + " " + $0.message }
        ]
        if model.description.isEmpty {
            succeeded = false
            payload["openError"] = "没读到职责说明"
        }

        // 2. 故意改错：看校验有没有指出错在哪。
        model.rows = [CAOProfileParamRow(name: "1bad name", type: "string")]
        model.applyRows()
        model.validateNow()
        wait(timeout: 60) { model.isValidating }
        let badFindings = model.findings.map { ($0.path ?? "") + " " + $0.message }
        payload["invalidParams"] = [
            "clientSideErrors": CAOProfileParams.rowErrors(model.rows).map { $0.name ?? "" },
            "serverFindings": badFindings
        ]
        if CAOProfileParams.rowErrors(model.rows).allSatisfy({ $0.isEmpty }) {
            succeeded = false
            payload["invalidParamsError"] = "参数名写错了却没有报错"
        }

        // 3. 改回合法的值，改职责说明，存回去。
        model.rows = [
            CAOProfileParamRow(
                name: "region",
                type: "string",
                required: false,
                defaultValue: "cn-hangzhou",
                allowedText: "cn-hangzhou, cn-beijing",
                description: "要查的区"
            )
        ]
        model.applyRows()
        model.description = "票 #24 自检改过的职责说明"
        model.applyDescription()
        model.validateNow()
        wait(timeout: 60) { model.isValidating }
        model.save()
        wait(timeout: 90) { model.isSaving }
        payload["saved"] = [
            "message": model.savedMessage ?? "",
            "error": model.errorMessage ?? "",
            "warnings": model.warnings
        ]
        if model.savedMessage == nil {
            succeeded = false
        }

        // 4. 真读回来：原文与列表里都要是改过的内容。
        do {
            let source = try editor.fetchSource(name: name)
            payload["source"] = source
            let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
            let listed = profiles.first { $0.name == name }
            payload["list"] = [
                "description": listed?.description ?? "",
                "source": listed?.source ?? ""
            ]
            if !source.contains("票 #24 自检改过的职责说明") {
                succeeded = false
                payload["effectError"] = "原文里没有改过的职责说明"
            }
            if !source.contains("cn-beijing") {
                succeeded = false
                payload["effectError"] = "原文里没有改过的参数"
            }
            if listed?.description != "票 #24 自检改过的职责说明" {
                succeeded = false
                payload["effectError"] = "列表里的职责说明没有变"
            }
        } catch {
            succeeded = false
            payload["readBackError"] = ProfileListModel.describe(error)
        }

        // 收尾：真实删掉这个临时 profile。
        _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))
        let after = (try? CAOAgentCatalogClient(client: client).fetchProfiles()) ?? []
        payload["cleanedUp"] = !after.contains { $0.name == name }

        return Summary(json: jsonText(payload), succeeded: succeeded)
    }

    /// 自检用的 profile 文档。
    private static func document(name: String) -> String {
        [
            "---",
            "name: " + name,
            "description: t24 自检用的 profile",
            "params:",
            "  region:",
            "    description: 要查的区",
            "    type: string",
            "    required: true",
            "---",
            "",
            "# 自检",
            "",
            "这是自检真建的 profile。",
            ""
        ].joined(separator: "\n")
    }

    /// 临时 profile 名（带进程号，避免撞名）。
    static func temporaryName(_ suffix: String) -> String {
        "museloop-t24-" + suffix + "-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 等条件成立（最多 timeout 秒）。
    private static func wait(timeout: TimeInterval, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, condition() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// 参数区状态名。
    private static func modeName(_ mode: ProfileEditorModel.ParamsMode) -> String {
        switch mode {
        case .reading: return "reading"
        case .editable: return "editable"
        case .textOnly(let reason): return "textOnly: " + reason
        }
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
