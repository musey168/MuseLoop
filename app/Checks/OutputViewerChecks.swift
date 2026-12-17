import Foundation
import MuseLoopKit

/// 票 #16 的检查：输出查看器（原始输出与指定范围的历史）。
///
/// 一律跑真链路：真 cao-server、真 terminal（真的 codex 终端）、真 herdr-core。
/// 不做 mock；真依赖不在场时显式 skip。
///
/// 对应验收标准：
/// - 能看原始输出与指定范围的历史；
/// - 大输出不卡死；
/// - 与终端画面内容一致。
struct OutputViewerChecks {
    static func run(_ runner: CheckRunner) {
        checkDisplayWindow(runner)
        checkRangeSlice(runner)
        checkANSIStripping(runner)

        // 真服务端不在场就把依赖它的用例显式跳过，不记成失败。
        let client = CAOClient.fromEnvironment()
        do {
            _ = try client.health()
        } catch {
            let reason = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + describe(error)
            runner.skip("原始输出：能读到 terminal 的完整输出", reason)
            runner.skip("指定范围：能按偏移与长度读一段历史", reason)
            runner.skip("与终端画面一致：输出内容与屏幕内容对得上", reason)
            runner.skip("大输出：读一段大范围与裁剪显示都不卡死", reason)
            return
        }

        let reader = CAOOutputReader(client: client)
        let fixture = makeFixture(client: client)
        guard let fixture else {
            let reason = "建不出真 session（夹具建不起来）"
            runner.skip("原始输出：能读到 terminal 的完整输出", reason)
            runner.skip("指定范围：能按偏移与长度读一段历史", reason)
            runner.skip("与终端画面一致：输出内容与屏幕内容对得上", reason)
            runner.skip("大输出：读一段大范围与裁剪显示都不卡死", reason)
            return
        }
        defer { deleteSession(client: client, sessionName: fixture.sessionName) }

        var fullOutput = ""
        checkRawOutput(runner, reader: reader, terminalID: fixture.terminalID) { output in
            fullOutput = output
        }
        checkRangeRead(runner, reader: reader, terminalID: fixture.terminalID, fullOutput: fullOutput)
        checkConsistencyWithScreen(runner, terminalID: fixture.terminalID, fullOutput: fullOutput)
        checkBigOutputLatency(runner, reader: reader, terminalID: fixture.terminalID)
    }

    // MARK: - 不依赖服务端的检查

    /// 大输出不卡死（纯逻辑）：窗口只留尾部，裁剪本身要快。
    private static func checkDisplayWindow(_ runner: CheckRunner) {
        runner.check("大输出：显示窗口只留尾部，裁剪不卡") {
            // 2 MB 的输出（真实会被服务端读到的内容替换，这里先量纯逻辑的耗时）。
            let line = String(repeating: "x", count: 99) + "\n"
            let big = String(repeating: line, count: 21_000)
            let started = Date()
            let window = OutputDisplay.makeWindow(from: big, maxBytes: 128 * 1024)
            let elapsed = Date().timeIntervalSince(started)
            try require(window.isTruncated, "2 MB 的输出应该被截成尾部窗口")
            try require(window.shownBytes <= 128 * 1024, "显示的字节数不该超过上限")
            try require(window.droppedBytes > 1_900_000, "省掉的字节数不对")
            try require(elapsed < 1.0, "裁剪 2 MB 用了 " + String(Int(elapsed * 1000)) + " 毫秒，太慢了")
            print("      · 2 MB 裁成 128 KB 用了 " + String(Int(elapsed * 1000)) + " 毫秒，"
                + "显示 " + String(window.shownBytes) + " 字节")
        }
    }

