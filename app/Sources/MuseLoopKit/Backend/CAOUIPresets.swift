import Foundation

/// 站点只读预设里的一条提示词（ui-presets.json 的 prompts 项）。
///
/// 与本地的 PromptPreset 分开：这一类是部署方给的，只读，界面不能改也不能删。
public struct CAOUIPromptPreset: Equatable, Sendable, Identifiable {
    /// 给人看的名字。
    public let label: String
    /// 提示词原文（原样填进输入框，不改写）。
    public let text: String

    public var id: String { label }

    public init(label: String, text: String) {
        self.label = label
        self.text = text
    }
}

/// 站点只读预设里的一条一键安装（ui-presets.json 的 installs 项）。
///
/// source 是 profile 名或 https:// URL：CAO 的安装接口只认这两种形态。
public struct CAOUIInstallPreset: Equatable, Sendable, Identifiable {
    /// chip 上显示的名字。
    public let label: String
    /// 安装源：profile 名或 https:// URL。
    public let source: String
    /// 目标 provider（可空：空了就用 profile 自己的 frontmatter）。
    public let provider: String?

    public var id: String { label }

    public init(label: String, source: String, provider: String? = nil) {
        self.label = label
        self.source = source
        self.provider = provider
    }
}

/// 站点只读预设的全体（GET /ui-presets.json 的内容）。
///
/// 口径照 CAO Web UI 2.5.5：这个文件是部署方可选提供的，平时没有；
/// 字段缺失或类型不对就当没有这一项，不猜、不填默认值。
public struct CAOUIPresets: Equatable, Sendable {
    /// 只读提示词预设。
    public let prompts: [CAOUIPromptPreset]
    /// 一键安装项。
    public let installs: [CAOUIInstallPreset]

    /// 什么都没有（文件不存在、读不到、正文不是 JSON 对象时的结果）。
    public static let empty = CAOUIPresets(prompts: [], installs: [])

    public init(prompts: [CAOUIPromptPreset] = [], installs: [CAOUIInstallPreset] = []) {
        self.prompts = prompts
        self.installs = installs
    }

    /// 是不是什么都没有。
    public var isEmpty: Bool {
        prompts.isEmpty && installs.isEmpty
    }

    /// 从 /ui-presets.json 的 JSON 对象里解析。
    public init(json: [String: Any]) {
        let rawPrompts = json["prompts"] as? [Any] ?? []
        prompts = rawPrompts.compactMap { item -> CAOUIPromptPreset? in
            guard let dict = item as? [String: Any],
                  let label = dict["label"] as? String, !label.isEmpty,
                  let text = dict["text"] as? String else { return nil }
            return CAOUIPromptPreset(label: label, text: text)
        }
        let rawInstalls = json["installs"] as? [Any] ?? []
        installs = rawInstalls.compactMap { item -> CAOUIInstallPreset? in
            guard let dict = item as? [String: Any],
                  let label = dict["label"] as? String, !label.isEmpty,
                  let source = dict["source"] as? String, !source.isEmpty else { return nil }
            let provider = dict["provider"] as? String
            return CAOUIInstallPreset(
                label: label,
                source: source,
                provider: (provider?.isEmpty == true) ? nil : provider
            )
        }
    }
}

/// 读 ui-presets.json 的客户端。
///
/// 口径（票 #52 B12）：**读不到就当没有**——不报错、不拦界面。
/// 文件平时就不在（这是常见情况），所以这里永远不抛错，只记一条日志。
/// HTTP 仍然只走 CAOClient → CAOTransport 这一个出口。
public struct CAOUIPresetsClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一次站点预设。永远不抛：任何失败都当作「没有站点预设」。
    public func fetch() -> CAOUIPresets {
        do {
            let result = try client.get("/ui-presets.json")
            guard let object = result.jsonObject else {
                Logger.shared.log(
                    .warn,
                    "ui_presets.invalid",
                    "ui-presets.json 的正文不是 JSON 对象，当作没有站点预设",
                    fields: [
                        "subject": "cao-server",
                        "path": "/ui-presets.json"
                    ]
                )
                return .empty
            }
            let presets = CAOUIPresets(json: object)
            Logger.shared.log(
                .info,
                "ui_presets.loaded",
                "读到站点只读预设",
                fields: [
                    "subject": "cao-server",
                    "prompts": String(presets.prompts.count),
                    "installs": String(presets.installs.count)
                ]
            )
            return presets
        } catch let error as CAOError {
            // 404 = 服务端没放这个文件（常见情况）；别的错也一样：当作没有。
            Logger.shared.log(
                .info,
                "ui_presets.absent",
                "服务端没有站点只读预设，当作没有",
                fields: [
                    "subject": "cao-server",
                    "status_code": error.statusCode.map { String($0) } ?? "none",
                    "cause": error.operationError.cause
                ]
            )
            return .empty
        } catch let error as OperationError {
            Logger.shared.log(
                .info,
                "ui_presets.absent",
                "读不到站点只读预设，当作没有",
                fields: [
                    "subject": "cao-server",
                    "cause": error.cause
                ]
            )
            return .empty
        } catch {
            Logger.shared.log(
                .info,
                "ui_presets.absent",
                "读站点只读预设时出错，当作没有",
                fields: [
                    "subject": "cao-server",
                    "cause": String(describing: error)
                ]
            )
            return .empty
        }
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOUIPresetsClient: Sendable {}
