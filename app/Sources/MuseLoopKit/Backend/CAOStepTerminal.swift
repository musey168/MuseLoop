import Foundation

/// 一个步骤终端的屏幕快照（CAO 的 StepScreenView）。
///
/// 服务端给的是**纯文本**（没有转义序列）：可见画面加上滚屏，最多若干行。
/// 步骤还在跑的时候读它；终端已经结束就改读存档（CAOStepTranscript）。
public struct CAOStepScreen: Equatable, Sendable {
    /// 步骤跑在哪个 terminal 上。
    public let terminalID: String
    /// 屏幕上的纯文本。
    public let text: String
    /// 服务端是不是截断了（超出上限的部分没给）。
    public let truncated: Bool
    /// 服务端是不是脱敏过（秘密被换掉了）。
    public let redacted: Bool
    /// 抓屏时间（ISO-8601 原文）。
    public let capturedAt: String

    public init(
        terminalID: String,
        text: String,
        truncated: Bool,
        redacted: Bool,
        capturedAt: String
    ) {
        self.terminalID = terminalID
        self.text = text
        self.truncated = truncated
        self.redacted = redacted
        self.capturedAt = capturedAt
    }

    /// 从 JSON 里解析。缺 terminal_id 的不算一份屏幕。
    public init?(json: [String: Any]) {
        let terminalID = json["terminal_id"] as? String ?? ""
        guard !terminalID.isEmpty else { return nil }
        self.init(
            terminalID: terminalID,
            text: json["text"] as? String ?? "",
            truncated: json["truncated"] as? Bool ?? false,
            redacted: json["redacted"] as? Bool ?? false,
            capturedAt: json["captured_at"] as? String ?? ""
        )
    }
}

/// 一个步骤终端的存档记录（CAO 的 StepTranscriptView）。
///
/// 步骤的终端结束时，服务端把它最后那段输出存成文件；这个接口读的就是它。
public struct CAOStepTranscript: Equatable, Sendable {
    /// 步骤跑在哪个 terminal 上。
    public let terminalID: String
    /// 存档的纯文本。
    public let text: String
    /// 存档是不是被截断了。
    public let truncated: Bool
    /// 存档是不是脱敏过。
    public let redacted: Bool

    public init(terminalID: String, text: String, truncated: Bool, redacted: Bool) {
        self.terminalID = terminalID
        self.text = text
        self.truncated = truncated
        self.redacted = redacted
    }

    /// 从 JSON 里解析。缺 terminal_id 的不算一份存档。
    public init?(json: [String: Any]) {
        let terminalID = json["terminal_id"] as? String ?? ""
        guard !terminalID.isEmpty else { return nil }
        self.init(
            terminalID: terminalID,
            text: json["text"] as? String ?? "",
            truncated: json["truncated"] as? Bool ?? false,
            redacted: json["redacted"] as? Bool ?? false
        )
    }
}

/// 读步骤屏幕的结果。
///
/// 404 与 410 都是**正常状态**，不是错误：
/// - 404：步骤还没建起终端，或者根本没有记录；
/// - 410：终端已经结束，该改读存档了。
public enum CAOStepScreenOutcome: Equatable, Sendable {
    /// 读到了屏幕。
    case screen(CAOStepScreen)
    /// 终端已经结束（HTTP 410）。
    case terminalEnded
    /// 没有屏幕可读（HTTP 404）。
    case notFound
    /// 其他失败，带上人话说明。
    case failed(String)
}

/// 读步骤终端的屏幕与存档。
///
/// 复用票 #9 的 CAOClient：所有 HTTP 都走 CAOTransport 这一个出口。
public struct CAOStepTerminalClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient

    public init(client: CAOClient = CAOClient.fromEnvironment()) {
        self.client = client
    }

    /// 读一个步骤终端的屏幕：GET /workflows/runs/{run_id}/steps/{step_id}/screen。
    ///
    /// 404 与 410 都按正常状态返回（notFound / terminalEnded），不当错误。
    public func fetchScreen(runID: String, stepID: String) -> CAOStepScreenOutcome {
        guard let url = try? stepURL(runID: runID, stepID: stepID, suffix: "screen") else {
            return .failed("运行标识或步骤标识编不出合法地址")
        }
        do {
            let result = try client.request(method: "GET", url: url)
            guard let object = result.jsonObject, let screen = CAOStepScreen(json: object) else {
                return .failed("响应正文里没有可解析的屏幕：" + String(result.text.prefix(200)))
            }
            return .screen(screen)
        } catch let error as CAOError {
            switch error.statusCode {
            case 404: return .notFound
            case 410: return .terminalEnded
            default: return .failed(error.description)
            }
        } catch {
            return .failed(Self.describe(error))
        }
    }

    /// 读一个步骤终端的存档：GET /workflows/runs/{run_id}/steps/{step_id}/transcript。
    ///
    /// 没有存档时返回 nil（HTTP 404）：步骤还在跑，或者这个运行没有记录。
    public func fetchTranscript(runID: String, stepID: String) throws -> CAOStepTranscript? {
        guard let url = try? stepURL(runID: runID, stepID: stepID, suffix: "transcript") else {
            throw OperationError(
                location: "CAO 步骤存档 GET /workflows/runs/{run_id}/steps/{step_id}/transcript",
                usage: "运行标识与步骤标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识或步骤标识编不出合法地址"
            )
        }
        do {
            let result = try client.request(method: "GET", url: url)
            guard let object = result.jsonObject, let transcript = CAOStepTranscript(json: object) else {
                throw OperationError(
                    location: "CAO 步骤存档 GET " + url.absoluteString,
                    usage: "返回 {terminal_id, text, truncated, redacted}",
                    nextStep: "确认 cao-server 正常，再点刷新重试",
                    cause: "响应正文里没有可解析的存档：" + String(result.text.prefix(200))
                )
            }
            return transcript
        } catch let error as CAOError where error.statusCode == 404 {
            // 没有存档是正常情况：步骤还在跑，或这次运行没有留记录。
            return nil
        }
    }

    // MARK: - 内部实现

    /// 一个步骤终端接口的地址。
    private func stepURL(runID: String, stepID: String, suffix: String) throws -> URL {
        let run = try encode(runID)
        let step = try encode(stepID)
        return client.url(for: "/workflows/runs/" + run + "/steps/" + step + "/" + suffix)
    }

    /// 标识做百分号编码，避免路径被截断。
    private func encode(_ part: String) throws -> String {
        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OperationError(
                location: "CAO 步骤终端接口",
                usage: "运行标识与步骤标识都不能是空串",
                nextStep: "在运行列表里点某个运行的「详情」再试",
                cause: "收到了空的标识"
            )
        }
        guard let encoded = trimmed.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "CAO 步骤终端接口",
                usage: "标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "标识编不出合法地址：" + trimmed
            )
        }
        return encoded
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOStepTerminalClient: Sendable {}
