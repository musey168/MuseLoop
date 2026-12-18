import Foundation

/// 一次「删除 CAO session」的结果。
///
/// 服务端 DELETE /sessions/{name} 的返回体是 {success, deleted, errors}：
/// deleted 是确认删掉的 session 名，errors 是清理遗留（例如某个 provider
/// 的私有目录还没释放，清理被推迟）。errors 非空时 session 本身多半已经没了，
/// 但收尾没做完 —— 这两件事必须分开说，不能一律报「删除成功」。
public struct CAOSessionDeleteOutcome: Equatable, Sendable {
    /// 被删的 session 名（调用方给的那个）。
    public let sessionName: String
    /// 服务端确认删掉的 session 名列表。
    public let deleted: [String]
    /// 服务端报的清理遗留说明。
    public let errors: [String]

    public init(sessionName: String, deleted: [String], errors: [String]) {
        self.sessionName = sessionName
        self.deleted = deleted
        self.errors = errors
    }

    /// 这个 session 是不是确认删掉了。
    public var isDeleted: Bool {
        deleted.contains(sessionName)
    }

    /// 清理有没有遗留。遗留时要把服务端给的原文说给用户，不能装作删干净了。
    public var hasDeferredCleanup: Bool {
        !errors.isEmpty
    }

    /// 给人看的一句话说明。
    public var summary: String {
        var parts: [String] = []
        if isDeleted {
            parts.append("已删除 session " + sessionName)
        } else {
            parts.append("服务端没有确认删除 session " + sessionName)
        }
        if hasDeferredCleanup {
            parts.append("还有收尾没做完：" + errors.joined(separator: "；"))
        }
        return parts.joined(separator: "。")
    }
}

/// 删除一个 session 之前的那份「会没了什么」清单。
///
/// 界面上的二次确认框照着它渲染，检查也照着它核对：
/// 清单里的 terminal 必须正好是这个 session 名下的那些 ——
/// 少列一个就等于漏报了后果，用户是在没看到全貌的情况下点了确认。
public struct SessionDeletePlan: Equatable, Sendable {
    /// 要删的 session 名。
    public let sessionName: String
    /// 这个 session 名下的 terminal（删了它们会一起没）。
    public let terminals: [CAOTerminalSummary]

    public init(sessionName: String, terminals: [CAOTerminalSummary]) {
        self.sessionName = sessionName
        self.terminals = terminals
    }

    /// 会没了的 terminal 标识。
    public var terminalIDs: [String] {
        terminals.map { $0.id }
    }

    /// 确认框里的警告正文：说清不可撤销、terminal 会一起没。
    public var warningText: String {
        "这一步不可撤销。这个 session 名下的 " + String(terminals.count)
            + " 个 terminal 会一起没了，正在跑的 agent 会被直接终止，它的终端画面和历史都留不下。"
    }

    /// 确认框里逐条列出的 terminal 说明（profile、标识、状态、已有的说明）。
    public func terminalLines() -> [String] {
        terminals.map { terminal in
            var parts = [terminal.agentProfile, String(terminal.id.prefix(8)), terminal.status.displayName]
            if let description = terminal.description, !description.isEmpty {
                parts.append(description)
            }
            return parts.joined(separator: " · ")
        }
    }
}

/// 删除 CAO session（DELETE /sessions/{name}）。
///
/// 语义要点（照服务端 api/main.py 的 delete_session）：
/// - 删 session 会连它名下所有 terminal 一起拆掉，**不可撤销**；
/// - 这条路由要 cao:admin 权限（本机默认关鉴权时直接通过）；
/// - 服务端清理被推迟时回 409（cleanup deferred），此时 session 已经没了，
///   但 provider 的残留要等下次再删；
/// - 服务端对一个不存在的 session 也回 200（deleted 里带上这个名字），
///   所以「删完再读列表里有没有」才是判断依据，不能只看这一次的返回体。
///
/// HTTP 统一走 CAOClient → CAOTransport 这一个出口。
public struct CAOSessionDeleteClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 删一个 session。
    ///
    /// - Parameter name: session 名（服务端会给它加 cao- 前缀，删的时候按同一个约定走）。
    public func deleteSession(name: String) throws -> CAOSessionDeleteOutcome {
        let sessionName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sessionName.isEmpty else {
            throw OperationError(
                location: "删除 CAO session DELETE /sessions/{name}",
                usage: "DELETE /sessions/{name} 需要一个 session 名",
                nextStep: "在 session 列表里点某个 session 的「删除」再试",
                cause: "没有选中 session"
            )
        }
        let result = try client.request(method: "DELETE", url: try sessionURL(name: sessionName))
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "删除 CAO session DELETE " + client.url(for: "/sessions/" + sessionName).absoluteString,
                usage: "DELETE /sessions/{name} 返回 {success, deleted, errors}",
                nextStep: "确认 cao-server 正常，再点刷新看列表里还有没有这个 session",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let deleted = (object["deleted"] as? [String]) ?? []
        let errors = Self.errorTexts(object["errors"])
        return CAOSessionDeleteOutcome(sessionName: sessionName, deleted: deleted, errors: errors)
    }

    // MARK: - 内部实现

    /// 一个 session 的地址。名字做百分号编码，避免路径被截断。
    private func sessionURL(name: String) throws -> URL {
        guard let encoded = name.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "删除 CAO session DELETE /sessions/{name}",
                usage: "session 名只含字母数字与 -._~",
                nextStep: "换一个 session 再试",
                cause: "session 名编不出合法地址：" + name
            )
        }
        return client.url(for: "/sessions/" + encoded)
    }

    /// 服务端的 errors 既可能是字符串，也可能是对象（{terminal_id, error} 之类）。
    /// 两种都要变成能给人看的文字。
    private static func errorTexts(_ raw: Any?) -> [String] {
        guard let list = raw as? [Any] else { return [] }
        return list.compactMap { item in
            if let text = item as? String { return text }
            if let dict = item as? [String: Any] {
                let message = dict["error"] as? String
                    ?? dict["message"] as? String
                    ?? dict["detail"] as? String
                let terminalID = dict["terminal_id"] as? String ?? dict["id"] as? String
                if let message, let terminalID {
                    return terminalID + "：" + message
                }
                if let message { return message }
                if let terminalID { return terminalID }
                return nil
            }
            return String(describing: item)
        }
    }
}

extension CAOSessionDeleteClient: Sendable {}
