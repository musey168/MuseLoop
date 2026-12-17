import Foundation
import Combine
import MuseLoopKit

/// 界面上「模板」那一页的数据源。
///
/// 模板是 herdr-core 的模板（`~/.config/herdr-core/templates/<name>.md`）：
/// 选一个角色、给一件事，herdr-core 起一个 terminal 并把这件事发给它。
/// 模板起的 terminal 不归 CAO 管，所以这一页自己记着起过的那些。
@MainActor
final class TemplatesModel: ObservableObject {
    /// 读到的模板。
    @Published private(set) var templates: [HCTemplate] = []
    /// 读失败时的说明（人话）。有值就是错误态。
    @Published private(set) var errorMessage: String?
    /// 正在读。
    @Published private(set) var isLoading = false
    /// 起过的模板 terminal（地址、名字、状态）。
    @Published private(set) var startedTerminals: [HCTerminal] = []
    /// 选中的模板名。
    @Published var selectedTemplateName: String?
    /// 这次要模板做的事。
    @Published var task: String = ""
    /// 起 terminal 时用的工作目录。空串表示用当前目录。
    @Published var workingDirectory: String = ""
    /// 刚起好的 terminal 的说明（人话）。
    @Published private(set) var statusMessage: String?

    private let service: TemplateService

    init(service: TemplateService = TemplateService()) {
        self.service = service
    }

    /// 选中的模板对象。
    var selectedTemplate: HCTemplate? {
        guard let selectedTemplateName else { return nil }
        return templates.first { $0.name == selectedTemplateName }
    }

    /// 界面状态：加载中 / 空态 / 错误态 / 内容态。
    enum State: Equatable {
        case idle
        case loading
        case empty
        case failed(String)
        case loaded
    }

    /// 当前状态。
    var state: State {
        if isLoading { return .loading }
        if let errorMessage { return .failed(errorMessage) }
        if templates.isEmpty { return .empty }
        return .loaded
    }

    /// 读一遍模板清单。
    func refresh() {
        isLoading = true
        let service = self.service
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let templates = try service.listTemplates()
                DispatchQueue.main.async {
                    self?.apply(templates: templates)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.apply(error: error)
                }
            }
        }
    }

    /// 按选中的模板起一个 terminal。
    func start() {
        guard let template = selectedTemplate else {
            statusMessage = "先选一个模板"
            return
        }
        let task = self.task
        let cwd = workingDirectory.isEmpty ? nil : workingDirectory
        let service = self.service
        statusMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let terminal = try service.start(template: template, task: task, cwd: cwd)
                DispatchQueue.main.async {
                    self?.startedTerminals.insert(terminal, at: 0)
                    self?.statusMessage = "起了 terminal " + terminal.address
                }
            } catch {
                DispatchQueue.main.async {
                    self?.statusMessage = Self.describe(error)
                }
            }
        }
    }

    /// 读到了模板。
    private func apply(templates: [HCTemplate]) {
        self.templates = templates
        self.errorMessage = nil
        self.isLoading = false
        if selectedTemplateName == nil {
            selectedTemplateName = templates.first?.name
        }
        Logger.shared.log(
            .info,
            "template.list.refreshed",
            "读到 hc 模板清单",
            fields: ["subject": "herdr-core", "templates": String(templates.count)]
        )
    }

    /// 读失败：保留上一次的内容，错误单独呈现。
    private func apply(error: Error) {
        self.isLoading = false
        let message = Self.describe(error)
        self.errorMessage = message
        Logger.shared.log(
            .error,
            "template.list.failed",
            "读 hc 模板清单失败：" + message,
            fields: ["subject": "herdr-core"]
        )
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let operationError = error as? OperationError { return operationError.description }
        if let rpcError = error as? HCRPCError { return rpcError.description }
        return String(describing: error)
    }
}
