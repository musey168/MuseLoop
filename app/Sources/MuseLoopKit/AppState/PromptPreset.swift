import Foundation

/// 一条提示词预设：一个名字 + 一段任务原文（票 #38）。
///
/// 约定：
/// - `text` 是原样存的：多行、引号、中文都不改写，填进任务输入框时逐字节相同；
/// - `label` 只是给人看的名字，可以重名：同名时后存的覆盖先存的（和 CAO Web UI 一致）；
/// - 预设只存在 App 状态里（App 状态 = 界面偏好），不进 CAO。
public struct PromptPreset: Codable, Equatable, Sendable, Identifiable {
    /// 预设的标识（删除时用）。
    public var id: String
    /// 给人看的名字。
    public var label: String
    /// 任务原文。原样保存、原样填入。
    public var text: String

    /// 造一条预设。
    public init(id: String = UUID().uuidString, label: String, text: String) {
        self.id = id
        self.label = label
        self.text = text
    }
}
