import Foundation
import MuseLoopKit

/// 票 #7 的检查：终端渲染的选型结论必须有真实流支撑。
///
/// 用真实抓下来的终端字节流（app/Fixtures/terminal/）守住两条边界：
/// - 普通命令行流：最土的纯文本方案能还原九成以上，所以它够当降级；
/// - 全屏 TUI 流：同一个方案只还原一半左右的行，所以必须上终端渲染库。
/// 参照画面是 SwiftTerm 渲染同一份字节流得到的屏幕快照（tools/terminal-bench 生成）。
enum TerminalRenderChecks {
    /// 真实终端流样本目录。
    static let fixturesDirectory = RepositoryLayout.root.appendingPathComponent("app/Fixtures/terminal")

    static func run(_ runner: CheckRunner) {
        runner.check("普通命令行流：最土方案还原度在九成以上") {
            try checkPlainCommandLineStream()
        }
        runner.check("全屏 TUI 流：最土方案还原度不到九成（所以必须用终端渲染库）") {
            try checkAgentTUIStream()
        }
        runner.check("真实流的转义序列普查与实测记录一致") {
            try checkCensus()
        }
        runner.check("参照画面快照格式正确（80 列 24 行）") {
            try checkOracleSnapshotFormat()
        }
        // 实时流要连真实 cao-server：不在场就显式跳过，不做假兜底。
        let live = liveStreamCensus()
        switch live {
        case .skipped(let reason):
            runner.skip("实时终端流里确实带光标定位这类指令", reason)
        case .captured(let census):
            runner.check("实时终端流里确实带光标定位这类指令") {
                print("      · 实时流：" + census.summary)
                try require(census.totalBytes > 0, "实时流是空的")
                try require(census.csiCount > 0, "实时流里没有转义序列，说明抓到的不是终端画面")
            }
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准：终端渲染库的选型有实测支撑（能渲染真实终端流）。
    private static func checkPlainCommandLineStream() throws {
        let stream = try loadFixture("cli-sgr-stream.bin")
        let oracle = try loadSnapshot("cli-sgr-screen.txt")
        let rendered = PlainTextTerminalRenderer.render(stream)
        let fidelity = TerminalFidelity.compare(reference: oracle, candidate: rendered.lines)
        print("      · 普通命令行流：" + fidelity.summary)
        try require(
            fidelity.lineCoverage >= 0.9,
            "普通命令行流的行覆盖只有 " + String(format: "%.1f%%", fidelity.lineCoverage * 100)
                + "，达不到九成：" + fidelity.summary
        )
        try require(
            fidelity.characterRecall >= 0.9,
            "普通命令行流的字符召回只有 " + String(format: "%.1f%%", fidelity.characterRecall * 100)
        )
    }

    /// 验收标准：最土方案顶不住 agent 的全屏 TUI，这正是必须上终端渲染库的证据。
    private static func checkAgentTUIStream() throws {
        let stream = try loadFixture("codex-tui-stream.bin")
        let oracle = try loadSnapshot("codex-tui-screen.txt")
        let rendered = PlainTextTerminalRenderer.render(stream)
        let fidelity = TerminalFidelity.compare(reference: oracle, candidate: rendered.lines)
        print("      · 全屏 TUI 流：" + fidelity.summary)
        try require(
            fidelity.lineCoverage < 0.9,
            "全屏 TUI 流的行覆盖居然到了 " + String(format: "%.1f%%", fidelity.lineCoverage * 100)
                + "，选型结论要重做"
        )
        // 字符不能丢：文字都还在，只是位置丢了。
        try require(
            fidelity.characterRecall >= 0.95,
            "全屏 TUI 流的字符召回只有 " + String(format: "%.1f%%", fidelity.characterRecall * 100)
        )
    }

    /// 转义序列普查是流本身的客观属性，可以当回归基准。
    private static func checkCensus() throws {
        let stream = try loadFixture("codex-tui-stream.bin")
        let census = TerminalStreamScanner.census(stream)
        print("      · " + census.summary)
        try require(census.totalBytes > 100_000, "真实流样本只有 " + String(census.totalBytes) + " 字节")
        try require(census.csiCount > 5_000, "CSI 序列只有 " + String(census.csiCount) + " 个，样本不对")
        try require(
            (census.csiByFinalByte["m"] ?? 0) > 5_000,
            "SGR 序列只有 " + String(census.csiByFinalByte["m"] ?? 0) + " 个，样本不对"
        )
        try require(
            (census.csiByFinalByte["H"] ?? 0) > 100,
            "光标定位序列只有 " + String(census.csiByFinalByte["H"] ?? 0) + " 个，样本不对"
        )
    }

    /// 参照快照的格式：80 列 24 行，末尾是换行。
    private static func checkOracleSnapshotFormat() throws {
        for name in ["cli-sgr-screen.txt", "codex-tui-screen.txt"] {
            let lines = try loadSnapshot(name)
            try requireEqual(lines.count, 24, name + " 的行数")
            for (index, line) in lines.enumerated() {
                try require(
                    line.count <= 80,
                    name + " 第 " + String(index + 1) + " 行有 " + String(line.count) + " 个字符，超过 80"
                )
            }
        }
    }

    /// 真实服务端的实时流：证明样本不是编出来的。
    private enum LiveStream {
        case captured(TerminalStreamCensus)
        case skipped(String)
    }

    private static func liveStreamCensus() -> LiveStream {
        guard let terminalID = ProcessInfo.processInfo.environment["CAO_TERMINAL_ID"],
              !terminalID.isEmpty else {
            return .skipped("没有 CAO_TERMINAL_ID 环境变量")
        }
        let baseURL = URL(string: ProcessInfo.processInfo.environment["MUSELOOP_CAO_BASE_URL"] ?? "http://127.0.0.1:9889")!
        let result = TerminalStreamCapture.capture(terminalID: terminalID, seconds: 3, baseURL: baseURL)
        if let failure = result.failure {
            return .skipped(failure)
        }
        return .captured(TerminalStreamScanner.census(result.bytes))
    }

    // MARK: - 工具

    private static func loadFixture(_ name: String) throws -> [UInt8] {
        let url = fixturesDirectory.appendingPathComponent(name)
        guard let data = FileManager.default.contents(atPath: url.path) else {
            throw CheckFailure("缺少终端流样本：" + url.path)
        }
        return Array(data)
    }

    /// 参照画面快照：每行一行的屏幕文本。
    private static func loadSnapshot(_ name: String) throws -> [String] {
        let url = fixturesDirectory.appendingPathComponent(name)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw CheckFailure("缺少参照画面快照：" + url.path)
        }
        var lines = text.components(separatedBy: "\n")
        if lines.last?.isEmpty == true {
            lines.removeLast()
        }
        return lines
    }
}
