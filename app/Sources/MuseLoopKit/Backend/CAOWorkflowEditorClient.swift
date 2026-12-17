import Foundation

/// workflow 编辑器的 CAO 出口：读 spec、校验、保存。
///
/// 所有请求都走 CAOTransport 这一个出口（票 #9 的 CAOClient）。
/// 路由：
/// - GET /workflows/{name}：读 spec（含 path、source、content_hash）。
/// - POST /workflows/validate：校验 spec 文本，不落盘。
/// - POST /workflows：新建一个 workflow。
/// - PUT /workflows/{name}：替换一个已存在的 workflow（要带读到的 content_hash）。
public struct CAOWorkflowEditorClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    // MARK: - 读

    /// 读一个 workflow 的 spec。
    public func fetchSpec(name: String) throws -> CAOWorkflowSpecDocument {
        let bare = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bare.isEmpty else {
            throw OperationError(
                location: "读 workflow spec GET /workflows/{name}",
                usage: "GET /workflows/{name} 需要一个 workflow 名",
                nextStep: "在 workflow 列表里点某个 workflow 的「编辑」再试",
                cause: "没有选中 workflow"
            )
        }
        let result = try client.get("/workflows/" + encoded(bare))
        guard let object = result.jsonObject,
              let document = CAOWorkflowSpecDocument(json: object) else {
            throw OperationError(
                location: "读 workflow spec GET " + client.url(for: "/workflows/" + encoded(bare)).absoluteString,
                usage: "GET /workflows/{name} 返回 spec 的 JSON（含 name、steps、source、content_hash）",
                nextStep: "确认 cao-server 正常，再点重新载入",
                cause: "响应正文里没有可读的 spec：" + String(result.text.prefix(200))
            )
        }
        return document
    }

    // MARK: - 校验

    /// 校验一段 spec 文本（不落盘）。
    ///
    /// 用 source 形式：POST /workflows/validate 带 source 与 tier。
    /// 服务端自己解析整份 spec，返回 pass / pass_reserved / fail。
    public func validate(source: String, tier: String = "yaml") throws -> CAOWorkflowValidation {
        let result = try client.post("/workflows/validate", json: ["source": source, "tier": tier])
        guard let object = result.jsonObject,
              let validation = CAOWorkflowValidation(json: object) else {
            throw OperationError(
                location: "校验 workflow POST /workflows/validate",
                usage: "POST /workflows/validate 返回 {status, errors, reserved_notes}",
                nextStep: "确认 cao-server 正常，再点校验重试",
                cause: "响应正文里没有 status 字段：" + String(result.text.prefix(200))
            )
        }
        return validation
    }

    // MARK: - 保存

    /// 新建一个 workflow（POST /workflows，201）。
    public func create(name: String, source: String, tier: String = "yaml") throws -> CAOWorkflowWriteResult {
        let bare = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bare.isEmpty else {
            throw OperationError(
                location: "新建 workflow POST /workflows",
                usage: "POST /workflows 需要 name、source、tier 三个字段",
                nextStep: "在编辑器里填一个名字再保存",
                cause: "workflow 名为空"
            )
        }
        let result = try client.post(
            "/workflows",
            json: ["name": bare, "source": source, "tier": tier]
        )
        guard let object = result.jsonObject,
              let write = CAOWorkflowWriteResult(json: object) else {
            throw OperationError(
                location: "新建 workflow POST /workflows",
                usage: "POST /workflows 返回 {name, path, content_hash}",
                nextStep: "确认 cao-server 正常，再点保存重试",
                cause: "响应正文里没有 name 字段：" + String(result.text.prefix(200))
            )
        }
        return write
    }

    /// 替换一个已存在的 workflow（PUT /workflows/{name}）。
    ///
    /// expectedHash 是读 spec 时拿到的 content_hash：
    /// 服务端拿它比对自己手里的文件，文件在这期间被改过就回 409，
    /// 而不是把别人的改动覆盖掉。这个值不能由服务端现算。
    public func update(
        name: String,
        source: String,
        expectedHash: String,
        tier: String = "yaml"
    ) throws -> CAOWorkflowWriteResult {
        let bare = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bare.isEmpty else {
            throw OperationError(
                location: "保存 workflow PUT /workflows/{name}",
                usage: "PUT /workflows/{name} 需要一个 workflow 名",
                nextStep: "重新打开编辑器再试",
                cause: "workflow 名为空"
            )
        }
        let result = try client.request(
            method: "PUT",
            url: client.url(for: "/workflows/" + encoded(bare)),
            json: ["source": source, "expected_hash": expectedHash, "tier": tier]
        )
        guard let object = result.jsonObject,
              let write = CAOWorkflowWriteResult(json: object) else {
            throw OperationError(
                location: "保存 workflow PUT /workflows/{name}",
                usage: "PUT /workflows/{name} 返回 {name, path, content_hash}",
                nextStep: "确认 cao-server 正常，再点保存重试",
                cause: "响应正文里没有 name 字段：" + String(result.text.prefix(200))
            )
        }
        return write
    }

    // MARK: - 内部实现

    /// workflow 名做百分号编码，避免路径被截断。
    private func encoded(_ name: String) -> String {
        name.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? name
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOWorkflowEditorClient: Sendable {}
