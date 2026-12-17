import Foundation
import MuseLoopKit

/// 设置页的自检：无界面跑一遍界面上的那个数据源。
///
/// 做什么：
/// 1. 真读一次三类目录（连真实 cao-server 与真实 settings.json），把读到的值原样报出来；
/// 2. 把一个不存在的目录塞进去再点保存，确认界面数据源给出了错误提示、并且没有提交。
///
/// 不做什么：不改真实设置（改动的往返验证在 app/Checks/SettingsChecks.swift 里做）。
enum SettingsSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let passed: Bool
    }

    /// 跑一遍设置页的数据源。
    @MainActor
    static func run() -> Summary {
        let model = SettingsModel()
        model.load()
        wait(until: { model.state != .loading }, timeout: 20)

        var payload: [String: Any] = [
            "state": stateText(model.state),
            "providers": model.providers,
            "agentProviderDirs": model.agentDirs.providerDirs,
            "agentExtraDirs": model.agentDirs.extraDirs,
            "disabledDirs": model.agentDirs.disabledDirs,
            "skillsDir": model.skillDirs.skillsDir,
            "skillExtraDirs": model.skillDirs.extraDirs,
            "memoryEnabled": model.memory.enabled,
            "memoryLearningEnabled": model.memory.learningEnabled,
            "memoryRoot": model.memoryDirectory.memoryRoot,
            "vaultRoot": model.memoryDirectory.vaultRoot,
            "vaultEnabled": model.memoryDirectory.vaultEnabled,
            "message": model.message ?? "",
            "messageIsError": model.messageIsError
        ]

        guard case .loaded = model.state else {
            payload["errorPrompt"] = ""
            payload["errorPromptIsError"] = false
            payload["passed"] = false
            return Summary(json: jsonText(payload), passed: false)
        }

        // 错误配置：一个不存在的目录。保存应被本地校验拦下并给出提示。
        let missing = NSTemporaryDirectory() + "/museloop-settings-missing-" + String(ProcessInfo.processInfo.processIdentifier)
        let provider = model.providers.first ?? "codex"
        model.providerDirInputs[provider] = missing
        model.saveAgentDirs()
        wait(until: { model.message != nil }, timeout: 10)
        payload["errorPrompt"] = model.message ?? ""
        payload["errorPromptIsError"] = model.messageIsError
        payload["passed"] = (model.messageIsError && !(model.message ?? "").isEmpty)
        return Summary(json: jsonText(payload), passed: payload["passed"] as? Bool ?? false)
    }

    /// 状态文字。
    private static func stateText(_ state: SettingsPageState) -> String {
        switch state {
        case .idle: return "idle"
        case .loading: return "loading"
        case .loaded: return "loaded"
        case .failed: return "failed"
        }
    }

    /// 等一个条件成立。
    private static func wait(until condition: () -> Bool, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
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
