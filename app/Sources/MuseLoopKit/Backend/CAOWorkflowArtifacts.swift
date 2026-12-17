import Foundation

/// 一次运行的产物清单里的一项（CAO 的 artifacts 路由）。
///
/// 服务器只把「指向一份可读报告文件」的输入列进来；能不能读由服务器说了算。
public struct CAOArtifactRef: Equatable, Sendable, Identifiable {
    /// 输入名（用来再取正文）。
    public let input: String
    /// 记录下来的路径（服务端限制在产物目录下的 .md 文件）。
    public let path: String
    /// 现在能不能读。
    public let available: Bool
    /// 文件大小（字节）。文件不在时是 nil。
    public let size: Int?

    public var id: String { input }

    public init(input: String, path: String, available: Bool, size: Int? = nil) {
        self.input = input
        self.path = path
        self.available = available
        self.size = size
    }

    /// 从 artifacts 路由的一行解析。缺 input 的不算一项。
    public init?(json: [String: Any]) {
        let input = json["input"] as? String ?? ""
        guard !input.isEmpty else { return nil }
        var size: Int?
        if let value = json["size"], !(value is NSNull) {
            size = (value as? Int) ?? (value as? NSNumber)?.intValue
        }
        self.init(
            input: input,
            path: json["path"] as? String ?? "",
            available: json["available"] as? Bool ?? false,
            size: size
        )
    }

    /// 文件大小的中文描述。
    public var sizeDisplayName: String {
        guard let size else { return "大小未知" }
        return String(size) + " 字节"
    }
}

/// 一次运行的产物正文（CAO 的 artifacts/{input} 路由）。
public struct CAOArtifact: Equatable, Sendable {
    /// 运行标识。
    public let runID: String
    /// 输入名。
    public let input: String
    /// 文件路径。
    public let path: String
    /// 文件大小（字节）。
    public let size: Int
    /// 正文（纯文本，按 UTF-8 解码）。
    public let content: String

    public init(runID: String, input: String, path: String, size: Int, content: String) {
        self.runID = runID
        self.input = input
        self.path = path
        self.size = size
        self.content = content
    }

    /// 从 artifacts/{input} 的响应解析。缺 input 的不算一份产物。
    public init?(json: [String: Any]) {
        let input = json["input"] as? String ?? ""
        guard !input.isEmpty else { return nil }
        var size = 0
        if let value = json["size"], !(value is NSNull) {
            size = (value as? Int) ?? (value as? NSNumber)?.intValue ?? 0
        }
        self.init(
            runID: json["run_id"] as? String ?? "",
            input: input,
            path: json["path"] as? String ?? "",
            size: size,
            content: json["content"] as? String ?? ""
        )
    }
}

/// 读一次运行的产物：GET /workflows/runs/{run_id}/artifacts 与 .../artifacts/{input}。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOWorkflowArtifactsClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 列出这次运行的产物。
    public func fetchArtifacts(runID: String) throws -> [CAOArtifactRef] {
        let url = try runURL(runID: runID, suffix: "artifacts")
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO 产物列表 GET " + url.absoluteString,
                usage: "GET /workflows/runs/{run_id}/artifacts 返回 {run_id, artifacts:[{input, path, available, size}]}",
                nextStep: "确认 cao-server 正常，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let rows = object["artifacts"] as? [[String: Any]] ?? []
        return rows.compactMap { CAOArtifactRef(json: $0) }
    }

    /// 读一份产物的正文。
    public func fetchArtifact(runID: String, input: String) throws -> CAOArtifact {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw OperationError(
                location: "CAO 产物 GET /workflows/runs/{run_id}/artifacts/{input}",
                usage: "读产物要给一个输入名",
                nextStep: "在产物列表里点一个产物再试",
                cause: "没有选中产物"
            )
        }
        let url = try runURL(runID: runID, suffix: "artifacts/" + name)
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject,
              let artifact = CAOArtifact(json: object) else {
            throw OperationError(
                location: "CAO 产物 GET " + url.absoluteString,
                usage: "GET /workflows/runs/{run_id}/artifacts/{input} 返回 {run_id, input, path, size, content}",
                nextStep: "确认 cao-server 正常，再点刷新重试",
                cause: "响应正文里没有可解析的产物：" + String(result.text.prefix(200))
            )
        }
        return artifact
    }

    // MARK: - 内部实现

    /// 一次运行的地址。名字做百分号编码，避免路径被截断。
    private func runURL(runID: String, suffix: String) throws -> URL {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "CAO 产物 GET /workflows/runs/{run_id}/artifacts",
                usage: "读产物需要一个运行标识",
                nextStep: "在运行列表里点某个运行的「详情」再试",
                cause: "没有选中运行"
            )
        }
        guard let encoded = id.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "CAO 产物 GET /workflows/runs/{run_id}/artifacts",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + id
            )
        }
        return client.url(for: "/workflows/runs/" + encoded + "/" + suffix)
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOWorkflowArtifactsClient: Sendable {}

