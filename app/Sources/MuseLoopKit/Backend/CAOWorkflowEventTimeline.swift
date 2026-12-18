import Foundation

/// 一次运行里的一个事件（CAO 的 EventRow）。
///
/// `seq` 是这次运行的全局序号，也是唯一的排序依据：
/// CAO 保证事件按 seq 递增落库，界面就按 seq 排，不按时间戳排
///（时间戳只用来显示，机器时钟不可信）。
public struct CAOWorkflowEvent: Equatable, Sendable, Identifiable {
    /// 所属运行标识。
    public let runID: String
    /// 本次运行内的序号（从 1 开始）。
    public let seq: Int
    /// 事件类型原文（例如 run.started / step.completed）。
    public let eventType: String
    /// 事件结构版本。
    public let eventSchemaVersion: Int
    /// 发生时间（ISO-8601 原文）。
    public let ts: String
    /// 关联的步骤标识。运行级事件没有。
    public let stepID: String?
    /// 第几次尝试。
    public let attempt: Int?
    /// 事件带的状态。
    public let state: String?
    /// 这一步跑了多久（毫秒）。
    public let elapsedMs: Int?
    /// 用的 provider。
    public let provider: String?
    /// 用的 agent profile。
    public let agentProfile: String?
    /// 关联的 terminal。
    public let terminalID: String?
    /// 事件发生那一刻在终端输出里的字节窗口起点。
    ///
    /// 服务端今天还没有填这两个字段（实测一直是 null），
    /// 但字段已经在事件表里（workflow_journal 的 terminal_offset_start /
    /// terminal_offset_len）。这里照样解析：CAO 一填上，
    /// 界面这一支就能直接接上，不用再改协议。
    public let terminalOffsetStart: Int?
    /// 事件发生那一刻在终端输出里的字节窗口长度。
    public let terminalOffsetLen: Int?
    /// 失败种类。
    public let errorKind: String?
    /// 原因原文。
    public let reason: String?
    /// 校验结论。
    public let validationResult: String?
    /// 产物引用。
    public let outputRef: String?

    /// 事件序号就是它的标识（一次运行内唯一）。
    public var id: Int { seq }

    public init(
        runID: String,
        seq: Int,
        eventType: String,
        eventSchemaVersion: Int = 1,
        ts: String = "",
        stepID: String? = nil,
        attempt: Int? = nil,
        state: String? = nil,
        elapsedMs: Int? = nil,
        provider: String? = nil,
        agentProfile: String? = nil,
        terminalID: String? = nil,
        terminalOffsetStart: Int? = nil,
        terminalOffsetLen: Int? = nil,
        errorKind: String? = nil,
        reason: String? = nil,
        validationResult: String? = nil,
        outputRef: String? = nil
    ) {
        self.runID = runID
        self.seq = seq
        self.eventType = eventType
        self.eventSchemaVersion = eventSchemaVersion
        self.ts = ts
        self.stepID = stepID
        self.attempt = attempt
        self.state = state
        self.elapsedMs = elapsedMs
        self.provider = provider
        self.agentProfile = agentProfile
        self.terminalID = terminalID
        self.terminalOffsetStart = terminalOffsetStart
        self.terminalOffsetLen = terminalOffsetLen
        self.errorKind = errorKind
        self.reason = reason
        self.validationResult = validationResult
        self.outputRef = outputRef
    }

    /// 从服务端的一行事件 JSON 解析。缺 seq 或缺事件类型的不算事件。
    public init?(json: [String: Any]) {
        guard let seq = jsonIntValue(json["seq"]), seq > 0 else { return nil }
        let eventType = json["event_type"] as? String ?? ""
        guard !eventType.isEmpty else { return nil }
        self.init(
            runID: json["run_id"] as? String ?? "",
            seq: seq,
            eventType: eventType,
            eventSchemaVersion: jsonIntValue(json["event_schema_version"]) ?? 1,
            ts: json["ts"] as? String ?? "",
            stepID: json["step_id"] as? String,
            attempt: jsonIntValue(json["attempt"]),
            state: json["state"] as? String,
            elapsedMs: jsonIntValue(json["elapsed_ms"]),
            provider: json["provider"] as? String,
            agentProfile: json["agent_profile"] as? String,
            terminalID: json["terminal_id"] as? String,
            terminalOffsetStart: jsonIntValue(json["terminal_offset_start"]),
            terminalOffsetLen: jsonIntValue(json["terminal_offset_len"]),
            errorKind: json["error_kind"] as? String,
            reason: json["reason"] as? String,
            validationResult: json["validation_result"] as? String,
            outputRef: json["output_ref"] as? String
        )
    }

