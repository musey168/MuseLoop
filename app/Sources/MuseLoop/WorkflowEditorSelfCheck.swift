import Foundation
import MuseLoopKit

/// workflow 编辑器的自检：真读 spec、真改步骤、真校验、真保存、真跑一次。
///
/// 界面看不到（worker 终端里 GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// 走界面上的那个数据源（WorkflowEditorModel），把每一步的真实结果打印成 JSON。
/// 夹具（workflow 夹具）用完就删，不给 CAO 留垃圾。
enum WorkflowEditorSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 夹具名：带进程号，避免撞别人的 workflow。
    static var fixtureName: String {
        "museloop-t34-app-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = WorkflowEditorModel()
        let listModel = WorkflowListModel()
        let client = CAOClient.fromEnvironment()
        let workflowClient = CAOWorkflowListClient(client: client)

        var payload: [String: Any] = [:]
        var runID: String?

        // 收尾：夹具一定要删掉。
        defer {
            if let runID {
                _ = try? workflowClient.deleteRun(runID: runID)
            }
            _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + fixtureName))
        }

        // 1. 建夹具（真实 POST /workflows）。
        do {
            try createFixture(client: client)
        } catch {
            return failure("建夹具失败：" + describe(error))
        }

        // 2. 打开编辑器：真读 spec。
        model.load(name: fixtureName)
        guard waitUntilTrue({ model.isEditable }, timeout: 20) else {
            return failure("编辑器没打开：" + stateText(model.state))
        }
        payload["stepsLoaded"] = model.draft.steps.count
        payload["stepPromptLoaded"] = model.draft.steps.first?.prompt ?? ""
        payload["contentHash"] = String(model.contentHash.prefix(12))

        // 3. 改一步的指令（界面上就是这么改的）。
        model.updateStep(0) { $0.prompt = "Reply with exactly: EDITED" }
        payload["promptEdited"] = model.draft.steps.first?.prompt ?? ""

        // 4. 校验（真的发给服务端）。
        model.validate()
        guard waitUntilTrue({ model.validation != nil }, timeout: 30) else {
            return failure("校验没回来：" + (model.actionErrorMessage ?? "无原因"))
        }
        payload["validationStatus"] = model.validation?.status ?? ""
        payload["validationErrors"] = model.validation?.errors ?? []

        // 5. 保存（真的写盘）。
        model.save()
        guard waitUntilTrue({ model.actionMessage != nil || model.actionErrorMessage != nil }, timeout: 30) else {
            return failure("保存没回来")
        }
        if let error = model.actionErrorMessage {
            return failure("保存失败：" + error)
        }
        payload["saveMessage"] = model.actionMessage ?? ""
        payload["savedContentHash"] = String(model.contentHash.prefix(12))

        // 6. 再读一次：改过的指令要真的落盘了。
        let reloaded = try? CAOWorkflowEditorClient(client: client).fetchSpec(name: fixtureName)
        payload["promptOnDisk"] = reloaded?.steps.first?.prompt ?? ""
        if reloaded?.steps.first?.prompt != "Reply with exactly: EDITED" {
            return failure("保存之后读回来的指令不对：" + (reloaded?.steps.first?.prompt ?? "读不到"))
        }

        // 7. 真跑一次：保存后的 workflow 要能跑起来。
        do {
            let ack = try workflowClient.submitRun(workflowName: fixtureName)
            runID = ack.runID
            let finished = waitForRunFinished(model: listModel, runID: ack.runID, timeout: 300)
            payload["runID"] = ack.runID
            payload["runFinished"] = finished
            if !finished {
                return failure("运行 " + ack.runID + " 没在 300 秒内结束")
            }
        } catch {
            return failure("启动运行失败：" + describe(error))
        }

        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 建声明式夹具 workflow。
    private static func createFixture(client: CAOClient) throws {
        let source = """
        name: __FIXTURE_NAME__
        description: MuseLoop 票 34 的 App 自检夹具
        mode: sequential
        steps:
          - id: reply
            provider: codex
            agent: reviewer
            prompt: "Reply with exactly: PASS"
        """
        .replacingOccurrences(of: "__FIXTURE_NAME__", with: fixtureName)
        _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + fixtureName))
        _ = try client.request(
            method: "POST",
            url: client.url(for: "/workflows"),
            json: ["name": fixtureName, "source": source, "tier": "yaml"]
        )
    }

    /// 轮询运行列表，等某个运行结束。
    @MainActor
    private static func waitForRunFinished(
        model: WorkflowListModel,
        runID: String,
        timeout: TimeInterval
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            model.refresh()
            _ = waitUntilTrue({ !model.isLoading }, timeout: 15)
            if model.runs.first(where: { $0.runID == runID })?.isFinished == true {
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    /// 界面状态的名字（调试用）。
    private static func stateText(_ state: WorkflowEditorModel.State) -> String {
        switch state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .ready: return "ready"
        case .blocked: return "blocked"
        case .failed: return "failed"
        }
    }

    /// 等一个条件成立（最多 timeout 秒）。
    ///
    /// 条件为真就算成了——等的是「成立」，不是「不成立」。
    @MainActor
    private static func waitUntilTrue(_ condition: () -> Bool, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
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
