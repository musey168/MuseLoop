import Foundation
import MuseLoopKit

/// 票 #52 的 B4 与 B11（flow 部分）的检查：新建、删除、cron 预设与过滤。
///
/// 一律跑真实 cao-server：真建 flow、真删掉，夹具用完就删干净
/// （flow 登记与定义文件两样都收掉），不给别人的 CAO 留垃圾。
/// cao-server 不在场时显式 SKIP，不做 mock。
enum FlowCreateDeleteChecks {
    /// 夹具名的随机后缀：别的进程不会撞名。
    private static let runToken = UUID().uuidString.prefix(8).lowercased()

    /// 夹具名。
    static func fixtureName(_ suffix: String) -> String {
        "museloop-t52-flow-" + suffix + "-" + String(runToken)
    }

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

        runner.skip("能新建 flow（真建真删）", serverDown)
        runner.skip("cron 预设下拉的取值与 CAO 行为一致", serverDown)
        runner.skip("删除 flow 会停掉定时任务", serverDown)
        runner.skip("provider 留空时按 CAO 的做法不传这个键", serverDown)
        runner.skip("flow 名按 CAO 的规则校验长度", serverDown)
        runner.skip("flow 名按 CAO 的规则只认 ASCII", serverDown)
        runner.skip("过滤不破坏现有列表", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        flowClient: CAOFlowListClient
    ) {
        var created: [String] = []

        defer {
            // 收尾：flow 登记与定义文件都删掉。
            for name in created {
                _ = try? flowClient.deleteFlow(name: name)
                removeDefinitionFile(name: name)
            }
        }

        // 验收标准 1：能新建 flow（真建真删）。
        runner.check("能新建 flow（真建真删）") {
            let name = fixtureName("create")
            created.append(name)
            _ = try? flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)

            let flow = try flowClient.createFlow(
                name: name,
                schedule: "0 * * * *",
                agentProfile: "reviewer",
                provider: "codex",
                promptTemplate: "Reply with exactly: PASS"
            )
            try requireEqual(flow.name, name, "新建回来的 flow 名")
            try requireEqual(flow.schedule, "0 * * * *", "新建回来的时间表")

            let listed = try flowClient.fetchFlows()
            try require(
                listed.contains { $0.name == name },
                "列表里没有刚建的 flow"
            )

            // 真删：删完列表里就没有它了。
            try flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)
            let after = try flowClient.fetchFlows()
            try require(
                !after.contains { $0.name == name },
                "flow 删掉后还在列表里"
            )
            print("      · 新建了 " + name + "，真删之后列表里没有它了")
        }

        // 验收标准 2：cron 预设下拉的取值与 CAO 行为一致。
        runner.check("cron 预设下拉的取值与 CAO 行为一致") {
            for (index, preset) in CAOFlowSchedulePresets.all.enumerated() {
                let name = fixtureName("preset" + String(index))
                created.append(name)
                _ = try? flowClient.deleteFlow(name: name)
                removeDefinitionFile(name: name)

                let flow = try flowClient.createFlow(
                    name: name,
                    schedule: preset.cron,
                    agentProfile: "reviewer",
                    provider: "codex",
                    promptTemplate: "Reply with exactly: PASS"
                )
                try requireEqual(flow.schedule, preset.cron, "预设「" + preset.label + "」的时间表")
                // CAO 认了这个表达式：它算出了下次运行时间。
                try require(
                    flow.nextRun != nil,
                    "CAO 没有给预设「" + preset.label + "」算出下次运行时间"
                )
                // 再读一次，确认服务端存的就是这个表达式（不是被改写过的）。
                let reread = try flowClient.fetchFlow(name: name)
                try requireEqual(reread.schedule, preset.cron, "服务端存的时间表")
                try flowClient.deleteFlow(name: name)
                removeDefinitionFile(name: name)
            }
            print("      · " + String(CAOFlowSchedulePresets.all.count) + " 个预设 CAO 全认，时间表原样存下")
        }

        // 验收标准 3：删除 flow 会停掉定时任务。
        runner.check("删除 flow 会停掉定时任务") {
            let name = fixtureName("delete")
            created.append(name)
            _ = try? flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)
            _ = try flowClient.createFlow(
                name: name,
                schedule: "*/5 * * * *",
                agentProfile: "reviewer",
                provider: "codex",
                promptTemplate: "Reply with exactly: PASS"
            )
            let before = try flowClient.fetchFlow(name: name)
            try require(before.nextRun != nil, "刚建的 flow 没有下次运行时间")

            try flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)

            // 删掉之后：单条读它会 404（定时任务已经不登记了）。
            do {
                _ = try flowClient.fetchFlow(name: name)
                throw CheckFailure("删掉的 flow 还能读到")
            } catch let error as CAOError {
                try requireEqual(error.statusCode ?? 0, 404, "读已删 flow 的状态码")
                try require(!error.detail.isEmpty, "错误没有给出原因")
            }
            print("      · 删掉之后再读是 404，定时任务已经不登记了")
        }

        // 验收标准 3.5：provider 留空时按 CAO 的做法不传这个键。
        runner.check("provider 留空时按 CAO 的做法不传这个键") {
            let name = fixtureName("noprovider")
            created.append(name)
            _ = try? flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)

            // provider 留空：客户端不传这个键，服务端用自己的默认值。
            let flow = try flowClient.createFlow(
                name: name,
                schedule: "0 * * * *",
                agentProfile: "reviewer",
                provider: "",
                promptTemplate: "Reply with exactly: PASS"
            )
            try require(
                !flow.provider.isEmpty,
                "留空 provider 之后服务端给的 provider 是空的"
            )
            let reread = try flowClient.fetchFlow(name: name)
            try require(
                !reread.provider.isEmpty,
                "留空 provider 建出来的 flow 里没有 provider"
            )
            try flowClient.deleteFlow(name: name)
            removeDefinitionFile(name: name)
            print("      · 留空 provider 也能建成，服务端给了自己的默认：" + reread.provider)
        }

        // 验收标准 3.6：flow 名按 CAO 的规则校验长度（1 到 64 个字符）。
        runner.check("flow 名按 CAO 的规则校验长度") {
            // 64 个字符：CAO 的上限，建得起来。
            let okName = String(repeating: "a", count: 64)
            _ = try? flowClient.deleteFlow(name: okName)
            removeDefinitionFile(name: okName)
            let flow = try flowClient.createFlow(
                name: okName,
                schedule: "0 * * * *",
                agentProfile: "reviewer",
                provider: "codex",
                promptTemplate: "Reply with exactly: PASS"
            )
            try requireEqual(flow.name, okName, "64 个字符的 flow 名")
            try flowClient.deleteFlow(name: okName)
            removeDefinitionFile(name: okName)

            // 65 个字符：CAO 的规则 ^[A-Za-z0-9_-]{1,64}$ 不认，客户端就要拦住。
            let tooLong = String(repeating: "a", count: 65)
            do {
                _ = try flowClient.createFlow(
                    name: tooLong,
                    schedule: "0 * * * *",
                    agentProfile: "reviewer",
                    provider: "codex",
                    promptTemplate: "Reply with exactly: PASS"
                )
                throw CheckFailure("65 个字符的 flow 名却建成了")
            } catch let error as OperationError {
                try require(
                    error.cause.contains("64"),
                    "错误没有说清长度上限：" + error.cause
                )
                print("      · 65 个字符被拦下：" + error.cause)
            }
            // 失败的请求不该留下夹具。
            let flows = try flowClient.fetchFlows()
            try require(
                !flows.contains { $0.name == tooLong },
                "被拦下的名字却留在了列表里"
            )
        }

        // 验收标准 3.7：flow 名按 CAO 的规则只认 ASCII。
        //
        // CAO 的规则是 ^[A-Za-z0-9_-]{1,64}$ —— 只认 ASCII。客户端之前用
        // CharacterSet.alphanumerics（把中文、café 的 é、数学字母都算成「字母数字」），
        // 那些名字过了客户端那道关，服务端却按 ASCII 规则拒掉（POST /flows 回 404），
        // 而且服务端先写 <name>.flow.md 再登记，拒绝时那个定义文件会留在磁盘上。
        runner.check("flow 名按 CAO 的规则只认 ASCII") {
            // 纯规则：ASCII 之外的一律不认。
            try require(CAOFlowName.isValid("my-flow_1"), "ASCII 的名字被判成不合法")
            try require(!CAOFlowName.isValid("测试flow"), "中文名被判成合法")
            try require(!CAOFlowName.isValid("café"), "带重音字母的名字被判成合法")
            try require(!CAOFlowName.isValid("flow name"), "带空格的名字被判成合法")
            try require(!CAOFlowName.isValid(String(repeating: "a", count: 65)), "65 个字符被判成合法")

            // 真走一次创建：客户端就该拦下（与服务端同一套规则），
            // 不至于等服务端回 404 才发现 —— 服务端拒绝时定义文件已经落在磁盘上了。
            let unicodeName = fixtureName("unicode") + "名"
            do {
                _ = try flowClient.createFlow(
                    name: unicodeName,
                    schedule: "0 * * * *",
                    agentProfile: "reviewer",
                    provider: "codex",
                    promptTemplate: "Reply with exactly: PASS"
                )
                throw CheckFailure("非 ASCII 的 flow 名却建成了：" + unicodeName)
            } catch let error as OperationError {
                try require(
                    error.cause.contains("ASCII"),
                    "非 ASCII 名的失败原因没说要 ASCII：" + error.cause
                )
                print("      · 非 ASCII 的 flow 名在客户端就被拦下：" + error.cause)
            }
            // 失败的请求不该留下夹具。
            let flows = try flowClient.fetchFlows()
            try require(
                !flows.contains { $0.name == unicodeName },
                "被拦下的名字却留在了列表里"
            )
        }

        // 验收标准 4：过滤不破坏现有列表（票 #52 的 B11）。
        runner.check("过滤不破坏现有列表") {
            let flows = try flowClient.fetchFlows()
            let noFilter = CAOFlowFilter().apply(to: flows, profileSources: [:])
            try requireEqual(noFilter.count, flows.count, "不筛时的条数")

            if let provider = flows.first(where: { !$0.provider.isEmpty })?.provider {
                let filtered = CAOFlowFilter(provider: provider)
                    .apply(to: flows, profileSources: [:])
                try require(!filtered.isEmpty, "按 provider 筛完一条都没剩")
                for flow in filtered {
                    try requireEqual(flow.provider, provider, "筛出来的 flow 的 provider")
                }
                // 别的 provider 一条都不该漏进来。
                for flow in flows where flow.provider != provider {
                    try require(
                        !filtered.contains { $0.name == flow.name },
                        "flow " + flow.name + " 的 provider 不是 " + provider + "，却留了下来"
                    )
                }
                print("      · 按 provider 筛：留下 " + String(filtered.count) + " 条，全是 " + provider)
            }

            // 来源筛：profile 的来源决定 flow 的来源。
            let catalog = CAOAgentCatalogClient(client: client)
            var sources: [String: String] = [:]
            for profile in (try? catalog.fetchProfiles()) ?? [] {
                sources[profile.name] = profile.source
            }
            let local = CAOFlowFilter(source: .local).apply(to: flows, profileSources: sources)
            for flow in local {
                try requireEqual(
                    CAOFlowSourceFilter.classify(profileSource: sources[flow.agentProfile]),
                    .local,
                    "flow " + flow.name + " 的来源"
                )
            }
            print("      · 按来源筛：本地 profile 的 flow 有 " + String(local.count) + " 条")
        }
    }

    /// 删掉 flow 定义文件（CAO 的 DELETE 只删数据库登记，文件留在磁盘上）。
    private static func removeDefinitionFile(name: String) {
        let home = ProcessInfo.processInfo.environment["CAO_HOME_DIR"]
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? (NSHomeDirectory() + "/.aws/cli-agent-orchestrator")
        let path = home + "/flows/" + name + ".flow.md"
        guard FileManager.default.fileExists(atPath: path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }
}
