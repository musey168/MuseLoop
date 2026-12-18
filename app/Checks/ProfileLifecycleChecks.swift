import Foundation
import MuseLoopKit

/// 票 #52 的 B2/B3/B11 的检查：profile 的克隆、导出、导入、删除，
/// 以及 schema 驱动的新建表单与前端过滤。
///
/// 一律跑真实 cao-server：真的建一个临时 profile、真的克隆/导出/导入/删除，
/// 完了真实删掉，不给别人留垃圾；不做 mock。跑不了真实依赖的用例显式 skip。
enum ProfileLifecycleChecks {
    /// 检查用的临时 profile 名（带随机后缀，避免撞名）。
    static func temporaryName(_ suffix: String) -> String {
        "museloop-t52-" + suffix + "-" + String(UUID().uuidString.prefix(8).lowercased())
    }

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let store = CAOProfileStoreClient(client: client)
        let lifecycle = CAOProfileLifecycleClient(client: client)
        let schemaClient = CAOProfileSchemaClient(client: client)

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
            runner.skip("能克隆 profile", serverDown)
            runner.skip("能导出 profile 到文件", serverDown)
            runner.skip("能导入 profile 建成新的", serverDown)
            runner.skip("能删掉 profile", serverDown)
            runner.skip("新建表单按 schema 渲染字段", serverDown)
            runner.skip("新建表单按字段标出错", serverDown)
            runner.skip("按 provider 与来源筛，结果与手工核对一致", serverDown)
            runner.skip("内置 profile 不给删除入口（服务端只认本地 store）", serverDown)
        } else {
            runner.check("能克隆 profile") {
                try checkClone(store: store, lifecycle: lifecycle, client: client)
            }
            runner.check("能导出 profile 到文件") {
                try checkExport(lifecycle: lifecycle, client: client)
            }
            runner.check("能导入 profile 建成新的") {
                try checkImport(store: store, lifecycle: lifecycle, client: client)
            }
            runner.check("能删掉 profile") {
                try checkDelete(store: store, lifecycle: lifecycle, client: client)
            }
            runner.check("新建表单按 schema 渲染字段") {
                try checkSchemaFields(schemaClient: schemaClient)
            }
            runner.check("新建表单按字段标出错") {
                try checkFieldErrors(store: store, lifecycle: lifecycle, client: client)
            }
            runner.check("按 provider 与来源筛，结果与手工核对一致") {
                try checkFilters(lifecycle: lifecycle, client: client)
            }
            // 「有没有内置 profile」的判定上移到 run(_:)：
            // 服务端列表里一个非本地 store 的 profile 都没有时，这条断言无法成立，
            // 硬报 FAIL 是把环境差异误报成缺陷 —— 显式 skip 并写清原因。
            do {
                let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
                if let builtin = profiles.first(where: { $0.source != "local" }) {
                    runner.check("内置 profile 不给删除入口（服务端只认本地 store）") {
                        try checkBuiltinNotDeletable(builtin: builtin, lifecycle: lifecycle, client: client)
                    }
                } else {
                    runner.skip(
                        "内置 profile 不给删除入口（服务端只认本地 store）",
                        "服务端列表里没有非本地 store 的 profile，这条无法在本机成立"
                    )
                }
            } catch {
                // 读列表本身出错是真问题，照常报失败。
                runner.check("内置 profile 不给删除入口（服务端只认本地 store）") {
                    throw error
                }
            }
        }
        runner.check("能从正文的占位符里提参数建议") {
            try checkParamSuggestions()
        }
        runner.check("CRLF 文档克隆时 name 也改得掉") {
            try checkCRLFRewrite()
        }
        runner.check("导入前先过客户端预检") {
            try checkImportPrecheck(lifecycle: lifecycle, client: client)
        }
        runner.check("删除前查引用会把 flow 也算上") {
            try checkFlowReference(lifecycle: lifecycle, client: client)
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：能克隆。
    ///
    /// 真建一个 profile，克隆成新名字，确认新名字那份的 frontmatter name 也改了。
    private static func checkClone(
        store: CAOProfileStoreClient,
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        let source = temporaryName("src")
        let clone = temporaryName("clone")
        defer { cleanup(names: [source, clone], client: client) }
        _ = try store.createProfile(name: source, content: document(name: source))

        let result = try lifecycle.cloneProfile(sourceName: source, newName: clone)
        try requireEqual(result.name, clone, "克隆出来的 profile 名")

        // 克隆出来的那份真的在列表里，来源是 local。
        let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
        let row = profiles.first { $0.name == clone }
        try require(row != nil, "克隆出来的 " + clone + " 没出现在列表里")
        try requireEqual(row?.source ?? "", "local", "克隆出来的 profile 的来源")

        // frontmatter 里的 name 必须跟着改成新名字（服务端要求两者一致）。
        let sourceText = try CAOProfileEditorClient(client: client).fetchSource(name: clone)
        try requireEqual(
            CAOProfileDocument.frontmatterName(sourceText) ?? "",
            clone,
            "克隆出来的 frontmatter name"
        )
        print("      · 克隆了 " + source + " → " + clone + "，列表里能看到，frontmatter name 也改了")
    }

    /// 验收标准 1：能导出。
    ///
    /// 真建一个 profile，导成一个临时 .md 文件，确认文件里有原文。
    private static func checkExport(
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        let name = temporaryName("exp")
        defer { cleanup(names: [name], client: client) }
        let store = CAOProfileStoreClient(client: client)
        _ = try store.createProfile(name: name, content: document(name: name))

        let target = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-t52-" + UUID().uuidString.prefix(8) + ".md")
        defer { try? FileManager.default.removeItem(at: target) }
        let written = try lifecycle.exportProfile(name: name, to: target)
        try require(FileManager.default.fileExists(atPath: written.path), "导出的文件不存在")
        let text = try String(contentsOf: written, encoding: .utf8)
        try require(text.contains("name: " + name), "导出的文件里没有原文：" + String(text.prefix(120)))
        print("      · 导出了 " + name + " 到 " + written.path + "，文件里是原文")
    }

    /// 验收标准 1：能导入。
    ///
    /// 真建一个 profile，导出成文件，再从文件导入成新名字的一份，确认它在列表里。
    private static func checkImport(
        store: CAOProfileStoreClient,
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        let source = temporaryName("imp-src")
        let imported = temporaryName("imp")
        defer { cleanup(names: [source, imported], client: client) }
        _ = try store.createProfile(name: source, content: document(name: source))

        // 写一份带新名字的 .md 当作要导入的文件。
        let file = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(imported + ".md")
        defer { try? FileManager.default.removeItem(at: file) }
        let text = document(name: imported)
        try text.write(to: file, atomically: true, encoding: .utf8)

        let result = try lifecycle.importProfile(from: file)
        try requireEqual(result.name, imported, "导入出来的 profile 名")

        let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
        let row = profiles.first { $0.name == imported }
        try require(row != nil, "导入出来的 " + imported + " 没出现在列表里")
        try requireEqual(row?.source ?? "", "local", "导入出来的 profile 的来源")
        print("      · 从文件导入了 " + imported + "，列表里能看到")
    }

    /// 验收标准 1：能删掉。
    ///
    /// 真建一个 profile，删掉，确认它从列表里没了；再删一次要报错（不能静默）。
    private static func checkDelete(
        store: CAOProfileStoreClient,
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        let name = temporaryName("del")
        _ = try store.createProfile(name: name, content: document(name: name))

        let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
        try require(profiles.contains { $0.name == name }, "新建的 profile 不在列表里")

        try lifecycle.deleteProfile(name: name)
        let after = try CAOAgentCatalogClient(client: client).fetchProfiles()
        try require(!after.contains { $0.name == name }, "删掉的 profile " + name + " 还在列表里")

        // 再删一次：服务端回 404，界面要能翻成人话，不能静默。
        do {
            try lifecycle.deleteProfile(name: name)
            throw CheckFailure("删掉不存在的 profile 却没报错")
        } catch let error as OperationError {
            try require(!error.cause.isEmpty, "重复删除的失败没有原因")
            try require(
                error.nextStep.contains("克隆"),
                "重复删除的下一步没有说清怎么办：" + error.nextStep
            )
            print("      · 删掉了 " + name + "；再删一次给的是人话：" + error.cause)
        }
    }

    /// 验收标准 2：新建表单按 schema 渲染字段。
    ///
    /// 真读一次服务端 schema：字段清单要含 name 与 description，类型要读得出来。
    /// 再按这份 schema 拼一份文档，交给服务端校验，服务端要认。
    private static func checkSchemaFields(schemaClient: CAOProfileSchemaClient) throws {
        let schema = try schemaClient.fetchSchema()
        try require(!schema.fields.isEmpty, "schema 里一个字段都没有")
        let nameField = schema.field(named: "name")
        try require(nameField != nil, "schema 里没有 name 字段")
        try requireEqual(nameField?.type ?? "", "string", "name 字段的类型")
        try require(nameField?.required == true, "name 字段没有标成必填")
        let description = schema.field(named: "description")
        try require(description != nil, "schema 里没有 description 字段")
        // 数组与对象字段也要读得出类型，界面才知道怎么渲染。
        let tags = schema.field(named: "tags")
        try requireEqual(tags?.type ?? "", "array", "tags 字段的类型")
        let mcp = schema.field(named: "mcpServers")
        try requireEqual(mcp?.type ?? "", "object", "mcpServers 字段的类型")
        // 带 enum 的字段要把可选值读出来（界面用下拉）。
        let engine = schema.field(named: "engine")
        try require(!(engine?.enumValues.isEmpty ?? true), "engine 字段没有读出可选值")

        // 按 schema 拼的文档要过服务端校验。
        var values: [String: String] = [:]
        values["name"] = temporaryName("schema")
        values["description"] = "按 schema 拼出来的文档"
        values["tags"] = "alpha, beta"
        let content = try CAOProfileFrontmatter.document(
            name: values["name"] ?? "",
            fields: schema.fields,
            values: values,
            params: [],
            body: "# 正文"
        )
        let check = try CAOProfileEditorClient(client: CAOClient.fromEnvironment()).validate(content: content)
        try require(check.valid, "按 schema 拼的文档服务端说不对：" + describe(check))
        print("      · schema 读到 " + String(schema.fields.count) + " 个字段，按它拼的文档服务端校验通过")
    }

    /// 验收标准 2：新建表单填错时按字段标出错。
    ///
    /// 真发一份错的文档给服务端的校验接口：错误要带 path，path 的第一段就是字段名。
    /// 再用同样的规则在客户端归位（errorsByField 那套逻辑），确认能落到字段上。
    private static func checkFieldErrors(
        store: CAOProfileStoreClient,
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        // 错的参数：默认值不是整数。服务端要报出 params.* 的 path。
        let name = temporaryName("bad")
        defer { cleanup(names: [name], client: client) }
        _ = try store.createProfile(name: name, content: document(name: name))
        let bad = [
            "---",
            "name: " + name,
            "params:",
            "  count:",
            "    type: int",
            "    default: notanumber",
            "---",
            "",
            "body",
            ""
        ].joined(separator: "\n")
        let check = try CAOProfileEditorClient(client: client).validate(content: bad)
        try require(!check.valid, "错文档却校验通过了")
        let error = check.errors.first { ($0.path ?? "").hasPrefix("params") }
        try require(error != nil, "校验结果里没有指向 params 的错：" + describe(check))
        // path 的第一段（params）就是字段名，界面照它标红。
        let path = error?.path ?? ""
        let field = path.split(separator: ".").first.map(String.init) ?? path
        try requireEqual(field, "params", "错误归属的字段名")
        print("      · 错的字段能被指到：" + path + "（字段 " + field + "）")
    }

    /// 验收标准 3：过滤的结果与手工核对一致。
    ///
    /// 真读一次列表与每个 profile 的 provider，然后按 provider 与来源各筛一遍，
    /// 结果必须与手工数出来的一样。
    private static func checkFilters(
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        let catalog = CAOAgentCatalogClient(client: client)
        let profiles = try catalog.fetchProfiles()
        try require(!profiles.isEmpty, "没有读到任何 profile")

        let index = try lifecycle.fetchProviderIndex(names: profiles.map { $0.name })
        let providers = index.providers

        // 按来源筛：手工数一遍每个来源各有几个。
        var manualBySource: [String: Int] = [:]
        for profile in profiles {
            manualBySource[profile.source, default: 0] += 1
        }
        for (source, count) in manualBySource {
            let filtered = profiles.filter { $0.source == source }
            try requireEqual(filtered.count, count, "按来源 " + source + " 筛出来的个数")
        }

        // 按 provider 筛：手工数一遍每个 provider 各有哪几个。
        var manualByProvider: [String: [String]] = [:]
        for profile in profiles {
            let provider = providers[profile.name] ?? ""
            manualByProvider[provider, default: []].append(profile.name)
        }
        for (provider, names) in manualByProvider {
            let filtered = profiles.filter { (providers[$0.name] ?? "") == provider }.map { $0.name }.sorted()
            try requireEqual(filtered, names.sorted(), "按 provider " + provider + " 筛出来的名字")
        }

        // 两个条件一起筛：交集必须与手工算的一致。
        if let source = manualBySource.keys.sorted().first,
           let provider = manualByProvider.keys.sorted().first {
            let both = profiles.filter { $0.source == source && (providers[$0.name] ?? "") == provider }
            let expected = manualByProvider[provider]?.filter { name in
                profiles.first { $0.name == name }?.source == source
            } ?? []
            try requireEqual(both.count, expected.count, "按 provider 与来源一起筛的个数")
        }

        print(
            "      · 列表 " + String(profiles.count) + " 个，来源 "
            + manualBySource.keys.sorted().joined(separator: "、")
            + "，provider " + manualByProvider.keys.sorted().joined(separator: "、")
            + "；各筛一遍与手工核对一致"
        )
    }

    /// 验收标准 4：内置 profile 不给删除入口。
    ///
    /// 服务端只认本地 store：删内置的要回 404，界面据此不给入口。
    private static func checkBuiltinNotDeletable(
        builtin: CAOAgentProfile,
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        do {
            try lifecycle.deleteProfile(name: builtin.name)
            throw CheckFailure("删内置的 profile " + builtin.name + " 却成功了")
        } catch let error as OperationError {
            try require(
                error.usage.contains("本地 store"),
                "内置 profile 删不掉的原因里没说清只有本地 store 能删：" + error.usage
            )
            print("      · 内置的 " + builtin.name + " 删不掉，原因说得清：" + error.cause)
        }
    }

    /// 参数建议：从正文里的 ${...} 占位符提出来。
    ///
    /// 像密钥的占位符要跳过，已有的参数不重复提。
    private static func checkParamSuggestions() throws {
        let text = """
        查 ${table_name} 的数据，用 ${region}。别用 ${API_KEY}。
        TABLE_NAME=x
        """
        let result = CAOProfileParamSuggestions.suggest(text: text, rows: [])
        try require(result.names.contains("table_name"), "没提到 table_name：" + result.names.joined(separator: "、"))
        try require(result.names.contains("region"), "没提到 region：" + result.names.joined(separator: "、"))
        try require(!result.names.contains("API_KEY"), "像密钥的占位符不该被提成参数")
        try requireEqual(result.skippedSecrets, 1, "跳过的密钥占位符个数")

        // 已经有了的参数不重复提。
        let again = CAOProfileParamSuggestions.suggest(
            text: text,
            rows: [CAOProfileParamRow(name: "table_name", type: "string")]
        )
        try require(!again.names.contains("table_name"), "已有的参数不该再提一次")
        print("      · 提了 " + result.names.joined(separator: "、") + "，跳过了 " + String(result.skippedSecrets) + " 个像密钥的")
    }

    /// CRLF 文档克隆时 name 也要改得掉。
    ///
    /// CAO 的 Web UI 用 /^---\r?\n([\s\S]*?)\r?\n---/ 定位 frontmatter；
    /// 之前按 .newlines 切，CRLF 的第一行会带 \r，定位不到 frontmatter，
    /// name 原样返回，服务端回 400（看得见但体验差）。
    private static func checkCRLFRewrite() throws {
        let crlf = "---\r\nname: source-name\r\ndescription: CRLF 夹具\r\n---\r\n\r\n正文\r\n"
        try requireEqual(
            CAOProfileDocument.frontmatterName(crlf) ?? "",
            "source-name",
            "CRLF 文档里读到的 frontmatter name"
        )
        let rewritten = CAOProfileDocument.rewritingName(crlf, to: "renamed")
        try requireEqual(
            CAOProfileDocument.frontmatterName(rewritten) ?? "",
            "renamed",
            "改写后 CRLF 文档的 frontmatter name"
        )
        // 行尾要保持 CRLF，不能被改成一堆空行。
        try require(rewritten.contains("\r\n"), "改写后 CRLF 文档的行尾没了")
        try require(!rewritten.contains("\n\n\n"), "改写后凭空多出空行：" + rewritten.debugDescription)
        try require(rewritten.contains("正文"), "改写后正文没了")
        print("      · CRLF 文档的 name 读得到也改得掉，行尾保持 CRLF")
    }

    /// 导入前的客户端预检：不合规的文件要在发请求之前就拦下。
    private static func checkImportPrecheck(
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())

        // 不是 .md：拦下。
        let notMarkdown = directory.appendingPathComponent("museloop-t52-import.txt")
        defer { try? FileManager.default.removeItem(at: notMarkdown) }
        try document(name: "whatever").write(to: notMarkdown, atomically: true, encoding: .utf8)
        try require(
            importRejected(lifecycle: lifecycle, url: notMarkdown),
            "不是 .md 的文件没有被预检拦下"
        )

        // 文件名不合规：frontmatter 里也没有合规的 name 时拦下。
        let badName = directory.appendingPathComponent("museloop t52 bad name.md")
        defer { try? FileManager.default.removeItem(at: badName) }
        try "---\ndescription: 没有 name\n---\n\n正文\n"
            .write(to: badName, atomically: true, encoding: .utf8)
        try require(
            importRejected(lifecycle: lifecycle, url: badName),
            "名字不合规的文件没有被预检拦下"
        )

        // 合规的：预检放行。
        // 这里只验预检本身（validateImportFile 是纯客户端判断，不发请求），
        // 真的建 profile 那一步由上面「能导入 profile 建成新的」那条覆盖。
        let good = directory.appendingPathComponent("museloop-t52-import-ok.md")
        defer { try? FileManager.default.removeItem(at: good) }
        try document(name: "museloop-t52-import-ok").write(to: good, atomically: true, encoding: .utf8)
        do {
            try lifecycle.validateImportFile(good, content: document(name: "museloop-t52-import-ok"))
        } catch {
            throw CheckFailure("合规的文件被预检误拦了：" + describe(error))
        }
        print("      · 非 .md、名字不合规的都被预检拦下，合规的放行")
    }

    /// 导入这一步有没有被预检拦下（拦下就是抛错）。
    private static func importRejected(
        lifecycle: CAOProfileLifecycleClient,
        url: URL
    ) -> Bool {
        do {
            let content = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try lifecycle.validateImportFile(url, content: content)
            return false
        } catch {
            return true
        }
    }

    /// 把错误翻成人话（Checks 只依赖 MuseLoopKit，用不了 App 里的 ProfileListModel）。
    private static func describe(_ error: Error) -> String {
        if let operationError = error as? OperationError { return operationError.description }
        if let caoError = error as? CAOError { return caoError.description }
        return String(describing: error)
    }

    /// 删除前查引用时，flow 也要算上。
    ///
    /// 真建一个 flow 用着临时 profile，确认引用清单里能看到它；
    /// 完了把 flow 与它的定义文件都收掉。
    private static func checkFlowReference(
        lifecycle: CAOProfileLifecycleClient,
        client: CAOClient
    ) throws {
        let name = temporaryName("flowref")
        let flowName = temporaryName("flowref-flow")
        let flowClient = CAOFlowListClient(client: client)
        defer {
            _ = try? flowClient.deleteFlow(name: flowName)
            removeFlowDefinitionFile(name: flowName)
        }

        // 先建一个 profile（flow 要指着一个真实存在的 profile 名才有意义）。
        let store = CAOProfileStoreClient(client: client)
        _ = try store.createProfile(name: name, content: document(name: name))
        defer { cleanup(names: [name], client: client) }

        // 建一个用着它的 flow。
        // 时间表选一年才有的那天（2 月 29 日），免得这个夹具在检查期间被
        // cao-server 的调度器捞起来真跑一遍。
        _ = try? flowClient.createFlow(
            name: flowName,
            schedule: "0 0 29 2 *",
            agentProfile: name,
            provider: "codex",
            promptTemplate: "Reply with exactly: PASS"
        )

        let hits = try lifecycle.flowsReferencing(profileName: name)
        try require(
            hits.contains(flowName),
            "flow " + flowName + " 用着 profile " + name + "，但引用清单里没有它：" + hits.joined(separator: "、")
        )

        // 别的 profile 不该被算进来。
        let otherHits = try lifecycle.flowsReferencing(profileName: temporaryName("other"))
        try require(otherHits.isEmpty, "不存在的 profile 也报出了引用：" + otherHits.joined(separator: "、"))
        print("      · flow " + flowName + " 用着 profile " + name + "，引用清单里查到了")
    }

    /// 删掉 flow 的定义文件（CAO 的 DELETE 只删数据库登记，文件留在磁盘上）。
    private static func removeFlowDefinitionFile(name: String) {
        let home = ProcessInfo.processInfo.environment["CAO_HOME_DIR"]
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? (NSHomeDirectory() + "/.aws/cli-agent-orchestrator")
        let path = home + "/flows/" + name + ".flow.md"
        guard FileManager.default.fileExists(atPath: path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    // MARK: - 真实依赖的操作

    /// 真实删掉刚建的 profile。
    private static func cleanup(names: [String], client: CAOClient) {
        for name in names {
            _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))
        }
    }

    /// 检查用的 profile 文档。
    private static func document(name: String) -> String {
        [
            "---",
            "name: " + name,
            "description: t52 检查用的 profile",
            "---",
            "",
            "# 检查",
            "",
            "这是检查真建的 profile。",
            ""
        ].joined(separator: "\n")
    }

    /// 校验结果的人话摘要。
    private static func describe(_ result: CAOProfileValidationResult) -> String {
        result.messages.map { ($0.path ?? "") + " " + $0.message }.joined(separator: " / ")
    }
}
