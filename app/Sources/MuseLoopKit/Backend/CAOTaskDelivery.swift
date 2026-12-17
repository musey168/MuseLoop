import Foundation

/// 一次「把任务送给 conductor」的投递结果。
///
/// 结果里只有真实观察到的东西：帧发出去了几帧、conductor 的画面里有没有出现
/// 这段任务、conductor 有没有真的开始干活。没观察到的就写 false 或原因文字，
/// 不猜。
public struct CAOTaskDeliveryResult: Equatable, Sendable {
    /// 收任务的 terminal id。
    public let terminalID: String
    /// 送出去的任务文字。
    public let taskText: String
    /// 实际发出的控制帧数（成功时是 2：文字一帧、回车一帧）。
    public let framesSent: Int
    /// conductor 的画面里出现了这段任务（真实送达的证据）。
    public let echoed: Bool
    /// 回车之后 conductor 开始干活（提交成功的证据）。
    public let submitted: Bool
    /// 提交证据（人话）。没观察到就说明看到了什么。
    public let submittedEvidence: String
    /// 失败原因。nil 表示投递本身没失败。
    public let failureReason: String?

    public init(
        terminalID: String,
        taskText: String,
        framesSent: Int,
        echoed: Bool,
        submitted: Bool,
        submittedEvidence: String,
        failureReason: String?
    ) {
        self.terminalID = terminalID
        self.taskText = taskText
        self.framesSent = framesSent
        self.echoed = echoed
        self.submitted = submitted
        self.submittedEvidence = submittedEvidence
        self.failureReason = failureReason
    }

    /// 这次投递是不是成功了（任务真的到了 conductor 面前）。
    public var succeeded: Bool {
        failureReason == nil && echoed
    }
}

/// 把一段任务文字真的送进某个 terminal（一般是 conductor）的输入框。
///
/// 走的是终端 WebSocket 的控制帧（票 #13 那条路），不是 CAO 的 HTTP 输入接口：
/// App 在这里的角色是「替人敲键盘」，文字怎么进 agent、什么时候提交，由帧的
/// 形状决定。
///
/// **实测约束（票 #13，别再踩）**：文字与回车必须分两帧送、间隔约 2 秒。
/// 合成一帧时，服务端那一次「写进 PTY」会把回车当成粘贴内容的一部分，
/// agent 的输入框不会提交（画面上看得到文字，但 agent 不干活）。
public struct CAOTaskDelivery: @unchecked Sendable {
    /// 文字帧与回车帧之间的间隔（秒）。
    ///
    /// 2 秒是实测值：隔 500ms 时 agent 的输入框还没收完这行字，回车会被当成
    /// 粘贴内容的一部分，提交不了。
    public static let enterDelaySeconds: Double = 2.0

    /// 连上终端、等握手完成的超时（秒）。
    public static let connectTimeoutSeconds: Double = 15.0

    /// 投递后等 conductor 画面出现这段任务的超时（秒）。
    public static let echoTimeoutSeconds: Double = 12.0

    /// HTTP 客户端（读 conductor 画面用）。
    public let client: CAOClient
    /// 终端 WebSocket 客户端。
    public let streamClient: TerminalStreamClient
    /// 日志去处。
    public let logger: Logger

    public init(
        client: CAOClient = CAOClient.fromEnvironment(),
        streamClient: TerminalStreamClient? = nil,
        logger: Logger = .shared
    ) {
        self.client = client
        self.streamClient = streamClient ?? TerminalStreamClient(client: client)
        self.logger = logger
    }

    /// 把任务送进 terminal。
    ///
    /// 不抛异常：连不上、送不到这类情况都写进 failureReason，
    /// 由界面明确提示「发送失败」，不静默丢任务。
    public func deliver(task: String, toTerminalID: String) async -> CAOTaskDeliveryResult {
        let text = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return failure(terminalID: toTerminalID, task: text, reason: "任务内容是空的，没有可发送的文字")
        }

        // 1. 连上这个 terminal 的 WebSocket（等握手完成）。
        let session: TerminalStreamSession
        do {
            session = try streamClient.openSession(terminalID: toTerminalID)
        } catch {
            return failure(terminalID: toTerminalID, task: text, reason: describe(error))
        }
        session.start()
        defer { session.close() }

