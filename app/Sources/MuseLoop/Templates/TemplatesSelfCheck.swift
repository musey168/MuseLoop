import Foundation
import Darwin
import MuseLoopKit

/// 模板与 keep 的 App 自检：走界面上的那两个数据源真跑一遍。
///
/// 界面看不到（worker 终端里 GUI 进程接不到窗口服务），所以用 App 进程自己跑：
/// - 模板清单：临时建一个模板文件，用 TemplatesModel 读回来；
/// - 启动模板：用 TemplatesModel 起一个 terminal，确认它是活的、第一条消息送出去了；
/// - keep：用 KeepModel 给它开保活，再读一次确认标记写进去了；
/// - 恢复：用信号把它的程序打死（丢失），确认它在原地重启了一个 shell。
///
/// 夹具自己建自己删：临时模板用完删掉，临时 terminal 用完 kill + rm。
enum TemplatesSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 临时模板放哪儿。
    static let templateDirectory = NSString(string: "~/.config/herdr-core/templates").expandingTildeInPath
    /// 恢复的等待上限（秒）。
    static let recoveryTimeout: TimeInterval = 40

    /// 走界面上的数据源跑一遍。
    @MainActor
    static func runThroughModel() -> Summary {
        // 临时模板名带进程号：撞名的概率可以忽略，也不会碰到别人的模板。
        let templateName = "zz-museloop-app-check-" + String(ProcessInfo.processInfo.processIdentifier)
        let templatePath = templateDirectory + "/" + templateName + ".md"
        let hcClient = HCClient.fromEnvironment()
        var address: String?

        do {
            try FileManager.default.createDirectory(
                atPath: templateDirectory,
                withIntermediateDirectories: true
            )
            try writeTemplate(name: templateName, path: templatePath)
        } catch {
            return failure("建临时模板失败：" + describe(error))
        }
        defer {
            try? FileManager.default.removeItem(atPath: templatePath)
        }

        var payload: [String: Any] = [
            "template": templateName,
            "hcSession": hcClient.session
        ]

        // 1. 模板清单：界面上的数据源要读得到它。
        let model = TemplatesModel()
        model.refresh()
        wait(until: { !model.isLoading }, timeout: 30)
        guard let template = model.templates.first(where: { $0.name == templateName }) else {
            payload["templatesRead"] = model.templates.map { $0.name }
            payload["error"] = "模板清单里没有 " + templateName
            return Summary(json: jsonText(payload), succeeded: false)
        }
        payload["templatesRead"] = model.templates.count
        payload["templateDescription"] = template.description
        payload["templateUsable"] = template.isUsable

        // 2. 按模板起一个 terminal。
        model.selectedTemplateName = templateName
        model.task = "MuseLoop App 自检"
        model.keepOnLaunch = false
        model.start()
        wait(until: { !model.startedTerminals.isEmpty || model.startErrorMessage != nil }, timeout: 120)
        if let error = model.startErrorMessage {
            payload["error"] = "起模板失败：" + error
            return Summary(json: jsonText(payload), succeeded: false)
        }
        guard let terminal = model.startedTerminals.first else {
            payload["error"] = "起模板之后没有拿到 terminal"
            return Summary(json: jsonText(payload), succeeded: false)
        }
        address = terminal.address
        payload["terminal"] = terminal.address
        payload["terminalState"] = terminal.state
        payload["terminalTemplate"] = terminal.template ?? ""
        payload["firstMessageSent"] = terminal.firstMessageSent ?? false
        payload["firstMessageReason"] = terminal.firstMessageReason ?? ""
        guard terminal.state == "live", terminal.firstMessageSent == true else {
            payload["error"] = "起好的 terminal 不对：状态 " + terminal.state
                + "，第一条消息送出 " + String(describing: terminal.firstMessageSent)
            cleanup(address: terminal.address, client: hcClient)
            return Summary(json: jsonText(payload), succeeded: false)
        }

        // 3. keep：界面上的开关要能真的写进去。
        let keepModel = KeepModel(target: .hcAddress(terminal.address))
        keepModel.setKeep(true)
        wait(until: { !keepModel.isWorking }, timeout: 30)
        if let error = keepModel.errorMessage {
            payload["error"] = "开 keep 失败：" + error
            cleanup(address: terminal.address, client: hcClient)
            return Summary(json: jsonText(payload), succeeded: false)
        }
        payload["keepSwitchOn"] = keepModel.isOn
        let keepReadBack = try? hcClient.terminalGet(terminal.address)
        payload["keepOnTerminal"] = keepReadBack?.keep ?? false
        payload["stateAfterKeep"] = keepReadBack?.state ?? ""
        guard keepModel.isOn, keepReadBack?.keep == true, keepReadBack?.state == "live" else {
            payload["error"] = "keep 没写进去：开关 " + String(describing: keepModel.isOn)
                + "，terminal 上 " + String(describing: keepReadBack?.keep)
                + "，状态 " + String(describing: keepReadBack?.state)
            cleanup(address: terminal.address, client: hcClient)
            return Summary(json: jsonText(payload), succeeded: false)
        }

        // 4. 恢复：把它的程序用信号打死（丢失），看它在不在原地重启。
        guard let pid = terminal.pid else {
            payload["error"] = "这个 terminal 没有进程号，杀不掉"
            cleanup(address: terminal.address, client: hcClient)
            return Summary(json: jsonText(payload), succeeded: false)
        }
        payload["pidBefore"] = pid
        if kill(Int32(pid), SIGKILL) != 0 {
            payload["error"] = "打信号失败：errno " + String(Darwin.errno)
            cleanup(address: terminal.address, client: hcClient)
            return Summary(json: jsonText(payload), succeeded: false)
        }

        var sawLoss = false
        let lostDeadline = Date().addingTimeInterval(15)
        while Date() < lostDeadline, !sawLoss {
            let current = try? hcClient.terminalGet(terminal.address)
            if current?.reason == "signaled" { sawLoss = true }
            if current == nil { break }
            Thread.sleep(forTimeInterval: 0.3)
        }
        payload["sawLoss"] = sawLoss

        var recovered = false
        let deadline = Date().addingTimeInterval(recoveryTimeout)
        while Date() < deadline, !recovered {
            let current = try? hcClient.terminalGet(terminal.address)
            if let current, current.state == "live", current.reason == nil, current.pid != pid {
                recovered = true
                payload["pidAfter"] = current.pid ?? -1
                payload["argvAfter"] = current.argv.joined(separator: " ")
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        payload["recovered"] = recovered

        cleanup(address: terminal.address, client: hcClient)

        guard sawLoss, recovered else {
            payload["error"] = "丢失之后没有原地恢复（丢失看到 " + String(describing: sawLoss)
                + "，恢复看到 " + String(describing: recovered) + "）"
            return Summary(json: jsonText(payload), succeeded: false)
        }
        payload["ok"] = true
        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 写一个临时模板文件：逐行的 `键: 值` frontmatter + 正文。
    private static func writeTemplate(name: String, path: String) throws {
        let content = """
        ---
        description: MuseLoop App 自检模板
        command: /bin/sh
        ready: quiet
        ---
        MuseLoop App 自检用的模板正文（\(name)）。
        """
        try content.write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// 收尾：把自己起的 terminal 关掉并删掉。
    private static func cleanup(address: String, client: HCClient) {
        _ = try? client.call("terminal.kill", ["terminal": address])
        _ = try? client.call("terminal.rm", ["terminal": address])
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
        if let operationError = error as? OperationError { return operationError.description }
        if let rpcError = error as? HCRPCError { return rpcError.description }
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
