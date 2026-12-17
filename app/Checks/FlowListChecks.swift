import Foundation
import MuseLoopKit

/// 票 #35 的检查：flow 列表、启用、停用、立即运行。
///
/// 一律跑真实 cao-server：真建 flow、真跑一次、真删掉。
/// 夹具用完就删（flow 记录、定义文件、跑出来的 CAO session 三样都收干净），
/// 不给别人的 CAO 留垃圾，也不碰别人已有的 flow。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum FlowListChecks {
    /// 夹具名：带进程号，保证每次跑都不撞名、不依赖上一次留下的状态。
    static var fixtureName: String {
        "museloop-t35-check-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    /// 夹具用的时间表：每年 1 月 1 日零点。不会在验收期间被时间表触发。
    static let fixtureSchedule = "0 0 1 1 *"
    /// 夹具用的 profile 与 provider：reviewer + codex（本机装好的 provider）。
    static let fixtureProfile = "reviewer"
    static let fixtureProvider = "codex"
    /// 夹具的提示词：只让 agent 回一句话，不做任何别的事。
    static let fixturePrompt = "Reply with exactly: PASS"

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let flowClient = CAOFlowListClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        guard let serverDown else {
            runLiveChecks(runner, client: client, flowClient: flowClient)
            return
        }

        runner.skip("列表显示所有 flow", serverDown)
        runner.skip("能停用与启用 flow", serverDown)
        runner.skip("能立即运行 flow", serverDown)
        runner.skip("列表与 CAO 数据一致", serverDown)
        runner.skip("失败时给出原因", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        flowClient: CAOFlowListClient
    ) {
        let name = fixtureName
        var created = false
        var ranSession = false

        defer {
            // 收尾：flow 记录、定义文件、跑出来的 CAO session 三样都清掉。
            _ = try? flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)
            if ranSession {
                _ = try? client.request(method: "DELETE", url: client.url(for: "/sessions/cao-flow-" + name))
            }
        }

        // 验收标准 1：列表显示所有 flow。
        runner.check("列表显示所有 flow") {
            do {
                created = try createFixture(client: flowClient, name: name)
            } catch {
                throw CheckFailure("建 flow 夹具失败：" + describe(error))
            }
            let flows = try flowClient.fetchFlows()
            try require(
                flows.contains { $0.name == name },
                "列表里没有刚建的 flow 夹具"
            )
            for flow in flows {
                try require(!flow.name.isEmpty, "有一条 flow 缺名字")
                try require(!flow.schedule.isEmpty, "flow " + flow.name + " 缺时间表")
                try require(!flow.agentProfile.isEmpty, "flow " + flow.name + " 缺 profile")
            }
            print("      · 读到 " + String(flows.count) + " 个 flow，含刚建的夹具")
        }

        // 验收标准 2：启用与停用可用。
        runner.check("能停用与启用 flow") {
            guard created else { throw CheckFailure("夹具没建成") }
            try flowClient.disableFlow(name: name)
            let disabled = try flowClient.fetchFlow(name: name)
            try requireEqual(disabled.enabled, false, "停用后 flow 的 enabled")
            try flowClient.enableFlow(name: name)
            let enabled = try flowClient.fetchFlow(name: name)
            try requireEqual(enabled.enabled, true, "启用后 flow 的 enabled")
            print("      · 停用与启用都生效，enabled 依次为 false 与 true")
        }

        // 验收标准 3：立即运行可用（真跑一个 agent flow）。
        runner.check("能立即运行 flow") {
            guard created else { throw CheckFailure("夹具没建成") }
            let executed = try flowClient.runFlow(name: name)
            ranSession = true
            try require(executed, "CAO 说这次没真跑（executed=false）")
            let after = try flowClient.fetchFlow(name: name)
            try require(
                after.lastRun != nil,
                "跑完之后 flow 的上次运行时间还是空的"
            )
            print("      · 立即运行成功，executed=true，上次运行时间 " + (after.lastRun ?? "?"))
        }

        // 验收标准 4：与 CAO 数据一致。
        runner.check("列表与 CAO 数据一致") {
            guard created else { throw CheckFailure("夹具没建成") }
            // 直接读一次 CAO 的接口当基准，再和 App 侧读到的逐条比。
            let raw = try client.get("/flows")
            guard let rows = raw.jsonArray else {
                throw CheckFailure("CAO 的 GET /flows 没返回 JSON 数组")
            }
            let flows = try flowClient.fetchFlows()
            try requireEqual(flows.count, rows.count, "flow 条数")
            for row in rows {
                guard let name = row["name"] as? String else { continue }
                let mine = flows.first { $0.name == name }
                try require(mine != nil, "App 侧列表里没有 CAO 给的 flow " + name)
                try requireEqual(mine?.schedule ?? "", row["schedule"] as? String ?? "", "flow " + name + " 的时间表")
                try requireEqual(mine?.agentProfile ?? "", row["agent_profile"] as? String ?? "", "flow " + name + " 的 profile")
                try requireEqual(mine?.enabled ?? false, row["enabled"] as? Bool ?? false, "flow " + name + " 的启用状态")
            }
            print("      · App 侧读到 " + String(flows.count) + " 个 flow，与 CAO 接口逐条一致")
        }

        // 验收标准 5：失败时给出原因。
        runner.check("失败时给出原因") {
            let missing = name + "-not-exist"
            do {
                _ = try flowClient.disableFlow(name: missing)
                throw CheckFailure("停用一个不存在的 flow 却成功了")
            } catch let error as CAOError {
                try requireEqual(error.statusCode ?? 0, 404, "停用不存在的 flow 的状态码")
                try require(!error.detail.isEmpty, "错误没有给出原因")
                // 界面状态也必须是明确的失败态。
                let message = FlowListMessage.describe(error)
                let state = CAOFlowListState.resolve(flows: nil, errorMessage: message, isLoading: false)
                try requireEqual(state, .failed(message), "失败时的界面状态")
                print("      · 失败原因：" + error.detail)
            }
        }
    }

    // MARK: - 真实夹具

    /// 建一个 flow 夹具（真写文件、真登记）。同名先删一次，保证重建不撞名。
    private static func createFixture(client: CAOFlowListClient, name: String) throws -> Bool {
        _ = try? client.deleteFlow(name: name)
        removeDefinitionFile(name: name)
        let flow = try client.createFlow(
            name: name,
            schedule: fixtureSchedule,
            agentProfile: fixtureProfile,
            provider: fixtureProvider,
            promptTemplate: fixturePrompt
        )
        return flow.name == name
    }

    /// 删掉 flow 定义文件。
    ///
    /// CAO 的 DELETE /flows/{name} 只删数据库登记，定义文件留在磁盘上，
    /// 所以收尾时要把文件一起删掉，不给别人的 CAO 留垃圾。
    private static func removeDefinitionFile(name: String) {
        let home = ProcessInfo.processInfo.environment["CAO_HOME_DIR"]
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? (NSHomeDirectory() + "/.aws/cli-agent-orchestrator")
        let path = home + "/flows/" + name + ".flow.md"
        guard FileManager.default.fileExists(atPath: path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

/// 错误翻成人话的小工具：与界面用的是同一套规则。
enum FlowListMessage {
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
