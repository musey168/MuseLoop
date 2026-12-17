import Foundation

/// 一次终端健康检查的结果。
public struct TerminalHealthReport: Equatable, Sendable {
    /// 查的是哪个 terminal。
    public let terminalID: String
    /// 服务端上还有没有这个 terminal。
    public let exists: Bool
    /// 服务端说的「身份是否验证通过」。nil 表示服务端没给这个字段。
    ///
    /// 为什么重要：服务端在身份没验证通过时会**照常转发画面、但把每个输入帧丢掉**
    /// （CAO main.py 终端 WebSocket 路由的 _input_allowed）。这就是最典型的静默失败：
    /// 不报错、不断线、画面还在，就是打不进字。
    public let identityVerified: Bool?
    /// 服务端报的状态（idle / processing / completed / error …）。
    public let status: String
    /// 要提醒用户的话。
    public let warnings: [String]

    public init(
        terminalID: String,
        exists: Bool,
        identityVerified: Bool?,
        status: String,
        warnings: [String]
    ) {
        self.terminalID = terminalID
        self.exists = exists
        self.identityVerified = identityVerified
        self.status = status
        self.warnings = warnings
    }

    /// 输入会不会被服务端静默丢弃。
    public var inputDroppedSilently: Bool {
        identityVerified == false
    }
}

/// 终端健康检查：问服务端「这个 terminal 现在还能用吗」。
///
/// 用途是抓「不报错但用不了」的情况：
/// - terminal 已经不存在（404）：重连多少次都没用，要说清楚；
/// - 身份没验证通过：服务端照常推画面，但输入帧被逐帧丢弃，
///   用户看着界面正常、字打不进去——没有这条提示就会一直以为是自己没打好。
public struct TerminalHealthProbe {
    private let client: CAOClient
    private let logger: Logger

    public init(client: CAOClient = CAOClient.fromEnvironment(), logger: Logger = .shared) {
        self.client = client
        self.logger = logger
    }

    /// 查一次。
    ///
    /// 出错（连不上服务端）不算 terminal 坏掉：返回 exists = true 且带一条说明。
    public func probe(terminalID: String) -> TerminalHealthReport {
        do {
            let response = try client.get("/terminals/" + terminalID)
            guard let object = response.jsonObject else {
                return TerminalHealthReport(
                    terminalID: terminalID,
                    exists: true,
                    identityVerified: nil,
                    status: "unknown",
                    warnings: ["服务端返回的不是 JSON 对象，读不出 terminal 的状态"]
                )
            }
            let identity = (object["identity_verified"] as? NSNumber)?.boolValue
            let status = (object["status"] as? String) ?? "unknown"
            var warnings: [String] = []
            if let warning = Self.warning(forIdentityVerified: identity) {
                warnings.append(warning)
            }
            if status == "error" {
                warnings.append("服务端报这个 terminal 出错了")
            }
            logger.log(
                .info,
                "terminal.health",
                "查了 terminal 的健康状态",
                fields: [
                    "subject": terminalID,
                    "status": status,
                    "identity_verified": identity.map { String($0) } ?? "nil"
                ]
            )
            return TerminalHealthReport(
                terminalID: terminalID,
                exists: true,
                identityVerified: identity,
                status: status,
                warnings: warnings
            )
        } catch let error as CAOError {
            if error.statusCode == 404 {
                return TerminalHealthReport(
                    terminalID: terminalID,
                    exists: false,
                    identityVerified: nil,
                    status: "missing",
                    warnings: ["这个 terminal 已经不在服务端了（404），重连没有意义，要重新建一个"]
                )
            }
            return TerminalHealthReport(
                terminalID: terminalID,
                exists: true,
                identityVerified: nil,
                status: "unknown",
                warnings: ["查不到 terminal 的状态：" + error.description]
            )
        } catch {
            return TerminalHealthReport(
                terminalID: terminalID,
                exists: true,
                identityVerified: nil,
                status: "unknown",
                warnings: ["查不到 terminal 的状态：" + CAOTransport.describe(error: error)]
            )
        }
    }

    /// 把服务端的 identity_verified 字段翻成一句提醒。
    ///
    /// 单拎出来是为了能单独验这条规则（检查里直接喂 true/false/nil）。
    public static func warning(forIdentityVerified identity: Bool?) -> String? {
        guard identity == false else { return nil }
        return "服务端的身份校验还没通过：这个 terminal 的输入会被静默丢弃（画面照常显示，字打不进去）"
    }
}
