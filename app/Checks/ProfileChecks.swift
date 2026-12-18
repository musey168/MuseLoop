import Foundation
import MuseLoopKit

/// 票 #23 的检查：profile 列表、模板安装与新建。
///
/// 一律跑真实 cao-server：真的读列表、真的从模板装一个 profile、真的新建一个，
/// 完了真实删掉，不给别人留垃圾；不做 mock。跑不了真实依赖的用例显式 skip。
enum ProfileChecks {
    /// 检查用的临时 profile 名（带本次运行的随机后缀，避免撞名）。
    static func temporaryName(_ suffix: String) -> String {
        "museloop-t23-" + suffix + "-" + String(UUID().uuidString.prefix(8).lowercased())
    }

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        let store = CAOProfileStoreClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        if let serverDown {
            runner.skip("列表显示所有 profile 及其来源", serverDown)
            runner.skip("能从模板安装 profile", serverDown)
            runner.skip("能新建 profile", serverDown)
            runner.skip("失败时给出原因", serverDown)
        } else {
            runner.check("列表显示所有 profile 及其来源") {
                try checkList(catalog: catalog, client: client)
            }
            runner.check("能从模板安装 profile") {
                try checkInstallFromTemplate(store: store, client: client)
            }
            runner.check("能新建 profile") {
                try checkCreate(store: store, client: client)
            }
            runner.check("失败时给出原因") {
                try checkFailures(store: store)
            }
        }

