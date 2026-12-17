import Foundation

/// CAO 接口报错时抛出的错误。
///
/// 解析规则照抄 CAO Web UI 的约定（web/src/api.ts）：
/// - `detail` 是字符串：直接当错误信息。
/// - `detail` 是数组：每项取字符串或对象的 msg/message，一行一条拼起来。
/// - `detail` 是对象：存进 detailMeta，其中的 message 覆盖 detail，kind 单独取。
/// - 正文不是 JSON：detail 留空，不抛二次异常。
public struct CAOError: Error, CustomStringConvertible {
    /// HTTP 状态码。传输层失败时没有状态码。
    public let statusCode: Int?
    /// 人能读的错误信息。
    public let detail: String
    /// 后端给出的结构化失败类型（例如 run-step 的 error/timeout/provider_error）。
    public let kind: String?
    /// 错误体里的附加字段。
    public let detailMeta: [String: String]
    /// 错误体里的 detail 对象（profile 写接口的 {message, errors} 就是它）。
    public let detailObject: [String: Any]?
    /// 同一件事的 OperationError 版本：直接拿去写日志，四件套齐全。
    public let operationError: OperationError

    public init(
        statusCode: Int?,
        detail: String,
        kind: String? = nil,
        detailMeta: [String: String] = [:],
        detailObject: [String: Any]? = nil,
        operationError: OperationError
    ) {
        self.statusCode = statusCode
        self.detail = detail
        self.kind = kind
        self.detailMeta = detailMeta
        self.detailObject = detailObject
        self.operationError = operationError
    }

    public var description: String {
        let code = statusCode.map { String($0) } ?? "无状态码"
        return "HTTP " + code + "：" + (detail.isEmpty ? "服务端没有给出错误说明" : detail)
            + "。用法：" + operationError.usage + "。下一步：" + operationError.nextStep
    }

    /// 从一次失败的响应里造出错误。
    ///
    /// - Parameters:
    ///   - statusCode: HTTP 状态码。
    ///   - body: 响应正文（原始字节）。
    ///   - location: 错在哪个接口。
    public static func make(statusCode: Int, body: Data, location: String) -> CAOError {
        let parsed = parse(body: body)
        let cause = "HTTP " + String(statusCode)
            + (parsed.detail.isEmpty ? "" : "，detail：" + parsed.detail)
            + (parsed.kind.map { "，kind：" + $0 } ?? "")
        let operationError = OperationError(
            location: location,
            usage: "cao-server 正常时这个接口返回 2xx；带 token 的部署还要带 Authorization 头",
            nextStep: "按错误信息修正请求后重试；若报 404，先核对路由路径与 HTTP 方法",
            cause: cause
        )
        return CAOError(
            statusCode: statusCode,
            detail: parsed.detail,
            kind: parsed.kind,
            detailMeta: parsed.meta,
            detailObject: parsed.object,
            operationError: operationError
        )
    }

    /// 解析错误体。
    public static func parse(
        body: Data
    ) -> (detail: String, kind: String?, meta: [String: String], object: [String: Any]?) {
        guard !body.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return ("", nil, [:], nil)
        }
        var meta: [String: String] = [:]
        var detail = ""
        var kind: String?
        var detailObject: [String: Any]?

        if let text = object["detail"] as? String {
            detail = text
        } else if let list = object["detail"] as? [Any] {
            let lines = list.compactMap { item -> String? in
                if let text = item as? String { return text }
                if let dict = item as? [String: Any] {
                    return dict["msg"] as? String ?? dict["message"] as? String
                }
                return nil
            }
            detail = lines.joined(separator: "\n")
        } else if let dict = object["detail"] as? [String: Any] {
            detailObject = dict
            for (key, value) in dict {
                if let text = value as? String {
                    meta[key] = text
                } else if value is NSNull {
                    // 票 #48：null 是「没有这个值」，不是字符串 "null"。
                    // 服务端冻结失败时 plan_id 就是 null：把它变成字符串会得到一个
                    // 看起来能批准的假标识（「批准 null」只会批准错东西或者直接失败）。
                    continue
                } else {
                    meta[key] = String(describing: value)
                }
            }
            detail = meta["message"] ?? ""
            kind = meta["kind"]
        }

        // 顶层也可能直接带 kind（例如 run-step 的失败体）。
        if kind == nil, let topKind = object["kind"] as? String {
            kind = topKind
        }
        return (detail, kind, meta, detailObject)
    }
}