    /// 事件类型的中文标签。认不出的原值按原文显示，不猜。
    public var typeDisplayName: String {
        switch eventType {
        case "run.started": return "运行开始"
        case "run.completed": return "运行完成"
        case "run.failed": return "运行失败"
        case "run.cancelled": return "运行取消"
        case "step.started": return "步骤开始"
        case "step.completed": return "步骤完成"
        case "step.failed": return "步骤失败"
        case "step.skipped": return "步骤跳过"
        case "step.reprompted": return "步骤被追问"
        case "step.attempt.started": return "尝试开始"
        case "step.attempt.completed": return "尝试完成"
        case "step.attempt.failed": return "尝试失败"
        case "step.output.received": return "收到输出"
        case "terminal.created": return "终端创建"
        case "terminal.killed": return "终端结束"
        default: return eventType
        }
    }

    /// 显示用的时间：ISO-8601 原文去掉秒后面的零头（前端自己排版，这里给原文）。
    public var timeText: String {
        ts.isEmpty ? "—" : ts
    }

    /// 耗时显示（毫秒转成一句话）。服务端没记就是 nil。
    public var elapsedText: String? {
        guard let elapsedMs else { return nil }
        return String(elapsedMs) + " 毫秒"
    }

    /// 这一条是不是失败类事件（用于配色）。
    public var isFailure: Bool {
        eventType.hasSuffix(".failed") || (errorKind?.isEmpty == false)
    }

    /// 这条事件带不带「那一刻的字节窗口」。
    ///
    /// 与 CAO Web UI 2.5.5 的 hasTerminalOffsets 一个口径：
    /// 三个字段（terminal_id、offset 起点、offset 长度）都在才算。
    public var hasTerminalOffsets: Bool {
        guard let terminalID, !terminalID.isEmpty else { return false }
        guard terminalOffsetStart != nil, terminalOffsetLen != nil else { return false }
        return true
    }
}

/// 服务端声明的事件序列缺口（CAO 的 GapMarker）。
///
/// 缺口是服务端给的数据：CAO 在读事件时发现序号中间少了几条，
/// 就把这个洞原样声明出来。客户端不许拿序号自己推算缺口——
/// 「什么都没发生」和「有事件丢了」是两回事，只有服务端知道是哪种。
public struct CAOWorkflowEventGap: Equatable, Sendable, Identifiable {
    /// 缺口之前的最后一个序号。
    public let afterSeq: Int
    /// 缺口之后的第一个序号。
    public let beforeSeq: Int
    /// 缺了几条事件。
    public let missingCount: Int
    /// 服务端给的原因原文。
    public let reason: String

    public init(afterSeq: Int, beforeSeq: Int, missingCount: Int, reason: String) {
        self.afterSeq = afterSeq
        self.beforeSeq = beforeSeq
        self.missingCount = missingCount
        self.reason = reason
    }

    /// 从服务端声明的缺口 JSON 解析。缺关键字段就不算缺口。
    public init?(json: [String: Any]) {
        guard let afterSeq = jsonIntValue(json["after_seq"]),
              let beforeSeq = jsonIntValue(json["before_seq"]),
              let missingCount = jsonIntValue(json["missing_count"]) else {
            return nil
        }
        self.init(
            afterSeq: afterSeq,
            beforeSeq: beforeSeq,
            missingCount: missingCount,
            reason: json["reason"] as? String ?? ""
        )
    }

    /// 标识：一段缺口区间加原因，唯一。
    public var id: String {
        "gap-" + String(afterSeq) + "-" + String(beforeSeq) + "-" + reason
    }

    /// 界面上的说明：缺几条、在哪一段、为什么。
    public var displayText: String {
        let head = "缺少 " + String(missingCount) + " 条事件（序号 "
            + String(afterSeq) + " → " + String(beforeSeq) + "）"
        if reason.isEmpty { return head }
        return head + "：" + reason
    }
}

/// 时间线上的一格：要么是一个事件，要么是服务端声明的一个缺口。
public enum CAOWorkflowTimelineEntry: Equatable, Sendable, Identifiable {
    case event(CAOWorkflowEvent)
    case gap(CAOWorkflowEventGap)

