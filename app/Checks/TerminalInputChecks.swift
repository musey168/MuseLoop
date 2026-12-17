import Foundation
import MuseLoopKit

/// 票 #13 的检查：终端输入与尺寸。
///
/// 一律跑真链路：真 cao-server、真终端 WebSocket、真 agent（真的 codex 终端）、
/// 真 herdr-core。不做 mock；真依赖不在场时显式 skip。
///
/// 三条验收标准对应的检查：
/// - 输入的文字与快捷键真实送达 agent；
/// - 调整窗口尺寸后服务端尺寸同步；
/// - 中文与多字节输入不丢字。
///
/// 给后面票的一个实测约束（别再踩）：
/// 文字与回车必须分两帧送、间隔约 2 秒。合成一帧时，服务端那一次「写进 PTY」
/// 会把回车当成粘贴内容的一部分，agent 的输入框不会提交（画面上看得到文字，
/// 但 agent 不干活）。终端画面那条路每个按键本来就是单独一帧，不受影响；
/// 输入框那条路是先发文字、隔 2 秒再单独发 0x0D。
struct TerminalInputChecks {
    /// 真链路的观测结果。
    struct LiveScenario {
        /// 真 agent 的画面里出现了这段文字。
        var asciiEchoed = false
        /// 「中」「文」各自的 UTF-8 字节都在回显里出现了。
        var chineseSeen: [String: Bool] = [:]
        /// 回显里出现了 U+FFFD 替换字符（说明字节被弄丢了）。
        var replacementSeen = false
        /// agent 干活时留下的标记（例如 esc to interrupt）。
        var agentMarkers: [String] = []
        /// 改尺寸之前服务端上的尺寸。
        var sizeBefore: (cols: Int, rows: Int)?
        /// 改尺寸之后服务端上的尺寸。
        var sizeAfter: (cols: Int, rows: Int)?
        /// 收到的字节数。
        var byteCount = 0
        /// 去掉 ANSI 转义后的画面尾部（失败时打给人看）。
        var plainTail = ""
        /// 收流期间出的错。
        var streamError = ""
    }

    static func run(_ runner: CheckRunner) {
        checkCodecRoundTrip(runner)
        checkFrameShape(runner)

        // 真服务端不在场就把依赖它的用例显式跳过，不记成失败。
        let client = CAOClient.fromEnvironment()
        var setupFailure: String? = nil
        do {
            _ = try client.health()
        } catch {
            setupFailure = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + describe(error)
        }

        var scenario: LiveScenario?
        if setupFailure == nil {
            let result = runLiveScenario(client: client)
            if let failure = result.setupFailure {
                setupFailure = failure
            } else {
                scenario = result.scenario
            }
        }

        if let setupFailure {
            runner.skip("终端输入：文字与快捷键真实送达 agent", setupFailure)
            runner.skip("终端尺寸：改窗口后服务端尺寸同步", setupFailure)
            runner.skip("终端输入：中文与多字节不丢字", setupFailure)
            return
        }
        guard let scenario else {
            runner.skip("终端输入：文字与快捷键真实送达 agent", "真链路没有跑起来")
            runner.skip("终端尺寸：改窗口后服务端尺寸同步", "真链路没有跑起来")
            runner.skip("终端输入：中文与多字节不丢字", "真链路没有跑起来")
            return
        }

        runner.check("终端输入：文字与快捷键真实送达 agent") {
            try checkInputReachedAgent(scenario)
        }
        runner.check("终端尺寸：改窗口后服务端尺寸同步") {
            try checkResizeSynced(scenario)
        }
        runner.check("终端输入：中文与多字节不丢字") {
            try checkMultibyteIntact(scenario)
        }
    }

    // MARK: - 不依赖服务端的检查

    /// 字节转文本必须无损：服务端是把字符串按 UTF-8 编码后写进 PTY 的，
    /// 客户端这边转一次、服务端再编一次，两次之后还得是同样的字节。
    private static func checkCodecRoundTrip(_ runner: CheckRunner) {
        runner.check("终端输入：按键字节转协议文本是无损的") {
            let samples: [[UInt8]] = [
                Array("MUSELOOP".utf8),
                Array("中文输入".utf8),
                Array("emoji 🚀".utf8),
                [0x1B, 0x5B, 0x41],
                [0x03],
                [0x0D]
            ]
            for sample in samples {
                let conversion = TerminalInputCodec.text(fromBytes: sample)
                try require(
                    conversion.lossless,
                    "这段字节转成文本后不无损：" + String(decoding: sample, as: UTF8.self)
                )
                try requireEqual(
                    Array(conversion.text.utf8),
                    sample,
                    "转换后再编码的字节"
                )
            }
        }
    }

