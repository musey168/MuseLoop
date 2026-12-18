import Foundation
import MuseLoopKit

/// B8 的检查：删除 CAO session、改单个 agent 的描述。
///
/// 一律跑真实 cao-server：真建一个夹具 session、真改描述、真读回来、真删。
/// 用完把夹具删掉，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum SessionDeleteChecks {
    /// 夹具 session 的名前缀（每次跑带不同的后缀，不撞别人的）。
    static let fixtureBase = "museloop-ticket06-session-fixture"

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        let creator = CAOSessionCreator(client: client)
        let deleteClient = CAOSessionDeleteClient(client: client)
        let descriptionClient = CAOAgentDescriptionClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        // 不依赖服务端的规则先跑：归一化、长度上限、确认清单。
        runner.check("agent 描述的归一化与长度上限") {
            try checkNormalization()
        }
        runner.check("删除前的清单列得全，漏一个就是漏报后果") {
            try checkPlanShape()
        }
        runner.check("409 的语义是「session 已删、收尾推迟」，不是「没删成」") {
            try checkDeferredCleanupSemantics()
        }

        guard let serverDown else {
            runLiveChecks(
                runner,
                client: client,
                catalog: catalog,
                creator: creator,
                deleteClient: deleteClient,
                descriptionClient: descriptionClient
            )
            return
        }

        runner.skip("真建一个 session 再真删，删后列表与 terminal 都没了", serverDown)
        runner.skip("真改一次 agent 描述，读回一致", serverDown)
        runner.skip("描述改的是 terminal，不是 profile 的职责说明", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        catalog: CAOAgentCatalogClient,
        creator: CAOSessionCreator,
        deleteClient: CAOSessionDeleteClient,
        descriptionClient: CAOAgentDescriptionClient
    ) {
        // 本机装好的 provider：没有它就建不出真 session。
        var installedProvider: String?
        var providerReason: String? = nil
        do {
            installedProvider = try catalog.fetchProviders().first(where: { $0.installed })?.name
            if installedProvider == nil {
                providerReason = "本机没有装好的 provider，建不出真 session"
            }
        } catch {
            providerReason = "读 provider 清单失败：" + describe(error)
        }

        // 验收标准 1：真建一个夹具 session 再真删。
        if let providerReason {
            runner.skip("真建一个 session 再真删，删后列表与 terminal 都没了", providerReason)
            runner.skip("真改一次 agent 描述，读回一致", providerReason)
            runner.skip("描述改的是 terminal，不是 profile 的职责说明", providerReason)
            return
        }
        guard let provider = installedProvider else { return }

        runner.check("真建一个 session 再真删，删后列表与 terminal 都没了") {
            try checkDeleteSession(
                client: client,
                catalog: catalog,
                creator: creator,
                deleteClient: deleteClient,
                provider: provider
            )
        }

        runner.check("真改一次 agent 描述，读回一致") {
            try checkDescription(
                client: client,
                catalog: catalog,
                creator: creator,
                descriptionClient: descriptionClient,
                provider: provider
            )
        }

        runner.check("描述改的是 terminal，不是 profile 的职责说明") {
            try checkDescriptionScope(
                client: client,
                catalog: catalog,
                creator: creator,
                descriptionClient: descriptionClient,
                provider: provider
            )
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：真建一个夹具 session 再真删。
    ///
    /// 删前确认拦得住：确认框要用的那份清单（会没了哪些 terminal）
    /// 必须在删之前就备好，并且正好是这个 session 名下的那些。
    private static func checkDeleteSession(
        client: CAOClient,
        catalog: CAOAgentCatalogClient,
        creator: CAOSessionCreator,
        deleteClient: CAOSessionDeleteClient,
        provider: String
    ) throws {
        let fixtureName = fixtureBase + "-" + String(UUID().uuidString.prefix(8).lowercased())
        let created = try createFixtureSession(
            client: client,
            catalog: catalog,
            creator: creator,
            provider: provider,
            sessionName: fixtureName
        )
        var cleaned = false
        defer { if !cleaned { _ = try? deleteClient.deleteSession(name: created.sessionName) } }

        // 夹具真的在列表里。
        let sessions = try client.get("/sessions").jsonArray ?? []
        try require(
            sessions.contains { ($0["name"] as? String) == created.sessionName },
            "新建的 session " + created.sessionName + " 没出现在 GET /sessions 里"
        )

        // 删前的那份清单：正好是这个 session 名下的 terminal。
        let detailJSON = try client.get("/sessions/" + created.sessionName).jsonObject
        let terminals = (detailJSON?["terminals"] as? [[String: Any]] ?? []).compactMap {
            CAOTerminalSummary(json: $0, fallbackSessionName: created.sessionName)
        }
        let plan = SessionDeletePlan(sessionName: created.sessionName, terminals: terminals)
        try require(
            plan.terminalIDs.contains(created.terminalID),
            "删除前的清单里没有夹具自己的 terminal " + created.terminalID
        )
        try require(
            plan.warningText.contains("不可撤销"),
            "确认框的警告没写清不可撤销：" + plan.warningText
        )
        try require(
            plan.warningText.contains(String(terminals.count)),
            "确认框的警告没写清会没几个 terminal：" + plan.warningText
        )
        // 删前它确实在：直接按 id 查得到（后面用同一个查询证明它没了）。
        let terminalBefore = try client.get("/terminals/" + created.terminalID)
        try require(
            terminalBefore.jsonObject != nil,
            "删之前 GET /terminals/" + created.terminalID + " 没查到它"
        )
        print("      · 删除前清单：" + plan.terminalLines().joined(separator: " / "))
        print("      · 删前 GET /terminals/" + created.terminalID + " 查得到它")

        // 真删。
        let outcome = try deleteClient.deleteSession(name: created.sessionName)
        try require(outcome.isDeleted, "服务端没有确认删除：" + outcome.summary)
        print("      · " + outcome.summary)

        // 删后列表里没有它了。
        let after = try client.get("/sessions").jsonArray ?? []
        try require(
            !after.contains { ($0["name"] as? String) == created.sessionName },
            "删掉的 session " + created.sessionName + " 还在列表里"
        )

        // 它的 terminal 也没了：同一个查询，删前查得到、删后查不到。
        // 删后得到 404 正是「它没了」的证据 —— 客户端把非 2xx 抛成 CAOError，
        // 所以这里要接住 404，而不是把它当成失败。
        var terminalGone = false
        var goneReason = ""
        do {
            let terminalAfter = try client.get("/terminals/" + created.terminalID)
            // 2xx = 服务端还查得到它 = 没删掉（正文是什么不重要）。
            terminalGone = false
            goneReason = "服务端还查得到它（HTTP " + String(terminalAfter.statusCode) + "）"
        } catch let error as CAOError {
            // 404 = 这个 terminal 没了；别的状态码是真出了别的问题。
            try requireEqual(error.statusCode ?? 0, 404, "删后查 terminal 的状态码")
            terminalGone = true
            goneReason = "服务端回 404（这个 terminal 没了）"
        }
        try require(terminalGone, "terminal " + created.terminalID + " 还在：" + goneReason)
        print("      · session 与它的 terminal 都没了（" + goneReason + "）")
        cleaned = true
    }

    /// 验收标准 2：真改一次 agent 描述，读回一致。
    private static func checkDescription(
        client: CAOClient,
        catalog: CAOAgentCatalogClient,
        creator: CAOSessionCreator,
        descriptionClient: CAOAgentDescriptionClient,
        provider: String
    ) throws {
        let fixtureName = fixtureBase + "-desc-" + String(UUID().uuidString.prefix(8).lowercased())
        let created = try createFixtureSession(
            client: client,
            catalog: catalog,
            creator: creator,
            provider: provider,
            sessionName: fixtureName
        )
        defer { _ = try? CAOSessionDeleteClient(client: client).deleteSession(name: created.sessionName) }

        // 改之前的原值（夹具 terminal 的描述一般是空的，但以服务端为准）。
        let original = try readDescription(client: client, terminalID: created.terminalID)
        let text = "票 06 改描述 " + String(UUID().uuidString.prefix(6).lowercased())
        defer { _ = try? descriptionClient.updateDescription(terminalID: created.terminalID, description: original) }

        let saved = try descriptionClient.updateDescription(terminalID: created.terminalID, description: text)
        try requireEqual(saved ?? "", text, "改完服务端返回的描述")

        // 真读回来：GET /terminals/{id} 与 GET /sessions/{name} 两处都要一致。
        let readBack = try readDescription(client: client, terminalID: created.terminalID)
        try requireEqual(readBack ?? "", text, "GET /terminals/{id} 读回来的描述")
        let detailJSON = try client.get("/sessions/" + created.sessionName).jsonObject
        let rows = detailJSON?["terminals"] as? [[String: Any]] ?? []
        let fromSession = rows.first { ($0["id"] as? String) == created.terminalID }?["description"] as? String
        try requireEqual(fromSession ?? "", text, "GET /sessions/{name} 里读回来的描述")
        print("      · 描述改完读回一致：" + text)
    }

    /// 验收标准 2（续）：描述挂在 terminal 上，不是 profile 的职责说明。
    ///
    /// 改完夹具 terminal 的描述后，profile 清单里的那条说明不能跟着变。
    private static func checkDescriptionScope(
        client: CAOClient,
        catalog: CAOAgentCatalogClient,
        creator: CAOSessionCreator,
        descriptionClient: CAOAgentDescriptionClient,
        provider: String
    ) throws {
        let fixtureName = fixtureBase + "-scope-" + String(UUID().uuidString.prefix(8).lowercased())
        let created = try createFixtureSession(
            client: client,
            catalog: catalog,
            creator: creator,
            provider: provider,
            sessionName: fixtureName
        )
        defer { _ = try? CAOSessionDeleteClient(client: client).deleteSession(name: created.sessionName) }

        let profileBefore = try catalog.fetchProfiles().first { $0.name == created.agentProfile }?.description
        guard let profileBefore else {
            throw CheckFailure("清单里没有夹具用的 profile " + created.agentProfile)
        }
        let original = try readDescription(client: client, terminalID: created.terminalID)
        let text = "这一句只说这个 agent 实例 " + String(UUID().uuidString.prefix(6).lowercased())
        defer { _ = try? descriptionClient.updateDescription(terminalID: created.terminalID, description: original) }
        _ = try descriptionClient.updateDescription(terminalID: created.terminalID, description: text)

        let profileAfter = try catalog.fetchProfiles().first { $0.name == created.agentProfile }?.description
        try requireEqual(profileAfter ?? "", profileBefore, "profile 的职责说明")
        // 同一个 session 里的另一个 terminal 不该被连带改掉（描述是逐 terminal 的）。
        let detailJSON = try client.get("/sessions/" + created.sessionName).jsonObject
        let rows = detailJSON?["terminals"] as? [[String: Any]] ?? []
        try require(
            rows.allSatisfy { ($0["id"] as? String) == created.terminalID || ($0["description"] as? String) != text },
            "描述串到了别的 terminal 上"
        )
        print("      · 描述只落在 terminal 上，profile 的职责说明没变")
    }

    // MARK: - 纯规则检查（不依赖服务端）

    /// 归一化与长度上限：照服务端 utils/description.py 的规则。
    private static func checkNormalization() throws {
        // 换行变成空格，控制字符被去掉，首尾空白被去掉。
        try requireEqual(
            CAOAgentDescription.normalize("第一行\n第二行") ?? "",
            "第一行 第二行",
            "换行的处理"
        )
        try requireEqual(
            CAOAgentDescription.normalize("  前后都有空白  ") ?? "",
            "前后都有空白",
            "首尾空白"
        )
        try requireEqual(
            CAOAgentDescription.normalize("带\u{0007}控制符") ?? "",
            "带控制符",
            "控制字符"
        )
        // 空的一律当「没有描述」（服务端用 null 表示清空）。
        try require(CAOAgentDescription.normalize("   ") == nil, "纯空白应归一成 nil")
        try require(CAOAgentDescription.normalize(nil) == nil, "nil 应归一成 nil")

        // 长度上限：64 个码点。超了本地就拒（服务端也会拒）。
        let ok = String(repeating: "字", count: 64)
        try requireEqual(CAOAgentDescription.length(of: CAOAgentDescription.normalize(ok)), 64, "64 个字符的长度")
        do {
            _ = try CAOAgentDescription.normalizedOrThrow(String(repeating: "字", count: 65))
            throw CheckFailure("65 个字符却没被拒")
        } catch let error as OperationError {
            try require(error.cause.contains("65"), "超长原因里要写清多长：" + error.cause)
            try require(!error.nextStep.isEmpty, "超长要给下一步")
        }
        print("      · 归一化与 64 字上限都对")
    }

    /// 删除前的清单：terminal 一个不能少，也不能多。
    private static func checkPlanShape() throws {
        let terminals = [
            CAOTerminalSummary(
                id: "aaaaaaaa",
                sessionName: "cao-x",
                provider: "codex",
                agentProfile: "developer",
                description: "在改脚本",
                status: .processing
            ),
            CAOTerminalSummary(
                id: "bbbbbbbb",
                sessionName: "cao-x",
                provider: "codex",
                agentProfile: "reviewer"
            )
        ]
        let plan = SessionDeletePlan(sessionName: "cao-x", terminals: terminals)
        try requireEqual(plan.terminalIDs.count, 2, "清单里的 terminal 数")
        try requireEqual(plan.terminalIDs.first ?? "", "aaaaaaaa", "清单里的第一个 terminal")
        try require(plan.warningText.contains("2"), "警告里要写清会没几个")
        try require(plan.warningText.contains("不可撤销"), "警告里要写清不可撤销")
        try requireEqual(plan.terminalLines().count, 2, "逐条列出的行数")
        try require(plan.terminalLines()[0].contains("developer"), "逐条列出的第一行")
        print("      · 删除前的清单与警告文案都对")
    }

    /// 409（cleanup deferred）的说法：session 已经没了，只是收尾推迟。
    ///
    /// 服务端语义（api/main.py 的 delete 分支）：errors 非空或 session 名没进
    /// deleted 时回 409，detail 是 "cleanup deferred for session '…'; retry delete
    /// after residual Grok processes exit"。此时 tmux session 已经拆了，
    /// 剩下的只是 provider 的残留。界面必须说成「已删除，收尾推迟」，
    /// 报成「没删成」会让用户以为要重来一遍。
    private static func checkDeferredCleanupSemantics() throws {
        let reason = "cleanup deferred for session 'cao-x'; retry delete after residual Grok processes exit"
        let deferred = CAOSessionDeleteOutcome(
            sessionName: "cao-x",
            deleted: [],
            errors: [],
            cleanupDeferred: true,
            deferredReason: reason
        )
        try require(deferred.cleanupDeferred, "409 这一支要标出收尾推迟")
        try require(deferred.hasDeferredCleanup, "409 这一支属于「收尾没做完」")
        try require(deferred.isSessionGone, "409 之后 session 本身已经没了")
        try require(deferred.summary.contains("已删除"), "说法里要写清 session 已删除：" + deferred.summary)
        try require(
            deferred.summary.contains("残留收尾未完成"),
            "说法里要写清收尾没做完：" + deferred.summary
        )
        try require(
            deferred.summary.contains(reason),
            "说法里要带上服务端给的原因：" + deferred.summary
        )
        try require(
            deferred.summary.contains("稍后重试删除即可"),
            "说法里要给下一步（稍后重试）：" + deferred.summary
        )
        try require(
            !deferred.summary.contains("没有确认删除"),
            "409 不该说成「没有确认删除」：" + deferred.summary
        )

        // 正常路径（200）不受影响：确认删掉了就说删掉了。
        let ok = CAOSessionDeleteOutcome(sessionName: "cao-x", deleted: ["cao-x"], errors: [])
        try require(ok.isDeleted, "200 路径要确认删除")
        try require(ok.isSessionGone, "200 路径 session 也算没了")
        try require(!ok.cleanupDeferred, "200 路径不该标收尾推迟")
        try require(ok.summary.contains("已删除 session cao-x"), "200 路径的说法：" + ok.summary)
        print("      · 409 说成「已删除、收尾推迟」；200 路径不变")
    }

    // MARK: - 工具

    /// 建一个夹具 session。
    private static func createFixtureSession(
        client: CAOClient,
        catalog: CAOAgentCatalogClient,
        creator: CAOSessionCreator,
        provider: String,
        sessionName: String
    ) throws -> CAOCreatedSession {
        let profiles = try catalog.fetchProfiles()
        guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            throw CheckFailure("没有可用 profile")
        }
        let detail = try catalog.fetchProfileDetail(name: profile.name)
        return try creator.create(
            CAOSessionCreateRequest(
                agentProfile: profile.name,
                provider: provider,
                model: detail.model,
                sessionName: sessionName
            )
        )
    }

    /// 读一个 terminal 的描述（真读服务端）。
    private static func readDescription(client: CAOClient, terminalID: String) throws -> String? {
        let result = try client.get("/terminals/" + terminalID)
        return result.jsonObject?["description"] as? String
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
