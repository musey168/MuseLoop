import Foundation

/// 校验结果里的一条（CAO 的 {severity, message, path}）。
///
/// path 是 frontmatter 里的位置，例如 params.region；path 为空表示这条错
/// 不挂在某个字段上。
public struct CAOProfileValidationMessage: Equatable, Sendable, Identifiable {
    /// 严重程度：error 或 warning。
    public let severity: String
    /// 人话说明。
    public let message: String
    /// 错在哪个字段（frontmatter 里的路径）。没有就是空。
    public let path: String?

    public var id: String { severity + "|" + (path ?? "") + "|" + message }

    public init(severity: String, message: String, path: String? = nil) {
        self.severity = severity
        self.message = message
        self.path = path
    }

    /// 是不是挡保存的错。
    public var isError: Bool { severity == "error" }

    /// 从服务端的一条校验结果解析。
    public init?(json: [String: Any]) {
        guard let severity = json["severity"] as? String,
              let message = json["message"] as? String else { return nil }
        self.init(severity: severity, message: message, path: json["path"] as? String)
    }
}

/// 一次校验的结果（POST /agents/profiles/validate）。
public struct CAOProfileValidationResult: Equatable, Sendable {
    /// 是不是没有 error 级别的错。
    public let valid: Bool
    /// 全部校验结果（error 与 warning）。
    public let messages: [CAOProfileValidationMessage]
    /// 服务端读到的参数声明。没有 params 块时是 nil。
    public let params: [String: CAOProfileParamDecl]?

    public init(
        valid: Bool,
        messages: [CAOProfileValidationMessage] = [],
        params: [String: CAOProfileParamDecl]? = nil
    ) {
        self.valid = valid
        self.messages = messages
        self.params = params
    }

    /// 只有 error 的那些。
    public var errors: [CAOProfileValidationMessage] {
        messages.filter { $0.isError }
    }
}

/// profile 的编辑：读原文、校验、存回。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOProfileEditorClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// GET /agents/profiles/{name}/source：profile 的原始文档。
    ///
    /// 存回去时要用原文：解析过的 GET /agents/profiles/{name} 已经把环境变量
    /// 占位符替换掉了，拿它编辑会把替换后的值写进文件。
    public func fetchSource(name: String) throws -> String {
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

    /// POST /agents/profiles/validate：校验一份 profile 文档，不写任何东西。
    public func validate(content: String) throws -> CAOProfileValidationResult {
        let path = "/agents/profiles/validate"
        let result = try client.post(path, json: ["content": content])
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO profile 校验 POST " + client.url(for: path).absoluteString,
                usage: "校验接口返回 {valid, messages, params}",
                nextStep: "核对文档是不是带 frontmatter 的 markdown，再点校验重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let messages = (object["messages"] as? [[String: Any]] ?? []).compactMap {
            CAOProfileValidationMessage(json: $0)
        }
        var params: [String: CAOProfileParamDecl]?
        if let raw = object["params"] as? [String: Any] {
            var declarations: [String: CAOProfileParamDecl] = [:]
            for (key, value) in raw {
                guard let dict = value as? [String: Any],
                      let declaration = CAOProfileParamDecl(json: dict) else { continue }
                declarations[key] = declaration
            }
            params = declarations
        }
        let valid = object["valid"] as? Bool ?? messages.filter { $0.isError }.isEmpty
        return CAOProfileValidationResult(valid: valid, messages: messages, params: params)
    }

    /// PUT /agents/profiles/{name}：把编辑好的文档存回 CAO 的本地 store。
    ///
    /// 只有本地 store 里的 profile 能存：内置与 provider 托管的 profile
    /// 不在这个 store 里，服务端回 404。
    public func replaceProfile(name: String, content: String) throws -> CAOProfileWriteResult {
        let path = "/agents/profiles/" + name
        let result = try client.put(path, json: ["content": content])
        guard let object = result.jsonObject, let parsed = CAOProfileWriteResult(json: object) else {
            throw OperationError(
                location: "CAO 保存 profile PUT " + client.url(for: path).absoluteString,
                usage: "保存接口返回 {name, warnings}",
                nextStep: "按回执里的失败原因核对文档内容，修正后重试",
                cause: "响应正文不是写入结果：" + String(result.text.prefix(200))
            )
        }
        return parsed
    }

    /// 从一个写接口的错误里取出校验结果（{message, errors:[{severity, message, path}]}）。
    ///
    /// 取不到就返回空数组：错误本身仍然带着原因，界面照旧显示。
    public static func findings(from error: CAOError) -> [CAOProfileValidationMessage] {
        guard let detail = error.detailObject,
              let errors = detail["errors"] as? [[String: Any]] else { return [] }
        return errors.compactMap { CAOProfileValidationMessage(json: $0) }
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOProfileEditorClient: Sendable {}
