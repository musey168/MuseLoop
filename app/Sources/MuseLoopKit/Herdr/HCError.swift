import Foundation

/// herdr-core 回了错误时抛出的错误。
///
/// 错误体长这样（照抄 CAO 自己的 hc 客户端 src/cli_agent_orchestrator/clients/hc_rpc.py
/// 的解析规则）：
/// {"error":{"code":-32000,"data":{"kind":"not_found","hint":"..."},"message":"..."}}
/// - kind 是稳定的机器可读分类，是分支判断的依据；
/// - message 是服务端给的一句话；
/// - hint 是服务端给的提示（没有就空）。
public struct HCRPCError: Error, CustomStringConvertible {
    /// 错误分类，例如 not_found / invalid_params。
    public let kind: String
    /// 服务端给的一句话。
    public let message: String
    /// 服务端给的提示（没有就空串）。
    public let hint: String
    /// JSON-RPC 错误码。
    public let code: Int?
    /// 出错的方法名，例如 terminal.get；拿不到时是 nil。
    ///
    /// 用来区分「找不到 terminal」与「找不到文件」——两者的下一步不一样。
    public let method: String?

    public init(
        kind: String,
        message: String,
        hint: String = "",
        code: Int? = nil,
        method: String? = nil
    ) {
        self.kind = kind
        self.message = message
        self.hint = hint
        self.code = code
        self.method = method
    }

    /// 人话版的错误说明：这个分类意味着什么。
    public var readable: String {
        let summary = HCErrors.summary(for: kind)
        let detail = message.isEmpty ? "服务端没有给出具体说明" : message
        return summary + "（" + detail + "）"
    }

    /// 出错之后该做什么。
    public var nextStep: String {
        HCErrors.nextStep(for: kind, method: method)
    }

    public var description: String {
        var text = "herdr-core " + kind + "：" + readable
        if !hint.isEmpty {
            text += "。提示：" + hint
        }
        text += "。下一步：" + nextStep
        return text
    }

    /// 从 JSON-RPC 错误体里解析出错误。
    ///
    /// - Parameter object: 整个响应对象。
    /// - Parameter method: 出错的方法名；调用方知道就传进来，不知道就留 nil（不猜）。
    public static func parse(_ object: [String: Any], method: String? = nil) -> HCRPCError? {
        guard let error = object["error"] as? [String: Any] else { return nil }
        let data = error["data"] as? [String: Any] ?? [:]
        let kind = (data["kind"] as? String) ?? "error"
        let message = (error["message"] as? String) ?? ""
        let hint = (data["hint"] as? String) ?? ""
        let code = (error["code"] as? NSNumber)?.intValue
        return HCRPCError(kind: kind, message: message, hint: hint, code: code, method: method)
    }
}

/// herdr-core 的协议代次或方法集与 MuseLoop 要的不一样。
public struct HCProtocolError: Error, CustomStringConvertible {
    /// 错在哪。
    public let reason: String
    /// 出错后该做什么。
    public let nextStep: String

    public init(reason: String, nextStep: String) {
        self.reason = reason
        self.nextStep = nextStep
    }

    public var description: String {
        reason + "。下一步：" + nextStep
    }
}

/// herdr-core 错误分类的可读说明表。
///
/// 分类取值来自 hc schema 的 errors 数组（hc 0.1.23），另外补上了实测出现的 unknown_method。
public enum HCErrors {
    /// 这个分类意味着什么。
    public static func summary(for kind: String) -> String {
        switch kind {
        case "not_found":
            return "要找的东西不存在"
        case "invalid_params":
            return "参数不对"
        case "unknown_method":
            return "这个方法不存在"
        case "internal":
            return "herdr-core 内部出错"
        case "unavailable":
            return "herdr-core 现在不可用"
        case "needs_framed":
            return "这个方法要在 framed 模式下调用"
        case "machine_unknown":
            return "找不到这台 machine"
        case "name_taken":
            return "名字已经被占用"
        case "already_added":
            return "这台 machine 已经加过了"
        case "unreachable":
            return "连不上目标机器"
        case "hc_missing":
            return "目标机器上没有装 herdr-core"
        case "incompatible":
            return "版本对不上"
        case "conflict":
            return "和现有的状态冲突"
        case "not_text":
            return "内容不是纯文本"
        case "io":
            return "读写出错"
        case "edit_failed":
            return "改文件失败"
        case "spawn_failed":
            return "起进程失败"
        case "needs_update":
            return "版本太旧，需要先升级"
        case "finished":
            return "目标已经结束了"
        case "status_mismatch":
            return "状态对不上"
        case "cancelled":
            return "操作被取消了"
        default:
            return "herdr-core 报了未知分类"
        }
    }

    /// 出错之后该做什么。
    ///
    /// - Parameter method: 出错的方法名。`not_found` 的下一步跟方法类别有关：
    ///   terminal 类要给「用 hc ls --all 核对 terminal」，file 类要给「核对文件路径与权限」，
    ///   拿不到方法名就只给一句中性提示，不猜。
    public static func nextStep(for kind: String, method: String? = nil) -> String {
        switch kind {
        case "not_found":
            return notFoundNextStep(method: method)
        case "invalid_params":
            return "按 hc schema 里该方法的参数表补齐参数后重试"
        case "unknown_method":
            return "用 hc schema 核对方法名，确认当前 hc 版本支持它"
        case "internal":
            return "看 hc server status 是否还健康；core 起不来就重启 herdr-core 后重试"
        case "unavailable":
            return "确认目标 hc session 的 core 在跑（hc server status），必要时先起 core"
        case "needs_framed":
            return "改用 framed 模式连接后重试，或换一个 plain 模式支持的方法"
        case "machine_unknown":
            return "用 hc machine list 核对 machine 名字后重试"
        case "name_taken":
            return "换一个名字后重试"
        case "already_added":
            return "不用重复添加，直接用已有的 machine"
        case "unreachable":
            return "检查目标机器的网络与 herdr-core 是否在跑后重试"
        case "hc_missing":
            return "在目标机器上安装与本机兼容的 herdr-core 后重试"
        case "incompatible", "needs_update":
            return "把两端升级到同一版本后重试"
        case "conflict":
            return "重新读一次现状，基于最新状态再操作（写文档时要带上读到的 version）"
        case "not_text":
            return "改用二进制内容（base64）传递后重试"
        case "io":
            return "检查目标路径与权限后重试"
        case "edit_failed":
            return "确认被替换的文本唯一命中后再重试"
        case "spawn_failed":
            return "检查命令、cwd 与环境变量后重试"
        case "finished":
            return "目标已经结束，重新起一个 terminal 再操作"
        case "status_mismatch":
            return "重新读一次状态，基于最新状态再操作"
        case "cancelled":
            return "确认操作是否还需要，必要时重新发起"
        default:
            return "看 hc schema 里这个方法的错误说明，确认调用方式后重试"
        }
    }

    /// not_found 的下一步：按方法类别给不同的核对方式。
    public static func notFoundNextStep(method: String?) -> String {
        guard let method = method, !method.isEmpty else {
            // 拿不到方法名时不能瞎猜成 terminal。
            return "核对要找的东西是否真的存在、名字与标识是否写对，再重试"
        }
        if method.hasPrefix("terminal.") {
            return "先用 hc ls --all 看现存的 terminal 与地址，核对后再重试"
        }
        if method.hasPrefix("file.") {
            return "核对文件路径与权限，确认文件存在后再重试"
        }
        return "核对要找的东西是否真的存在、名字与标识是否写对，再重试"
    }
}
