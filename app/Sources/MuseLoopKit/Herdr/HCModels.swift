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
            cols: (json["cols"] as? NSNumber)?.intValue,
            rows: (json["rows"] as? NSNumber)?.intValue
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