    /// 标识：事件用序号，缺口用缺口自己的标识。
    public var id: String {
        switch self {
        case .event(let event): return "event-" + String(event.seq)
        case .gap(let gap): return gap.id
        }
    }

    /// 这一格是不是缺口。
    public var isGap: Bool {
        if case .gap = self { return true }
        return false
    }
}

/// 一次运行的事件时间线（界面直接按 `entries` 画）。
public struct CAOWorkflowEventTimeline: Equatable, Sendable {
    /// 按 seq 排好序的事件。
    public let events: [CAOWorkflowEvent]
    /// 服务端声明的缺口。
    public let gaps: [CAOWorkflowEventGap]
    /// 服务端给的重连游标（本页最大 seq）。
    public let nextAfterSeq: Int?
    /// 排好序的时间线条目：事件与缺口按位置交错。
    public let entries: [CAOWorkflowTimelineEntry]

    public init(
        events: [CAOWorkflowEvent] = [],
        gaps: [CAOWorkflowEventGap] = [],
        nextAfterSeq: Int? = nil
    ) {
        self.events = events.sorted { $0.seq < $1.seq }
        self.gaps = gaps.sorted { $0.beforeSeq != $1.beforeSeq ? $0.beforeSeq < $1.beforeSeq : $0.afterSeq < $1.afterSeq }
        self.nextAfterSeq = nextAfterSeq
        self.entries = CAOWorkflowEventTimeline.interleave(events: self.events, gaps: self.gaps)
    }

    /// 把缺口摆到它该在的位置。
    ///
    /// 规则和服务端 SSE 的排法一致：
    /// - 缺口如果在两条事件中间（`before_seq` 就是某条事件的 seq），就画在那条事件前面；
    /// - 对不上任何事件的缺口（例如运行结束时服务端声明的尾部缺口）排在最后。
    ///
    /// 缺口的位置完全由服务端给的字段决定，不由序号差推算。
    public static func interleave(
        events: [CAOWorkflowEvent],
        gaps: [CAOWorkflowEventGap]
    ) -> [CAOWorkflowTimelineEntry] {
        var pending: [Int: [CAOWorkflowEventGap]] = [:]
        for gap in gaps {
            pending[gap.beforeSeq, default: []].append(gap)
        }
        var entries: [CAOWorkflowTimelineEntry] = []
        for event in events {
            if let matched = pending.removeValue(forKey: event.seq) {
                for gap in matched.sorted(by: { $0.afterSeq < $1.afterSeq }) {
                    entries.append(.gap(gap))
                }
            }
            entries.append(.event(event))
        }
        // 对不上任何事件的缺口（尾部缺口）按 before_seq 排在最后。
        let remaining = pending.values.flatMap { $0 }.sorted {
            $0.beforeSeq != $1.beforeSeq ? $0.beforeSeq < $1.beforeSeq : $0.afterSeq < $1.afterSeq
        }
        for gap in remaining {
            entries.append(.gap(gap))
        }
        return entries
    }

    /// 最大的事件序号（没有事件时 nil）。
    public var maxSeq: Int? {
        events.last?.seq
    }

    /// 有没有缺口。
    public var hasGaps: Bool {
        !gaps.isEmpty
    }

    /// 缺口的个数。
    public var gapCount: Int {
        gaps.count
    }
}

/// 读一次运行的事件时间线：GET /workflows/runs/{run_id}/events。
///
/// 两个形态都在服务端同一条路由上：
/// - 批量读（普通 Accept）：一次性拿到 `{events, gaps, next_after_seq}`；
/// - 跟随读（Accept: text/event-stream）：服务端逐帧推，帧里带缺口声明。
///
/// 所有 HTTP 都走 CAOTransport 这一个出口（CAOClient 内部转交）。
public struct CAOWorkflowEventTimelineClient {
    /// 底层 CAO 客户端。
    public let client: CAOClient
    /// 跟随读的最长等待秒数（服务端在运行进入终态时自己关闭流）。
    public let streamTimeout: TimeInterval

    public init(client: CAOClient = CAOClient.fromEnvironment(), streamTimeout: TimeInterval = 900) {
        self.client = client
        self.streamTimeout = streamTimeout
    }

    // MARK: - 批量读

