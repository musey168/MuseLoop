import Foundation

/// 一台 machine：herdr-core 记住的另一台 core（本机用 ssh 或一条命令连过去）。
///
/// 字段与 hc schema 的 Machine / MachineView 一致：
/// - name 是本 core 给它的名字（改名只改这个）；
/// - target 是怎么找到它（ssh 目标，或 via 的命令）；
/// - id / host / version 是上次见到它时的自述。
public struct HCMachine {
    /// 本 core 给它的名字。
    public let name: String
    /// 怎么找到它：ssh 目标，或 via 的命令。
    public let target: String
    /// 对端 core 的永久 id。
    public let id: String
    /// 对端 core 叫自己的名字（通常是主机名）。
    public let host: String
    /// 上次见到它时的 hc 版本。
    public let version: String
    /// 对端的 hc session；空表示用对端默认的。
    public let session: String?
    /// target 是一条命令（via）而不是 ssh 目标。
    public let via: Bool
    /// 短命机器（任务用的沙箱），界面可以把它与常驻的分开显示。
    public let temporary: Bool
    /// 连接状态（例如 connected）。core 没给时是空串。
    public let state: String
    /// 最后观察到的 systemd 登出保护；老版本或不支持时是空。
    public let keepsRunningAfterLogout: Bool?
    /// 适用时的 systemd linger 账号。
    public let logoutLingerUser: String?

    public init(
        name: String,
        target: String,
        id: String,
        host: String,
        version: String,
        session: String?,
        via: Bool,
        temporary: Bool,
        state: String,
        keepsRunningAfterLogout: Bool?,
        logoutLingerUser: String?
    ) {
        self.name = name
        self.target = target
        self.id = id
        self.host = host
        self.version = version
        self.session = session
        self.via = via
        self.temporary = temporary
        self.state = state
        self.keepsRunningAfterLogout = keepsRunningAfterLogout
        self.logoutLingerUser = logoutLingerUser
    }

    /// 从 machine 对象（machine.add / machine.list / machine.connect / machine.rename 的结果）里解析。
    public init?(json: [String: Any]) {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        self.init(
            name: name,
            target: json["target"] as? String ?? "",
            id: json["id"] as? String ?? "",
            host: json["host"] as? String ?? "",
            version: json["version"] as? String ?? "",
            session: json["session"] as? String,
            via: (json["via"] as? NSNumber)?.boolValue ?? false,
            temporary: (json["temporary"] as? NSNumber)?.boolValue ?? false,
            state: json["state"] as? String ?? "",
            keepsRunningAfterLogout: (json["keeps_running_after_logout"] as? NSNumber)?.boolValue,
            logoutLingerUser: json["logout_linger_user"] as? String
        )
    }

    /// 界面上怎么描述这台机器：怎么找到它。
    public var subtitle: String {
        target.isEmpty ? host : target
    }
}

/// 添加 machine 的请求参数（machine.add）。
///
/// 两种连法二选一：
/// - target 是 ssh 目标（vps、can@10.0.0.7、~/.ssh/config 里的 Host）；
/// - via 是一条命令（fly ssh console、wsl.exe -d Ubuntu -e sh -c），它必须原样传字节、不问话，
///   并且必须给 name。
public struct HCMachineAddRequest {
    /// ssh 目标。
    public var target: String?
    /// 本 core 给它的名字。用 via 时必填。
    public var name: String?
    /// 对端的 hc session。
    public var session: String?
    /// 代替 ssh 的连接命令。
    public var via: String?
    /// 是不是短命机器（任务沙箱）。
    public var temporary: Bool

    public init(
        target: String? = nil,
        name: String? = nil,
        session: String? = nil,
        via: String? = nil,
        temporary: Bool = false
    ) {
        self.target = target
        self.name = name
        self.session = session
        self.via = via
        self.temporary = temporary
    }

    /// 转成 JSON-RPC 的参数对象（空值不出现在请求里）。
    public var parameters: [String: Any] {
        var params: [String: Any] = [:]
        if let target, !target.isEmpty { params["target"] = target }
        if let name, !name.isEmpty { params["name"] = name }
        if let session, !session.isEmpty { params["session"] = session }
        if let via, !via.isEmpty { params["via"] = via }
        if temporary { params["temporary"] = true }
        return params
    }
}
