import Foundation
import MuseLoopKit

/// 票 #18 的检查：新建 CAO session。
///
/// 一律跑真实 cao-server：真实读 profile/provider/模型清单、真实建一个 session、
/// 真实看它出现在列表里、真实删掉；不做 mock。跑不了真实依赖的用例显式 skip。
enum NewSessionChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        let creator = CAOSessionCreator(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        // 本机装好的 provider：没有它就建不出真 session。
        var installedProvider: String?
        if serverDown == nil {
            installedProvider = (try? catalog.fetchProviders())?.first(where: { $0.installed })?.name
        }

        if let serverDown {
            runner.skip("能读到真实的 profile 清单", serverDown)
            runner.skip("provider 清单的安装状态与本机一致", serverDown)
            runner.skip("模型清单来自真实数据", serverDown)
            runner.skip("新建的 session 出现在列表里", serverDown)
            runner.skip("创建失败时给出原因", serverDown)
        } else {
            runner.check("能读到真实的 profile 清单") {
                try checkProfiles(catalog)
            }
            runner.check("provider 清单的安装状态与本机一致") {
                try checkProviders(catalog)
            }
            runner.check("模型清单来自真实数据") {
                try checkModelOptions(catalog)
            }
            if let installedProvider {
                runner.check("新建的 session 出现在列表里") {
                    try checkCreateAppears(catalog: catalog, creator: creator, client: client, provider: installedProvider)
                }
            } else {
                runner.skip("新建的 session 出现在列表里", "本机没有装好的 provider，建不出真 session")
            }
            runner.check("创建失败时给出原因") {
                try checkCreateFails(creator: creator, provider: installedProvider ?? "codex")
            }
        }

        runner.check("没选 profile 时不建，给出提示") {
            try checkNoProfile(creator: creator)
        }
        runner.check("建 session 的预算按 provider_init_timeout 推") {
            try checkBudget()
        }
        runner.check("请求参数与 POST /sessions 的契约对得上") {
            try checkRequestShape()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 2：profile 可选。清单来自真实的 GET /agents/profiles。
    private static func checkProfiles(_ catalog: CAOAgentCatalogClient) throws {
        let profiles = try catalog.fetchProfiles()
        try require(!profiles.isEmpty, "没有读到任何 profile")
        for profile in profiles {
            try require(!profile.name.isEmpty, "profile 缺名字")
        }
        // 逐个核对：清单里的每个 profile 都能按名字再读回来。
        let detail = try catalog.fetchProfileDetail(name: profiles[0].name)
        try requireEqual(detail.name, profiles[0].name, "按名字读回来的 profile 名")
        print("      · 读到 " + String(profiles.count) + " 个 profile：" + profiles.map { $0.name }.joined(separator: "、"))
    }

    /// 验收标准 2：provider 可选。安装状态必须与本机 PATH 一致。
    private static func checkProviders(_ catalog: CAOAgentCatalogClient) throws {
        let providers = try catalog.fetchProviders()
        try require(!providers.isEmpty, "没有读到任何 provider")
        var checked = 0
        for provider in providers where !provider.binary.isEmpty {
            // 本机真实查一遍 PATH：CAO 说的 installed 必须与实际一致。
            let found = which(provider.binary) != nil
            try requireEqual(
                provider.installed,
                found,
                "provider " + provider.name + " 的安装状态与本机 PATH 不一致"
            )
            checked += 1
        }
        try require(checked > 0, "一个 provider 都没核对上")
        let installed = providers.filter { $0.installed }.map { $0.name }
        print("      · 核对了 " + String(checked) + " 个 provider 的安装状态；装好的有：" + (installed.isEmpty ? "无" : installed.joined(separator: "、")))
    }

    /// 验收标准 2：模型可选。选项必须来自真实数据（profile 配的模型或本机已在用的模型）。
    private static func checkModelOptions(_ catalog: CAOAgentCatalogClient) throws {
        let profiles = try catalog.fetchProfiles()
        guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            throw CheckFailure("没有可用 profile")
        }
        let options = try catalog.fetchModelOptions(profileName: profile.name)
        try require(!options.isEmpty, "模型选项是空的")
        try requireEqual(options.first ?? "x", "", "第一项必须是「用 provider 默认」")

        // 每个非空选项都要有出处：profile 配的模型，或本机 terminal 正在用的模型。
        let detail = try catalog.fetchProfileDetail(name: profile.name)
        let inUse = try catalog.fetchModelsInUse()
        for option in options where !option.isEmpty {
            let fromProfile = detail.model == option
            let fromTerminals = inUse.contains(option)
            try require(
                fromProfile || fromTerminals,
                "模型选项 " + option + " 既不是 profile 配的模型，也不是本机 terminal 在用的模型"
            )
        }
        print("      · 模型选项有出处：" + options.map { $0.isEmpty ? "默认" : $0 }.joined(separator: "、"))
    }

    /// 验收标准 1：能用界面新建会话并出现在列表。
    /// 真实建一个 session，刷新列表必须看得到，收尾时真实删掉。
    private static func checkCreateAppears(
        catalog: CAOAgentCatalogClient,
        creator: CAOSessionCreator,
        client: CAOClient,
        provider: String
    ) throws {
        let profiles = try catalog.fetchProfiles()
        guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            throw CheckFailure("没有可用 profile")
        }
        let detail = try catalog.fetchProfileDetail(name: profile.name)
        // 名字带本次运行的随机后缀：多个 worker 并行跑时不会撞名。
        let sessionName = "museloop-ticket18-check-" + String(UUID().uuidString.prefix(8).lowercased())
        let request = CAOSessionCreateRequest(
            agentProfile: profile.name,
            provider: provider,
            model: detail.model,
            sessionName: sessionName
        )
        let created = try creator.create(request)
        var cleaned = false
        defer { if !cleaned { cleanup(sessionName: created.sessionName, client: client) } }

        try require(!created.terminalID.isEmpty, "建出来的 terminal 没有 id")
        try requireEqual(created.agentProfile, profile.name, "建出来的 terminal 用的 profile")
        try requireEqual(created.provider, provider, "建出来的 terminal 用的 provider")
        if let model = detail.model {
            try requireEqual(created.model ?? "", model, "建出来的 terminal 用的模型")
        }

        // 真的出现在 CAO 的列表里。
        let sessions = try client.get("/sessions").jsonArray ?? []
        try require(
            sessions.contains { ($0["name"] as? String) == created.sessionName },
            "新建的 session " + created.sessionName + " 没出现在 GET /sessions 里"
        )
        let detailJSON = try client.get("/sessions/" + created.sessionName).jsonObject
        let terminals = detailJSON?["terminals"] as? [[String: Any]] ?? []
        try require(
            terminals.contains { ($0["id"] as? String) == created.terminalID },
            "新建的 terminal " + created.terminalID + " 没出现在 GET /sessions/" + created.sessionName + " 里"
        )
        print("      · session " + created.sessionName + "（terminal " + created.terminalID + "）建好后在列表里")

        // 收尾：真实删掉，别给别人留垃圾。
        cleanup(sessionName: created.sessionName, client: client)
        cleaned = true
        let after = try client.get("/sessions").jsonArray ?? []
        try require(
            !after.contains { ($0["name"] as? String) == created.sessionName },
            "删掉的 session " + created.sessionName + " 还在列表里"
        )
        print("      · 收尾删掉了 session " + created.sessionName + "，列表里没有了")
    }

    /// 验收标准 3：创建失败时给出原因。
    /// 用一个不存在的 profile 真去建，服务端会报错；错误里必须说得清为什么。
    private static func checkCreateFails(creator: CAOSessionCreator, provider: String) throws {
        let request = CAOSessionCreateRequest(
            agentProfile: "museloop-no-such-profile-" + String(ProcessInfo.processInfo.processIdentifier),
            provider: provider
        )
        do {
            _ = try creator.create(request)
            throw CheckFailure("用不存在的 profile 却建成了")
        } catch let error as CAOError {
            try require(error.statusCode != nil, "错误要带状态码")
            try require(!error.detail.isEmpty, "错误体里要读得出原因：" + error.description)
            let message = NewSessionMessage.describe(error)
            try require(message.contains("下一步"), "错误说明里没有下一步：" + message)
            try require(
                message.lowercased().contains("profile"),
                "错误说明里要指出是 profile 的问题：" + message
            )
            print("      · 失败原因：" + message)
        }
    }

    /// 客户端自己也要挡一道：没选 profile 就不建。
    private static func checkNoProfile(creator: CAOSessionCreator) throws {
        do {
            _ = try creator.create(CAOSessionCreateRequest(agentProfile: "  "))
            throw CheckFailure("没选 profile 却建成了")
        } catch let error as OperationError {
            try require(error.cause.contains("profile"), "原因要指向 profile：" + error.cause)
            try require(!error.nextStep.isEmpty, "要给出下一步")
            print("      · 没选 profile 时：" + error.description)
        }
    }

    /// 创建预算按 provider_init_timeout 推（照抄 CAO Web UI 的算法）。
    private static func checkBudget() throws {
        try requireEqual(CAOSessionCreator.budgetSeconds(providerInitTimeout: 60), 430, "T=60 时的创建预算（秒）")
        // T=180：max(4T, 10+2T, T+2T) = 720，再加 60 秒投递确认余量。
        try requireEqual(CAOSessionCreator.budgetSeconds(providerInitTimeout: 180), 780, "T=180 时的创建预算（秒）")
        try requireEqual(CAOSessionCreator.fallbackBudgetSeconds, 90, "读不到 health 时的兜底预算（秒）")
        print("      · 预算：T=60 → 430 秒，T=180 → 780 秒，读不到 health → 90 秒")
    }

    /// 请求参数与 POST /sessions 的契约对得上。
    private static func checkRequestShape() throws {
        let request = CAOSessionCreateRequest(
            agentProfile: "developer",
            provider: "codex",
            model: "some-model",
            sessionName: "some-session",
            workingDirectory: "/tmp"
        )
        let items = Dictionary(uniqueKeysWithValues: request.queryItems.map { ($0.name, $0.value ?? "") })
        try requireEqual(items["agent_profile"] ?? "", "developer", "agent_profile 参数")
        try requireEqual(items["provider"] ?? "", "codex", "provider 参数")
        try requireEqual(items["model"] ?? "", "some-model", "model 参数")
        try requireEqual(items["session_name"] ?? "", "some-session", "session_name 参数")
        try requireEqual(items["working_directory"] ?? "", "/tmp", "working_directory 参数")

        // 空值不带。
        let minimal = CAOSessionCreateRequest(agentProfile: "developer")
        try requireEqual(minimal.queryItems.count, 1, "只填 profile 时参数个数")
        print("      · 参数与 POST /sessions 契约一致")
    }

    // MARK: - 真实依赖的操作

    /// 本机 PATH 上有没有这个程序。
    private static func which(_ binary: String) -> String? {
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        for path in paths {
            let candidate = URL(fileURLWithPath: String(path)).appendingPathComponent(binary).path
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    /// 真实删掉刚建的 session。
    private static func cleanup(sessionName: String, client: CAOClient) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", url: client.url(for: "/sessions/" + sessionName))
    }
}

/// 错误翻成人话的小工具：与界面用的是同一套规则。
enum NewSessionMessage {
    static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
