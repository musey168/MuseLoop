import Foundation
import MuseLoopKit

/// 系统页读写能力的自检：用界面上那个真实数据源（SystemSettingsModel）跑一遍。
///
/// 真起 cao 子进程、真写盘、真还原：
/// 1. 环境变量：写 → 读回 → 列表里能看见 → 删 → 再读失败；
/// 2. 配置：读原值 → 写新值 → 列表里能看见 → 还原 → 值回到原样；
/// 3. 本地启动决定：读状态 → 写新状态 → 状态里能看见 → 还原。
///
/// 写操作只碰自建的测试键与一个可恢复的配置键（logging.level），跑完立刻还原。
@MainActor
enum SystemSettingsSelfCheck {
    /// 自检用的环境变量名。
    static let environmentKey = "MUSELOOP_APP_CHECK_ENV_40"
    /// 自检用的配置键（文件里本来就有，跑完还原成原值）。
    static let configurationKey = "logging.level"
    /// 自检用的配置新值。
    static let configurationProbeValue = "DEBUG"
    /// 自检用的决策点。
    static let decisionPoint = "model.route"

    /// 跑一遍，返回 JSON 与是否达到预期。
    static func run() -> (json: String, passed: Bool) {
        let model = SystemSettingsModel()
        let settings = CAOSettingsOperations()
        let decisions = CAODecisionOperations()
        var payload: [String: Any] = [:]
        var passed = true

        // 起点清理：可能残留的测试键先删掉。
        _ = try? settings.unsetEnvironmentVariable(key: environmentKey)

        // 一、环境变量：写 → 读 → 列 → 删。
        model.environmentKey = environmentKey
        model.environmentValue = "probe-app-40"
        model.setEnvironmentVariable()
        waitUntilSettled(model)
        let environmentAfterWrite = model.environmentVariables.first { $0.key == environmentKey }?.value
        payload["environmentAfterWrite"] = environmentAfterWrite ?? ""
        if environmentAfterWrite != "probe-app-40" {
            passed = false
            payload["environmentFailure"] = model.lastFailure ?? "写完没在列表里看到刚写的变量"
        }
        model.unsetEnvironmentVariable(key: environmentKey)
        waitUntilSettled(model)
        let environmentAfterUnset = model.environmentVariables.contains { $0.key == environmentKey }
        payload["environmentAfterUnset"] = environmentAfterUnset
        if environmentAfterUnset {
            passed = false
            payload["environmentFailure"] = "删完还在列表里"
        }

        // 二、配置：读 → 写 → 还原。
        let originalConfiguration = (try? settings.configurationValue(key: configurationKey)) ?? "INFO"
        payload["configurationOriginal"] = originalConfiguration
        model.configurationKey = configurationKey
        model.configurationValue = configurationProbeValue
        model.setConfiguration()
        waitUntilSettled(model)
        let configurationAfterWrite = model.configurationEntries.first { $0.key == configurationKey }?.value ?? ""
        payload["configurationAfterWrite"] = configurationAfterWrite
        if !configurationAfterWrite.contains(configurationProbeValue) {
            passed = false
            payload["configurationFailure"] = model.lastFailure ?? "写完没在列表里看到新值"
        }
        model.configurationValue = originalConfiguration
        model.setConfiguration()
        waitUntilSettled(model)
        let configurationRestored = model.configurationEntries.first { $0.key == configurationKey }?.value ?? ""
        payload["configurationRestored"] = configurationRestored
        if configurationRestored != originalConfiguration {
            passed = false
            payload["configurationFailure"] = "还原后的值不对：" + configurationRestored
        }

        // 三、本地启动决定：读 → 写 → 还原。
        let originalState = (try? decisions.status().point(decisionPoint)?.state) ?? "off"
        payload["decisionOriginal"] = originalState
        model.decisionPoint = decisionPoint
        model.decisionState = "shadow"
        model.applyDecision()
        waitUntilSettled(model)
        let stateAfterWrite = model.decisionStatus?.point(decisionPoint)?.state ?? ""
        payload["decisionAfterWrite"] = stateAfterWrite
        if stateAfterWrite != "shadow" {
            passed = false
            payload["decisionFailure"] = model.lastFailure ?? "写完状态没变"
        }
        model.decisionState = originalState
        model.applyDecision()
        waitUntilSettled(model)
        let stateRestored = model.decisionStatus?.point(decisionPoint)?.state ?? ""
        payload["decisionRestored"] = stateRestored
        if stateRestored != originalState {
            passed = false
            payload["decisionFailure"] = "还原后的状态不对：" + stateRestored
        }

        payload["passed"] = passed
        return (jsonText(payload), passed)
    }

    /// 等一次动作跑完（最多 30 秒）。
    private static func waitUntilSettled(_ model: SystemSettingsModel) {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.isBusy {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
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
