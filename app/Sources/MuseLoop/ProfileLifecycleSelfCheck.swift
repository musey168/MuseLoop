import Foundation
import MuseLoopKit

/// 票 #52 的 B2/B3/B11 自检：走界面上的那几个数据源真跑一遍。
///
/// 跑四件事：
/// 1. 克隆/导出/导入/删除：真建一个临时 profile，各真操作一次，完了真删净；
/// 2. schema 驱动的新建表单：真读 schema，真按它建一个 profile；
/// 3. 过滤：真列表上按 provider 与来源各筛一遍。
///
/// 不 mock：全部走 CAOClient 与真实文件。
@MainActor
enum ProfileLifecycleSelfCheck {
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

        // 1. 生命周期四个动作。
        let actions = ProfileActionsModel()
        let source = temporaryName("src")
        let clone = temporaryName("clone")
        let imported = temporaryName("imp")
        let deleted = temporaryName("del")

        let store = CAOProfileStoreClient(client: client)
        var createdOK = true
        for name in [source, deleted] {
            do {
                _ = try store.createProfile(name: name, content: document(name: name))
            } catch {
                createdOK = false
                payload["createError"] = ProfileListModel.describe(error)
            }
        }

        if createdOK {
            // 克隆。
            actions.clone(sourceName: source, newName: clone)
            wait(timeout: 20) { actions.busyAction == "clone" }
            payload["clone"] = [
                "source": source,
                "clone": clone,
                "message": actions.message ?? "",
                "error": actions.errorMessage ?? ""
            ]
            if actions.errorMessage != nil { succeeded = false }

            // 导出到真实文件。
            let exportURL = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent(clone + ".md")
            actions.export(name: clone, to: exportURL)
            wait(timeout: 20) { actions.busyAction == "export" }
            payload["export"] = [
                "path": exportURL.path,
                "exists": FileManager.default.fileExists(atPath: exportURL.path),
                "error": actions.errorMessage ?? ""
            ]
            if actions.errorMessage != nil { succeeded = false }

            // 导入：把导出的文件改个名字当新 profile 导入。
            if let text = try? String(contentsOf: exportURL, encoding: .utf8) {
                let rewritten = CAOProfileDocument.rewritingName(text, to: imported)
                try? rewritten.write(to: exportURL, atomically: true, encoding: .utf8)
                actions.importProfile(from: exportURL)
                wait(timeout: 20) { actions.busyAction == "import" }
                payload["import"] = [
                    "name": imported,
                    "message": actions.message ?? "",
                    "error": actions.errorMessage ?? ""
                ]
                if actions.errorMessage != nil { succeeded = false }
            }
            try? FileManager.default.removeItem(at: exportURL)

            // 删除：先查引用，再真删。
            actions.requestDelete(name: deleted, isLocal: true)
            wait(timeout: 20) { actions.isCheckingReferences }
            payload["delete"] = [
                "name": deleted,
                "referencingWorkflows": actions.referencedWorkflows,
                "referencingFlows": actions.referencedFlows,
                "pendingBeforeConfirm": actions.pendingDeleteName ?? ""
            ]
            // CAO 的口径：键入 profile 名才放行删除。
            actions.deleteConfirmationInput = "wrong-name"
            payload["deleteBlockedByWrongInput"] = !actions.canConfirmDelete(name: deleted)
            actions.deleteConfirmationInput = deleted
            payload["deleteAllowedByRightInput"] = actions.canConfirmDelete(name: deleted)
            actions.confirmDelete(name: deleted)
            wait(timeout: 20) { actions.busyAction == "delete" }
            payload["delete"] = [
                "name": deleted,
                "message": actions.message ?? "",
                "error": actions.errorMessage ?? ""
            ]
            if actions.errorMessage != nil { succeeded = false }
        } else {
            succeeded = false
        }

