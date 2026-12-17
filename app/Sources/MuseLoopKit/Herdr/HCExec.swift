import Foundation

/// 跑一条命令的请求（对应 hc 的 machine.exec）。
///
/// 两种给法二选一：
/// - argv：程序与参数，原样跑，不过 shell；
/// - line：一整行 shell 命令，由那台机器的 shell 跑（sh -c）。
///
/// 参数与返回照抄本机 hc 0.1.23 的 schema（hc schema 里的 machine.exec / ExecResult）。
public struct HCExecRequest {
    /// 程序与参数，原样跑（不过 shell）。
    public var argv: [String]?
    /// 一整行 shell 命令。
    public var line: String?
    /// 工作目录。空表示用 core 所在机器的默认目录。
    public var cwd: String?
    /// 追加到环境变量上的键值。
    public var environment: [String: String]
    /// 标准输入的内容。nil 表示关掉标准输入。
    public var input: Data?
    /// 在哪台 machine 上跑（hc machine ls 里的名字）。空表示本机（core 所在的机器）。
    public var machine: String?
    /// 超过多少秒就把它连同它起的东西一起结束。默认 60 秒，上限 600 秒。
    public var timeout: Double?

    public init(
        argv: [String]? = nil,
        line: String? = nil,
        cwd: String? = nil,
        environment: [String: String] = [:],
        input: Data? = nil,
        machine: String? = nil,
        timeout: Double? = nil
    ) {
        self.argv = argv
        self.line = line
        self.cwd = cwd
        self.environment = environment
        self.input = input
        self.machine = machine
        self.timeout = timeout
    }

    /// 转成 JSON-RPC 的参数对象：空值不出现在请求里。
    public var parameters: [String: Any] {
        var params: [String: Any] = [:]
        if let argv, !argv.isEmpty {
            params["argv"] = argv
        }
        if let line, !line.isEmpty {
            params["line"] = line
        }
        if let cwd, !cwd.isEmpty {
            params["cwd"] = cwd
        }
        if !environment.isEmpty {
            params["env"] = environment
        }
        if let input {
            params["input"] = input.base64EncodedString()
        }
        if let machine, !machine.isEmpty {
            params["on"] = machine
        }
        if let timeout {
            params["timeout"] = timeout
        }
        return params
    }
}

/// 跑命令的结果（对应 hc schema 的 ExecResult）。
///
/// 注意语义：命令没跑成是错误（抛异常），跑成了但退出码非零是结果，不是错误。
public struct HCExecResult {
    /// 标准输出（已从 base64 解出来）。
    public let standardOutput: String
    /// 标准错误（已从 base64 解出来）。
    public let standardError: String
    /// 退出码。被信号结束时是 nil。
    public let exitCode: Int?
    /// 结束它的信号（Unix 信号号）。
    public let signal: Int?
    /// 服务端只留了前一段输出（stdout 上限 8 MB，stderr 上限 1 MB）。
    public let truncated: Bool
    /// 它跑超时了，被服务端结束掉。
    public let timedOut: Bool
    /// 跑了多久（毫秒）。
    public let durationMilliseconds: Int

    public init(
        standardOutput: String,
        standardError: String,
        exitCode: Int?,
        signal: Int?,
        truncated: Bool,
        timedOut: Bool,
        durationMilliseconds: Int
    ) {
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.exitCode = exitCode
        self.signal = signal
        self.truncated = truncated
        self.timedOut = timedOut
        self.durationMilliseconds = durationMilliseconds
    }

    /// 从 machine.exec 的结果 JSON 里解析。
    public init?(json: [String: Any]) {
        guard let stdoutBase64 = json["stdout"] as? String,
              let stderrBase64 = json["stderr"] as? String else {
            return nil
        }
        self.init(
            standardOutput: HCBase64.decodeText(stdoutBase64),
            standardError: HCBase64.decodeText(stderrBase64),
            exitCode: (json["code"] as? NSNumber)?.intValue,
            signal: (json["signal"] as? NSNumber)?.intValue,
            truncated: json["truncated"] as? Bool ?? false,
            timedOut: json["timed_out"] as? Bool ?? false,
            durationMilliseconds: (json["ms"] as? NSNumber)?.intValue ?? 0
        )
    }

    /// 这次执行算不算成功：退出码 0 且没超时。
    public var succeeded: Bool {
        exitCode == 0 && !timedOut
    }