    /// 批量读一次时间线。`afterSeq` 是重放游标：只取 seq 大于它的部分。
    public func fetchTimeline(runID: String, afterSeq: Int? = nil) throws -> CAOWorkflowEventTimeline {
        let url = try eventsURL(runID: runID, afterSeq: afterSeq, stream: false)
        let result = try client.request(method: "GET", url: url)
        guard let object = result.jsonObject else {
            throw OperationError(
                location: "CAO 事件时间线 GET " + url.absoluteString,
                usage: "GET /workflows/runs/{run_id}/events 返回 {events:[...], gaps:[...], next_after_seq}",
                nextStep: "确认 cao-server 正常，再点刷新重试",
                cause: "响应正文不是 JSON 对象：" + String(result.text.prefix(200))
            )
        }
        let events = (object["events"] as? [[String: Any]] ?? []).compactMap { CAOWorkflowEvent(json: $0) }
        let gaps = (object["gaps"] as? [[String: Any]] ?? []).compactMap { CAOWorkflowEventGap(json: $0) }
        let nextAfterSeq = jsonIntValue(object["next_after_seq"])
        return CAOWorkflowEventTimeline(events: events, gaps: gaps, nextAfterSeq: nextAfterSeq)
    }

    // MARK: - 跟随读（SSE）

    /// 跟随一次运行的事件流。
    ///
    /// 服务端逐帧推：
    /// - 事件帧的 `data` 是完整的一行事件，`id:` 是它的 seq；
    /// - 缺口帧的 `event:` 是 `gap`，`data` 是 {after_seq, before_seq, missing_count, reason}，
    ///   服务端声明的缺口原样回调，不在这里推算。
    ///
    /// 流在运行进入终态时由服务端关闭。断了由调用方带着游标重连。
    public func follow(
        runID: String,
        afterSeq: Int? = nil,
        onEvent: @escaping (CAOWorkflowEvent) -> Void,
        onGap: @escaping (CAOWorkflowEventGap) -> Void
    ) throws {
        let url = try eventsURL(runID: runID, afterSeq: afterSeq, stream: true)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let token = client.token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }

        var parser = CAOSSEParser()
        var absent = false

        // 一帧怎么处置：事件帧回调 onEvent，服务端声明的缺口帧回调 onGap。
        func handle(_ frame: CAOSSEFrame) {
            switch frame.event {
            case "gap":
                if let object = frame.dataObject,
                   let gap = CAOWorkflowEventGap(json: object) {
                    onGap(gap)
                }
            case "run_absent":
                absent = true
            default:
                if let object = frame.dataObject,
                   let event = CAOWorkflowEvent(json: object) {
                    onEvent(event)
                }
            }
        }

        try CAOTransport.streamLines(
            request,
            timeout: streamTimeout,
            usage: "GET /workflows/runs/{run_id}/events 带 Accept: text/event-stream 会返回事件流",
            nextStep: "确认 cao-server 在跑，再重试跟随事件流",
            onLine: { line in
                for frame in parser.consume(line: line) {
                    handle(frame)
                }
            },
            onEnd: {
                // 流结束：把最后一帧收掉（服务端最后一行之后没有分帧信号）。
                if let last = parser.flush() {
                    handle(last)
                }
            }
        )
        if absent {
            throw CAOWorkflowEventTimelineError.runAbsent(runID: runID)
        }
    }

    // MARK: - 内部实现

    /// 事件路由的地址。查询参数用 URLComponents 拼，避免手拼出坏地址。
    private func eventsURL(runID: String, afterSeq: Int?, stream: Bool) throws -> URL {
        let id = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            throw OperationError(
                location: "CAO 事件时间线 GET /workflows/runs/{run_id}/events",
                usage: "事件路由需要一个运行标识",
                nextStep: "在运行列表里点某个运行再试",
                cause: "没有选中运行"
            )
        }
        guard let encoded = id.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) else {
            throw OperationError(
                location: "CAO 事件时间线 GET /workflows/runs/{run_id}/events",
                usage: "运行标识只含字母数字与 -._~",
                nextStep: "换一个运行再试",
                cause: "运行标识编不出合法地址：" + id
            )
        }
        guard var components = URLComponents(
            url: client.url(for: "/workflows/runs/" + encoded + "/events"),
            resolvingAgainstBaseURL: false
        ) else {
            throw OperationError(
                location: "CAO 事件时间线 GET /workflows/runs/{run_id}/events",
                usage: "运行标识要能编成合法地址",
                nextStep: "换一个运行再试",
                cause: "事件路由地址拼不出来：" + id
            )
        }
        var items: [URLQueryItem] = []
        if let afterSeq {
            items.append(URLQueryItem(name: "after_seq", value: String(afterSeq)))
        }
        if stream {
            items.append(URLQueryItem(name: "stream", value: "true"))
        }
        if !items.isEmpty {
            components.queryItems = items
        }
        guard let url = components.url else {
            throw OperationError(
                location: "CAO 事件时间线 GET /workflows/runs/{run_id}/events",
                usage: "运行标识与游标要能编成合法地址",
                nextStep: "换一个运行再试",
                cause: "事件路由地址拼不出来：" + id
            )
        }
        return url
    }
}

