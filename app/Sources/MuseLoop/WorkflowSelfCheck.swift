import Foundation
import MuseLoopKit

/// workflow 自检：真读列表、真启动一次运行、真删运行与脚本。
///
/// 界面看不到（worker 终端里 GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// 走界面上的那个数据源（WorkflowListModel），把每一步的真实结果打印成 JSON。
/// 夹具（workflow 夹具）用完就删，不给 CAO 留垃圾。
enum WorkflowSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 声明式夹具名：能真跑一次（YAML 型运行不需要人工批准）。
    ///
    /// 带进程号：两个自检同时跑时不会互相删掉对方的夹具。
    static var fixtureName: String {
        "museloop-ticket27-app-fixture-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = WorkflowListModel()
        let client = CAOClient.fromEnvironment()

        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        guard let snapshot = model.snapshot else {
            return failure(
                "没读到 workflow 列表（状态 " + stateText(model.state)
                + "，错误 " + (model.errorMessage ?? "无")
                + "，正在读 " + (model.isLoading ? "是" : "否") + "）"
            )
        }

        var payload: [String: Any] = [
            "state": stateText(model.state),
            "workflows": snapshot.workflows.map { workflow -> [String: Any] in
                [
                    "name": workflow.name,
                    "mode": workflow.mode,
                    "stepCount": workflow.stepCount ?? -1,
                    "sourcePath": workflow.sourcePath
                ]
            },
            "runsBefore": snapshot.runs.count
        ]

        // 收尾：夹具一定要删掉。
        defer {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + fixtureName))
        }

        // 1. 建夹具（真实 POST /workflows），刷新后必须出现在列表里。
        do {
            try createFixture(client: client)
        } catch {
            return failure("建夹具失败：" + describe(error))
        }
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        guard model.workflows.contains(where: { $0.name == fixtureName }) else {
            return failure("夹具没出现在 workflow 列表里")
        }
        payload["fixtureListed"] = true

        // 2. 启动一次运行（走界面上的那个方法）。
        model.run(workflowName: fixtureName)
        wait(until: { model.lastStartedRunID != nil }, timeout: 60)
        guard let runID = model.lastStartedRunID else {
            return failure(model.actionErrorMessage ?? "没启动起来")
        }
        payload["startedRunID"] = runID
        payload["startMessage"] = model.actionMessage ?? ""

        // 3. 刷新后运行必须出现在列表里。
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let appeared = model.runs.contains { $0.runID == runID }
        payload["runAppeared"] = appeared
        payload["runsAfterStart"] = model.runs.count
        guard appeared else {
            return failure("运行 " + runID + " 没出现在运行列表里")
        }

        // 4. 在跑的运行删不掉（服务端回 409）：先等它跑完。
        let finished = waitForRunFinished(model: model, runID: runID, timeout: 180)
        payload["runFinished"] = finished
        if !finished {
            return failure("运行 " + runID + " 没在 180 秒内结束")
        }

        // 5. 删掉这次运行，列表里必须没有它了。
        model.deleteRun(runID: runID)
        wait(until: { model.deletingIdentifier == nil }, timeout: 30)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let stillThere = model.runs.contains { $0.runID == runID }
        payload["runDeleted"] = !stillThere
        payload["deleteMessage"] = model.actionMessage ?? ""
        if stillThere {
            return failure("运行 " + runID + " 删掉后还在列表里")
        }

        // 6. 删掉脚本，列表里必须没有它了。
        model.deleteWorkflow(name: fixtureName)
        wait(until: { model.deletingIdentifier == nil }, timeout: 30)
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 20)
        let workflowStillThere = model.workflows.contains { $0.name == fixtureName }
        payload["workflowDeleted"] = !workflowStillThere
        payload["deleteWorkflowMessage"] = model.actionMessage ?? ""
        if workflowStillThere {
            return failure("脚本 " + fixtureName + " 删掉后还在列表里")
        }

        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 建声明式夹具 workflow。
    private static func createFixture(client: CAOClient) throws {
        let source = """
        name: __FIXTURE_NAME__
        description: MuseLoop 票 27 的 App 自检夹具
        mode: sequential
        steps:
          - id: reply
            provider: codex
            agent: reviewer
            prompt: "Reply with exactly: PASS"
        """
        .replacingOccurrences(of: "__FIXTURE_NAME__", with: fixtureName)
        // 先删同名残留再建：夹具不依赖上一次运行留下的状态。
        deleteFixture(client: client)
        do {
            _ = try client.request(
                method: "POST",
                url: client.url(for: "/workflows"),
                json: ["name": fixtureName, "source": source, "tier": "yaml"]
            )
        } catch let error as CAOError where error.statusCode == 409 {
            // 并发时撞了同名：删掉重建一次。
            deleteFixture(client: client)
            _ = try client.request(
                method: "POST",
                url: client.url(for: "/workflows"),
                json: ["name": fixtureName, "source": source, "tier": "yaml"]
            )
        }
    }

    /// 删掉夹具（本来就不存在也算成功）。
    private static func deleteFixture(client: CAOClient) {
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + fixtureName))
    }

    /// 反复刷新直到某次运行结束（在跑的运行删不掉，服务端会回 409）。
    @MainActor
    private static func waitForRunFinished(
        model: WorkflowListModel,
        runID: String,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            model.refresh()
            wait(until: { !model.isLoading }, timeout: 15)
            if model.runs.first(where: { $0.runID == runID })?.isFinished == true {
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// 界面状态的名字（调试用）。
    private static func stateText(_ state: CAOWorkflowListState) -> String {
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
    /// workflow 与运行的自检信息：只报真实读到的值。
    static func workflowListJSON(_ snapshot: CAOWorkflowSnapshot) -> String {
        let workflows = snapshot.workflows.map { workflow -> [String: Any] in
            [
                "name": workflow.name,
                "mode": workflow.mode,
                "stepCount": workflow.stepCount ?? -1,
                "sourcePath": workflow.sourcePath,
                "description": workflow.description
            ]
        }
        let runs = snapshot.runs.map { run -> [String: Any] in
            [
                "runID": run.runID,
                "workflow": run.workflowName,
                "state": run.state,
                "stateLabel": run.stateDisplayName,
                "tier": run.tier,
                "startedAt": run.startedAt
            ]
        }
        return workflowJSONText(["workflows": workflows, "runs": runs])
    }

    /// 读列表失败时的自检信息。
    static func workflowListErrorJSON(_ error: Error) -> String {
        let message: String
        if let caoError = error as? CAOError {
            message = caoError.description
        } else if let operationError = error as? OperationError {
            message = operationError.description
        } else {
            message = String(describing: error)
        }
        return workflowJSONText(["error": message])
    }
}

/// workflow 自检专用的 JSON 序列化（SelfCheckReport 里的那个是私有的）。
private func workflowJSONText(_ payload: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
          let text = String(data: data, encoding: .utf8) else {
        return "{}"
    }
    return text
}
