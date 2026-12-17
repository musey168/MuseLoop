import Foundation

/// cao-server 的健康检查结果（GET /health）。
public struct CAOHealth: Equatable {
    /// 服务状态，正常时是 ok。
    public let status: String
    /// 版本号。
    public let version: String
    /// 服务名。
    public let service: String
    /// 终端后端（例如 herdr-app）。
    public let terminalBackend: String
    /// provider 初始化超时秒数。创建类请求的超时预算按它推算。
    public let providerInitTimeout: Int
    /// 各组件状态（cao / herdr-core / claude 等）。
    public let components: [String: String]

    public init(
        status: String,
        version: String,
        service: String,
        terminalBackend: String,
        providerInitTimeout: Int,
        components: [String: String]
    ) {
        self.status = status
        self.version = version
        self.service = service
        self.terminalBackend = terminalBackend
        self.providerInitTimeout = providerInitTimeout
        self.components = components
    }

    /// 服务是不是正常。
    public var isHealthy: Bool {
        status == "ok"
    }

    /// 从 /health 的 JSON 里解析。字段缺失时用空串或默认值，不猜。
    public init?(json: [String: Any]) {
        guard let status = json["status"] as? String else { return nil }
        var components: [String: String] = [:]
        if let raw = json["components"] as? [String: Any] {
            for (key, value) in raw {
                components[key] = value as? String ?? String(describing: value)
            }
        }
        self.init(
            status: status,
            version: json["version"] as? String ?? "",
            service: json["service"] as? String ?? "",
            terminalBackend: json["terminal_backend"] as? String ?? "",
            providerInitTimeout: json["provider_init_timeout"] as? Int ?? 90,
            components: components
        )
    }
}