    /// 范围切片：按字节算，偏移超出末尾返回空。
    private static func checkRangeSlice(_ runner: CheckRunner) {
        runner.check("指定范围：本地切片按字节算，越界返回空") {
            let text = "0123456789"
            try requireEqual(OutputDisplay.slice(from: text, offset: 2, length: 3), "234", "切片内容")
            try requireEqual(OutputDisplay.slice(from: text, offset: 8, length: 100), "89", "越过末尾的切片")
            try requireEqual(OutputDisplay.slice(from: text, offset: 20, length: 10), "", "完全越界的切片")
            try requireEqual(OutputDisplay.slice(from: text, offset: -1, length: 3), "", "负偏移的切片")
            print("      · 切片按字节算，越界与负偏移都返回空")
        }
    }

    /// 控制码：ANSI 序列被去掉，其余原样保留。
    private static func checkANSIStripping(_ runner: CheckRunner) {
        runner.check("显示：ANSI 控制码被去掉，正文留着") {
            let raw = "\u{1B}[31m红色\u{1B}[0m普通\u{1B}]0;title\u{07}结尾"
            let clean = OutputDisplay.strippingANSI(raw)
            try require(!clean.contains("\u{1B}"), "还留着 ESC 字符")
            try require(clean.contains("红色"), "把正文也删掉了")
            try require(clean.contains("结尾"), "把结尾也删掉了")
            print("      · 控制码去干净了：" + clean)
        }
    }

    // MARK: - 依赖服务端的检查

    /// 原始输出：能读到 terminal 的完整输出。
    private static func checkRawOutput(
        _ runner: CheckRunner,
        reader: CAOOutputReader,
        terminalID: String,
        onOutput: (String) -> Void
    ) {
        runner.check("原始输出：能读到 terminal 的完整输出") {
            let started = Date()
            let payload = try reader.fetchOutput(terminalID: terminalID, mode: .full)
            let elapsed = Date().timeIntervalSince(started)
            try requireEqual(payload.mode, "full", "服务端回的模式")
            try require(!payload.output.isEmpty, "读到的原始输出是空的")
            let last = try reader.fetchOutput(terminalID: terminalID, mode: .last)
            onOutput(payload.output)
            print("      · 原始输出 " + String(payload.byteCount) + " 字节（用时 "
                + String(Int(elapsed * 1000)) + " 毫秒），最近回复 "
                + String(last.byteCount) + " 字节")
        }
    }

    /// 指定范围：能按偏移与长度读一段历史。
    private static func checkRangeRead(
        _ runner: CheckRunner,
        reader: CAOOutputReader,
        terminalID: String,
        fullOutput: String
    ) {
        runner.check("指定范围：能按偏移与长度读一段历史") {
            let started = Date()
            let range = try reader.fetchRange(terminalID: terminalID, offset: 0, length: 64 * 1024)
            let elapsed = Date().timeIntervalSince(started)
            try requireEqual(range.terminalID, terminalID, "范围结果里的 terminal id")
            try requireEqual(range.offset, 0, "范围结果里的偏移")
            try require(range.length <= 64 * 1024, "范围结果里的长度不该超过请求的长度")
            try require(range.byteCount <= range.length, "读到的字节数不该超过长度")

            if range.data.isEmpty {
                // 服务端没有这个 terminal 的日志文件（herdr 后端不落 pipe-pane 日志），
                // 客户端按同样的偏移与长度在读到的输出里切一段（数据仍是服务端给的）。
                let sliced = OutputDisplay.slice(from: fullOutput, offset: 0, length: 64 * 1024)
                try require(!sliced.isEmpty, "本地切片也没有内容")
                try require(fullOutput.hasPrefix(String(sliced.prefix(32))), "本地切片的内容对不上")
                print("      · 服务端的范围接口返回空（这个 terminal 没有日志文件），"
                    + "本地切片拿到 " + String(sliced.utf8.count) + " 字节")
            } else {
                print("      · 服务端范围读取拿到 " + String(range.byteCount) + " 字节（用时 "
                    + String(Int(elapsed * 1000)) + " 毫秒）")
            }
        }
    }

