import Foundation
import AppKit
import MuseLoopKit

/// 票 #38 的无界面自检：提示词预设。
///
/// 跑的是界面上真正那条路：TaskDeliveryModel（任务输入框的数据源）
/// 读预设、存预设、填输入框、删预设。
///
/// 预设只存在 App 状态里，不经过 CAO，所以这一条不连服务端：
/// 真状态文件（隔离的一份，跑完删）+ 真模型 + 真输入框。
enum PromptPresetSelfCheck {
    /// 自检结果。
    struct Outcome {
        /// 打印用的 JSON。
        var json: String
        /// 有没有全过。
        var passed: Bool
    }

    /// 跑一遍。
    @MainActor
    static func run() -> Outcome {
        var payload: [String: Any] = ["ok": false]

        // 隔离的 App 状态：不动用户自己的 app-state.json。
        let pid = ProcessInfo.processInfo.processIdentifier
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-app-prompt-presets-\(pid)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent(AppStateStore.fileName)
        let suiteName = "museloop.selfcheck.promptpresets.\(pid)"
        setenv("MUSELOOP_APP_STATE_FILE", fileURL.path, 1)
        setenv("MUSELOOP_APP_STATE_SUITE", suiteName, 1)
        defer {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let model = TaskDeliveryModel()
        model.loadPresets()
        payload["initialPresets"] = model.presets.count

        // 存一条「难搞」的预设：多行、引号、中文。
        let text = Self.sampleText
        model.taskText = text
        guard let saved = model.savePreset(label: "自检预设") else {
            payload["stage"] = "save"
            payload["error"] = "预设存不进去"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        payload["savedLabel"] = saved.label
        payload["savedChars"] = saved.text.count

        // 读回来：内容逐字节原样。
        model.loadPresets()
        payload["presetsAfterSave"] = model.presets.count
        guard let stored = model.presets.first(where: { $0.id == saved.id }) else {
            payload["stage"] = "reload"
            payload["error"] = "App 状态里读不到刚存的预设"
            return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: false)
        }
        payload["textUnchanged"] = stored.text == text
        payload["byteCount"] = stored.text.utf8.count

        // 一键填进任务输入框：内容不被改写。
        model.taskText = "这里本来有别的字，要被预设覆盖"
        model.insertPreset(stored)
        payload["insertedUnchanged"] = model.taskText == stored.text
        payload["taskTextChars"] = model.taskText.count

        // 删掉。
        model.deletePreset(id: saved.id)
        model.loadPresets()
        payload["presetsAfterDelete"] = model.presets.count

        let ok = payload["textUnchanged"] as? Bool == true
            && payload["insertedUnchanged"] as? Bool == true
            && (payload["presetsAfterDelete"] as? Int) == 0
        payload["ok"] = ok
        return Outcome(json: SelfCheckReport.terminalJSON(payload), passed: ok)
    }

    /// 一段「难搞」的任务原文：多行、双引号、中文。
    static let sampleText = """
    第一行：请读一下 README
    第二行：带 "双引号" 和 '单引号'
    第三行：中文标点，括号（）与反斜杠 \\(escaped)
    第四行：符号 & < > | $ # @ %
    """
}
