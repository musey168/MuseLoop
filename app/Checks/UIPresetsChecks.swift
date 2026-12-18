import Foundation
import MuseLoopKit

/// 票 #52 B12 的检查：站点只读预设（ui-presets.json）。
///
/// 跑的是真东西：真的 HTTP 往返（临时回环服务器）、真的 cao-server。
/// 不 mock 客户端；服务端没有这个文件时的行为（当没有）也是被检查的一部分。
enum UIPresetsChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("站点只读预设：服务端提供 ui-presets.json 时读得到提示词与安装项") {
            try checkAgainstServer()
        }
        runner.check("站点只读预设：服务端没有这个文件时当作没有（不报错）") {
            try checkAbsent()
        }
        runner.check("站点只读预设：服务端连不上时当作没有（不报错）") {
            try checkUnreachable()
        }
        runner.check("站点只读预设：真实 cao-server 上读它不报错") {
            try checkLiveServer()
        }
        runner.check("站点只读预设：正文不是 JSON 对象时当作没有") {
            try checkMalformed()
        }
        runner.check("站点只读预设：字段类型不对的项被丢掉") {
            try checkBadItems()
        }
        runner.check("站点一键安装：服务端说没装成时给出原因（success=false）") {
            try checkInstallRefused()
        }
        runner.check("站点一键安装：服务端报错时抛出带原因的错误") {
            try checkInstallError()
        }
    }

    /// 一个真的临时 HTTP 服务器提供 ui-presets.json。
    private static func checkAgainstServer() throws {
        let server = LoopbackJSONServer(routes: [
            "/ui-presets.json": .json(
                """
                {
                  "prompts": [
                    {"label": "站点标准评审", "text": "请按站点的评审口径检查这次改动。"}
                  ],
                  "installs": [
                    {"label": "团队评审 profile", "source": "reviewer", "provider": "claude"}
                  ]
                }
                """
            )
        ])
        let url = try server.start()
        defer { server.stop() }
        let client = CAOClient(baseURL: url, timeout: 10)
        let presets = CAOUIPresetsClient(client: client).fetch()
        try requireEqual(presets.prompts.count, 1, "提示词条数")
        try requireEqual(presets.installs.count, 1, "安装项条数")
        try requireEqual(presets.prompts[0].label, "站点标准评审", "提示词名字")
        try requireEqual(presets.prompts[0].text, "请按站点的评审口径检查这次改动。", "提示词原文")
        try requireEqual(presets.installs[0].source, "reviewer", "安装源")
        try requireEqual(presets.installs[0].provider, "claude", "安装 provider")
        print("      · 读到 " + String(presets.prompts.count) + " 条提示词、" + String(presets.installs.count) + " 条安装项")
    }

    /// 一个确定没有这个文件的临时服务（路由表里就没有它 → 404）：当作没有，不报错。
    ///
    /// 不用真的 cao-server 来测这条：部署方真把 ui-presets.json 放上去是正常事，
    /// 那时断言「服务端没有这个文件」反而会假失败。
    private static func checkAbsent() throws {
        let server = LoopbackJSONServer(routes: ["/别的路径": .json("{}")])
        let url = try server.start()
        defer { server.stop() }
        let presets = CAOUIPresetsClient(client: CAOClient(baseURL: url, timeout: 10)).fetch()
        try require(presets.isEmpty, "服务端没有 ui-presets.json（404）时却读出了东西")
        print("      · 服务端没有这个文件时当作没有（不报错、不拦界面）")
    }

    /// 服务端连不上：也是当作没有，不抛错。
    private static func checkUnreachable() throws {
        guard let port = LoopbackPorts.unusedPort() else {
            throw CheckFailure("拿不到一个没人听的本机端口")
        }
        let url = URL(string: "http://127.0.0.1:" + String(port))!
        let presets = CAOUIPresetsClient(client: CAOClient(baseURL: url, timeout: 5)).fetch()
        try require(presets.isEmpty, "服务端连不上时却读出了东西")
    }

    /// 真的 cao-server：读它不报错。
    ///
    /// 服务端有没有这个文件由部署方决定，所以这里只断言「读得到一个合法的结果」，
    /// 有就报条数，没有也正常。
    private static func checkLiveServer() throws {
        let client = CAOClient.fromEnvironment()
        let presets = CAOUIPresetsClient(client: client).fetch()
        print("      · 真实 cao-server 上读到 " + String(presets.prompts.count) + " 条提示词、"
            + String(presets.installs.count) + " 条安装项（没有这个文件时是 0）")
    }

    /// 正文不是 JSON 对象：当作没有。
    private static func checkMalformed() throws {
        let server = LoopbackJSONServer(routes: [
            "/ui-presets.json": .json("这不是 JSON")
        ])
        let url = try server.start()
        defer { server.stop() }
        let presets = CAOUIPresetsClient(client: CAOClient(baseURL: url, timeout: 10)).fetch()
        try require(presets.isEmpty, "正文不是 JSON 时却读出了东西")
    }

    /// 字段类型不对的项被丢掉，别的项照常读。
    private static func checkBadItems() throws {
        let server = LoopbackJSONServer(routes: [
            "/ui-presets.json": .json(
                """
                {
                  "prompts": [
                    {"label": "好的", "text": "正文"},
                    {"label": "没有正文"},
                    {"text": "没有名字"},
                    "不是对象"
                  ],
                  "installs": [
                    {"label": "好的", "source": "reviewer"},
                    {"label": "没有源"},
                    {"source": "reviewer"}
                  ]
                }
                """
            )
        ])
        let url = try server.start()
        defer { server.stop() }
        let presets = CAOUIPresetsClient(client: CAOClient(baseURL: url, timeout: 10)).fetch()
        try requireEqual(presets.prompts.count, 1, "提示词条数")
        try requireEqual(presets.installs.count, 1, "安装项条数")
        try requireEqual(presets.prompts[0].label, "好的", "留下的提示词")
        try requireEqual(presets.installs[0].source, "reviewer", "留下的安装项")
    }

    /// 服务端回了 success=false：回执要带出它给的原因。
    private static func checkInstallRefused() throws {
        let server = LoopbackJSONServer(routes: [
            "/agents/profiles/install": .json(
                """
                {"success": false, "message": "profile 'reviewer' 不存在"}
                """
            )
        ])
        let url = try server.start()
        defer { server.stop() }
        let store = CAOProfileStoreClient(client: CAOClient(baseURL: url, timeout: 10))
        let result = try store.installProfile(source: "reviewer")
        try require(!result.success, "服务端说没装成，结果里却是成功")
        try require(result.message.contains("不存在"), "回执里没有服务端给的原因：" + result.message)
        print("      · 没装成时回执里带着服务端给的原因：" + result.message)
    }

    /// 服务端直接报错（CAO 的安装接口失败时回 400）：错误里要带原因。
    private static func checkInstallError() throws {
        let server = LoopbackJSONServer(routes: [
            "/agents/profiles/install": .json(
                """
                {"detail": "profile name must match [A-Za-z0-9_-]+"}
                """,
                status: 400
            )
        ])
        let url = try server.start()
        defer { server.stop() }
        let store = CAOProfileStoreClient(client: CAOClient(baseURL: url, timeout: 10))
        do {
            _ = try store.installProfile(source: "reviewer")
            throw CheckFailure("服务端报错时竟然没抛错")
        } catch let error as CAOError {
            try require(
                error.detail.contains("profile name must match"),
                "错误里没有服务端给的原因：" + error.detail
            )
            print("      · 服务端报错时错误里带着原因：" + error.detail)
        }
    }
}
