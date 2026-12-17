import Foundation

/// 提示词预设的存取（票 #38）。
///
/// 预设只存在 App 状态里（界面偏好），不进 CAO。
/// 这一层只管「存取与增删」，不碰界面；填进任务输入框由界面那一层做
/// （见 TaskDeliveryModel.insertPreset），填进去的内容原样不改写。
public final class PromptPresetStore {
    /// App 状态的存取。
    private let stateStore: AppStateStore

    /// 造一个预设存取。
    public init(stateStore: AppStateStore = AppStateStore()) {
        self.stateStore = stateStore
    }

    /// 读出现在存的预设（没有就是空）。
    public func load() -> [PromptPreset] {
        stateStore.promptPresets()
    }

    /// 存一条预设：名字或文字为空就不存（返回 nil）。
    ///
    /// 文字原样保存：只是拿它判空，不 trim、不转义、不改写。
    /// 同名预设被覆盖（和 CAO Web UI 一致），覆盖后的这条排在最后。
    @discardableResult
    public func save(label: String, text: String) -> PromptPreset? {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let preset = PromptPreset(label: name, text: text)
        var list = load().filter { $0.label != name }
        list.append(preset)
        stateStore.recordPromptPresets(list)
        return preset
    }

    /// 删掉一条预设。返回是不是真的删掉了。
    @discardableResult
    public func delete(id: String) -> Bool {
        let list = load()
        let remaining = list.filter { $0.id != id }
        guard remaining.count != list.count else { return false }
        stateStore.recordPromptPresets(remaining)
        return true
    }
}
