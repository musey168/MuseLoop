import Foundation

/// 一个 cron 预设（下拉里的一项）。
///
/// 预设的取值照 CAO Web UI 2.5.5 的 FlowsPanel：同一批 cron 表达式，
/// 只是文案换成 MuseLoop 的中文说法。cron 本身必须是 CAO 认的五段表达式。
public struct CAOFlowSchedulePreset: Equatable, Sendable, Identifiable {
    /// 下拉里显示的中文说法。
    public let label: String
    /// 五段 cron 表达式。
    public let cron: String

    public var id: String { cron }

    public init(label: String, cron: String) {
        self.label = label
        self.cron = cron
    }
}

/// flow 的 cron 预设表与表达式校验。
///
/// 界面上的下拉、界面上的自定义输入框、检查里的断言都用这一份，
/// 避免三处各写一套 cron 文本而对不上。
public enum CAOFlowSchedulePresets {
    /// 预设表：顺序与 CAO Web UI 一致。
    public static let all: [CAOFlowSchedulePreset] = [
        CAOFlowSchedulePreset(label: "每 5 分钟", cron: "*/5 * * * *"),
        CAOFlowSchedulePreset(label: "每 15 分钟", cron: "*/15 * * * *"),
        CAOFlowSchedulePreset(label: "每小时", cron: "0 * * * *"),
        CAOFlowSchedulePreset(label: "每 6 小时", cron: "0 */6 * * *"),
        CAOFlowSchedulePreset(label: "每天 9:00", cron: "0 9 * * *"),
        CAOFlowSchedulePreset(label: "工作日 9:00", cron: "0 9 * * 1-5"),
        CAOFlowSchedulePreset(label: "每周一 9:00", cron: "0 9 * * 1"),
        CAOFlowSchedulePreset(label: "每月 1 号 0:00", cron: "0 0 1 * *")
    ]

    /// 某个 cron 表达式对应的预设说法。没有预设就返回原文（不猜、不改写）。
    public static func label(forCron cron: String) -> String {
        let bare = cron.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preset = all.first(where: { $0.cron == bare }) {
            return preset.label
        }
        return bare
    }

    /// 是不是五段 cron 表达式。
    ///
    /// 只做形状检查（段数与字符集），不做「这一天有没有第 32 号」这种语义检查：
    /// 语义由 CAO 自己判（它会回 400 并说明哪一段不对），
    /// 这里拦的是明显写错的输入，不要替服务端猜。
    public static func isValidCronExpression(_ expression: String) -> Bool {
        let bare = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields = bare.split(separator: " ", omittingEmptySubsequences: false)
        guard fields.count == 5 else { return false }
        let allowed = CharacterSet(charactersIn: "*?/-,LW")
            .union(.decimalDigits)
        return fields.allSatisfy { field in
            guard !field.isEmpty else { return false }
            return field.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
    }
}
