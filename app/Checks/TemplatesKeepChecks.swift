import Foundation
import Darwin
import MuseLoopKit

/// 票 #47 的真实行为检查：hc 模板与 keep。
///
/// 全部连真实的 hc：
/// - 模板清单：临时建一个模板文件，读清单，看得到它；用完删掉；
/// - 启动模板：按模板起一个 terminal，确认它是活的、第一条消息送出去了；
/// - keep：给活着的 terminal 开 keep，确认 keep 标记写进去了，terminal 照旧活着；
/// - 恢复：让 keep 的 terminal 被信号打死（丢失），确认它在原地重启了一个 shell；
/// - 终态：正常退出的 terminal 即使开着 keep 也不会恢复（keep 只管「丢失」）。
///
/// 这些检查跑在专用的 hc session（museloop-check）里，不碰 cao / default session，
/// 也不动本会话的 terminal。临时模板与临时 terminal 都自己起自己收。
enum TemplatesKeepChecks {
    /// 专用 hc session 名：跟 cao / default 分开，测试终端不落到别人那儿。
    static let sessionName = ProcessInfo.processInfo.environment["MUSELOOP_CHECK_HC_SESSION"] ?? "museloop-check"
    /// 临时模板放哪儿。
    static let templateDirectory = NSString(string: "~/.config/herdr-core/templates").expandingTildeInPath
    /// 恢复的等待上限（秒）：hc 的恢复有一条宽限期（实测约 3 秒）。
    static let recoveryTimeout: TimeInterval = 40

