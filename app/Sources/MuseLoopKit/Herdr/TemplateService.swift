import Foundation

/// 模板服务：列 hc 模板、按模板起 terminal。
///
/// 模板住在 `~/.config/herdr-core/templates/<name>.md`：frontmatter 是逐行的
/// `键: 值`（`command` 必填，还有 `description` / `ready` / `submit` / `stop`），
/// 正文是给 agent 的第一条消息。模板名取文件名（frontmatter 里的 name 不作数）。
/// 这个服务只做两件事：读清单、起 terminal。传输层还是票 #43 的 HCClient。
public struct TemplateService {
    /// herdr-core 客户端。
    public let hcClient: HCClient

    public init(hcClient: HCClient = HCClient.fromEnvironment()) {
        self.hcClient = hcClient
    }

    /// 读模板清单。
    public func listTemplates() throws -> [HCTemplate] {
        try hcClient.templatesList()
    }

    /// 按模板起一个 terminal。
    ///
    /// - Parameters:
    ///   - template: 要用的模板。
    ///   - task: 这次要它做的事。
    ///   - cwd: 工作目录。
    ///   - terminalName: 给 terminal 起的名字（1-32 个 a-z 0-9 - _）。
    ///   - keep: 失落后是否原地恢复。
    ///   - startTimeout: 等 agent 就绪的上限（秒）。
    /// - Returns: 起好的 terminal（含地址、状态，以及第一条消息有没有送出去）。
    @discardableResult
    public func start(
        template: HCTemplate,
        task: String? = nil,
        cwd: String? = nil,
        terminalName: String? = nil,
        keep: Bool = false,
        startTimeout: TimeInterval = HCClient.templateStartTimeout
    ) throws -> HCTerminal {
        guard template.isUsable else {
            throw OperationError(
                location: "按模板 " + template.name + " 起 terminal",
                usage: "模板文件出错时不能用它启动：" + (template.error ?? "未知原因"),
                nextStep: "修好 ~/.config/herdr-core/templates/" + template.name + ".md 后重试",
                cause: template.error ?? "模板文件不可用"
            )
        }
        let terminal = try hcClient.runTemplate(
            name: template.name,
            task: task,
            cwd: cwd,
            terminalName: terminalName,
            keep: keep,
            startTimeout: startTimeout
        )
        Logger.shared.log(
            .info,
            "template.started",
            "按模板起了 terminal " + terminal.address,
            fields: [
                "subject": "herdr-core",
                "template": template.name,
                "address": terminal.address,
                "keep": String(keep)
            ]
        )
        return terminal
    }
}

/// 模板服务里只有一个不可变的 HCClient 引用；HCClient 自己的调用有锁，跨线程用是安全的。
extension TemplateService: @unchecked Sendable {}
