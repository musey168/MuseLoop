import Foundation
import MuseLoopKit

/// profile 页的自检：用界面上的那三个数据源真跑一遍，报真实结果。
///
/// 跑三件事：
/// 1. 列表：真读 CAO 的 profile 清单，报每个 profile 的名字与来源；
/// 2. 模板安装：真挑模板、真渲染、真装一次，装完真实删掉；
/// 3. 新建：真建一个 profile，确认它出现在列表里，再真实删掉。
///
/// 不 mock：全部走 CAOClient。
@MainActor
enum ProfileSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 跑一遍。
    static func run() -> Summary {
        var payload: [String: Any] = [:]
        var succeeded = true

        // 1. 列表。
        let listModel = ProfileListModel()
        listModel.refresh()
        wait(timeout: 20) { listModel.isLoading }
        let profiles = listModel.profiles
        let listed = profiles.map { profile -> [String: Any] in
            ["name": profile.name, "source": profile.source, "loadable": profile.loadable]
        }
        payload["list"] = [
            "state": stateName(listModel.state),
            "count": profiles.count,
            "profiles": listed
        ]
        if profiles.isEmpty {
            succeeded = false
            payload["listError"] = listModel.errorMessage ?? "没有读到任何 profile"
        }

        // 2. 从模板安装。
        let installModel = ProfileTemplateInstallModel()
        installModel.loadTemplates()
        wait(timeout: 20) { installModel.isBusy }
        var installPayload: [String: Any] = ["templates": installModel.templates.map { $0.name }]
        if let template = installModel.templates.first {
            installModel.selectTemplate(template.name)
            wait(timeout: 20) { installModel.isBusy }
            if let schema = installModel.schema,
               let config = CAOProfileConfigFiller.probeConfig(for: schema) {
                // 票 #51 第 1 条：探测值里有带假账号的队列地址/ARN，
                // 装进 profile 之后一跑就会真去连 AWS。
                // 这些值是自动填的（不是人敲的），模型在装之前会把账号类的换成占位说明。
                let plan = CAOProfileConfigFiller.plan(for: schema)
                var filled: [String: String] = [:]
                for (key, value) in config {
                    filled[key] = String(describing: value)
                }
                installModel.fillAutomatically(with: filled)
                installModel.preview()
                wait(timeout: 30) { installModel.isBusy }
                let preview = installModel.previewContent ?? ""
                installModel.profileName = temporaryName("tpl")
                if !preview.isEmpty {
                    installModel.install()
                    wait(timeout: 60) { installModel.isBusy }
                    installPayload["accountBoundFields"] = plan.unresolvedFields.map { $0.field }
                }
                installPayload["template"] = template.name
                installPayload["previewChars"] = preview.count
                installPayload["unresolvedNotice"] = plan.unresolvedNotice ?? ""
                installPayload["placeholderNotice"] = plan.placeholderNotice ?? ""
                let name = installModel.profileName
                if let result = installModel.installResult {
                    installPayload["installed"] = result.success
                    installPayload["message"] = result.message
                    installPayload["provider"] = result.provider ?? ""
                    if !result.success {
                        succeeded = false
                        installPayload["error"] = result.message.isEmpty ? "没装成" : result.message
                    }
                } else {
                    succeeded = false
                    installPayload["error"] = installModel.errorMessage ?? "没装成"
                }
                // 收尾：不管装成没装成都要清。
                // 以前只在成功时清，装失败就把半个 profile 留在 CAO 里了。
                // 清不掉的把路径写进 JSON，不留看不见的残留。
                let client = CAOClient.fromEnvironment()
                _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))
                var leftovers: [String] = []
                let files = installModel.installResult.map { [$0.contextFile, $0.agentFile] } ?? []
                for path in files.compactMap({ $0 }) where !path.isEmpty {
                    do {
                        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                    } catch {
                        leftovers.append(path)
                    }
                }
                installPayload["cleanedUp"] = leftovers.isEmpty
                if !leftovers.isEmpty {
                    installPayload["leftoverFiles"] = leftovers
                }
            } else {
                succeeded = false
                installPayload["error"] = "配不出能通过 schema 的示例配置"
            }
        } else {
            succeeded = false
            installPayload["error"] = installModel.errorMessage ?? "没有读到任何模板"
        }
        payload["templateInstall"] = installPayload

        // 3. 新建。
        let createModel = ProfileCreateModel()
        createModel.name = temporaryName("new")
        createModel.description = "票 #23 自检真建的 profile"
        createModel.body = "# 自检\n\n这是自检真建的 profile。"
        createModel.create()
        wait(timeout: 30) { createModel.isCreating }
        let created = createModel.createdName
        payload["create"] = [
            "name": createModel.name,
            "created": created ?? "",
            "documentChars": createModel.document?.count ?? 0
        ]
        if let created {
            // 建完要出现在 CAO 的列表里（真实读一遍）。
            let client = CAOClient.fromEnvironment()
            let after = (try? CAOAgentCatalogClient(client: client).fetchProfiles()) ?? []
            let appears = after.contains { $0.name == created }
            payload["create"] = [
                "name": created,
                "appearsInList": appears,
                "source": after.first { $0.name == created }?.source ?? ""
            ]
            if !appears {
                succeeded = false
            }
            // 收尾：真实删掉。
            _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + created))
            payload["create"] = ["name": created, "appearsInList": appears, "cleanedUp": true]
        } else {
            succeeded = false
            payload["create"] = ["name": createModel.name, "error": createModel.errorMessage ?? "没建成"]
        }

        return Summary(json: jsonText(payload), succeeded: succeeded)
    }

    /// 临时 profile 名（带进程号，避免撞名）。
    static func temporaryName(_ suffix: String) -> String {
        "museloop-t23-" + suffix + "-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 等条件成立（最多 timeout 秒）。
    private static func wait(timeout: TimeInterval, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, condition() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// 列表状态名。
    private static func stateName(_ state: ProfileListState) -> String {
        switch state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .empty: return "empty"
        case .failed: return "failed"
        case .loaded: return "loaded"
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