    /// 截断提示：服务端丢了输出时说明丢了多少。
    ///
    /// hc 只保留 stdout 的前 8 MB、stderr 的前 1 MB；超出的部分服务端直接扔掉。
    public var truncationNotice: String? {
        guard truncated else { return nil }
        return "输出太长，herdr-core 只保留了前 8 MB（错误输出前 1 MB），后面的已经丢掉。"
    }

    /// 超时提示：它是被时间限制掐掉的。
    public var timeoutNotice: String? {
        guard timedOut else { return nil }
        return "命令跑超时被掐掉了，下面是超时前拿到的输出。"
    }
}

/// 读文件的结果（对应 hc schema 的 FileReadResult）。
public struct HCFileReadResult {
    /// 读到的内容（行尾保留原样）。
    public let text: String
    /// 给出的第一行行号（从 1 起）。
    public let firstLine: Int
    /// 给出的最后一行行号（比 first 小表示没给出行）。
    public let lastLine: Int
    /// 文件里一共多少行。
    public let lineCount: Int

    public init(text: String, firstLine: Int, lastLine: Int, lineCount: Int) {
        self.text = text
        self.firstLine = firstLine
        self.lastLine = lastLine
        self.lineCount = lineCount
    }

    /// 从 file.read 的结果 JSON 里解析。
    public init?(json: [String: Any]) {
        guard let text = json["text"] as? String else { return nil }
        self.init(
            text: text,
            firstLine: (json["first"] as? NSNumber)?.intValue ?? 0,
            lastLine: (json["last"] as? NSNumber)?.intValue ?? 0,
            lineCount: (json["lines"] as? NSNumber)?.intValue ?? 0
        )
    }
}

/// 写文件的结果（对应 hc schema 的 FileResult）。
public struct HCFileResult {
    /// 写完的文件绝对路径。
    public let path: String
    /// 写了多少字节。
    public let bytes: Int

    public init(path: String, bytes: Int) {
        self.path = path
        self.bytes = bytes
    }

    /// 从 file.write / file.edit 的结果 JSON 里解析。
    public init?(json: [String: Any]) {
        guard let path = json["path"] as? String else { return nil }
        self.init(path: path, bytes: (json["bytes"] as? NSNumber)?.intValue ?? 0)
    }
}

/// 一处替换（对应 hc schema 的 Edit）。
///
/// old 必须原样命中文件里唯一的一处；命中零处或多处都会失败。
public struct HCFileEdit {
    /// 被替换掉的原文。
    public let old: String
    /// 换上去的新文。
    public let new: String

    public init(old: String, new: String) {
        self.old = old
        self.new = new
    }

    /// 转成 JSON-RPC 里的一条 edit。
    public var parameters: [String: Any] {
        ["old": old, "new": new]
    }
}

/// base64 文本的解码帮手：hc 的命令输出与文件内容都是 base64 传过来的。
public enum HCBase64 {
    /// 解 base64 并按 UTF-8 读出文本；不是合法 base64 时返回空串。
    public static func decodeText(_ base64: String) -> String {
        guard !base64.isEmpty else { return "" }
        guard let data = Data(base64Encoded: base64, options: [.ignoreUnknownCharacters]) else {
            return ""
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// 文本转 base64（写文件时用）。
    public static func encodeText(_ text: String) -> String {
        return Data(text.utf8).base64EncodedString()
    }
}

/// 输出显示的上限策略：太长就截掉，并在界面上说清楚截了。
///
/// 两层截断是分开的：
/// - 服务端截断（HCExecResult.truncated）：hc 只保留前 8 MB，丢掉的是真内容；
/// - 显示截断（本类型）：只是界面上不铺开那么多字，文字还在内存里。
public struct HCOutputPolicy: Equatable {
    /// 界面上最多显示多少个字符。
    public let maximumCharacters: Int

    public init(maximumCharacters: Int = 32_000) {
        self.maximumCharacters = maximumCharacters
    }

    /// 截一段文本，返回截后的内容与截断提示（没截就是 nil）。
    public func clip(_ text: String) -> (text: String, notice: String?) {
        guard maximumCharacters > 0, text.count > maximumCharacters else {
            return (text, nil)
        }
        let kept = String(text.prefix(maximumCharacters))
        let notice = "输出共 " + String(text.count) + " 字，界面上只显示前 "
            + String(maximumCharacters) + " 字。"
        return (kept, notice)
    }
}
