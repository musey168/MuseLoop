import Foundation
import MuseLoopKit

/// 票 #47 的真实行为检查：hc 模板与 keep。
///
/// 全部连真实的 hc：
/// - 模板清单：临时建一个模板文件，读清单，看得到它；用完删掉；
/// - 启动模板：按模板起一个 terminal，确认它是活的；
/// - keep：给活着的 terminal 开 keep，确认 keep 标记写进去了；
/// - 恢复：起一个 keep 的 terminal，让它的进程被信号打死，等它原地恢复。
///
/// 临时 terminal 与临时模板都自己起自己收，不碰别人的东西。
enum TemplatesKeepChecks {
    /// 临时模板放哪儿。
    static let templateDirectory = NSString(string: "~/.config/herdr-core/templates").expandingTildeInPath
    /// 恢复的等待上限（秒）：hc 的恢复有一条宽限期。
    static let recoveryTimeout: TimeInterval = 40

    /// 跑这一组检查。
    static func run(_ runner: CheckRunner) {
        guard HCTransport.locateBinary() != nil else {
            runner.skip("hc 模板清单", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            runner.skip("按模板启动 terminal", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            runner.skip("给 terminal 开 keep", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            runner.skip("丢失的 terminal 按 keep 恢复", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            return
        }

        let client = HCClient.fromEnvironment()
        let templateName = "zz-museloop-check-" + String(ProcessInfo.processInfo.processIdentifier)
        let templatePath = templateDirectory + "/" + templateName + ".md"
        var startedAddresses: [String] = []

        // 临时模板：命令跑 /bin/sh，没有副作用。
        do {
            try FileManager.default.createDirectory(
                atPath: templateDirectory,
                withIntermediateDirectories: true
            )
            try writeTemplate(name: templateName, path: templatePath)
        } catch {
            runner.skip("hc 模板清单", "建临时模板失败：" + error.localizedDescription)
            runner.skip("按模板启动 terminal", "建临时模板失败：" + error.localizedDescription)
            runner.skip("给 terminal 开 keep", "建临时模板失败：" + error.localizedDescription)
            runner.skip("丢失的 terminal 按 keep 恢复", "建临时模板失败：" + error.localizedDescription)
            return
        }
        defer {
            try? FileManager.default.removeItem(atPath: templatePath)
        }

        // 1. 模板清单。
        runner.check("hc 模板清单能读到模板") {
            let templates = try client.templatesList()
            guard let found = templates.first(where: { $0.name == templateName }) else {
                throw CheckFailure("清单里没有 " + templateName + "，读到的有 " + templates.map { $0.name }.joined(separator: ","))
            }
            try requireEqual(found.description, "MuseLoop 临时检查模板", "模板说明")
            try require(found.isUsable, "模板自己报错了：" + (found.error ?? ""))
        }

        // 2. 按模板起一个 terminal。
        runner.check("按模板启动的 terminal 是活的") {
            let terminal = try client.runTemplate(
                name: templateName,
                task: "MuseLoop 检查",
                terminalName: "zzmlchk" + String(UInt16.random(in: 100...999))
            )
            startedAddresses.append(terminal.address)
            try requireEqual(terminal.state, "live", "terminal 状态")
            try requireEqual(terminal.template, templateName, "terminal 用的模板")
        }

        // 3. 给活着的 terminal 开 keep。
        runner.check("给活着的 terminal 开 keep") {
            let terminal = try client.terminalRun(
                argv: ["sh", "-c", "sleep 300"],
                name: "zzmlkeep" + String(UInt16.random(in: 100...999))
            )
            startedAddresses.append(terminal.address)
            try requireEqual(terminal.keep, false, "刚起时的 keep")
            let updated = try client.setKeep(terminal.address, keep: true)
            try require(updated.keep, "terminal.keep 回来的 keep 不是 true")
            let readBack = try client.terminalGet(terminal.address)
            try require(readBack.keep, "再读一次 keep 不是 true")
        }

        // 4. 丢失的 terminal 按 keep 恢复。
        runner.check("丢失的 terminal 按 keep 原地恢复") {
            let terminal = try client.terminalRun(
                argv: ["sh", "-c", "kill -9 $$"],
                name: "zzmllost" + String(UInt16.random(in: 100...999)),
                keep: true
            )
            startedAddresses.append(terminal.address)
            try require(terminal.keep, "起的时候 keep 不是 true")
            // 等 hc 的宽限期过去：terminal 会原地重启一个 shell。
            let deadline = Date().addingTimeInterval(TemplatesKeepChecks.recoveryTimeout)
            var recovered = false
            var lastReason = ""
            while Date() < deadline {
                let current = try client.terminalGet(terminal.address)
                lastReason = current.reason ?? ""
                if current.reason == nil, current.argv.first != "sh", current.state == "live" {
                    recovered = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            try require(
                recovered,
                "等了 " + String(Int(TemplatesKeepChecks.recoveryTimeout)) + " 秒 terminal 也没恢复（原因：" + lastReason + "）"
            )
        }

        // 收尾：把自己起的 terminal 都关掉。
        for address in startedAddresses {
            _ = try? client.call("terminal.kill", ["terminal": address])
        }
        for address in startedAddresses {
            _ = try? client.call("terminal.rm", ["terminal": address])
        }
    }

    /// 写一个临时模板文件：frontmatter 是 name / description / command，正文是给 agent 的消息。
    private static func writeTemplate(name: String, path: String) throws {
        let content = """
        ---
        name: (name)
        description: MuseLoop 临时检查模板
        command: /bin/sh
        ---
        MuseLoop 检查用的模板正文。
        """
        try content.write(toFile: path, atomically: true, encoding: .utf8)
    }
}