    /// 控制帧的形状：服务端按 type 分支，字段名错了就静默不做事。
    private static func checkFrameShape(_ runner: CheckRunner) {
        runner.check("终端输入：控制帧是服务端认得的形状") {
            let input = TerminalControlFrame.input("中")
            let inputObject = try JSONSerialization.jsonObject(with: Data(input.utf8)) as? [String: Any]
            try requireEqual(inputObject?["type"] as? String ?? "", "input", "输入帧的 type")
            try requireEqual(inputObject?["data"] as? String ?? "", "中", "输入帧的 data")

            let resize = TerminalControlFrame.resize(rows: 40, cols: 120)
            let resizeObject = try JSONSerialization.jsonObject(with: Data(resize.utf8)) as? [String: Any]
            try requireEqual(resizeObject?["type"] as? String ?? "", "resize", "尺寸帧的 type")
            try requireEqual((resizeObject?["rows"] as? NSNumber)?.intValue ?? 0, 40, "尺寸帧的行数")
            try requireEqual((resizeObject?["cols"] as? NSNumber)?.intValue ?? 0, 120, "尺寸帧的列数")
        }
    }

    // MARK: - 真链路

    /// 真链路跑一遍：建真 session、真连终端 WebSocket、真发输入与尺寸、真看服务端尺寸。
    private static func runLiveScenario(client: CAOClient) -> (scenario: LiveScenario?, setupFailure: String?) {
        // 1. 选一个能用的 profile（真读服务端清单，不写死）。
        let catalog = CAOAgentCatalogClient(client: client)
        let profiles: [CAOAgentProfile]
        do {
            profiles = try catalog.fetchProfiles()
        } catch {
            return (nil, "读不到真实 profile 清单：" + describe(error))
        }
        guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
            return (nil, "服务端一个 profile 都没有")
        }

        // 2. 建真 session（provider 用 codex：本机的 codex CLI 是装好的）。
        let creator = CAOSessionCreator(client: client)
        let created: CAOCreatedSession
        do {
            created = try creator.create(
                CAOSessionCreateRequest(agentProfile: profile.name, provider: "codex")
            )
        } catch {
            return (nil, "建不出真 session：" + describe(error))
        }

        defer { deleteSession(client: client, sessionName: created.sessionName) }

        // 3. 连真终端 WebSocket。
        let sink = ByteSink()
        let sessionBox = SessionBox()
        let streamClient = TerminalStreamClient(client: client)
        let streamTask = Task {
            do {
                try await streamClient.stream(
                    terminalID: created.terminalID,
                    onBytes: { bytes in sink.append(bytes) },
                    onSession: { session in sessionBox.store(session) }
                )
            } catch {
                sink.setError(describe(error))
            }
        }
        defer {
            sessionBox.session?.close()
            streamTask.cancel()
        }

        // 4. 等连接握手完成（拿到 session 才能发帧）。
        let deadline = Date().addingTimeInterval(20)
        while sessionBox.session == nil, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard let session = sessionBox.session else {
            return (nil, "终端 WebSocket 没连上：" + (sink.error ?? "等不到握手完成"))
        }

        var scenario = LiveScenario()

        // 5. 改尺寸之前，先读一次服务端上的尺寸（真 herdr-core 记录）。
        scenario.sizeBefore = serverSize(terminalID: created.terminalID)

        // 6. 发尺寸帧，然后读一次服务端上的尺寸。
        session.sendResize(rows: 40, cols: 120)
        Thread.sleep(forTimeInterval: 2)
        scenario.sizeAfter = serverSize(terminalID: created.terminalID)

        // 7. 发输入：文字一帧，回车（快捷键）单独一帧。
        //
        // 文字与回车必须分开送：合在一帧里，服务端那一次「写进 PTY」会把回车当成
        // 粘贴内容的一部分，agent 的输入框不会提交（实测过）。
        let probe = "MUSELOOP_PROBE 中文"
        session.sendInput(probe)
        Thread.sleep(forTimeInterval: 2)
        session.sendInput("\r")

        // 8. 收真字节：等 agent 干完活（出现干活标记就收工）。
        let collectDeadline = Date().addingTimeInterval(60)
        var markers: [String] = []
        while Date() < collectDeadline {
            let bytes = sink.bytes
            let plain = stripANSI(bytes)
            markers = Self.agentMarkers(in: plain)
            if !markers.isEmpty {
                break
            }
            Thread.sleep(forTimeInterval: 0.5)
        }

