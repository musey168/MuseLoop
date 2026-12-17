import Foundation

/// hello 的结果：herdr-core 的协议代次、能力与方法集。
public struct HCHello {
    /// 协议代次。MuseLoop 只支持 1。
    public let generation: Int
    /// herdr-core 版本。
    public let version: String
    /// core 标识（id 与名字）。
    public let coreID: String
    /// core 名字。
    public let coreName: String
    /// 是不是 framed 模式。
    public let framed: Bool
    /// core 支持的方法名。
    public let methods: [String]
    /// core 的能力标记。
    public let features: [String]

    public init(
        generation: Int,
        version: String,
        coreID: String,
        coreName: String,
        framed: Bool,
        methods: [String],
        features: [String]
    ) {
        self.generation = generation
        self.version = version
        self.coreID = coreID
        self.coreName = coreName
        self.framed = framed
        self.methods = methods
        self.features = features
    }

    /// 从 hello 的 JSON 里解析。
    public init?(json: [String: Any]) {
        guard let generation = json["generation"] as? Int else { return nil }
        let core = json["core"] as? [String: Any] ?? [:]
        self.init(
            generation: generation,
            version: json["version"] as? String ?? "",
            coreID: core["id"] as? String ?? "",
            coreName: core["name"] as? String ?? "",
            framed: json["framed"] as? Bool ?? false,
            methods: json["methods"] as? [String] ?? [],
            features: json["features"] as? [String] ?? []
        )
    }
}

/// server.status 的结果：core 的运行事实。
public struct HCServerStatus {
    /// core 标识。
    public let coreID: String
    /// core 名字。
    public let coreName: String
    /// herdr-core 版本。
    public let version: String
    /// core 进程号。
    public let pid: Int?
    /// 活了多久（毫秒）。
    public let uptimeMilliseconds: Int?
    /// 活着的 terminal 数量。
    public let live: Int
    /// 已结束的 terminal 数量。
    public let finished: Int

    public init(
        coreID: String,
        coreName: String,
        version: String,
        pid: Int?,
        uptimeMilliseconds: Int?,
        live: Int,
        finished: Int
    ) {
        self.coreID = coreID
        self.coreName = coreName
        self.version = version
        self.pid = pid
        self.uptimeMilliseconds = uptimeMilliseconds
        self.live = live
        self.finished = finished
    }

    /// 从 server.status 的 JSON 里解析。
    public init?(json: [String: Any]) {
        let core = json["core"] as? [String: Any] ?? [:]
        self.init(
            coreID: core["id"] as? String ?? "",
            coreName: core["name"] as? String ?? "",
            version: json["version"] as? String ?? "",
            pid: (json["pid"] as? NSNumber)?.intValue,
            uptimeMilliseconds: (json["uptime_ms"] as? NSNumber)?.intValue,
            live: (json["live"] as? NSNumber)?.intValue ?? 0,
            finished: (json["finished"] as? NSNumber)?.intValue ?? 0
        )
    }
}

/// 一个 terminal（herdr-core 里的伪终端）。
public struct HCTerminal {
    /// 地址（例如 t17），是 herdr-core 里的 terminal 标识。
    public let address: String
    /// 名字。
    public let name: String
    /// terminal 的存活性（live / finished）：程序还在跑还是已经结束。
    public let state: String
    /// 程序自己说的状态词（working / idle / done / blocked / error，OSC 7501）。
    /// 拿不到时是 nil：程序没说过，或它已经退出。
    public let agentState: String?
    /// 工作目录。
    public let cwd: String
    /// 标签（CAO 靠标签把 terminal 与 CAO 记录对上）。
    public let labels: [String: String]
    /// 启动的命令行。
    public let argv: [String]
    /// 进程号。
    public let pid: Int?
    /// 失落后是否原地恢复（keep）。true 时程序丢了会在同一个 terminal 里重启一个 shell。
    public let keep: Bool
    /// 用哪个 hc 模板起的（没有就是普通命令）。
    public let template: String?
    /// 程序为什么结束的（exited / signaled / killed…）。没结束就是 nil。
    public let reason: String?
    /// 程序是被哪个信号结束的。
    public let signal: Int?
    /// 模板启动时第一条消息有没有送出去。普通命令起的 terminal 没有这个字段。
    public let firstMessageSent: Bool?
    /// 第一条消息没送出去的原因（例如程序在就绪前就退出了）。
    public let firstMessageReason: String?
    /// 终端宽度（列）。服务端没报就是 nil。
    public let cols: Int?
    /// 终端高度（行）。服务端没报就是 nil。
    public let rows: Int?

