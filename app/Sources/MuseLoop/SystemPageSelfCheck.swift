import Foundation
import MuseLoopKit

/// 系统页自检：用界面上的那条真实数据源跑一次 cao 子进程，报真实结果。
///
/// 跑两件事：
/// 1. 一条只读命令（cao info）——成功时把退出码与解析出的条目报出来；
/// 2. 一条注定失败的命令（cao env get 一个不存在的变量）——失败时把退出码与 stderr 报出来。
///
/// 这两件事都不 mock：真的起 cao 子进程。
@MainActor
enum SystemPageSelfCheck {
    /// 跑一遍，返回 JSON 与是否达到预期。
    ///
    /// 预期：只读命令退出码 0 且解析出条目；注定失败的那条退出码非 0 且 stderr 非空。
    static func run() -> (json: String, passed: Bool) {
        let model = SystemPageModel()

        // 第一条：只读命令，成功时把退出码与解析出的条目报出来。
        let okCommand = CAOCLICommandCatalog.systemPageCommands.first { $0.id == "info" }
            ?? CAOCLICommand(id: "info", title: "当前编排信息", subtitle: "cao info", arguments: ["info"])
        model.run(okCommand)
        waitUntilSettled(model)
        let success = successPayload(model: model, command: okCommand)
        let successOK = (model.state == .succeeded)
            && (model.result?.exitCode == 0)
            && ((model.parsed?.entries.count ?? 0) > 0)

        // 第二条：注定失败的命令，失败时把退出码与 stderr 报出来。
        let failureCommand = CAOCLICommand(
            id: "env.get.missing",
            title: "读取不存在的环境变量",
            subtitle: "cao env get MUSELOOP_CLI_CHECK_MISSING：注定失败，用来证明错误不被吞掉",
            arguments: ["env", "get", "MUSELOOP_CLI_CHECK_MISSING"]
        )
        model.run(failureCommand)
        waitUntilSettled(model)
        let failure = failurePayload(model: model, command: failureCommand)
        let failureOK = (model.state.failureMessage != nil)
            && (model.result.map { $0.exitCode != 0 } ?? false)
            && !(model.result?.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

        var payload: [String: Any] = [:]
        payload["success"] = success
        payload["failure"] = failure
        return (jsonText(payload), successOK && failureOK)
    }

    /// 是否达到预期：成功那条通了，失败那条把退出码与 stderr 摆出来了。
    private static func passed(model: SystemPageModel) -> Bool {
        if case .failed = model.state {} else { return false }
        guard let result = model.result, result.exitCode != 0 else { return false }
        return !result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 等命令跑完（最多 30 秒）。
    private static func waitUntilSettled(_ model: SystemPageModel) {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.state == .running {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// 成功那条的实况。
    private static func successPayload(model: SystemPageModel, command: CAOCLICommand) -> [String: Any] {
        var payload: [String: Any] = [
            "command": command.displayCommand,
            "state": stateName(model.state)
        ]
        if let result = model.result {
            payload["exitCode"] = Int(result.exitCode)
            payload["stderr"] = result.stderr
            payload["stdoutHead"] = String(result.stdout.prefix(400))
        }
        if let parsed = model.parsed {
            payload["parseFormat"] = parsed.format.rawValue
            payload["entryCount"] = parsed.entries.count
            payload["entryKeys"] = parsed.entries.map { $0.key }
            payload["parseNote"] = parsed.parseNote ?? ""
        }
        return payload
    }

    /// 失败那条的实况：退出码与 stderr 必须都在。
    private static func failurePayload(model: SystemPageModel, command: CAOCLICommand) -> [String: Any] {
        var payload: [String: Any] = [
            "command": command.displayCommand,
            "state": stateName(model.state)
        ]
        if let result = model.result {
            payload["exitCode"] = Int(result.exitCode)
            payload["stderr"] = result.stderr
        }
        if let message = model.state.failureMessage {
            payload["failureMessage"] = message
        }
        return payload
    }

    /// 状态名。
    private static func stateName(_ state: SystemPageState) -> String {
        switch state {
        case .idle: return "idle"
        case .running: return "running"
        case .succeeded: return "succeeded"
        case .failed: return "failed"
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
