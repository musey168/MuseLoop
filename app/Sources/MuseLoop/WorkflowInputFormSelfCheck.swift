import Foundation
import MuseLoopKit

/// workflow 启动输入表单的自检（票 #52 的 B10）。
///
/// 走界面上的那个数据源（WorkflowListModel）：建一个声明了输入的声明式 workflow，
/// 打开输入表单、改值、带输入启动一次，然后确认运行真的起来了。
/// 夹具（workflow 与运行）用完就删。
enum WorkflowInputFormSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 夹具名：带进程号，每次跑都不撞名。
    static var fixtureName: String {
        "museloop-t52-input-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 夹具源码：声明一个必填入参，步骤提示词把它带出来。
    static let sourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 52 的输入表单自检夹具
    mode: sequential
    inputs:
      token:
        type: string
        required: true
    steps:
      - id: echo
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: {{workflow.inputs.token}}"
    """

    /// 入参取值：随机一段，跑到步骤输出里能认出来。
    static var tokenValue: String {
        "TOKEN-" + String(UUID().uuidString.prefix(8))
    }

    /// 脚本型夹具：声明一个必填入参 INPUTS。
    ///
    /// 脚本型 workflow 的第一次运行会被服务端拦下等批准（票 #33），
    /// 正好用来验「改了入参，待批的计划要作废」。
    static let scriptSourceTemplate = """
    from __future__ import annotations

    from cao_workflow import emit_output

    INPUTS = {"token": {"type": "string", "required": True}}


    def main() -> None:
        emit_output({"token": "TOKEN"})


    if __name__ == "__main__":
        main()
    """

    /// 走界面上的那个数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = WorkflowListModel()
        let client = CAOClient.fromEnvironment()
        let editor = CAOWorkflowEditorClient(client: client)
        let workflowClient = CAOWorkflowListClient(client: client)
        let name = fixtureName
        let source = sourceTemplate.replacingOccurrences(of: "__FIXTURE_NAME__", with: name)

        var payload: [String: Any] = [:]
        var runID: String?

        defer {
            if let runID {
                _ = try? workflowClient.deleteRun(runID: runID)
            }
            _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + name))
        }

        // 1. 建夹具（真写文件、真登记）。
        do {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + name))
            _ = try editor.create(name: name, source: source, tier: "yaml")
        } catch {
            return failure("建夹具失败：" + describe(error))
        }

        // 2. 打开输入表单：表单行要按声明生成（必填、有类型）。
        model.openInputForm(workflowName: name)
        wait(until: { model.inputRows.count > 0 || model.inputFormError != nil }, timeout: 30)
        payload["inputRowCount"] = model.inputRows.count
        payload["inputFormError"] = model.inputFormError ?? ""
        guard let row = model.inputRows.first else {
            return failure("输入表单没有生成任何行：" + (model.inputFormError ?? "未知原因"))
        }
        payload["declaredKey"] = row.key
        payload["declaredRequired"] = row.required
        payload["declaredType"] = row.type
        guard row.key == "token", row.required else {
            return failure("表单行与声明对不上：key=" + row.key + " required=" + String(row.required))
        }

        // 3. 改值，带输入启动一次。
        model.updateInputRow(id: row.id, value: tokenValue)
        model.runWithInputs(workflowName: name)
        wait(until: { model.runningWorkflowName == nil && model.lastStartedRunID != nil }, timeout: 120)
        payload["startedRunID"] = model.lastStartedRunID ?? ""
        payload["actionMessage"] = model.actionMessage ?? ""
        payload["actionError"] = model.actionErrorMessage ?? ""
        guard model.actionErrorMessage == nil else {
            return failure("带输入启动失败：" + (model.actionErrorMessage ?? "未知原因"))
        }
        guard let started = model.lastStartedRunID, !started.isEmpty else {
            return failure("带输入启动没有拿到运行标识")
        }
        runID = started

        // 4. 运行真的在跑列表里。
        let runs = try? workflowClient.fetchRuns()
        let appeared = (runs ?? []).contains { $0.runID == started }
        payload["runAppeared"] = appeared
        if !appeared {
            return failure("带输入启动的运行没出现在运行列表里")
        }

        // 5. 脚本型 workflow：改了入参，待批的计划要作废（票 #52 的 B10 补充）。
        let scriptName = name + "-script"
        do {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + scriptName))
            _ = try editor.create(name: scriptName, source: scriptSourceTemplate, tier: "python")
        } catch {
            return failure("建脚本夹具失败：" + describe(error))
        }
        defer {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/workflows/" + scriptName))
        }

        model.openInputForm(workflowName: scriptName)
        wait(until: { model.inputRows.count > 0 || model.inputFormError != nil }, timeout: 30)
        guard let scriptRow = model.inputRows.first else {
            return failure("脚本夹具的输入表单没有行：" + (model.inputFormError ?? "无说明"))
        }
        payload["scriptDeclaredKey"] = scriptRow.key

        // 脚本型第一次运行会被服务端拦下等批准（这里不批准，只要那个 plan_id）。
        model.updateInputRow(id: scriptRow.id, value: tokenValue)
        model.runWithInputs(workflowName: scriptName)
        wait(until: { model.pendingApproval != nil }, timeout: 60)
        guard let pending = model.pendingApproval else {
            return failure("脚本型 workflow 没被拦下等批准：" + (model.actionErrorMessage ?? model.actionMessage ?? "无说明"))
        }
        payload["pendingPlanID"] = pending.planID
        payload["pendingInputs"] = CAOWorkflowInputForm.summary(of: pending.inputs)

        // 反向对照：入参没改，待批的计划就还作数（不能清掉）。
        //
        // 这一条是给「入参没改就不清计划」兜底的：如果 inputsMatch 哪天退化成恒假
        // （永远说不匹配），上面的「改了入参就作废」照样会通过，但计划会在人没动
        // 入参时也被清掉 —— 只有这条反向对照能把它露出来。
        model.updateInputRow(id: scriptRow.id, value: tokenValue)
        wait(until: { model.actionMessage != nil || model.pendingApproval == nil }, timeout: 10)
        payload["pendingKeptWhenInputUnchanged"] = model.pendingApproval != nil
        guard model.pendingApproval != nil else {
            return failure("入参没改，待批的计划却被清掉了：" + (model.actionMessage ?? "无说明"))
        }

        // 改了入参：那个待批的计划必须作废（批了也是批旧入参）。
        model.updateInputRow(id: scriptRow.id, value: tokenValue + "-CHANGED")
        wait(until: { model.pendingApproval == nil }, timeout: 20)
        payload["pendingClearedAfterInputChange"] = model.pendingApproval == nil
        payload["invalidateMessage"] = model.actionMessage ?? ""
        guard model.pendingApproval == nil else {
            return failure("改了入参，待批的计划还在")
        }

        return Summary(json: jsonText(payload), succeeded: true)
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
