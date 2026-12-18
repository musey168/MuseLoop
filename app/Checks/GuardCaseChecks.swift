import Foundation
import MuseLoopKit

/// 票 #48 的检查：拦事故用例（最容易「悄悄算错」的五个角落）。
///
/// 约定（与其它票一致）：
/// - 一条用例只断言业务结果，不断言实现细节；
/// - 真链路（cao-server / hc）跑真依赖，跑不了的显式 skip；
/// - 夹具自己建自己删，名字带进程号，不碰别人的东西。
///
/// 五个角落：
/// 1. 断线期间排队的输入会不会静默消失（输入投递丢失）；
/// 2. 收件箱的未读数会不会被条数上限少算（收件箱已读记账）；
/// 3. 审批拒绝里的 plan_id 会不会变成假的（审批台账与 plan_id 绑定）；
/// 4. 审批台账并发写会不会丢决定（并发竞争）；
/// 5. 模板自动挑的值会不会服务端根本不认（静默失败：挑了个看着像的值）。
enum GuardCaseChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("断线时排队没送出去的输入必须被报告，不能悄悄消失") {
            try checkQueuedInputIsReported()
        }
        runner.check("收件箱读出来的条数必须与服务端真实条数一致") {
            try checkInboxCountMatchesServer()
        }
        runner.check("审批拒绝里的计划标识必须是真的，冻结失败的计划不可批准") {
            try checkPlanIdentityIsReal()
        }
        runner.check("审批台账并发写不能丢决定") {
            try checkLedgerKeepsConcurrentDecisions()
        }
        runner.check("读不到未读数时不能报 0 条（读失败不等于没有未读）") {
            try checkUnreadFailureIsNotZero()
        }
        runner.check("模板自动挑出的配置必须真能过服务端校验") {
            try checkTemplateConfigsPassServerValidation()
        }
    }

    // MARK: - 1. 断线期间排队的输入

    /// 用户在连接还没握手成功时敲的字，连接随后断掉：这段字必须被报告为
    /// 「没送出去」（上层才能重排），不能凭空消失。
    ///
    /// 走真实链路：真的去连一个没人听的本机端口（连接必然失败），真的排队一帧。
    private static func checkQueuedInputIsReported() throws {
        let session = TerminalStreamSession(
            request: URLRequest(url: URL(string: "ws://127.0.0.1:9/terminals/00000000")!)
        )
        let reported = ReportedFrames()
        session.onSendFailure = { frame in reported.append(frame) }
        session.start()
        let text = "排队里的输入-" + String(ProcessInfo.processInfo.processIdentifier)
        session.sendInput(text)
        // 连接不会建立（端口没人听），等它自己失败。
        Thread.sleep(forTimeInterval: 0.5)
        session.close()

        try require(
            reported.contains(text),
            "连接断掉后，排队没送出去的输入没有报告给上层（用户以为字打进去了，实际没了）"
        )
        print("      · 排队里的输入在连接断掉时被报告成「没送出去」，没有静默消失")
    }

    /// 收到「没送出去」的帧的收集器（回调发生在别的线程上）。
    private final class ReportedFrames: @unchecked Sendable {
        private let lock = NSLock()
        private var frames: [String] = []

        func append(_ frame: String) {
            lock.lock()
            frames.append(frame)
            lock.unlock()
        }

        func contains(_ text: String) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return frames.contains { $0.contains(text) }
        }
    }

    // MARK: - 2. 收件箱条数

    /// 收件箱读回来的消息条数必须与服务端的真实条数一致：
    /// 不能因为客户端默认的条数上限而少算（界面上的未读角标会因此偏小）。
    ///
    /// 走真实链路：真的连真实 cao-server，真的读真实 terminal 的 inbox。
    private static func checkInboxCountMatchesServer() throws {
        let client = CAOClient.fromEnvironment()
        let snapshot = try CAOSessionListClient(client: client).fetchSnapshot()
        let inbox = CAOInboxClient(client: client)

        var mismatches: [String] = []
        var compared = 0
        for terminal in snapshot.terminals {
            // 服务端一次最多给 100 条：先看服务端到底有多少条。
            let serverMessages = try client.request(
                method: "GET",
                url: try serverSideURL(client: client, terminalID: terminal.id)
            ).jsonArray ?? []
            guard !serverMessages.isEmpty else { continue }
            if serverMessages.count >= 100 {
                // 超过服务端单次上限，本用例比不了（跳过这个 terminal）。
                continue
            }
            compared += 1
            let read = try inbox.fetchMessages(terminalID: terminal.id).count
            if read != serverMessages.count {
                mismatches.append(
                    terminal.id + "：服务端有 " + String(serverMessages.count)
                        + " 条，客户端只读到 " + String(read) + " 条"
                )
            }
        }

        try require(compared > 0, "真实 cao-server 上没有带消息的 terminal，用例没法验证")
        try require(
            mismatches.isEmpty,
            "收件箱条数与服务端对不上：" + mismatches.joined(separator: "；")
        )
        print("      · 比对了 " + String(compared) + " 个有消息的 terminal，条数与服务端一致")
    }

    /// 服务端收件箱接口的完整地址（查询参数要单独拼，不能塞进路径里）。
    private static func serverSideURL(client: CAOClient, terminalID: String) throws -> URL {
        guard var components = URLComponents(
            url: client.url(for: "/terminals/" + terminalID + "/inbox/messages"),
            resolvingAgainstBaseURL: false
        ) else {
            throw CheckFailure("拼不出收件箱接口的地址")
        }
        components.queryItems = [
            URLQueryItem(name: "limit", value: "100"),
            URLQueryItem(name: "order", value: "asc")
        ]
        guard let url = components.url else {
            throw CheckFailure("拼不出收件箱接口的地址")
        }
        return url
    }

    // MARK: - 3. plan_id 绑定

    /// 服务端冻结失败时的失败体（CAO v2.5.5 的 `_approval_refusal_detail`）：
    /// `plan_id` 存在但为 null。此时没有可批准的标识，界面不能给出一个假的。
    ///
    /// 另外验证正常形态：审批被拦下时（403）plan_id 必须原样带出来，不做改写。
    private static func checkPlanIdentityIsReal() throws {
        let frozenBody = #"{"detail":{"kind":"plan_identity_unavailable","plan_id":null,"message":"读不出计划标识"}}"#
        let frozen = CAOError.make(
            statusCode: 503,
            body: Data(frozenBody.utf8),
            location: "POST /workflows/runs"
        )
        let frozenRefusal = CAOPlanApprovalRefusal.parse(frozen)
        try require(frozenRefusal != nil, "服务端冻结失败的失败体没被认成审批拒绝")
        try requireEqual(
            frozenRefusal?.kind.rawValue ?? "",
            CAOPlanApprovalRefusal.Kind.planIdentityUnavailable.rawValue,
            "冻结失败的拒绝种类"
        )
        try require(
            frozenRefusal?.planID == nil,
            "冻结失败的计划不该有可批准的标识，实际拿到的是「" + (frozenRefusal?.planID ?? "nil") + "」"
        )
        try require(
            frozenRefusal?.isApprovable == false,
            "冻结失败的计划被判成可批准了"
        )

        // 正常形态：审批被拦下，plan_id 原样带出来。
        let planID = "plan-v2:9f1c2d3e4b5a6978"
        let requiredBody = "{\"detail\":{\"kind\":\"approval_required\",\"plan_id\":\"" + planID + "\",\"message\":\"这个计划还没被人批准过\"}}"
        let required = CAOError.make(
            statusCode: 403,
            body: Data(requiredBody.utf8),
            location: "POST /workflows/runs"
        )
        let requiredRefusal = CAOPlanApprovalRefusal.parse(required)
        try require(requiredRefusal != nil, "审批被拦下的失败体没被认成审批拒绝")
        try requireEqual(
            requiredRefusal?.planID ?? "",
            planID,
            "审批被拦下时的计划标识（原样，不改写）"
        )
        try require(requiredRefusal?.isApprovable == true, "审批被拦下的计划应该可以批准")
        print("      · 冻结失败的计划没有假标识；审批被拦下的计划标识原样带出")
    }

    // MARK: - 4. 台账并发写

    /// 审批台账并发写不能丢决定：
    /// 「拒绝过这个计划」这件事必须留下，不能因为两次写撞在一起就没了。
    ///
    /// 夹具自己建自己删（临时目录，名字带进程号）。
    private static func checkLedgerKeepsConcurrentDecisions() throws {
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-ticket48-check-" + pid, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let ledger = WorkflowApprovalLedger(
            fileURL: directory.appendingPathComponent("workflow-approvals.json")
        )

        let writers = 8
        let perWriter = 10
        let start = DispatchSemaphore(value: 0)
        let group = DispatchGroup()
        for writer in 0..<writers {
            DispatchQueue.global().async {
                start.wait()
                for index in 0..<perWriter {
                    try? ledger.record(
                        WorkflowApprovalDecision.make(
                            planID: "plan-" + String(writer) + "-" + String(index),
                            decision: .rejected,
                            workflowName: "ticket48-probe",
                            note: "并发写检查"
                        )
                    )
                }
                group.leave()
            }
            group.enter()
        }
        // 所有写者同时开始：这样它们读到的是同一份旧状态。
        for _ in 0..<writers { start.signal() }
        group.wait()

        let expected = writers * perWriter
        let actual = ledger.decisions().count
        try requireEqual(actual, expected, "并发写之后台账里的决定条数")
        print("      · " + String(writers) + " 个线程并发写了 " + String(expected) + " 条决定，一条没少")
    }

    /// 读不到未读数时不能报 0 条。
    ///
    /// 走真实链路：真的去连一个没人听的本机端口（连接必然失败）。
    /// 「读不到」与「没有未读」是两件事，报成 0 条就是静默算错。
    private static func checkUnreadFailureIsNotZero() throws {
        let deadClient = CAOClient(baseURL: URL(string: "http://127.0.0.1:9")!, timeout: 2)
        let unread = CAOInboxClient(client: deadClient).fetchUnread(
            terminalID: "00000000",
            readMessageIDs: []
        )
        try require(
            unread == .unknown,
            "读不到未读数时应该报「读不到」，实际报的是 " + String(describing: unread)
        )
        print("      · 收件箱读不到时未读数报「读不到」，没有当成 0 条")
    }

    // MARK: - 5. 模板自动取值

    /// 模板自动挑出来的示例配置必须真能过服务端校验：
    /// 挑不出来就等于这个模板装不了，不能悄悄跳过当没事。
    ///
    /// 走真实链路：真的读真实 cao-server 的模板与 schema，
    /// 真的把配置发给服务端校验（POST /agents/profiles/templates/validate）。
    ///
    /// 票 #51 第 1 条：这里用的是**探测配置**（probeConfig），
    /// 它只用来问服务端「这份 schema 收不收」，值里可能有带假账号的地址与 ARN；
    /// 这份配置不会被装进任何 profile，也不会被运行。
    /// 真正装东西的时候只装语义安全的值（见 ProfileChecks 与 ProfileSelfCheck）。
    private static func checkTemplateConfigsPassServerValidation() throws {
        let client = CAOClient.fromEnvironment()
        let store = CAOProfileStoreClient(client: client)
        let templates = try store.fetchTemplates()
        try require(!templates.isEmpty, "服务端没有读到任何模板")

        var problems: [String] = []
        for template in templates {
            let schema = try store.fetchTemplateSchema(template: template.name)
            guard let config = CAOProfileConfigFiller.probeConfig(for: schema) else {
                problems.append(template.name + "：自动挑不出能用的配置")
                continue
            }
            let result = try client.post(
                "/agents/profiles/templates/validate",
                json: ["template": template.name, "config": config]
            )
            let object = result.jsonObject ?? [:]
            let valid = (object["valid"] as? Bool) ?? false
            if !valid {
                let errors = (object["errors"] as? [String]) ?? []
                problems.append(
                    template.name + "：服务端不认这份配置"
                        + (errors.isEmpty ? "" : "（" + errors.joined(separator: "；") + "）")
                )
            }
        }
        try require(
            problems.isEmpty,
            "有 " + String(problems.count) + " 个模板的自动配置不成立：" + problems.joined(separator: "；")
        )
        print("      · " + String(templates.count) + " 个模板的探测配置都过了服务端校验（探测配置只用于验 schema，不会被安装）")
    }
}