        let connected = await waitForOpen(session)
        guard connected else {
            let code = session.closeCode
            let reason = code == 0
                ? "没能连上这个 terminal 的实时通道（" + String(Int(Self.connectTimeoutSeconds)) + " 秒内没握手完成）"
                : "实时通道被服务端关闭（关闭码 " + String(code) + "）：" + TerminalStreamError.reason(forCloseCode: code)
            return failure(terminalID: toTerminalID, task: text, reason: reason)
        }

        // 服务端可能在握手后立刻关掉连接（例如 terminal 不存在，关闭码 4004）。
        // 这种情况下不要再往里写东西：写了也送不到，还会让错误变得难懂。
        if let code = await waitForEarlyClose(session) {
            return failure(
                terminalID: toTerminalID,
                task: text,
                reason: "实时通道被服务端关闭（关闭码 " + String(code) + "）："
                    + TerminalStreamError.reason(forCloseCode: code)
            )
        }

        // 2. 文字一帧、回车一帧，中间隔 2 秒（实测约束，票 #13）。
        session.sendInput(bytes: Array(text.utf8))
        try? await Task.sleep(nanoseconds: UInt64(Self.enterDelaySeconds * 1_000_000_000))
        session.sendInput(bytes: [0x0D])

        logger.log(
            .info,
            "task.delivery.sent",
            "已把任务送进 terminal",
            fields: [
                "subject": toTerminalID,
                "chars": String(text.count),
                "frames": "2"
            ]
        )

        // 3. 看 conductor 的画面里有没有这段任务（真实送达的证据）。
        let echoed = await waitForEcho(terminalID: toTerminalID, task: text)
        let (submitted, evidence) = await waitForSubmit(terminalID: toTerminalID, task: text)