/// 事件流里出现的、服务端明确说「这个运行不存在」的帧。
public enum CAOWorkflowEventTimelineError: Error, CustomStringConvertible {
    case runAbsent(runID: String)

    public var description: String {
        switch self {
        case .runAbsent(let runID):
            return "CAO 说运行 " + runID + " 不存在（可能已被删掉或被保留策略清掉）"
        }
    }
}

/// SSE 帧解析：按帧的字段顺序拼帧。
///
/// 服务端的帧格式是固定的（见 CAO 的 _event_sse_frame）：
/// 事件帧是 event: <类型> + data: <整行事件 JSON> + id: <seq>，
/// 缺口帧是 event: gap + data: <缺口 JSON>，不带 id:（缺口不占序号）。
///
/// 注意：不能靠空行分帧——Foundation 的 URLSession.AsyncBytes.lines
/// 会把空行丢掉，收不到分帧信号。这里改成「见到下一个 event: 就是上一帧收尾」，
/// 最后一帧在流结束时由 flush() 收尾。
struct CAOSSEParser {
    private var event: String?
    private var dataLines: [String] = []
    private var id: String?

    /// 吃掉一行，返回这一行凑齐的帧。
    mutating func consume(line: String) -> [CAOSSEFrame] {
        var frames: [CAOSSEFrame] = []
        if line.hasPrefix("event:") {
            // 新的一帧开始：上一帧（如果有）先收尾。
            if let pending = takePending() {
                frames.append(pending)
            }
            event = value(of: line, prefix: "event:")
        } else if line.hasPrefix("data:") {
            dataLines.append(value(of: line, prefix: "data:"))
        } else if line.hasPrefix("id:") {
            id = value(of: line, prefix: "id:")
        }
        // 注释行（以 : 开头）与未知字段：服务端协议里没有，忽略。
        return frames
    }

    /// 流结束时收尾：把还没收掉的最后一帧算出来。
    mutating func flush() -> CAOSSEFrame? {
        takePending()
    }

    /// 取出攒着的这一帧，并清空攒着的东西。
    private mutating func takePending() -> CAOSSEFrame? {
        guard event != nil || !dataLines.isEmpty else { return nil }
        let frame = CAOSSEFrame(
            event: event,
            data: dataLines.joined(separator: String(UnicodeScalar(10))),
            id: id
        )
        event = nil
        dataLines = []
        id = nil
        return frame
    }

    /// 去掉字段前缀与首尾空白。
    private func value(of line: String, prefix: String) -> String {
        String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }
}
/// 一个 SSE 帧。
struct CAOSSEFrame {
    /// 帧的事件名（事件帧是事件类型，缺口帧是 "gap"）。
    let event: String?
    /// 帧的数据正文（原文）。
    let data: String
    /// 帧的 id（事件帧是 seq；缺口帧没有）。
    let id: String?

    /// 数据正文解析成 JSON 对象。解析不了返回 nil。
    var dataObject: [String: Any]? {
        guard !data.isEmpty else { return nil }
        guard let parsed = try? JSONSerialization.jsonObject(with: Data(data.utf8)) else { return nil }
        return parsed as? [String: Any]
    }
}

// 里面只有一个不可变的 CAOClient，可以跨线程用。
extension CAOWorkflowEventTimelineClient: @unchecked Sendable {}

/// JSON 里的整数（CAO 可能给 Int，也可能给 Double）。没有就是 nil。
private func jsonIntValue(_ value: Any?) -> Int? {
    if value == nil || value is NSNull { return nil }
    if let int = value as? Int { return int }
    if let double = value as? Double { return Int(double) }
    if let number = value as? NSNumber { return number.intValue }
    return nil
}
