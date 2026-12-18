import Foundation
import MuseLoopKit

/// flow 新建、删除与过滤的自检（票 #52 的 B4 与 B11）。
///
/// 走界面上的那个数据源（FlowListModel）：填表单新建、按 provider 过滤、再删掉，
/// 每一步的真实结果打印成 JSON。夹具用完就删（登记与定义文件都收干净）。
enum FlowCreateDeleteSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 夹具名：带进程号，每次跑都不撞名。
    static var fixtureName: String {
        "museloop-t52-app-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = FlowListModel()
        let client = CAOClient.fromEnvironment()
        let flowClient = CAOFlowListClient(client: client)
        let name = fixtureName

        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        guard model.errorMessage == nil else {
            return failure("没读到 flow 列表：" + (model.errorMessage ?? "未知原因"))
        }

        var payload: [String: Any] = [
            "state": stateText(model.state),
            "flowsBefore": model.flows.count
        ]

        // profile 与 provider 清单：新建表单的下拉靠它。
        model.refreshCatalog()
        wait(until: { !model.installedProviderOptions.isEmpty }, timeout: 30)
        payload["profileOptionCount"] = model.profileOptions.count
        payload["installedProviders"] = model.installedProviderOptions.joined(separator: ",")
        // 没选过 provider 时，默认挑第一个装好的（与 CAO Web UI 一致）。
        payload["defaultProvider"] = model.createDraft.provider
        if let first = model.installedProviderOptions.first {
            guard model.createDraft.provider == first else {
                return failure("默认 provider 不是第一个装好的：" + model.createDraft.provider)
            }
        }

        defer {
            _ = try? flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)
            _ = try? client.request(method: "DELETE", url: client.url(for: "/sessions/cao-flow-" + name))
        }

        // 1. 填表单新建（走界面上的那个动作）。
        model.createDraft = FlowCreateDraft(
            name: name,
            schedule: "0 * * * *",
            selectedPresetCron: "0 * * * *",
            isCustomSchedule: false,
            agentProfile: "reviewer",
            provider: "codex",
            promptTemplate: "Reply with exactly: PASS"
        )
        model.createFlow()
        wait(until: { !model.isCreating && (model.actionMessage != nil || model.actionErrorMessage != nil) }, timeout: 60)
        payload["createMessage"] = model.actionMessage ?? ""
        payload["createError"] = model.actionErrorMessage ?? ""
        guard model.actionErrorMessage == nil else {
            return failure("新建 flow 失败：" + (model.actionErrorMessage ?? "未知原因"))
        }

        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let created = model.flows.contains { $0.name == name }
        payload["created"] = created
        payload["flowsAfterCreate"] = model.flows.count
        guard created else {
            return failure("新建的 flow 没出现在列表里")
        }

        // 2. 过滤：按 provider 筛，夹具必须还在（筛不坏列表）。
        model.providerFilter = "codex"
        let stillThere = model.filteredFlows.contains { $0.name == name }
        payload["filteredContainsFixture"] = stillThere
        payload["filteredCount"] = model.filteredFlows.count
        model.sourceFilter = .local
        payload["localSourceCount"] = model.filteredFlows.count
        model.providerFilter = ""
        model.sourceFilter = .all
        payload["afterClearCount"] = model.filteredFlows.count
        guard stillThere else {
            return failure("按 provider 过滤之后夹具不见了")
        }

        // 3. 删除（走界面上的那个动作）。
        model.deleteFlow(flowName: name)
        wait(until: { model.deletingFlowName == nil }, timeout: 60)
        payload["deleteMessage"] = model.actionMessage ?? ""
        payload["deleteError"] = model.actionErrorMessage ?? ""
        guard model.actionErrorMessage == nil else {
            return failure("删除 flow 失败：" + (model.actionErrorMessage ?? "未知原因"))
        }
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let gone = !model.flows.contains { $0.name == name }
        payload["deleted"] = gone
        payload["flowsAfterDelete"] = model.flows.count
        if !gone {
            return failure("flow " + name + " 删掉后还在列表里")
        }

        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 删掉 flow 定义文件（CAO 的 DELETE 只删数据库登记，文件留在磁盘上）。
    private static func removeDefinitionFile(name: String) {
        let home = ProcessInfo.processInfo.environment["CAO_HOME_DIR"]
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? (NSHomeDirectory() + "/.aws/cli-agent-orchestrator")
        let path = home + "/flows/" + name + ".flow.md"
        guard FileManager.default.fileExists(atPath: path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    /// 界面状态的名字（调试用）。
    private static func stateText(_ state: CAOFlowListState) -> String {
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

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
