import Foundation

/// CAO 的 agent profile（GET /agents/profiles 的一行）。
///
/// profile 决定一个 terminal 的角色、模型与可用工具，字段取自 CAO 返回的原文，
/// 缺什么就是什么，不猜。
public struct CAOAgentProfile: Equatable, Sendable, Identifiable {
    /// profile 名（建 session 时传的就是它）。
    public let name: String
    /// 一句话说明。
    public let description: String
    /// 角色标签，例如 developer、reviewer。
    public let role: String
    /// 来源：built-in / local 等。
    public let source: String
    /// CAO 能不能真的加载它。
    public let loadable: Bool

    public var id: String { name }

    public init(
        name: String,
        description: String = "",
        role: String = "",
        source: String = "",
        loadable: Bool = true
    ) {
        self.name = name
        self.description = description
        self.role = role
        self.source = source
        self.loadable = loadable
    }

    /// 从 GET /agents/profiles 的一行解析。缺 name 的行不算 profile。
    public init?(json: [String: Any]) {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        self.init(
            name: name,
            description: json["description"] as? String ?? "",
            role: json["role"] as? String ?? "",
            source: json["source"] as? String ?? "",
            loadable: json["loadable"] as? Bool ?? true
        )
    }
}

/// CAO 的 provider（GET /agents/providers 的一行）。
///
/// provider 是 CAO 启动 agent 命令行的适配层（例如 codex）。
public struct CAOProvider: Equatable, Sendable, Identifiable {
    /// provider 名（建 session 时传的就是它）。
    public let name: String
    /// 对应的命令行程序名。
    public let binary: String
    /// 本机有没有装上这个程序。
    public let installed: Bool

    public var id: String { name }

    public init(name: String, binary: String = "", installed: Bool = false) {
        self.name = name
        self.binary = binary
        self.installed = installed
    }

    /// 从 GET /agents/providers 的一行解析。缺 name 的行不算 provider。
    public init?(json: [String: Any]) {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        self.init(
            name: name,
            binary: json["binary"] as? String ?? "",
            installed: json["installed"] as? Bool ?? false
        )
    }
}

/// profile 详情里与模型有关的部分（GET /agents/profiles/{name}）。
public struct CAOProfileDetail: Equatable, Sendable {
    /// profile 名。
    public let name: String
    /// profile 自己配的模型（没有就是空，表示用 provider 默认）。
    public let model: String?

    public init(name: String, model: String? = nil) {
        self.name = name
        self.model = model
    }
}

/// 读 CAO 的 profile、provider 与模型清单。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOAgentCatalogClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// GET /agents/profiles：所有装好的 profile。
    public func fetchProfiles() throws -> [CAOAgentProfile] {
        let result = try client.get("/agents/profiles")
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO profile 列表 GET " + client.url(for: "/agents/profiles").absoluteString,
                usage: "GET /agents/profiles 返回一个 JSON 数组，每行有 name 与 description",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOAgentProfile(json: $0) }
    }

    /// GET /agents/providers：所有 provider 与它们的安装状态。
    public func fetchProviders() throws -> [CAOProvider] {
        let result = try client.get("/agents/providers")
        guard let rows = result.jsonArray else {
            throw OperationError(
                location: "CAO provider 列表 GET " + client.url(for: "/agents/providers").absoluteString,
                usage: "GET /agents/providers 返回一个 JSON 数组，每行有 name、binary、installed",
                nextStep: "确认 " + client.baseURL.absoluteString + " 上跑的是 cao-server，再点刷新重试",
                cause: "响应正文不是 JSON 数组：" + String(result.text.prefix(200))
            )
        }
        return rows.compactMap { CAOProvider(json: $0) }
    }

    /// GET /agents/profiles/{name}：profile 详情（主要看它配的模型）。
    public func fetchProfileDetail(name: String) throws -> CAOProfileDetail {
        let result = try client.get("/agents/profiles/" + name)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO profile 详情 GET " + client.url(for: "/agents/profiles/" + name).absoluteString,
                usage: "GET /agents/profiles/{name} 返回一个 JSON 对象，里面有 name 与 model",
                nextStep: "先用 GET /agents/profiles 核对 profile 名，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let model = object["model"] as? String
        return CAOProfileDetail(
            name: object["name"] as? String ?? name,
            model: (model?.isEmpty ?? true) ? nil : model
        )
    }

    /// 本机 CAO 里已经在用的模型名（去重、排序）。
    ///
    /// 来源是现有 terminal 报上来的 model 字段：真实数据，不编模型清单。
    public func fetchModelsInUse() throws -> [String] {
        let sessions = try client.get("/sessions").jsonArray ?? []
        var models: Set<String> = []
        for session in sessions {
            guard let name = session["name"] as? String, !name.isEmpty else { continue }
            guard let detail = try? client.get("/sessions/" + name).jsonObject,
                  let terminals = detail["terminals"] as? [[String: Any]] else { continue }
            for terminal in terminals {
                guard let model = terminal["model"] as? String, !model.isEmpty else { continue }
                models.insert(model)
            }
        }
        return models.sorted()
    }

    /// 界面上的模型选项：默认项 + profile 配的模型 + 本机已在用的模型。
    ///
    /// 空字符串代表「用 provider 自己的默认模型」，建 session 时不传 model 参数。
    public func fetchModelOptions(profileName: String) throws -> [String] {
        var options: [String] = [""]
        var seen: Set<String> = [""]
        let detail = try? fetchProfileDetail(name: profileName)
        if let model = detail?.model, !model.isEmpty, seen.insert(model).inserted {
            options.append(model)
        }
        for model in (try? fetchModelsInUse()) ?? [] where seen.insert(model).inserted {
            options.append(model)
        }
        return options
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOAgentCatalogClient: Sendable {}
