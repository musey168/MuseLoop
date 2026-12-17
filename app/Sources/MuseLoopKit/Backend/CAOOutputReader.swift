import Foundation

/// CAO 的终端输出模式（对应服务端的 OutputMode）。
///
/// - full：完整输出（服务端滚动缓冲 / 屏幕抓取），即「原始输出」。
/// - last：最近一次回复（服务端按 provider 的回复标记抽出来的一段文字）。
public enum CAOTerminalOutputMode: String, Sendable, CaseIterable {
    case full
    case last

    /// 界面上用的中文说法。
    public var displayText: String {
        switch self {
        case .full: return "原始输出"
        case .last: return "最近回复"
        }
    }
}

/// 一次输出读取的结果。
public struct CAOOutputPayload: Equatable, Sendable {
    /// 读到的文字。
    public let output: String
    /// 服务端回的模式（通常是请求的模式）。
    public let mode: String

    public init(output: String, mode: String) {
        self.output = output
        self.mode = mode
    }

    /// 文字的字节数（范围读取按字节算，这里也要按字节算）。
    public var byteCount: Int {
        output.utf8.count
    }
}

/// 一次范围读取的结果（对应服务端的 TerminalOutputRange）。
public struct CAOOutputRange: Equatable, Sendable {
    /// 读的是哪个 terminal。
    public let terminalID: String
    /// 请求的起始偏移（字节）。
    public let offset: Int
    /// 服务端实际读了多少字节（超上限时会被服务端夹住）。
    public let length: Int
    /// 读到的内容。
    public let data: String

    public init(terminalID: String, offset: Int, length: Int, data: String) {
        self.terminalID = terminalID
        self.offset = offset
        self.length = length
        self.data = data
    }

    /// 读到的字节数。
    public var byteCount: Int {
        data.utf8.count
    }
}

/// 读 CAO 的终端输出：原始输出（GET /terminals/{id}/output）与
/// 指定范围的历史（GET /terminals/{id}/output/range）。
///
/// 约定：
/// - HTTP 只走 CAOClient（CAOTransport 是唯一出口）；
/// - 参数在客户端先校验一遍：偏移不能为负，长度超上限先夹住
///   （服务端的上限是 TERMINAL_RANGE_MAX_LENGTH = 1 MiB，超了会回 422）；
/// - 服务端回了非 2xx 时由 CAOClient 抛 CAOError。
public struct CAOOutputReader: Sendable {
    /// 服务端单次范围读取的上限：1 MiB（main.py 的 TERMINAL_RANGE_MAX_LENGTH）。
    public static let maxRangeLength = 1024 * 1024

    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一个 terminal 的输出。
    ///
    /// - Parameters:
    ///   - terminalID: CAO 的 terminal id（8 位小写十六进制）。
    ///   - mode: 读完整输出还是最近一次回复。
    /// - Throws: CAOError（服务端回了非 2xx）、OperationError（连不上或参数不合法）。
    public func fetchOutput(
        terminalID: String,
        mode: CAOTerminalOutputMode = .full
    ) throws -> CAOOutputPayload {
        guard !terminalID.isEmpty else {
            throw OperationError(
                location: "读 CAO terminal 的输出",
                usage: "GET /terminals/{id}/output 需要一个 terminal id",
                nextStep: "从终端列表里挑一个 terminal 再打开输出查看器",
                cause: "terminal id 是空的"
            )
        }
        let path = "/terminals/" + terminalID + "/output"
        guard let url = Self.url(client: client, path: path, query: [URLQueryItem(name: "mode", value: mode.rawValue)]) else {
            throw OperationError(
                location: "GET " + path,
                usage: "GET /terminals/{id}/output 需要一个能拼出来的地址",
                nextStep: "检查 CAO 客户端的 baseURL 配置",
                cause: "地址拼不出来"
            )
        }
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "GET " + url.absoluteString,
                usage: "GET /terminals/{id}/output 返回一个 JSON 对象，里面有 output 与 mode",
                nextStep: "确认 cao-server 版本支持 /terminals/{id}/output",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return CAOOutputPayload(
            output: object["output"] as? String ?? "",
            mode: object["mode"] as? String ?? mode.rawValue
        )
    }

    /// 读一个 terminal 的指定字节范围。
    ///
    /// 偏移超出末尾时服务端回空内容（不报错），这里照原样返回。
    ///
    /// - Parameters:
    ///   - terminalID: CAO 的 terminal id。
    ///   - offset: 起始字节偏移，不能为负。
    ///   - length: 最多读多少字节，超上限先夹到 1 MiB。
    /// - Throws: CAOError（服务端回了非 2xx）、OperationError（连不上或参数不合法）。
    public func fetchRange(
        terminalID: String,
        offset: Int,
        length: Int
    ) throws -> CAOOutputRange {
        guard !terminalID.isEmpty else {
            throw OperationError(
                location: "读 CAO terminal 的输出范围",
                usage: "GET /terminals/{id}/output/range 需要一个 terminal id",
                nextStep: "从终端列表里挑一个 terminal 再打开输出查看器",
                cause: "terminal id 是空的"
            )
        }
        guard offset >= 0 else {
            throw OperationError(
                location: "GET /terminals/" + terminalID + "/output/range",
                usage: "offset 是字节偏移，不能为负",
                nextStep: "把起始偏移改成 0 或更大的数再读",
                cause: "offset 是 " + String(offset)
            )
        }
        let capped = max(0, min(length, Self.maxRangeLength))
        let path = "/terminals/" + terminalID + "/output/range"
        guard let url = Self.url(
            client: client,
            path: path,
            query: [
                URLQueryItem(name: "offset", value: String(offset)),
                URLQueryItem(name: "length", value: String(capped))
            ]
        ) else {
            throw OperationError(
                location: "GET " + path,
                usage: "GET /terminals/{id}/output/range 需要一个能拼出来的地址",
                nextStep: "检查 CAO 客户端的 baseURL 配置",
                cause: "地址拼不出来"
            )
        }
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "GET " + url.absoluteString,
                usage: "GET /terminals/{id}/output/range 返回一个 JSON 对象，里面有 terminal_id、offset、length、data",
                nextStep: "确认 cao-server 版本支持 /terminals/{id}/output/range",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        return CAOOutputRange(
            terminalID: object["terminal_id"] as? String ?? terminalID,
            offset: object["offset"] as? Int ?? offset,
            length: object["length"] as? Int ?? capped,
            data: object["data"] as? String ?? ""
        )
    }

    /// 拼带查询参数的地址。
    ///
    /// CAOClient.url(for:) 走的是 appendingPathComponent，查询参数要另拼，
    /// 否则 "?" 会被当成路径的一部分编码掉（结果是 404）。
    private static func url(
        client: CAOClient,
        path: String,
        query: [URLQueryItem]
    ) -> URL? {
        var components = URLComponents(
            url: client.url(for: path),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = query
        return components?.url
    }
}
