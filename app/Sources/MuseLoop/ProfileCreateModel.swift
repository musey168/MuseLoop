import Foundation
import Combine
import MuseLoopKit

/// 界面上「新建 profile」的数据源。
///
/// 新建走 CAO 的 POST /agents/profiles：CAO 的 profile 文档是带 YAML frontmatter 的
/// markdown，frontmatter 里只有 name 是必填的。这里让用户填名字、一句话说明与正文，
/// 文档由 App 按 CAO 的形状拼出来（名字必须与 frontmatter 里的 name 一致）。
@MainActor
final class ProfileCreateModel: ObservableObject {
    /// profile 名（本地 store 的文件名）。
    @Published var name: String = ""
    /// 一句话说明。
    @Published var description: String = ""
    /// 正文（系统提示词）。
    @Published var prompt: String = ""
    /// 正在写。
    @Published private(set) var isCreating = false
    /// 失败说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 写成功后服务端回的 profile 名。
    @Published private(set) var createdName: String?
    /// 写成功后的回调：界面据此收起弹窗并刷新列表。
    var onCreated: ((String) -> Void)?

    private let store: CAOProfileStoreClient

    init(store: CAOProfileStoreClient = CAOProfileStoreClient()) {
        self.store = store
    }

    /// 名字合不合法（与 CAO 服务端的规则一致）。
    var isNameValid: Bool {
        CAOProfileDocument.isValidName(name.trimmingCharacters(in: .whitespaces))
    }

    /// 现在能不能建。
    var canCreate: Bool {
        isNameValid && !isCreating
    }

    /// 清掉上一次的状态：重新打开弹窗时用。
    func reset() {
        name = ""
        description = ""
        prompt = ""
        errorMessage = nil
        createdName = nil
    }

    /// 拼出来的 profile 文档（界面上给用户看清楚要写进去什么）。
    var document: String {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedDescription = description.trimmingCharacters(in: .whitespaces)
        var lines: [String] = ["---", "name: " + trimmedName]
        if !trimmedDescription.isEmpty {
            lines.append("description: " + trimmedDescription)
        }
        lines.append("---")
        let body = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        return lines.joined(separator: "\n") + "\n" + (body.isEmpty ? "" : "\n" + body + "\n")
    }

    /// 建。
    func create() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard CAOProfileDocument.isValidName(trimmedName) else {
            errorMessage = "profile 名不合规：只能用字母、数字、下划线与短横线，最长 64 个字符"
            return
        }
        isCreating = true
        errorMessage = nil
        let store = self.store
        let content = document
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let result = try store.createProfile(name: trimmedName, content: content)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isCreating = false
                    self.createdName = result.name
                    self.onCreated?(result.name)
                    Logger.shared.log(
                        .info,
                        "profile.created",
                        "新建了 profile " + result.name,
                        fields: [
                            "subject": "cao-server",
                            "profile": result.name,
                            "warnings": String(result.warnings.count)
                        ]
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isCreating = false
                    let message = ProfileListModel.describe(error)
                    self.errorMessage = message
                    Logger.shared.log(
                        .error,
                        "profile.create.failed",
                        "新建 profile 失败：" + message,
                        fields: ["subject": "cao-server"]
                    )
                }
            }
        }
    }
}
