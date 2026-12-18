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
        runner.check("站点只读预设：正文不是 JSON 对象时当作没有") {
            try checkMalformed()
        }
        runner.check("站点只读预设：字段类型不对的项被丢掉") {
            try checkBadItems()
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

    /// 真的 cao-server 上没有这个文件（这是常见情况）：当作没有，不报错。
    private static func checkAbsent() throws {
        let client = CAOClient.fromEnvironment()
        let presets = CAOUIPresetsClient(client: client).fetch()
        try require(presets.isEmpty, "服务端没有 ui-presets.json，却读出了东西")
        print("      · 服务端没有这个文件时当作没有（不报错、不拦界面）")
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
}
