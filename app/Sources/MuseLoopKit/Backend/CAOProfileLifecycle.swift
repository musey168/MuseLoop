import Foundation

/// profile 的生命周期操作：克隆、导出、导入、删除，以及查引用它的 workflow。
///
/// 四条路由的形状照 CAO 服务端（2.5.5）：
/// - GET /agents/profiles/{name}/source：原文（跨 store 都能读，内置也能读）；
/// - POST /agents/profiles：新建到本地 store；
/// - DELETE /agents/profiles/{name}：只删本地 store 里的（内置的会回 404）；
/// - GET /workflows 与 GET /workflows/{name}：查哪些 workflow 用着这个 profile。
public struct CAOProfileLifecycleClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    // MARK: - 删除

    /// DELETE /agents/profiles/{name}：删掉本地 store 里的一个 profile。
    ///
    /// 内置与 provider 托管的 profile 不在这个 store 里，服务端回 404：
    /// 界面不给它们删除入口，这里也把 404 翻成一句人话。
    public func deleteProfile(name: String) throws {
        let path = "/agents/profiles/" + name
        do {
            _ = try client.request(method: "DELETE", url: client.url(for: path))
        } catch let error as CAOError where error.statusCode == 404 {
            throw OperationError(
                location: "删除 profile " + name,
                usage: "只有本地 store 里的 profile 能删；内置的要先克隆成自己的副本",
                nextStep: "改用「克隆」把它复制成一份自己的，再删那份副本",
                cause: "服务端没有在本地 store 里找到 " + name + "（HTTP 404）"
            )
        }
    }

    // MARK: - 克隆

    /// 克隆一个 profile：读它的原文，改掉 frontmatter 里的 name，写成本地 store 的新 profile。
    ///
    /// 内置 profile 也能克隆（原文接口跨 store 读），克隆出来的那份落在本地 store。
    public func cloneProfile(sourceName: String, newName: String) throws -> CAOProfileWriteResult {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard CAOProfileDocument.isValidName(trimmed) else {
            throw OperationError(
                location: "克隆 profile " + sourceName,
                usage: "新 profile 名只能用字母、数字、下划线与短横线，最长 64 个字符",
                nextStep: "换一个合规的名字再克隆",
                cause: "名字不合规：" + trimmed
            )
        }
        let source = try fetchSource(name: sourceName)
        let document = CAOProfileDocument.rewritingName(source, to: trimmed)
        return try createProfile(name: trimmed, content: document)
    }

    // MARK: - 导出与导入

    /// 导出一个 profile：读它的原文，写成一个 .md 文件。
    ///
    /// 落盘的是原文，不做加工：导出的文件再导入回来就是同一份东西。
    public func exportProfile(name: String, to fileURL: URL) throws -> URL {
        let content = try fetchSource(name: name)
        guard let data = content.data(using: .utf8) else {
            throw OperationError(
                location: "导出 profile " + name,
                usage: "profile 原文要能编成 UTF-8 文本",
                nextStep: "重新导出一次",
                cause: "原文编不出 UTF-8"
            )
        }
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    /// 导入一个 profile：从 .md 文件读进原文，作为新 profile 建到本地 store。
    ///
    /// 名字取文件里的 frontmatter name；文件里没有就用文件名（去扩展名）。
    /// 服务端要求 frontmatter 的 name 与请求的 name 一致，所以这里按名字改写一遍。
    public func importProfile(from fileURL: URL) throws -> CAOProfileWriteResult {
        let content = try readProfileFile(fileURL)
        let name = importName(for: content, fileURL: fileURL)
        let document = CAOProfileDocument.rewritingName(content, to: name)
        return try createProfile(name: name, content: document)
    }

    /// 导入用的 profile 名：frontmatter 里的 name 优先，其次文件名。
    public func importName(for content: String, fileURL: URL) -> String {
        if let declared = CAOProfileDocument.frontmatterName(content),
           CAOProfileDocument.isValidName(declared) {
            return declared
        }
        let stem = fileURL.deletingPathExtension().lastPathComponent
        return CAOProfileDocument.isValidName(stem) ? stem : "imported-profile"
    }

    /// 读一个 .md 文件（导入用）。
    private func readProfileFile(_ fileURL: URL) throws -> String {
        do {
            return try String(contentsOf: fileURL, encoding: .utf8)
        } catch {
            throw OperationError(
                location: "读 profile 文件 " + fileURL.path,
                usage: "导入的文件要是 UTF-8 编码的文本（.md）",
                nextStep: "换一个 .md 文件再导入",
                cause: String(describing: error)
            )
        }
    }

    // MARK: - provider 与 workflow 引用

    /// 每个 profile 用的 provider，以及哪些没查到。
    ///
    /// profile 自己写了 frontmatter 的 provider 就是它；没写的记成空串，
    /// 界面显示成「跟着终端走」。读失败的单独记在 failed 里：
    /// 「没写 provider」与「没查到」是两回事，不能混成同一个空串。
    public struct ProviderIndex: Equatable, Sendable {
        /// profile 名 → 它的 provider（没写就是空串）。
        public let providers: [String: String]
        /// 没查到的 profile 名。
        public let failed: [String]

        public init(providers: [String: String], failed: [String] = []) {
            self.providers = providers
            self.failed = failed
        }

        /// provider 名 → 有哪几个 profile。
        public func names(byProvider provider: String) -> [String] {
            providers
                .filter { $0.value == provider }
                .keys
                .sorted()
        }
    }

    /// 每个 profile 用的 provider。
    public func fetchProviderIndex(names: [String]) throws -> ProviderIndex {
        var providers: [String: String] = [:]
        var failed: [String] = []
        for name in names {
            do {
                providers[name] = try fetchProvider(name: name)
            } catch {
                providers[name] = ""
                failed.append(name)
            }
        }
        return ProviderIndex(providers: providers, failed: failed)
    }

    /// 一个 profile 自己的 provider（GET /agents/profiles/{name}）。
    public func fetchProvider(name: String) throws -> String {
        let path = "/agents/profiles/" + name
        let result = try client.get(path)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO profile 详情 GET " + client.url(for: path).absoluteString,
                usage: "GET /agents/profiles/{name} 返回一个 JSON 对象",
                nextStep: "先用 GET /agents/profiles 核对 profile 名，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return object["provider"] as? String ?? ""
    }

    /// 哪些 workflow 的步骤用着这个 profile。
    ///
    /// 走的是 GET /workflows 与 GET /workflows/{name}：spec 的 steps 里每一项的
    /// agent 字段就是它用的 profile 名。删之前先看这份清单，删完界面才提示得到。
    public func workflowsReferencing(profileName: String) throws -> [String] {
        let list = try client.get("/workflows").jsonArray ?? []
        var hits: [String] = []
        for row in list {
            guard let name = row["name"] as? String, !name.isEmpty else { continue }
            guard let spec = try? client.get("/workflows/" + name).jsonObject else { continue }
            let steps = spec["steps"] as? [[String: Any]] ?? []
            if steps.contains(where: { ($0["agent"] as? String) == profileName }) {
                hits.append(name)
            }
        }
        return hits.sorted()
    }

    // MARK: - 内部实现

    /// GET /agents/profiles/{name}/source：profile 的原始文档。
    private func fetchSource(name: String) throws -> String {
        let path = "/agents/profiles/" + name + "/source"
        let result = try client.get(path)
        guard let object = result.jsonObject, let content = object["content"] as? String else {
            throw OperationError(
                location: "CAO profile 原文 GET " + client.url(for: path).absoluteString,
                usage: "GET /agents/profiles/{name}/source 返回 {name, content}，content 是原始文档",
                nextStep: "先用 GET /agents/profiles 核对 profile 名，再点刷新重试",
                cause: "响应正文里没有 content：" + String(result.text.prefix(200))
            )
        }
        return content
    }

    /// POST /agents/profiles：新建一个 profile 到本地 store。
    private func createProfile(name: String, content: String) throws -> CAOProfileWriteResult {
        let path = "/agents/profiles"
        let result = try client.post(path, json: ["name": name, "content": content])
        guard let object = result.jsonObject, let parsed = CAOProfileWriteResult(json: object) else {
            throw OperationError(
                location: "CAO 新建 profile POST " + client.url(for: path).absoluteString,
                usage: "新建接口返回 {name, warnings}",
                nextStep: "按回执里的失败原因核对 profile 名与文档，修正后重试",
                cause: "响应正文不是写入结果：" + String(result.text.prefix(200))
            )
        }
        return parsed
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOProfileLifecycleClient: Sendable {}