    public init(
        address: String,
        name: String,
        state: String,
        agentState: String? = nil,
        cwd: String,
        labels: [String: String],
        argv: [String],
        pid: Int?,
        keep: Bool = false,
        template: String? = nil,
        reason: String? = nil,
        signal: Int? = nil,
        firstMessageSent: Bool? = nil,
        firstMessageReason: String? = nil,
        cols: Int? = nil,
        rows: Int? = nil
    ) {
        self.address = address
        self.name = name
        self.state = state
        self.agentState = agentState
        self.cwd = cwd
        self.labels = labels
        self.argv = argv
        self.pid = pid
        self.keep = keep
        self.template = template
        self.reason = reason
        self.signal = signal
        self.firstMessageSent = firstMessageSent
        self.firstMessageReason = firstMessageReason
        self.cols = cols
        self.rows = rows
    }

    /// 从 terminal 对象的 JSON 里解析。
    public init?(json: [String: Any]) {
        guard let address = json["address"] as? String else { return nil }
        var labels: [String: String] = [:]
        if let raw = json["labels"] as? [String: Any] {
            for (key, value) in raw {
                labels[key] = value as? String ?? String(describing: value)
            }
        }
        // 原始 RPC 里 status 是一个 7501 记录对象（里面才有 working / idle 这类状态词）；
        // 少数时候是字符串，两种都认。
        let rawStatus = json["status"]
        let agentState: String?
        if let object = rawStatus as? [String: Any] {
            agentState = object["state"] as? String
        } else {
            agentState = rawStatus as? String
        }
        self.init(
            address: address,
            name: json["name"] as? String ?? "",
            state: json["state"] as? String ?? "",
            agentState: agentState,
            cwd: json["cwd"] as? String ?? "",
            labels: labels,
            argv: json["argv"] as? [String] ?? [],
            pid: (json["pid"] as? NSNumber)?.intValue,
            keep: json["keep"] as? Bool ?? false,
            template: json["template"] as? String,
            reason: json["reason"] as? String,
            signal: (json["signal"] as? NSNumber)?.intValue,
            firstMessageSent: (json["first_message"] as? [String: Any])?["sent"] as? Bool,
            firstMessageReason: (json["first_message"] as? [String: Any])?["reason"] as? String,
            cols: (json["cols"] as? NSNumber)?.intValue,
            rows: (json["rows"] as? NSNumber)?.intValue
        )
    }
}

/// 一个 hc 模板：名字、说明、启动命令。
///
/// 模板是 `~/.config/herdr-core/templates/<name>.md`：frontmatter 是逐行的
/// `键: 值`（`command` 必填，还有 `description` / `ready` / `submit` / `stop`），
/// 正文是给 agent 的第一条消息。名字取文件名。
public struct HCTemplate: Equatable, Sendable, Identifiable {
    /// 模板名（文件名去掉 .md）。用它启动。
    public let name: String
    /// 模板说明：选角色时看的那句话。
    public let description: String
    /// 模板的启动命令。
    public let command: String
    /// 模板文件有问题时的说明（例如命令写错）。没有就是 nil。
    public let error: String?

    public init(
        name: String,
        description: String,
        command: String,
        error: String? = nil
    ) {
        self.name = name
        self.description = description
        self.command = command
        self.error = error
    }

    /// 模板身份：名字。
    public var id: String { name }

    /// 这个模板能不能用：文件本身没报错。
    public var isUsable: Bool { error == nil }

    /// 从 templates.list 的 JSON 里解析。
    public init?(json: [String: Any]) {
        guard let name = json["name"] as? String, !name.isEmpty else { return nil }
        self.init(
            name: name,
            description: json["description"] as? String ?? "",
            command: json["command"] as? String ?? "",
            error: json["error"] as? String
        )
    }
}

/// terminal.read 的结果：屏幕上的一屏内容。
public struct HCReadResult {
    /// 读到的文本。
    public let text: String
    /// 内容是不是完整的。
    public let complete: Bool
    /// 怎么读来的（screen / history / stitched）。
    public let how: String

    public init(text: String, complete: Bool, how: String) {
        self.text = text
        self.complete = complete
        self.how = how
    }

    /// 从 terminal.read 的 JSON 里解析。
    public init?(json: [String: Any]) {
        guard let text = json["text"] as? String else { return nil }
        self.init(
            text: text,
            complete: json["complete"] as? Bool ?? true,
            how: json["how"] as? String ?? ""
        )
    }
}
