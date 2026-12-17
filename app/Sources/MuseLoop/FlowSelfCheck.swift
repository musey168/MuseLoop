import Foundation
import MuseLoopKit

/// flow 自检：真读列表、真停用与启用、真立即运行一次、真删掉。
///
/// 界面看不到（worker 终端里 GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// 走界面上的那个数据源（FlowListModel），把每一步的真实结果打印成 JSON。
/// 夹具用完就删（flow 记录、定义文件、跑出来的 CAO session 三样都收干净）。
enum FlowSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 夹具名：带进程号，每次跑都不撞名、不依赖上一次留下的状态。
    static var fixtureName: String {
        "museloop-t35-app-" + String(ProcessInfo.processInfo.processIdentifier)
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

        // 收尾：夹具一定要删干净。
        defer {
            _ = try? flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)
            _ = try? client.request(method: "DELETE", url: client.url(for: "/sessions/cao-flow-" + name))
        }

        // 1. 建夹具（真实 POST /flows），刷新后必须出现在列表里。
        do {
            _ = try flowClient.createFlow(
                name: name,
                schedule: "0 0 1 1 *",
                agentProfile: "reviewer",
                provider: "codex",
                promptTemplate: "Reply with exactly: PASS"
            )
        } catch {
            return failure("建夹具失败：" + describe(error))
        }
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let listed = model.flows.contains { $0.name == name }
        payload["fixtureListed"] = listed
        payload["flowsAfterCreate"] = model.flows.count
        guard listed else {
            return failure("夹具没出现在 flow 列表里")
        }

        // 2. 停用（走界面上的那个方法），列表里的 enabled 必须变 false。
        model.disable(flowName: name)
        wait(until: { model.actingFlowName == nil }, timeout: 60)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let disabled = model.flows.first { $0.name == name }?.enabled == false
        payload["disabled"] = disabled
        payload["disableMessage"] = model.actionMessage ?? ""
        if !disabled {
            return failure(model.actionErrorMessage ?? "停用后 enabled 还是 true")
        }

        // 3. 启用，enabled 必须变回 true。
        model.enable(flowName: name)
        wait(until: { model.actingFlowName == nil }, timeout: 60)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let enabled = model.flows.first { $0.name == name }?.enabled == true
        payload["enabled"] = enabled
        payload["enableMessage"] = model.actionMessage ?? ""
        if !enabled {
            return failure(model.actionErrorMessage ?? "启用后 enabled 还是 false")
        }

        // 4. 立即运行：会真起一个 agent 流程。
        model.runNow(flowName: name)
        wait(until: { model.actingFlowName == nil }, timeout: 300)
        payload["ran"] = model.lastRunFlowName == name
        payload["runMessage"] = model.actionMessage ?? ""
        payload["runError"] = model.actionErrorMessage ?? ""
        guard model.lastRunFlowName == name else {
            return failure(model.actionErrorMessage ?? "立即运行没成功")
        }
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        payload["lastRun"] = model.flows.first { $0.name == name }?.lastRun ?? ""

        // 5. 删掉夹具，列表里必须没有它了。
        try? flowClient.deleteFlow(name: name)
        removeDefinitionFile(name: name)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let stillThere = model.flows.contains { $0.name == name }
        payload["deleted"] = !stillThere
        payload["flowsAfterDelete"] = model.flows.count
        if stillThere {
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
    /// flow 列表的自检信息：只报真实读到的值。
    static func flowListJSON(_ flows: [CAOFlow]) -> String {
        let rows = flows.map { flow -> [String: Any] in
            [
                "name": flow.name,
                "schedule": flow.schedule,
                "agentProfile": flow.agentProfile,
                "provider": flow.provider,
                "enabled": flow.enabled,
                "lastRun": flow.lastRun ?? "",
                "nextRun": flow.nextRun ?? "",
                "filePath": flow.filePath
            ]
        }
        return flowJSONText(["flows": rows])
    }

    /// 读列表失败时的自检信息。
    static func flowListErrorJSON(_ error: Error) -> String {
        let message: String
        if let caoError = error as? CAOError {
            message = caoError.description
        } else if let operationError = error as? OperationError {
            message = operationError.description
        } else {
            message = String(describing: error)
        }
        return flowJSONText(["error": message])
    }
}

/// flow 自检专用的 JSON 序列化（SelfCheckReport 里的那个是私有的）。
private func flowJSONText(_ payload: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
          let text = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return text
}