        // 9. 汇总观测。
        let bytes = sink.bytes
        scenario.byteCount = bytes.count
        scenario.streamError = sink.error ?? ""
        scenario.asciiEchoed = containsUTF8(bytes, "MUSELOOP_PROBE")
        scenario.chineseSeen["中"] = containsUTF8(bytes, "中")
        scenario.chineseSeen["文"] = containsUTF8(bytes, "文")
        scenario.replacementSeen = containsUTF8(bytes, "\u{FFFD}")
        scenario.agentMarkers = markers
        scenario.plainTail = String(stripANSI(bytes).suffix(600))
        return (scenario, nil)
    }

    /// 验收标准 1：输入的文字与快捷键真实送达 agent。
    private static func checkInputReachedAgent(_ scenario: LiveScenario) throws {
        try require(
            scenario.asciiEchoed,
            "真 agent 的画面里没有出现输入的文字 MUSELOOP_PROBE（收到的字节 " + String(scenario.byteCount) + "）"
        )
        try require(
            !scenario.agentMarkers.isEmpty,
            "回车（快捷键）没有让 agent 动手干活，画面里看不到干活标记。收到的字节 "
                + String(scenario.byteCount) + "，画面尾部：" + scenario.plainTail
        )
        print("      · agent 画面里出现了输入的文字；干活标记：" + scenario.agentMarkers.joined(separator: "、"))
    }

    /// 验收标准 2：调整窗口尺寸后服务端尺寸同步。
    private static func checkResizeSynced(_ scenario: LiveScenario) throws {
        guard let before = scenario.sizeBefore, let after = scenario.sizeAfter else {
            throw CheckFailure("读不到服务端上的终端尺寸（herdr-core 没报这个 terminal）")
        }
        try require(
            before.cols != after.cols || before.rows != after.rows,
            "发完尺寸帧以后服务端尺寸没变，还是 " + String(before.cols) + "×" + String(before.rows)
        )
        try requireEqual(after.cols, 120, "服务端上的列数")
        try requireEqual(after.rows, 40, "服务端上的行数")
        print("      · 服务端尺寸从 " + String(before.cols) + "×" + String(before.rows)
            + " 变成 " + String(after.cols) + "×" + String(after.rows))
    }

    /// 验收标准 3：中文与多字节输入不丢字。
    private static func checkMultibyteIntact(_ scenario: LiveScenario) throws {
        for character in ["中", "文"] {
            try require(
                scenario.chineseSeen[character] ?? false,
                "输入里的「" + character + "」没有原样出现在回显里（说明字节被弄坏了）"
            )
        }
        try require(
            !scenario.replacementSeen,
            "回显里出现了 U+FFFD 替换字符，说明多字节输入被破坏了"
        )
        print("      · 「中」「文」的 UTF-8 字节都原样到了 agent，回显里没有替换字符")
    }

    // MARK: - 真链路辅助

    /// 读服务端上这个 terminal 的真实尺寸（真 herdr-core 的 terminal.list）。
    ///
    /// CAO 建 terminal 时给 herdr-core 打了 cao.terminal_id 标签，靠它对上号。
    private static func serverSize(terminalID: String) -> (cols: Int, rows: Int)? {
        let client = HCClient.fromEnvironment()
        defer { client.close() }
        guard let terminals = try? client.terminalList() else { return nil }
        guard let terminal = terminals.first(where: { $0.labels["cao.terminal_id"] == terminalID }),
              let cols = terminal.cols,
              let rows = terminal.rows else {
            return nil
        }
        return (cols, rows)
    }

    /// 建完用完的 session 要删掉，不给别人的 CAO 留垃圾。
    private static func deleteSession(client: CAOClient, sessionName: String) {
        guard !sessionName.isEmpty else { return }
        _ = try? client.request(method: "DELETE", path: "/sessions/" + sessionName)
    }

    /// agent 干活时在画面上留下的标记。
    private static func agentMarkers(in plain: String) -> [String] {
        let candidates = ["esc to interrupt", "Working(", "Worked for"]
        return candidates.filter { plain.contains($0) }
    }

    /// 判断一段字节里有没有这个字符串的 UTF-8 编码。
    private static func containsUTF8(_ bytes: [UInt8], _ text: String) -> Bool {
        let needle = Array(text.utf8)
        guard !needle.isEmpty, bytes.count >= needle.count else { return false }
        for start in 0...(bytes.count - needle.count) {
            if Array(bytes[start..<(start + needle.count)]) == needle {
                return true
            }
        }
        return false
    }

    /// 去掉 ANSI 转义序列，只留人看的文字。
    private static func stripANSI(_ bytes: [UInt8]) -> String {
        let characters = Array(String(decoding: bytes, as: UTF8.self))
        var output = ""
        var index = 0
        while index < characters.count {
            if characters[index] == "\u{1B}", index + 1 < characters.count, characters[index + 1] == "[" {
                var cursor = index + 2
                while cursor < characters.count, !("a"..."z").contains(characters[cursor]) {
                    cursor += 1
                }
                index = min(cursor + 1, characters.count)
                continue
            }
            output.append(characters[index])
            index += 1
        }
        return output
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// 跨线程收字节的小口袋。
    final class ByteSink: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [UInt8] = []
        private var failure = ""

        func append(_ bytes: [UInt8]) {
            lock.lock()
            storage.append(contentsOf: bytes)
            lock.unlock()
        }

        func setError(_ message: String) {
            lock.lock()
            failure = message
            lock.unlock()
        }

        var bytes: [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }

        var error: String? {
            lock.lock()
            defer { lock.unlock() }
            return failure.isEmpty ? nil : failure
        }
    }

    /// 跨线程传连接的小口袋。
    final class SessionBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: TerminalStreamSession?

        func store(_ session: TerminalStreamSession) {
            lock.lock()
            storage = session
            lock.unlock()
        }

        var session: TerminalStreamSession? {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }
}