    /// 跑这一组检查。
    static func run(_ runner: CheckRunner) {
        guard HCTransport.locateBinary() != nil else {
            runner.skip("hc 模板清单", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            runner.skip("按模板启动 terminal", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            runner.skip("keep 让 terminal 存活", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            runner.skip("丢失的 terminal 按 keep 原地恢复", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            runner.skip("正常退出的 terminal 不恢复", "本机没有 hc 可执行文件，跑不了真实 herdr-core")
            return
        }

        let client = HCClient(session: sessionName, timeout: 30)
        // 临时模板名带进程号：撞名的概率可以忽略，也不会碰到别人的模板。
        let templateName = "zz-museloop-check-" + String(ProcessInfo.processInfo.processIdentifier)
        let templatePath = templateDirectory + "/" + templateName + ".md"
        var startedAddresses: [String] = []

        // 临时模板：跑 /bin/sh，没有副作用；ready: quiet 让它不用等 agent 状态就绪。
        do {
            try FileManager.default.createDirectory(
                atPath: templateDirectory,
                withIntermediateDirectories: true
            )
            try writeTemplate(name: templateName, path: templatePath)
        } catch {
            runner.skip("hc 模板清单", "建临时模板失败：" + error.localizedDescription)
            runner.skip("按模板启动 terminal", "建临时模板失败：" + error.localizedDescription)
            runner.skip("keep 让 terminal 存活", "建临时模板失败：" + error.localizedDescription)
            runner.skip("丢失的 terminal 按 keep 原地恢复", "建临时模板失败：" + error.localizedDescription)
            runner.skip("正常退出的 terminal 不恢复", "建临时模板失败：" + error.localizedDescription)
            return
        }
        defer {
            try? FileManager.default.removeItem(atPath: templatePath)
        }

        // 1. 模板清单。
        runner.check("hc 模板清单能读到模板") {
            let templates = try client.templatesList()
            guard let found = templates.first(where: { $0.name == templateName }) else {
                throw CheckFailure(
                    "清单里没有 " + templateName + "，读到的有 "
                        + templates.map { $0.name }.joined(separator: ",")
                )
            }
            try requireEqual(found.description, "MuseLoop 临时检查模板", "模板说明")
            try require(found.isUsable, "模板自己报错了：" + (found.error ?? ""))
        }

        // 2. 按模板起一个 terminal。
        runner.check("按模板启动的 terminal 是活的，第一条消息送出去了") {
            let terminal = try client.runTemplate(
                name: templateName,
                task: "MuseLoop 检查",
                terminalName: "zzmlchk" + String(UInt16.random(in: 100...999))
            )
            startedAddresses.append(terminal.address)
            try requireEqual(terminal.state, "live", "terminal 状态")
            try requireEqual(terminal.template, templateName, "terminal 用的模板")
            try requireEqual(terminal.firstMessageSent, true, "第一条消息有没有送出去")
            let readBack = try client.terminalGet(terminal.address)
            try requireEqual(readBack.state, "live", "再读一次的状态")
        }

        // 3. keep 让 terminal 活着。
        runner.check("开 keep 之后 terminal 照旧活着，keep 标记写进去了") {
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
            try requireEqual(readBack.state, "live", "开 keep 之后的状态")
        }

        // 4. 丢失的 terminal 按 keep 原地恢复。
        runner.check("丢失的 terminal 按 keep 原地恢复") {
            let terminal = try client.terminalRun(
                argv: ["sh", "-c", "sleep 300"],
                name: "zzmllost" + String(UInt16.random(in: 100...999)),
                keep: true
            )
            startedAddresses.append(terminal.address)
            try require(terminal.keep, "起的时候 keep 不是 true")
            guard let pid = terminal.pid else {
                throw CheckFailure("这个 terminal 没有进程号，杀不掉")
            }
            // 用信号打死它：这就是「丢失」（没有退出码）。
            try killBySignal(pid: pid)

            // 先等它真的丢了。
            let lostDeadline = Date().addingTimeInterval(15)
            var lost = false
            while Date() < lostDeadline {
                let current = try client.terminalGet(terminal.address)
                if current.reason == "signaled" {
                    lost = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.3)
            }
            try require(lost, "打了信号之后没看到丢失（reason 不是 signaled）")

            // 再等它原地恢复：同一个地址，进程换了（hc 把它重启成一个 shell）。
            let deadline = Date().addingTimeInterval(recoveryTimeout)
            var recovered = false
            var lastState = ""
            while Date() < deadline {
                let current = try client.terminalGet(terminal.address)
                lastState = current.state + "/" + (current.reason ?? "-")
                if current.state == "live", current.reason == nil, current.pid != pid {
                    recovered = true
                    break
                }
                Thread.sleep(forTimeInterval: 0.3)
            }
            try require(
                recovered,
                "等了 " + String(Int(recoveryTimeout)) + " 秒 terminal 也没恢复（最后状态：" + lastState + "）"
            )
        }

        // 5. 终态：正常退出不是「丢失」，即使开着 keep 也不会恢复。
        runner.check("正常退出的 terminal 不恢复（keep 只管丢失）") {
            let terminal = try client.terminalRun(
                argv: ["sh", "-c", "exit 0"],
                name: "zzmldone" + String(UInt16.random(in: 100...999)),
                keep: true
            )
            startedAddresses.append(terminal.address)
            Thread.sleep(forTimeInterval: 2)
            let current = try client.terminalGet(terminal.address)
            try requireEqual(current.reason, "exited", "正常退出后的 reason")
            try requireEqual(current.state, "finished", "正常退出后的状态")
            // 再等一会儿：终态的 terminal 不会自己变回 live。
            Thread.sleep(forTimeInterval: 3)
            let later = try client.terminalGet(terminal.address)
            try requireEqual(later.state, "finished", "等一会儿之后的状态")
            try requireEqual(later.reason, "exited", "等一会儿之后的 reason")
        }

        // 6. CAO 的 terminal：按标签反查 hc 地址，再读 keep（只读，不动别人的终端）。
        let keepController = TerminalKeepController()
        let caoMap: TerminalMapResult
        do {
            caoMap = try keepController.mapClient.fetchMap()
        } catch {
            runner.skip(
                "CAO terminal 的 keep 能按映射读出来",
                "读不到 CAO 的 terminal 列表：" + error.localizedDescription
            )
            caoMap = TerminalMapResult(terminals: [], anomalies: [])
        }
        if let mapped = caoMap.terminals.first(where: { $0.hcAddress != nil }) {
            runner.check("CAO terminal 的 keep 能按映射读出来") {
                let enabled = try keepController.keepEnabled(caoTerminalID: mapped.caoTerminalID)
                // 读到的要么开要么关，重要的是没读崩、且读的就是那条 terminal。
                try requireEqual(
                    mapped.keep,
                    enabled,
                    "映射里的 keep 与按地址读到的 keep（" + mapped.caoTerminalID + "）"
                )
            }
        } else {
            runner.skip("CAO terminal 的 keep 能按映射读出来", "现在没有能对上 hc 的 CAO terminal")
        }

        // 收尾：把自己起的 terminal 都关掉并删掉，不给别人留垃圾。
        for address in startedAddresses {
            _ = try? client.call("terminal.kill", ["terminal": address])
        }
        for address in startedAddresses {
            _ = try? client.call("terminal.rm", ["terminal": address])
        }
    }

    /// 写一个临时模板文件。
    ///
    /// frontmatter 是逐行的 `键: 值`（herdr-core 自己解析，不是完整 YAML）：
    /// `command` 必填，`description` 是一句话说明，`ready: quiet` 表示不用等
    /// agent 的状态上报就算就绪。正文是给 agent 的第一条消息。
    private static func writeTemplate(name: String, path: String) throws {
        let content = """
        ---
        description: MuseLoop 临时检查模板
        command: /bin/sh
        ready: quiet
        ---
        MuseLoop 检查用的模板正文（\(name)）。
        """
        try content.write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// 用 SIGKILL 打死一个进程号：模拟「丢失」（没有退出码的那种死法）。
    private static func killBySignal(pid: Int) throws {
        guard kill(Int32(pid), SIGKILL) == 0 else {
            throw CheckFailure("打信号失败：errno " + String(Darwin.errno))
        }
    }
}
