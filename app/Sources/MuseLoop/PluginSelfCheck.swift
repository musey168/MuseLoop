import Foundation
import MuseLoopKit

/// 插件自检：真读列表、真校验、真删插件，外加一次失败。
///
/// 界面看不到（worker 终端里 GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// 走界面上的那个数据源（PluginListModel），把每一步的真实结果打印成 JSON。
/// 夹具插件用完就删，只删自己建的。
enum PluginSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 夹具插件名（带进程号，避免撞别人的插件）。
    static func fixtureName() -> String {
        "museloop-t36-app-fixture-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = PluginListModel()
        let client = CAOClient.fromEnvironment()

        model.refresh()
        wait(until: { !model.isLoading }, timeout: 30)
        guard model.listing != nil else {
            return failure(
                "没读到插件列表（状态 " + stateText(model.state)
                + "，错误 " + (model.errorMessage ?? "无")
                + "）"
            )
        }

        var payload: [String: Any] = [
            "state": stateText(model.state),
            "pluginsBefore": model.plugins.map { plugin -> [String: Any] in
                [
                    "name": plugin.name,
                    "version": plugin.version ?? "",
                    "skills": plugin.projectedSkillNames,
                    "source": plugin.source.kind + ":" + plugin.source.location,
                    "findings": plugin.findings.count
                ]
            }
        ]

        // 夹具目录：自检结束要删掉。
        let fixture = makeFixture()

        // 收尾：夹具一定要删掉。
        defer {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/plugins/" + fixtureName()))
            try? FileManager.default.removeItem(at: fixture)
        }

        // 1. 建夹具（真实 POST /plugins），刷新后必须出现在列表里。
        do {
            try createFixture(client: client, at: fixture)
        } catch {
            return failure("建夹具失败：" + describe(error))
        }
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 30)
        let listed = model.plugins.contains { $0.name == fixtureName() }
        payload["fixtureListed"] = listed
        guard listed else {
            return failure("夹具没出现在插件列表里")
        }

        // 2. 校验（走界面上的那个方法）。
        model.sourceText = fixture.path
        model.validate()
        wait(until: { !model.isValidating }, timeout: 60)
        guard let report = model.validationReport else {
            return failure(model.actionErrorMessage ?? "没拿到校验报告")
        }
        payload["validation"] = [
            "name": report.name ?? "",
            "loadable": report.loadable,
            "blockedByCAO": report.blockedByCAO,
            "skills": report.skillNames,
            "findings": report.findings.map { $0.severity + "|" + $0.message }
        ]
        guard report.loadable else {
            return failure("校验结果不是可加载：" + report.summaryText)
        }

        // 3. 删除（走界面上的那个方法：先请求确认，再确认删除）。
        model.requestDelete(name: fixtureName())
        payload["pendingDelete"] = model.pendingDeleteName ?? ""
        model.confirmDelete()
        wait(until: { model.deletingName == nil }, timeout: 60)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 30)
        let stillThere = model.plugins.contains { $0.name == fixtureName() }
        payload["deleted"] = !stillThere
        payload["deleteMessage"] = model.actionMessage ?? ""
        payload["deleteError"] = model.actionErrorMessage ?? ""
        if stillThere {
            return failure("插件 " + fixtureName() + " 删掉后还在列表里")
        }

        // 4. 失败时要有原因：删一个不存在的插件。
        model.requestDelete(name: fixtureName() + "-not-exist")
        model.confirmDelete()
        wait(until: { model.deletingName == nil }, timeout: 60)
        let failureReason = model.actionErrorMessage ?? ""
        payload["failureReason"] = failureReason
        guard !failureReason.isEmpty else {
            return failure("删不存在的插件没有给出原因")
        }

        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 建一个最小可加载的插件包，返回它的目录。
    private static func makeFixture() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-t36-app-" + String(ProcessInfo.processInfo.processIdentifier))
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// 把夹具装上去（准备步骤，不属于被检查的功能）。
    private static func createFixture(client: CAOClient, at directory: URL) throws {
        let skillDirectory = directory.appendingPathComponent("skills/demo-skill")
        try FileManager.default.createDirectory(at: skillDirectory, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "$schema": "https://agent-plugins.org/schemas/1.0.0/plugin.schema.json",
            "name": fixtureName(),
            "version": "0.0.1",
            "description": "MuseLoop 票 #36 的 App 自检夹具"
        ]
        let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted])
        try manifestData.write(to: directory.appendingPathComponent("plugin.json"))
        let skill = """
        ---
        name: demo-skill
        description: MuseLoop 票 36 的 App 自检夹具技能
        ---

        # demo-skill

        票 #36 的 App 自检夹具。
        """
        try skill.write(
            to: skillDirectory.appendingPathComponent("SKILL.md"),
            atomically: true,
            encoding: .utf8
        )
        let result = try client.post("/plugins", json: ["source": directory.path])
        guard result.jsonObject?["installed"] as? Bool == true else {
            throw CheckFailureForSelfCheck("装夹具没成功：" + String(result.text.prefix(200)))
        }
    }

    /// 自检专用的失败类型（界面层不该依赖检查层的错误类型）。
    struct CheckFailureForSelfCheck: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// 界面状态的名字（调试用）。
    private static func stateText(_ state: CAOPluginListState) -> String {
        switch state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .empty: return "empty"
        case .failed: return "failed"
        case .loaded: return "loaded"
        }
    }

    /// 等一个条件成立（最多 timeout 秒）。
    @MainActor
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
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

extension SelfCheckReport {
    /// 插件列表的自检信息：只报真实读到的值。
    static func pluginListJSON(_ listing: CAOPluginListing) -> String {
        let payload: [String: Any] = [
            "plugins": listing.plugins.map { plugin -> [String: Any] in
                [
                    "name": plugin.name,
                    "version": plugin.version ?? "",
                    "skills": plugin.projectedSkillNames,
                    "unprojected": plugin.unprojectedSkillNames,
                    "source": plugin.source.kind + ":" + plugin.source.location,
                    "findings": plugin.findings.map { $0.severity + "|" + $0.message },
                    "affectedSessions": plugin.affectedSessions.count
                ]
            },
            "untrustedContentWarning": listing.untrustedContentWarning
        ]
        return pluginJSONText(payload)
    }

    /// 读列表失败时的自检信息。
    static func pluginListErrorJSON(_ error: Error) -> String {
        let message: String
        if let caoError = error as? CAOError {
            message = caoError.description
        } else if let operationError = error as? OperationError {
            message = operationError.description
        } else {
            message = String(describing: error)
        }
        return pluginJSONText(["error": message])
    }
}

/// 插件自检专用的 JSON 序列化（SelfCheckReport 里的那个是私有的）。
private func pluginJSONText(_ payload: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
          let text = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return text
}
