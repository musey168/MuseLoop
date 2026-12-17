import Foundation
import MuseLoopKit

/// 票 #24 的检查：profile 的编辑、参数与校验。
///
/// 一律跑真实 cao-server：真的建一个临时 profile、真的改、真的存、真的读回来，
/// 完了真实删掉，不给别人留垃圾；不做 mock。跑不了真实依赖的用例显式 skip。
enum ProfileEditChecks {
    /// 检查用的临时 profile 名（带进程号，避免撞名）。
    static func temporaryName(_ suffix: String) -> String {
        "museloop-t24-" + suffix + "-" + String(ProcessInfo.processInfo.processIdentifier)
    }

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let store = CAOProfileStoreClient(client: client)
        let editor = CAOProfileEditorClient(client: client)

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
            runner.skip("能改职责说明与参数并存回去", serverDown)
            runner.skip("改完真的生效", serverDown)
            runner.skip("校验错误能指出错在哪", serverDown)
        } else {
            runner.check("能改职责说明与参数并存回去") {
                try checkEditAndSave(store: store, editor: editor, client: client)
            }
            runner.check("改完真的生效") {
                try checkEffect(store: store, editor: editor, client: client)
            }
            runner.check("校验错误能指出错在哪") {
                try checkValidation(store: store, editor: editor, client: client)
            }
        }

        runner.check("改职责说明不动别的字节") {
            try checkDescriptionEdit()
        }
        runner.check("改参数块不动块外的字节") {
            try checkParamsSplice()
        }
        runner.check("读不懂的参数块不改写") {
            try checkParamsRefusals()
        }
        runner.check("参数行的错误能指到字段") {
            try checkRowErrors()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：能编辑职责说明与参数。
    ///
    /// 真建一个 profile，改职责说明、改参数，校验后存回去。
    private static func checkEditAndSave(
        store: CAOProfileStoreClient,
        editor: CAOProfileEditorClient,
        client: CAOClient
    ) throws {
        let name = temporaryName("edit")
        defer { cleanup(name: name, client: client) }
        _ = try store.createProfile(name: name, content: document(name: name))

        let source = try editor.fetchSource(name: name)
        try require(source.contains("description: t24 检查用的 profile"), "原文里没有职责说明")

        // 改职责说明。
        let described = CAOProfileDescription.set("票 #24 检查改过的职责说明", in: source)
        guard let afterDescription = described.text else {
            throw CheckFailure("改职责说明被拒：" + (described.refusalReason ?? ""))
        }
        try require(
            afterDescription.contains("description: \"票 #24 检查改过的职责说明\""),
            "改完的原文里没有新的职责说明"
        )

        // 改参数。
        let rows = [
            CAOProfileParamRow(
                name: "region",
                type: "string",
                required: false,
                defaultValue: "cn-hangzhou",
                allowedText: "cn-hangzhou, cn-beijing",
                description: "要查的区"
            )
        ]
        let spliced = CAOProfileParams.splice(afterDescription, rows: rows)
        guard let afterParams = spliced.text else {
            throw CheckFailure("改参数被拒：" + (spliced.refusalReason ?? ""))
        }
        try require(afterParams.contains("params:"), "改完的原文里没有 params 块")
        try require(afterParams.contains("cn-beijing"), "改完的原文里没有允许取值")

        // 校验：服务端要认这份文档。
        let check = try editor.validate(content: afterParams)
        try require(check.valid, "服务端说这份文档不合法：" + describe(check))
        try require(check.params?["region"] != nil, "服务端没读到改过的参数")

        // 存回去。
        let result = try editor.replaceProfile(name: name, content: afterParams)
        try requireEqual(result.name, name, "存回去的 profile 名")
        print("      · 改了职责说明与一个参数，校验通过并存回 " + name)
    }

    /// 验收标准 3：保存后真实生效。
    ///
    /// 存完真的再读一遍原文与列表。
    private static func checkEffect(
        store: CAOProfileStoreClient,
        editor: CAOProfileEditorClient,
        client: CAOClient
    ) throws {
        let name = temporaryName("effect")
        defer { cleanup(name: name, client: client) }
        _ = try store.createProfile(name: name, content: document(name: name))

        let source = try editor.fetchSource(name: name)
        let rows = [
            CAOProfileParamRow(
                name: "region",
                type: "string",
                required: false,
                defaultValue: "cn-hangzhou",
                allowedText: "cn-hangzhou, cn-beijing"
            )
        ]
        let described = CAOProfileDescription.set("票 #24 检查改过的职责说明", in: source)
        guard let afterDescription = described.text,
              let afterParams = CAOProfileParams.splice(afterDescription, rows: rows).text else {
            throw CheckFailure("改不动这份文档")
        }
        _ = try editor.replaceProfile(name: name, content: afterParams)

        // 真的读回来。
        let reread = try editor.fetchSource(name: name)
        try require(
            reread.contains("票 #24 检查改过的职责说明"),
            "存完再读，职责说明没变"
        )
        try require(reread.contains("cn-beijing"), "存完再读，参数没变")

        // 列表里也是改过的（列表读的是解析后的 profile）。
        let profiles = try CAOAgentCatalogClient(client: client).fetchProfiles()
        let listed = profiles.first { $0.name == name }
        try require(listed != nil, "改过的 profile 不在列表里")
        try requireEqual(listed?.description ?? "", "票 #24 检查改过的职责说明", "列表里的职责说明")
        print("      · 存完再读，原文与列表里的职责说明、参数都是改过的")
    }

    /// 验收标准 2：校验错误显示在界面上并指出错在哪。
    ///
    /// 真发一份错的文档给服务端的校验接口：错误要带 severity 与 path。
    /// 再真存一次错的文档：服务端要拒，并且错误里也带 path。
    private static func checkValidation(
        store: CAOProfileStoreClient,
        editor: CAOProfileEditorClient,
        client: CAOClient
    ) throws {
        let name = temporaryName("bad")
        defer { cleanup(name: name, client: client) }
        _ = try store.createProfile(name: name, content: document(name: name))

        // 错的文档：int 参数的默认值不是整数。
        let bad = [
            "---",
            "name: " + name,
            "description: 故意写错的参数",
            "params:",
            "  count:",
            "    type: int",
            "    default: notanumber",
            "---",
            "",
            "body",
            ""
        ].joined(separator: "\n")

        let check = try editor.validate(content: bad)
        try require(!check.valid, "错文档却校验通过了")
        let error = check.errors.first { ($0.path ?? "").hasPrefix("params") }
        try require(error != nil, "校验结果里没有指向 params 的错：" + describe(check))
        try require(!(error?.path ?? "").isEmpty, "校验结果里没有指出错在哪个字段")
        print("      · 校验结果指到了错处：" + (error?.path ?? "") + " " + (error?.message ?? ""))

        // 真存一次：服务端要拒，错误里也要带 path。
        do {
            _ = try editor.replaceProfile(name: name, content: bad)
            throw CheckFailure("错的文档却存进去了")
        } catch let error as CAOError {
            try requireEqual(error.statusCode ?? 0, 400, "存错文档的状态码")
            let findings = CAOProfileEditorClient.findings(from: error)
            try require(
                findings.contains { ($0.path ?? "").hasPrefix("params") },
                "存错文档的错误里没有指出错在哪个字段：" + error.description
            )
            print("      · 存错文档被拒，错误里带着字段位置")
        }
    }

    // MARK: - 纯逻辑检查

    /// 改职责说明不动别的字节。
    private static func checkDescriptionEdit() throws {
        let source = [
            "---",
            "name: demo",
            "description: 原来的说明",
            "role: developer",
            "---",
            "",
            "# 正文",
            ""
        ].joined(separator: "\n")
        let edited = CAOProfileDescription.set("新的说明", in: source)
        guard let text = edited.text else {
            throw CheckFailure("改职责说明被拒：" + (edited.refusalReason ?? ""))
        }
        try require(text.contains("description: \"新的说明\""), "改完没有新的职责说明")
        try require(text.contains("role: developer"), "改职责说明动了 role")
        try require(text.contains("# 正文"), "改职责说明动了正文")
        try requireEqual(CAOProfileDescription.read(in: text) ?? "", "新的说明", "读回来的职责说明")

        // 没有 description 的文档：补一行。
        let without = "---\nname: demo\n---\n\nbody\n"
        let added = CAOProfileDescription.set("补上的说明", in: without)
        guard let addedText = added.text else {
            throw CheckFailure("补职责说明被拒：" + (added.refusalReason ?? ""))
        }
        try requireEqual(CAOProfileDescription.read(in: addedText) ?? "", "补上的说明", "补完读回来的职责说明")
        print("      · 只改 frontmatter 里的 description，其余字节不动")
    }

    /// 改参数块不动块外的字节。
    private static func checkParamsSplice() throws {
        let source = [
            "---",
            "name: demo",
            "description: 说明",
            "params:",
            "  old:",
            "    type: string",
            "---",
            "",
            "# 正文",
            ""
        ].joined(separator: "\n")
        let rows = [
            CAOProfileParamRow(name: "region", type: "string", allowedText: "a, b")
        ]
        let spliced = CAOProfileParams.splice(source, rows: rows)
        guard let text = spliced.text else {
            throw CheckFailure("改参数被拒：" + (spliced.refusalReason ?? ""))
        }
        try require(!text.contains("old:"), "旧的参数没被换掉")
        try require(text.contains("region:"), "新参数没写进去")
        try require(text.contains("enum: [\"a\", \"b\"]"), "允许取值没写进去")
        try require(text.contains("name: demo"), "改参数动了 name")
        try require(text.contains("# 正文"), "改参数动了正文")

        // 没有 params 块的文档：块插在 frontmatter 末尾。
        let without = "---\nname: demo\ndescription: 说明\n---\n\nbody\n"
        let inserted = CAOProfileParams.splice(without, rows: rows)
        guard let insertedText = inserted.text else {
            throw CheckFailure("插入参数块被拒：" + (inserted.refusalReason ?? ""))
        }
        try require(insertedText.contains("params:"), "没有插进 params 块")
        try require(
            insertedText.range(of: "params:")!.lowerBound < insertedText.range(of: "---", options: .backwards)!.lowerBound,
            "params 块插到了 frontmatter 外面"
        )
        print("      · 只改 params 块，块外的字节不动")
    }

    /// 读不懂的参数块不改写。
    private static func checkParamsRefusals() throws {
        let rows = [CAOProfileParamRow(name: "region", type: "string")]
        let cases: [(String, String)] = [
            (
                "---\nname: demo\n\"params\":\n  old: {}\n---\n",
                "键被加了引号"
            ),
            (
                "---\nname: demo\nparams: {old: 1}\n---\n",
                "写了行内值"
            ),
            (
                "---\nname: demo\nparams:\n  old: &anchor\n    type: string\n---\n",
                "用了锚点"
            ),
            (
                "没有 frontmatter 的正文\n",
                "没有 frontmatter"
            )
        ]
        for (source, reason) in cases {
            let result = CAOProfileParams.splice(source, rows: rows)
            try require(result.text == nil, reason + "的文档却改写了")
            try require(!(result.refusalReason ?? "").isEmpty, reason + "的文档没给出拒绝原因")
        }
        print("      · 读不懂的 params 块不改写，并给出原因")
    }

    /// 参数行的错误能指到字段。
    private static func checkRowErrors() throws {
        let rows = [
            CAOProfileParamRow(name: "1bad", type: "string"),
            CAOProfileParamRow(name: "need", type: "string", required: true, defaultValue: "x"),
            CAOProfileParamRow(name: "flag", type: "bool", allowedText: "true, false"),
            CAOProfileParamRow(name: "count", type: "int", defaultValue: "abc"),
            CAOProfileParamRow(name: "pick", type: "string", defaultValue: "c", allowedText: "a, b"),
            CAOProfileParamRow(name: "same", type: "string"),
            CAOProfileParamRow(name: "same", type: "string")
        ]
        let errors = CAOProfileParams.rowErrors(rows)
        try requireEqual(errors.count, rows.count, "错误条数")
        try require(errors[0].name != nil, "参数名不合法却没有报错")
        try require(errors[1].defaultValue != nil, "必填参数带默认值却没有报错")
        try require(errors[2].allowed != nil, "bool 参数带允许取值却没有报错")
        try require(errors[3].defaultValue != nil, "int 默认值不是整数却没有报错")
        try require(errors[4].defaultValue != nil, "默认值不在允许取值里却没有报错")
        try require(errors[6].name != nil, "参数重名却没有报错")
        try require(CAOProfileParams.hasErrors(rows), "有错的行却报成没错")
        print("      · 参数行的错误能指到具体字段")
    }

    // MARK: - 真实依赖的操作

    /// 真实删掉刚建的 profile。
    private static func cleanup(name: String, client: CAOClient) {
        _ = try? client.request(method: "DELETE", url: client.url(for: "/agents/profiles/" + name))
    }

    /// 检查用的 profile 文档。
    private static func document(name: String) -> String {
        [
            "---",
            "name: " + name,
            "description: t24 检查用的 profile",
            "params:",
            "  region:",
            "    description: 要查的区",
            "    type: string",
            "    required: true",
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
