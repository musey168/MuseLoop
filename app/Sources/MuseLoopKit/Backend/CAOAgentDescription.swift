import Foundation

/// CAO 的单 agent 描述（AgentDescription）。
///
/// 它是**某一个 terminal（agent 实例）**上的一句人话说明，存在 terminal 的
/// description 字段里，走 PATCH /terminals/{id}/description。
///
/// 它跟 profile 的「职责说明」是两回事：
/// - profile 的职责说明描述的是**角色**（这个 agent 类型的活是什么），在 profile 清单里；
/// - agent 描述描述的是**这一次实例**（这个 terminal 现在在干什么），跟着 terminal 走。
/// 界面上必须分开标注，不能混成同一个字段。
public enum CAOAgentDescription {
    /// 服务端允许的最大长度（按码点算）。超了服务端回 422。
    public static let maxLength = 64

    /// 把用户输入的原文按服务端的规则归一化。
    ///
    /// 规则照抄服务端 cli_agent_orchestrator/utils/description.py 的
    /// normalize_description：
    /// 1. 先按行切开，行与行之间换成一个空格（不留换行）；
    /// 2. 去掉 C0（U+0000–U+001F）与 C1（U+007F–U+009F）控制字符；
    /// 3. 去掉首尾空白。
    ///
    /// 归一化后是空串就当「没有描述」（服务端接受 null 表示清空）。
    public static func normalize(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let joined = splitLines(raw).joined(separator: " ")
        let stripped = String(joined.unicodeScalars.filter { !isControl($0) })
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 归一化并检查长度。超长时抛 OperationError，把「下一步」说清楚。
    ///
    /// - Throws: 归一化后超过 64 个码点时抛错（服务端也会拒，但本地先拒能立刻给出人话原因）。
    public static func normalizedOrThrow(_ raw: String?) throws -> String? {
        let normalized = normalize(raw)
        guard let normalized else { return nil }
        let count = normalized.unicodeScalars.count
        guard count <= maxLength else {
            throw OperationError(
                location: "改单个 agent 的描述",
                usage: "agent 描述最多 " + String(maxLength) + " 个字符（现在是 " + String(count) + " 个）",
                nextStep: "把描述缩短到 " + String(maxLength) + " 个字符以内再保存",
                cause: "描述超长：" + String(count) + " 个字符，超过上限 " + String(maxLength)
            )
        }
        return normalized
    }

    /// 归一化后的长度（按码点算，与服务端一致）。
    public static func length(of normalized: String?) -> Int {
        normalized?.unicodeScalars.count ?? 0
    }

    // MARK: - 内部实现

    /// 按 Python 的 str.splitlines() 那一组分隔符切行：
    /// \n、\r、\r\n、\v、\f、U+001C、U+001D、U+001E、U+0085、U+2028、U+2029。
    private static func splitLines(_ text: String) -> [String] {
        var lines: [String] = []
        var current = ""
        var iterator = text.makeIterator()
        var pending: Character? = nil
        func flush() {
            lines.append(current)
            current = ""
        }
        while let ch = pending ?? iterator.next() {
            pending = nil
            switch ch {
            case "\r":
                flush()
                // 可能是 \r\n：把 \n 吃掉。
                if let next = iterator.next() {
                    if next == "\n" {
                        // \r\n 一起算一次换行。
                    } else {
                        pending = next
                    }
                }
            case "\n", "\u{0B}", "\u{0C}", "\u{1C}", "\u{1D}", "\u{1E}", "\u{85}", "\u{2028}", "\u{2029}":
                flush()
            default:
                current.append(ch)
            }
        }
        flush()
        return lines
    }

    /// C0 与 C1 控制字符。
    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return value <= 0x1F || (value >= 0x7F && value <= 0x9F)
    }
}

/// 改单个 agent 的描述（PATCH /terminals/{terminal_id}/description）。
///
/// 服务端语义（api/main.py 的 update_terminal_description_endpoint）：
/// - body 必须带 description 这个键；显式给 null 表示清空，缺这个键是非法请求；
/// - 服务端自己再归一化一遍并按 64 字符上限校验，超了回 422；
/// - terminal 不存在回 404；
/// - 成功返回整个 terminal 对象。
public struct CAOAgentDescriptionClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 改一个 terminal 的描述。
    ///
    /// - Parameters:
    ///   - terminalID: CAO 的 terminal 标识。
    ///   - description: 人写的说明；nil 或空表示清空。
    /// - Returns: 服务端存下来的描述（归一化之后的那一份）。
    public func updateDescription(terminalID: String, description: String?) throws -> String? {
        let id = terminalID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "改单个 agent 的描述 PATCH /terminals/{id}/description",
                usage: "PATCH /terminals/{id}/description 需要一个 terminal 标识",
                nextStep: "在 session 列表里点某个 terminal 的「改描述」再试",
                cause: "没有选中 terminal"
            )
        }
        let normalized = try CAOAgentDescription.normalizedOrThrow(description)
        let result = try client.request(
            method: "PATCH",
            url: try terminalURL(id: id),
            // 清空描述时发显式的 null：服务端要求这个键必须在，
            // 缺键是非法请求，null 才是「清空」的意思。
            json: ["description": normalized.map { $0 as Any } ?? NSNull()]
        )
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "改单个 agent 的描述 PATCH " + client.url(for: "/terminals/" + id + "/description").absoluteString,
                usage: "PATCH /terminals/{id}/description 返回改好的 terminal 对象",
                nextStep: "确认 cao-server 正常，再点刷新看描述有没有变",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return object["description"] as? String
    }

    // MARK: - 内部实现

    /// 一个 terminal 的地址。标识做百分号编码，避免路径被截断。
    private func terminalURL(id: String) throws -> URL {
        guard let encoded = id.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "改单个 agent 的描述 PATCH /terminals/{id}/description",
                usage: "terminal 标识只含字母数字与 -._~",
                nextStep: "换一个 terminal 再试",
                cause: "terminal 标识编不出合法地址：" + id
            )
        }
        return client.url(for: "/terminals/" + encoded + "/description")
    }
}

extension CAOAgentDescriptionClient: Sendable {}