        runner.check("profile 名的形状与 CAO 一致") {
            try checkNameRules()
        }
        runner.check("frontmatter 里的 name 会按要求改写") {
            try checkNameRewrite()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：列表显示所有 profile 及其来源。
    private static func checkList(catalog: CAOAgentCatalogClient, client: CAOClient) throws {
        let profiles = try catalog.fetchProfiles()
        try require(!profiles.isEmpty, "没有读到任何 profile")
        // 来源不能缺：界面靠它分组显示。
        for profile in profiles {
            try require(!profile.name.isEmpty, "profile 缺名字")
            try require(!profile.source.isEmpty, "profile " + profile.name + " 缺来源")
        }
        // 列表要与 CAO 直接给的原始行一一对应（同一个接口，不做二次加工）。
        let raw = try client.get("/agents/profiles").jsonArray ?? []
        try requireEqual(profiles.count, raw.count, "profile 数量")
        let rawNames = Set(raw.compactMap { $0["name"] as? String })
        for profile in profiles {
            try require(rawNames.contains(profile.name), "profile " + profile.name + " 不在 CAO 的原始列表里")
        }
        print("      · 读到 " + String(profiles.count) + " 个 profile，来源有：" + Set(profiles.map { $0.source }).sorted().joined(separator: "、"))
    }

    /// 验收标准 2：能从模板安装 profile。
    /// 真的挑一个模板、真的渲染、真的装进 CAO，然后确认它出现在列表里，最后真实删掉。
    private static func checkInstallFromTemplate(store: CAOProfileStoreClient, client: CAOClient) throws {
        do {
            try checkInstallFromTemplateInner(store: store, client: client)
        } catch let error as CAOError {
            throw CheckFailure("装模板失败（" + error.operationError.location + "）：" + error.detail)
        } catch let error as OperationError {
            throw CheckFailure("装模板失败（" + error.location + "）：" + error.cause)
        }
    }

    /// 真跑模板安装的正文。
    private static func checkInstallFromTemplateInner(store: CAOProfileStoreClient, client: CAOClient) throws {
        let templates = try store.fetchTemplates()
        try require(!templates.isEmpty, "没有读到任何模板")

        var installed = false
        let lastReason = "所有模板都配不出能通过 schema 的示例配置"
        for template in templates {
            let schema = try store.fetchTemplateSchema(template: template.name)
            // 票 #51 第 1 条：渲染要用一份完整的配置，但探测值里有带假账号的队列地址/ARN，
            // 装进去的 profile 一跑就会真去连 AWS。
            // 所以：渲染用探测值，装之前把那些值换成看得见的占位说明。
            guard let config = CAOProfileConfigFiller.probeConfig(for: schema) else { continue }
            let content = try store.previewTemplate(template: template.name, config: config)
            let name = temporaryName("tpl")
            let plan = CAOProfileConfigFiller.plan(for: schema)
            let document = CAOProfileDocument.rewritingName(
                CAOProfileConfigFiller.neutralizingAccountBoundValues(
                    in: content,
                    plan: plan,
                    probeConfig: config
                ),
                to: name
            )
            let result: CAOProfileInstallResult
            do {
                result = try store.installProfile(name: name, content: document)
            } catch let error as CAOError {
                throw CheckFailure("装 profile 失败（" + error.operationError.location + "）：" + error.description)
            }
            try require(result.success, "装 profile 失败：" + result.message)
            try requireEqual(result.agentName ?? "", name, "装出来的 profile 名")

            // 装完要出现在 CAO 的 profile 列表里，来源是 local。
            let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
            let row = profiles.first { $0.name == name }
            try require(row != nil, "装好的 profile " + name + " 没出现在列表里")
            try requireEqual(row?.source ?? "", "local", "装好的 profile 的来源")

            // 收尾：真实删掉 profile，并把装到 provider 目录下的文件丢进废纸篓。
            cleanupProfile(name: name, client: client, result: result)
            print("      · 从模板 " + template.name + " 装了 " + name + "，列表里能看到，收尾已删")
            if let notice = plan.unresolvedNotice {
                print("      · " + notice)
            }
            if let notice = plan.placeholderNotice {
                print("      · " + notice)
            }
            installed = true
            break
        }
        try require(installed, lastReason)
    }

    /// 验收标准 3：能新建 profile。
    private static func checkCreate(store: CAOProfileStoreClient, client: CAOClient) throws {
        let name = temporaryName("new")
        let content = [
            "---",
            "name: " + name,
            "description: 票 #23 检查用的 profile",
            "---",
            "",
            "# " + name,
            "",
            "这是自检真建的 profile。",
            ""
        ].joined(separator: "\n")
        let result = try store.createProfile(name: name, content: content)
        try requireEqual(result.name, name, "新建出来的 profile 名")

        let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
        let row = profiles.first { $0.name == name }
        try require(row != nil, "新建的 profile " + name + " 没出现在列表里")
        try requireEqual(row?.source ?? "", "local", "新建的 profile 的来源")

        // 收尾：真实删掉。
        cleanupProfile(name: name, client: client, result: nil)
        let after = try CAOAgentCatalogClient(client: client).fetchProfiles()
        try require(
            !after.contains { $0.name == name },
            "删掉的 profile " + name + " 还在列表里"
        )
        print("      · 新建了 " + name + "，列表里能看到，收尾已删")
    }

    /// 验收标准 4：失败时给出原因。
    /// 两个真实失败：文档不合法（400）、名字已存在（409）。都要读得出原因。
    private static func checkFailures(store: CAOProfileStoreClient) throws {
        // 失败一：frontmatter 里的 name 与请求的 name 不一致。
        do {
            _ = try store.createProfile(
                name: temporaryName("bad"),
                content: "---\nname: some-other-name\n---\n\nbody\n"
            )
            throw CheckFailure("名字对不上却建成了")
        } catch let error as CAOError {
            try require(error.statusCode != nil, "错误要带状态码")
            try require(!error.detail.isEmpty, "错误体里要读得出原因：" + error.description)
            print("      · 名字对不上的失败原因：" + error.detail)
        }

        // 失败二：模板必填配置没填，预览要报出缺什么。
        let templates = try store.fetchTemplates()
        guard let template = templates.first else {
            throw CheckFailure("没有模板可试")
        }
        do {
            _ = try store.previewTemplate(template: template.name, config: [:])
            throw CheckFailure("空配置却预览成功了")
        } catch let error as CAOError {
            try require(!error.detail.isEmpty, "模板预览失败要有原因：" + error.description)
            print("      · 模板配置不全的失败原因：" + error.detail.replacingOccurrences(of: "\n", with: " / "))
        }
    }

    /// profile 名的形状与 CAO 一致。
    private static func checkNameRules() throws {
        try require(CAOProfileDocument.isValidName("developer"), "developer 应该是合法名字")
        try require(CAOProfileDocument.isValidName("my-agent_1"), "my-agent_1 应该是合法名字")
        try require(!CAOProfileDocument.isValidName("bad name"), "带空格的应该不合法")
        try require(!CAOProfileDocument.isValidName("bad/name"), "带斜杠的应该不合法")
        try require(!CAOProfileDocument.isValidName(String(repeating: "a", count: 65)), "超过 64 个字符应该不合法")
        print("      · 名字规则与 CAO 一致：[A-Za-z0-9_-]{1,64}")
    }

    /// frontmatter 里的 name 要按要求改写，正文不动。
    private static func checkNameRewrite() throws {
        let content = "---\nname: sqs-monitor-agent\ndescription: x\n---\n\n# 正文\nname: 不是 frontmatter\n"
        let rewritten = CAOProfileDocument.rewritingName(content, to: "my-agent")
        try requireEqual(CAOProfileDocument.frontmatterName(rewritten) ?? "", "my-agent", "改写后的 frontmatter name")
        try require(rewritten.contains("# 正文"), "正文要原样保留")
        try require(rewritten.contains("name: 不是 frontmatter"), "正文里的 name: 不该被改")
        print("      · 只改 frontmatter 里的 name，正文不动")
    }

    // MARK: - 真实依赖的操作

    /// 真实删掉刚建的 profile，并把装到 provider 目录下的文件丢进废纸篓。
    private static func cleanupProfile(name: String, client: CAOClient, result: CAOProfileInstallResult?) {
        _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))
        for path in [result?.contextFile, result?.agentFile] {
            guard let path, !path.isEmpty else { continue }
            try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
        }
    }
}
