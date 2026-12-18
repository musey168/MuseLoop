import Foundation
import Combine
import MuseLoopKit

/// 界面上「模板」那一页的数据源。
///
/// 模板是 herdr-core 的模板（`~/.config/herdr-core/templates/<name>.md`）：
/// 选一个角色、给一件事，herdr-core 起一个 terminal，把模板正文与这件事
/// 作为第一条消息送进去。
///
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
    /// 起 terminal 时是否顺便开保活（keep）：丢了以后原地恢复。
    @Published var keepOnLaunch: Bool = false
    /// 刚起好的 terminal 的说明（人话）。
    @Published private(set) var statusMessage: String?
    /// 起 terminal 失败时的说明（人话）。
    @Published private(set) var startErrorMessage: String?

    private let service: TemplateService
    private let hcClient: HCClient

    init(
        service: TemplateService = TemplateService(),
        hcClient: HCClient = HCClient.fromEnvironment()
    ) {
        self.service = service
        self.hcClient = hcClient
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

    /// 当前状态。有模板时以内容为准（读失败只当警告，不遮住已经读到的内容）。
    var state: State {
        if isLoading && templates.isEmpty { return .loading }
        if templates.isEmpty {
            if let errorMessage { return .failed(errorMessage) }
            return .empty
        }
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
            startErrorMessage = L10n.s("Pick a template first")
            return
        }
        let task = self.task
        let cwd = workingDirectory.isEmpty ? nil : workingDirectory
        let keep = self.keepOnLaunch
        let service = self.service
        statusMessage = nil
        startErrorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let terminal = try service.start(template: template, task: task, cwd: cwd, keep: keep)
                DispatchQueue.main.async {
                    self?.startedTerminals.insert(terminal, at: 0)
                    self?.statusMessage = Self.describeStart(terminal)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.startErrorMessage = Self.describe(error)
                }
            }
        }
    }

    /// 重新读一遍起过的 terminal：看它们现在活着还是丢了、keep 开着没有。
    func refreshStarted() {
        let addresses = startedTerminals.map { $0.address }
        guard !addresses.isEmpty else { return }
        let hcClient = self.hcClient
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var updated: [HCTerminal] = []
            for address in addresses {
                if let terminal = try? hcClient.terminalGet(address) {
                    updated.append(terminal)
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.startedTerminals = updated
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
            L10n.s("Read the hc template list"),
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
            L10n.s("Failed to read the hc template list: ") + message,
            fields: ["subject": "herdr-core"]
        )
    }

    /// 起好之后的说明：第一条消息送出去没有，是这页最该让人看到的事。
    static func describeStart(_ terminal: HCTerminal) -> String {
        var text = L10n.s("Started terminal ") + terminal.address
        if let template = terminal.template {
            text += L10n.s(" (template ") + template + L10n.s(") #2")
        }
        if let sent = terminal.firstMessageSent {
            if sent {
                text += L10n.s(": the first message was sent")
            } else if let reason = terminal.firstMessageReason, !reason.isEmpty {
                text += L10n.s(": the first message was not sent (") + reason + L10n.s(") #2")
            } else {
                text += L10n.s(": the first message was not sent")
            }
        }
        if terminal.keep {
            text += L10n.s("; keepalive is on")
        }
        return text
    }

    /// 把错误翻成人话。
    static func describe(_ error: Error) -> String {
        if let operationError = error as? OperationError { return operationError.description }
        if let rpcError = error as? HCRPCError { return rpcError.description }
        return String(describing: error)
    }
}
