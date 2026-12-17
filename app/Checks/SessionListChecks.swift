import Foundation
import MuseLoopKit

/// 票 #10 的检查：CAO session 与 terminal 列表。
///
/// 一律跑真实 cao-server：真实读列表、真实建一个 terminal、真实让它结束、
/// 真实删掉，不做 mock。跑不了真实依赖的用例显式 skip。
enum SessionListChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let listClient = CAOSessionListClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        // 真实建 terminal 需要调用方身份：只有跑在 CAO terminal 里才有。
        let liveContext = serverDown == nil ? liveContext() : nil

        if let serverDown {
            runner.skip("能列出真实的 CAO session 与 terminal", serverDown)
            runner.skip("每个 terminal 的状态直接来自 CAO", serverDown)
            runner.skip("刷新能看出新建的 terminal", serverDown)
            runner.skip("刷新能看出结束的 terminal", serverDown)
        } else {
            runner.check("能列出真实的 CAO session 与 terminal") {
                try checkListing(listClient)
            }
            runner.check("每个 terminal 的状态直接来自 CAO") {
                try checkStatusFromCAO(listClient, client: client)
            }
            if let liveContext {
                runner.check("刷新能看出新建的 terminal") {
                    try checkNewTerminalAppears(listClient, client: client, context: liveContext)
                }
                runner.check("刷新能看出结束的 terminal") {
                    try checkEndedTerminalAppears(listClient, client: client, context: liveContext)
                }
            } else {
                let reason = "真实建 terminal 需要 CAO_TERMINAL_ID 与 CAO_SESSION_NAME（本用例要在 CAO terminal 里跑）"
                runner.skip("刷新能看出新建的 terminal", reason)
                runner.skip("刷新能看出结束的 terminal", reason)
            }
        }

        runner.check("状态文案覆盖在干活、空闲、已完成") {
            try checkStatusLabels()
        }
        runner.check("空态有明确呈现") {
            try checkEmptyState()
        }
        runner.check("错误态有明确呈现") {
            try checkErrorState()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：列表显示每个 terminal 的原生状态（在干活、空闲、已完成）。
    /// 真实读一遍列表：session 与 terminal 都要有，terminal 要带状态。
    private static func checkListing(_ listClient: CAOSessionListClient) throws {
        let snapshot = try listClient.fetchSnapshot()
        try require(!snapshot.sessions.isEmpty, "没有读到任何 CAO session")
        try require(!snapshot.terminals.isEmpty, "没有读到任何 terminal")
        for session in snapshot.sessions {
            try require(!session.name.isEmpty, "session 缺名字")
            try require(!session.status.isEmpty, "session " + session.name + " 缺状态")
        }
        for terminal in snapshot.terminals {
            try require(!terminal.id.isEmpty, "terminal 缺 id")
            try require(!terminal.agentProfile.isEmpty, "terminal " + terminal.id + " 缺 profile")
            try require(!terminal.sessionName.isEmpty, "terminal " + terminal.id + " 缺 session 名")
        }
        // 每个 session 名下的 terminal 都要在汇总里，不能漏。
        for session in snapshot.sessions {
            let inSession = snapshot.terminals(inSession: session.name)
            try require(
                !inSession.isEmpty,
                "session " + session.name + " 下没读到 terminal"
            )
        }
        print("      · 读到 " + String(snapshot.sessions.count) + " 个 session、" + String(snapshot.terminals.count) + " 个 terminal")
        var counts: [String: Int] = [:]
        for terminal in snapshot.terminals {
            let label = terminal.status.displayName
            counts[label] = (counts[label] ?? 0) + 1
        }
        let summary = counts.keys.sorted().map { $0 + " " + String(counts[$0] ?? 0) }.joined(separator: "、")
        print("      · 状态分布：" + summary)
    }

    /// 验收标准 2：状态来自 CAO（源自 herdr-core 原生状态），不解析屏幕内容。
    /// 做法：把我们解析出来的状态跟 CAO 接口原文的状态逐条比对，必须一模一样。
    private static func checkStatusFromCAO(_ listClient: CAOSessionListClient, client: CAOClient) throws {
        let snapshot = try listClient.fetchSnapshot()
        var compared = 0
        for session in snapshot.sessions {
            let raw = try client.get("/sessions/" + session.name)
            guard let object = raw.jsonObject,
                  let rows = object["terminals"] as? [[String: Any]] else {
                throw CheckFailure("GET /sessions/" + session.name + " 里没有 terminals")
            }
            for row in rows {
                guard let id = row["id"] as? String else { continue }
                let rawStatus = row["status"] as? String
                guard let terminal = snapshot.terminals.first(where: { $0.id == id }) else {
                    throw CheckFailure("列表里少了 terminal " + id)
                }
                let expected = CAOTerminalStatus(raw: rawStatus)
                try requireEqual(
                    terminal.status,
                    expected,
                    "terminal " + id + " 的状态跟 CAO 给的不一致"
                )
                compared += 1
            }
        }
        try require(compared > 0, "一条状态都没比对上")
        print("      · 逐条比对了 " + String(compared) + " 个 terminal 的状态，全部与 CAO 原文一致")
    }

    /// 验收标准 3：新建的 terminal 能刷新出来。
    /// 真实建一个 terminal（defer_init，不等 provider 初始化），刷新后必须出现，
    /// 收尾时真实删掉。
    private static func checkNewTerminalAppears(
        _ listClient: CAOSessionListClient,
        client: CAOClient,
        context: LiveContext
    ) throws {
        let terminalID = try createTerminal(context: context, client: client, description: "museloop-ticket10-new")
        defer { cleanup(terminalID: terminalID, client: client) }

        let after = try listClient.fetchSnapshot()
        try require(
            after.terminals.contains { $0.id == terminalID },
            "新建的 terminal " + terminalID + " 没在刷新后的列表里"
        )
        print("      · 新建的 terminal " + terminalID + " 刷新后出现在列表里")
    }

    /// 验收标准 3（续）：结束的 terminal 能刷新出来，状态变成已完成。
    /// 真实建一个 terminal，等它进入空闲，然后真实让它退出，
    /// 刷新后它的原生状态必须变成已完成。
    private static func checkEndedTerminalAppears(
        _ listClient: CAOSessionListClient,
        client: CAOClient,
        context: LiveContext
    ) throws {
        let terminalID = try createTerminal(context: context, client: client, description: "museloop-ticket10-ended")
        defer { cleanup(terminalID: terminalID, client: client) }

        // 等它真的起来（原生状态从 processing 走到 idle）。
        let idle = try waitForStatus(
            terminalID: terminalID,
            listClient: listClient,
            wanted: [.idle],
            timeout: 90
        )
        try require(idle == .idle, "terminal " + terminalID + " 没进入空闲状态，当前是 " + idle.displayName)

        // 真实结束它：POST /terminals/{id}/exit。
        _ = try client.request(method: "POST", url: client.url(for: "/terminals/" + terminalID + "/exit"))

        let completed = try waitForStatus(
            terminalID: terminalID,
            listClient: listClient,
            wanted: [.completed],
            timeout: 90
        )
        try requireEqual(completed, .completed, "结束的 terminal 的原生状态")
        print("      · 结束的 terminal " + terminalID + " 刷新后状态是「已完成」")
    }

    /// 验收标准 4：状态文案覆盖在干活、空闲、已完成（以及其余已知状态）。
    private static func checkStatusLabels() throws {
        try requireEqual(CAOTerminalStatus.processing.displayName, "在干活", "在干活的文案")
        try requireEqual(CAOTerminalStatus.idle.displayName, "空闲", "空闲的文案")
        try requireEqual(CAOTerminalStatus.completed.displayName, "已完成", "已完成的文案")
        try requireEqual(CAOTerminalStatus.waitingUserAnswer.displayName, "等回答", "等回答的文案")
        try requireEqual(CAOTerminalStatus.error.displayName, "出错", "出错的文案")
        try requireEqual(CAOTerminalStatus.unknown.displayName, "未知", "未知的文案")
        // CAO 给的原始值必须一一对上，认不出的值落到未知，不猜。
        try requireEqual(CAOTerminalStatus(raw: "processing"), .processing, "原始值 processing")
        try requireEqual(CAOTerminalStatus(raw: "idle"), .idle, "原始值 idle")
        try requireEqual(CAOTerminalStatus(raw: "completed"), .completed, "原始值 completed")
        try requireEqual(CAOTerminalStatus(raw: "waiting_user_answer"), .waitingUserAnswer, "原始值 waiting_user_answer")
        try requireEqual(CAOTerminalStatus(raw: "error"), .error, "原始值 error")
        try requireEqual(CAOTerminalStatus(raw: nil), .unknown, "原始值缺失")
        try requireEqual(CAOTerminalStatus(raw: "whatever"), .unknown, "认不出的原始值")
        print("      · 状态文案与取值都对得上")
    }

    /// 验收标准 4：空态明确呈现。
    private static func checkEmptyState() throws {
        let empty = CAOSessionListSnapshot(sessions: [], terminals: [])
        let state = CAOSessionListState.resolve(snapshot: empty, errorMessage: nil, isLoading: false)
        try requireEqual(state, .empty, "空快照的界面状态")
        print("      · 空态是明确的 .empty，不是空白")
    }

    /// 验收标准 4：错误态明确呈现，带上错在哪与下一步。
    private static func checkErrorState() throws {
        // 指向一个没人听的端口：真实连不上，错误必须带齐说明。
        let port = try NetProbe.findFreePort()
        let client = CAOClient(baseURL: URL(string: "http://127.0.0.1:" + String(port))!, timeout: 3)
        let listClient = CAOSessionListClient(client: client)
        do {
            _ = try listClient.fetchSnapshot()
            throw CheckFailure("连不上的端口却读出了列表")
        } catch {
            let message = SessionListMessage.describe(error)
            try require(!message.isEmpty, "错误说明是空的")
            try require(message.contains("下一步"), "错误说明里没有下一步：" + message)
            let state = CAOSessionListState.resolve(snapshot: nil, errorMessage: message, isLoading: false)
            try requireEqual(state, .failed(message), "读失败时的界面状态")
            print("      · 错误态是明确的 .failed：" + message)
        }
    }

    // MARK: - 真实依赖的操作

    /// 真实建一个 terminal 需要调用方身份（caller_id）：只有跑在 CAO terminal 里才有。
    private struct LiveContext {
        let sessionName: String
        let terminalID: String
        let workingDirectory: String
    }

    /// 取真实运行环境；不在 CAO terminal 里就没有。
    private static func liveContext() -> LiveContext? {
        let environment = ProcessInfo.processInfo.environment
        guard let sessionName = environment["CAO_SESSION_NAME"], !sessionName.isEmpty,
              let callerID = environment["CAO_TERMINAL_ID"], !callerID.isEmpty else {
            return nil
        }
        return LiveContext(
            sessionName: sessionName,
            terminalID: callerID,
            workingDirectory: FileManager.default.currentDirectoryPath
        )
    }

    /// 真实建一个 terminal。defer_init=true：不等 provider 初始化，先把记录建出来。
    private static func createTerminal(context: LiveContext, client: CAOClient, description: String) throws -> String {
        var components = URLComponents(
            url: client.url(for: "/sessions/" + context.sessionName + "/terminals"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "agent_profile", value: "developer"),
            URLQueryItem(name: "provider", value: "codex"),
            URLQueryItem(name: "defer_init", value: "true"),
            URLQueryItem(name: "caller_id", value: context.terminalID),
            URLQueryItem(name: "working_directory", value: context.workingDirectory)
        ]
        guard let url = components?.url else {
            throw CheckFailure("建 terminal 的地址拼不出来")
        }
        let result = try client.request(
            method: "POST",
            url: url,
            json: ["description": description]
        )
        guard let object = result.jsonObject,
              let id = object["id"] as? String,
              !id.isEmpty else {
            throw CheckFailure("建 terminal 没有返回 id：" + String(result.text.prefix(200)))
        }
        return id
    }

    /// 轮询列表，等某个 terminal 的原生状态变成想要的状态。
    private static func waitForStatus(
        terminalID: String,
        listClient: CAOSessionListClient,
        wanted: Set<CAOTerminalStatus>,
        timeout: TimeInterval
    ) throws -> CAOTerminalStatus {
        let deadline = Date().addingTimeInterval(timeout)
        var last: CAOTerminalStatus = .unknown
        while Date() < deadline {
            let snapshot = try listClient.fetchSnapshot()
            if let terminal = snapshot.terminals.first(where: { $0.id == terminalID }) {
                last = terminal.status
                if wanted.contains(last) { return last }
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return last
    }

    /// 收尾：把真实建的 terminal 删掉，不给别人的 session 留垃圾。
    private static func cleanup(terminalID: String, client: CAOClient) {
        var components = URLComponents(
            url: client.url(for: "/terminals/" + terminalID),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "keep_if_enabled", value: "false")]
        guard let url = components?.url else { return }
        _ = try? client.request(method: "DELETE", url: url)
    }
}

/// 错误翻成人话的小工具：与界面用的是同一套规则。
enum SessionListMessage {
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