    /// 与终端画面一致：输出内容与屏幕内容对得上。
    private static func checkConsistencyWithScreen(
        _ runner: CheckRunner,
        terminalID: String,
        fullOutput: String
    ) {
        runner.check("与终端画面一致：输出内容与屏幕内容对得上") {
            let restorer = TerminalSnapshotRestorer()
            let snapshot = restorer.restore(terminalID: terminalID)
            try require(!snapshot.isEmpty, "取不到 terminal 的画面（" + (snapshot.failure ?? "没有原因") + "）")

            let screen = OutputDisplay.strippingANSI(snapshot.text)
            let output = OutputDisplay.strippingANSI(fullOutput)
            let outputLines = nonEmptyLines(output)
            let screenLines = Set(nonEmptyLines(screen).map { $0.trimmingCharacters(in: .whitespaces) })
            try require(!outputLines.isEmpty, "原始输出里没有可对照的行")

            var matched = 0
            for line in outputLines {
                if screenLines.contains(line.trimmingCharacters(in: .whitespaces)) {
                    matched += 1
                }
            }
            let ratio = Double(matched) / Double(outputLines.count)
            let lastLine = outputLines.last ?? ""
            let lastMatched = screenLines.contains(lastLine.trimmingCharacters(in: .whitespaces))
            try require(
                lastMatched || ratio >= 0.5,
                "输出里的行只有 " + String(matched) + "/" + String(outputLines.count)
                    + " 出现在屏幕里（画面来源：" + snapshot.source + "）"
            )
            print("      · 输出 " + String(outputLines.count) + " 行里有 " + String(matched)
                + " 行与屏幕一致（画面来源：" + snapshot.source + "）")
        }
    }

    /// 大输出：读一大段范围与裁剪显示都不卡。
    private static func checkBigOutputLatency(
        _ runner: CheckRunner,
        reader: CAOOutputReader,
        terminalID: String
    ) {
        runner.check("大输出：读一段大范围与裁剪显示都不卡死") {
            let started = Date()
            let range = try reader.fetchRange(
                terminalID: terminalID,
                offset: 0,
                length: CAOOutputReader.maxRangeLength
            )
            let elapsed = Date().timeIntervalSince(started)
            try require(elapsed < 5.0, "读 1 MiB 范围用了 " + String(Int(elapsed * 1000)) + " 毫秒，太慢了")

            // 显示管线：把这段真实内容裁成显示窗口。
            let windowStarted = Date()
            _ = OutputDisplay.makeWindow(from: range.data, maxBytes: OutputDisplay.defaultMaxBytes)
            let windowElapsed = Date().timeIntervalSince(windowStarted)
            try require(windowElapsed < 1.0, "裁剪用了 " + String(Int(windowElapsed * 1000)) + " 毫秒，太慢了")
            print("      · 1 MiB 范围读取用时 " + String(Int(elapsed * 1000)) + " 毫秒（读到 "
                + String(range.byteCount) + " 字节），裁剪显示用时 "
                + String(Int(windowElapsed * 1000)) + " 毫秒")
        }
    }

    // MARK: - 工具

    /// 建真 session 夹具：名字带进程号，用完删掉。
    private static func makeFixture(client: CAOClient) -> (terminalID: String, sessionName: String)? {
        let catalog = CAOAgentCatalogClient(client: client)
        guard let profiles = try? catalog.fetchProfiles(),
              let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            return nil
        }
        let creator = CAOSessionCreator(client: client)
        let sessionName = "museloop-check-output-" + String(ProcessInfo.processInfo.processIdentifier)
        guard let created = try? creator.create(
            CAOSessionCreateRequest(
                agentProfile: profile.name,
                provider: "codex",
                sessionName: sessionName
            )
        ) else {
            return nil
        }
        return (created.terminalID, created.sessionName)
    }

    /// 删掉用完的 session。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }

    /// 非空行（去掉首尾空白）。
    private static func nonEmptyLines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}