        if !echoed {
            let reason = Self.echoFailureReason(closeCode: session.closeCode)
            return CAOTaskDeliveryResult(
                terminalID: toTerminalID,
                taskText: text,
                framesSent: 2,
                echoed: false,
                submitted: submitted,
                submittedEvidence: evidence,
                failureReason: reason
            )
        }
        return CAOTaskDeliveryResult(
            terminalID: toTerminalID,
            taskText: text,
            framesSent: 2,
            echoed: true,
            submitted: submitted,
            submittedEvidence: evidence,
            failureReason: nil
        )
    }

    // MARK: - 内部实现

    /// 等握手完成。
    private func waitForOpen(_ session: TerminalStreamSession) async -> Bool {
        let deadline = Date().addingTimeInterval(Self.connectTimeoutSeconds)
        while Date() < deadline {
            if session.isOpen { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return session.isOpen
    }

    /// 握手后等一小会儿，看服务端是不是立刻把关掉了连接。
    ///
    /// 返回关闭码（没有关闭就是 nil）。只等 1 秒：再久就误伤正常连接的投递了。
    private func waitForEarlyClose(_ session: TerminalStreamSession) async -> Int? {
        let deadline = Date().addingTimeInterval(1.0)
        while Date() < deadline {
            let code = session.closeCode
            if code != 0 { return code }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let code = session.closeCode
        return code == 0 ? nil : code
    }

    /// 等 conductor 画面里出现这段任务。
    private func waitForEcho(terminalID: String, task: String) async -> Bool {
        let token = Self.echoToken(for: task)
        guard !token.isEmpty else { return false }
        let deadline = Date().addingTimeInterval(Self.echoTimeoutSeconds)
        while Date() < deadline {
            if let screen = readScreen(terminalID: terminalID), screen.contains(token) {
                return true
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return false
    }

    /// 等 conductor 真的开始处理这条任务。
    ///
    /// 两种证据：状态变成「在干活」，或画面里出现 agent 干活的标记
    /// （codex 的 TUI 会打 Working 之类）。都没有就如实说没观察到。
    private func waitForSubmit(terminalID: String, task: String) async -> (Bool, String) {
        let deadline = Date().addingTimeInterval(8.0)
        while Date() < deadline {
            let status = readStatus(terminalID: terminalID)
            if status == .processing {
                return (true, "conductor 的状态变成了「在干活」")
            }
            if let screen = readScreen(terminalID: terminalID), Self.hasAgentMarker(screen) {
                return (true, "conductor 的画面里出现了干活的标记")
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        let status = readStatus(terminalID: terminalID)
        return (false, "没观察到 conductor 提交这条任务（当前状态：" + status.displayName + "）")
    }

    /// 画面里没看到任务时的失败说明。
    static func echoFailureReason(closeCode: Int) -> String {
        if closeCode != 0 {
            let reason = "实时通道被服务端关闭（关闭码 " + String(closeCode) + "）："
                + TerminalStreamError.reason(forCloseCode: closeCode)
            return reason
        }
        let seconds = String(Int(Self.echoTimeoutSeconds))
        return "帧已经发出去了，但 " + seconds
            + " 秒内没在这个 terminal 的画面里看到这段任务，任务没送达"
            + "（这个 terminal 可能不存在，或者它不在等输入）"
    }

    /// 读 terminal 的当前画面（滚动的输出缓冲）。
    private func readScreen(terminalID: String) -> String? {
        guard var components = URLComponents(
            url: client.url(for: "/terminals/" + terminalID + "/output"),
            resolvingAgainstBaseURL: false
        ) else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "mode", value: "full")]
        guard let url = components.url else { return nil }
        guard let result = try? client.request(method: "GET", url: url) else { return nil }
        guard let object = result.jsonObject, let output = object["output"] as? String else { return nil }
        return Self.stripANSI(output)
    }

    /// 读 terminal 的原生状态。
    private func readStatus(terminalID: String) -> CAOTerminalStatus {
        guard let result = try? client.get("/terminals/" + terminalID),
              let object = result.jsonObject else { return .unknown }
        return CAOTerminalStatus(raw: object["status"] as? String)
    }

    /// profile 名看着像 conductor 吗（界面上用它挑默认目标）。
    public static func looksLikeConductor(profile: String) -> Bool {
        let lowered = profile.lowercased()
        return lowered.contains("supervisor") || lowered.contains("conductor") || lowered.contains("orchestrator")
    }

    /// 从任务文字里取一段用来对画面的短标记。
    ///
    /// 取第一行的开头几个字：TUI 会把长文本折行，整句匹配会失效，
    /// 短前缀不会。取不到就用整句。
    public static func echoToken(for task: String) -> String {
        let line = task.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? task
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return task }
        return String(trimmed.prefix(12))
    }

    /// 画面里有没有 agent 干活的标记。
    static func hasAgentMarker(_ screen: String) -> Bool {
        let markers = ["Working(", "esc to interrupt", "Working…", "Worked for"]
        return markers.contains { screen.contains($0) }
    }

    /// 去掉 ANSI 转义序列，只留人看的文字。
    static func stripANSI(_ text: String) -> String {
        var output = ""
        var iterator = text.makeIterator()
        var pendingEscape = false
        while let character = iterator.next() {
            if pendingEscape {
                pendingEscape = false
                if character == "[" {
                    // CSI 序列：吃到第一个字母为止。
                    while let next = iterator.next() {
                        if ("a"..."z").contains(next) || ("A"..."Z").contains(next) { break }
                    }
                    continue
                }
                continue
            }
            if character == "\u{1B}" {
                pendingEscape = true
                continue
            }
            output.append(character)
        }
        return output
    }

    /// 造一个失败结果。
    private func failure(terminalID: String, task: String, reason: String) -> CAOTaskDeliveryResult {
        logger.log(
            .error,
            "task.delivery.failed",
            "任务没送达：" + reason,
            fields: ["subject": terminalID]
        )
        return CAOTaskDeliveryResult(
            terminalID: terminalID,
            taskText: task,
            framesSent: 0,
            echoed: false,
            submitted: false,
            submittedEvidence: "没有送出任何东西",
            failureReason: reason
        )
    }

    /// 把错误翻成人话。
    private func describe(_ error: Error) -> String {
        if let streamError = error as? TerminalStreamError { return streamError.description }
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