        // 收尾：真删掉夹具。
        for name in [source, clone, imported, deleted] {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))
        }

        // 2. schema 驱动的新建表单。
        let createModel = ProfileCreateModel()
        createModel.loadSchema()
        wait(timeout: 20) { createModel.isLoadingSchema }
        let schemaFields = createModel.schema?.fields.map { $0.name } ?? []
        payload["schema"] = [
            "fieldCount": schemaFields.count,
            "fields": schemaFields,
            "error": createModel.schemaErrorMessage ?? ""
        ]
        if createModel.schema == nil {
            succeeded = false
        } else {
            let name = temporaryName("schema")
            createModel.name = name
            createModel.description = "票 #52 自检按 schema 建的真 profile"
            createModel.setValue("tags", to: "alpha, beta")
            createModel.body = "# 自检\n\n这是按 schema 建的 profile。"
            createModel.create()
            wait(timeout: 30) { createModel.isCreating }
            let afterCreate = (try? CAOAgentCatalogClient(client: client).fetchProfiles()) ?? []
            let appeared = afterCreate.contains { $0.name == name }
            payload["create"] = [
                "name": name,
                "created": createModel.createdName ?? "",
                "appearsInList": appeared,
                "documentChars": createModel.document?.count ?? 0,
                "error": createModel.errorMessage ?? ""
            ]
            if createModel.createdName == nil || !appeared { succeeded = false }
            _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))

            // 填错时按字段标出错：整数字段填了字母，要指出是哪个字段、为什么。
            let badModel = ProfileCreateModel()
            badModel.loadSchema()
            wait(timeout: 20) { badModel.isLoadingSchema }
            let badName = temporaryName("badfield")
            badModel.name = badName
            badModel.setValue("provider_init_timeout", to: "abc")
            badModel.create()
            wait(timeout: 30) { badModel.isCreating }
            payload["fieldError"] = [
                "field": "provider_init_timeout",
                "message": badModel.fieldErrors["provider_init_timeout"] ?? "",
                "error": badModel.errorMessage ?? "",
                "created": badModel.createdName ?? ""
            ]
            if badModel.createdName != nil { succeeded = false }
            _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + badName))

            // 参数建议：正文里的占位符要能提成参数，像密钥的跳过。
            let suggestModel = ProfileCreateModel()
            suggestModel.body = "查 ${table_name} 的数据，用 ${region}。别用 ${API_KEY}。"
            let suggestions = suggestModel.paramSuggestions
            payload["paramSuggestion"] = [
                "names": suggestions.names,
                "skippedSecrets": suggestions.skippedSecrets
            ]
            if !suggestions.names.contains("table_name") || suggestions.names.contains("API_KEY") {
                succeeded = false
            }
        }

        // 3. 过滤。
        let listModel = ProfileListModel()
        listModel.refresh()
        wait(timeout: 20) { listModel.isLoading }
        wait(timeout: 30) { listModel.isLoadingProviders }
        let all = listModel.profiles.count
        listModel.sourceFilter = listModel.availableSources.first ?? ""
        let bySource = listModel.filteredProfiles.count
        listModel.sourceFilter = ""
        if let provider = listModel.availableProviders.first {
            listModel.providerFilter = provider
        }
        let byProvider = listModel.filteredProfiles.count
        listModel.providerFilter = ""
        payload["filter"] = [
            "all": all,
            "sources": listModel.availableSources,
            "providers": listModel.availableProviders,
            "bySource": bySource,
            "byProvider": byProvider,
            "providerError": listModel.providerErrorMessage ?? ""
        ]
        if all == 0 { succeeded = false }

        return Summary(json: jsonText(payload), succeeded: succeeded)
    }

    /// 临时 profile 名（带随机后缀）。
    static func temporaryName(_ suffix: String) -> String {
        "museloop-t52-" + suffix + "-" + String(UUID().uuidString.prefix(8).lowercased())
    }

    /// 等条件成立（最多 timeout 秒）。
    private static func wait(timeout: TimeInterval, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, condition() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// 检查用的 profile 文档。
    private static func document(name: String) -> String {
        [
            "---",
            "name: " + name,
            "description: 票 #52 自检用的 profile",
            "---",
            "",
            "# 自检",
            "",
            "这是自检真建的 profile。",
            ""
        ].joined(separator: "\n")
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
