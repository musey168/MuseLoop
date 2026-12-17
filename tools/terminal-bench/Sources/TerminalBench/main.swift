import Foundation
import MuseLoopKit
import SwiftTerm

// 票 #7 的实测台。
//
// 三个子命令：
//   capture <terminalId> <out.bin> [秒数]  从真实 cao-server 的终端 WebSocket 抓原始字节
//   screen  <fixture.bin> [--out 快照.txt]  用 SwiftTerm 渲染成屏幕文本（参照画面）
//   compare <fixture.bin>                  参照画面与最土方案的画面还原度 + 吞吐

@main
struct TerminalBenchMain {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            printUsage()
            exit(2)
        }
        switch command {
        case "capture":
            await runCapture(Array(arguments.dropFirst()))
        case "screen":
            runScreen(Array(arguments.dropFirst()))
        case "compare":
            runCompare(Array(arguments.dropFirst()))
        case "plain":
            runPlain(Array(arguments.dropFirst()))
        default:
            printUsage()
            exit(2)
        }
    }

    static func printUsage() {
        print("用法：")
        print("  TerminalBench capture <terminalId> <out.bin> [秒数]")
        print("  TerminalBench screen  <fixture.bin> [--cols 80] [--rows 24] [--out 快照.txt]")
        print("  TerminalBench compare <fixture.bin> [--cols 80] [--rows 24]")
        print("  TerminalBench plain  <fixture.bin>")
    }
}

// MARK: - capture：抓真实终端流

/// 从 cao-server 的终端 WebSocket 抓原始 PTY 字节。
/// 走的是 App 将来要走的那条路（URLSessionWebSocketTask + 二进制帧），不是模拟出来的。
func runCapture(_ arguments: [String]) async {
    guard arguments.count >= 2 else {
        print("capture 需要 terminalId 与输出路径")
        exit(2)
    }
    let terminalID = arguments[0]
    let outputPath = arguments[1]
    let seconds = arguments.count >= 3 ? (Double(arguments[2]) ?? 8) : 8

    let baseURL = ProcessInfo.processInfo.environment["MUSELOOP_CAO_BASE_URL"] ?? "http://127.0.0.1:9889"
    guard let parsed = URL(string: baseURL),
          let url = URL(string: "ws://" + (parsed.host ?? "127.0.0.1")
            + ":" + (parsed.port.map(String.init) ?? "9889")
            + "/terminals/" + terminalID + "/ws") else {
        print("拼不出 WebSocket 地址")
        exit(2)
    }

    let task = URLSession.shared.webSocketTask(with: url)
    task.resume()
    var chunks: [Data] = []
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        do {
            let message = try await task.receive()
            if case .data(let data) = message {
                chunks.append(data)
            }
        } catch {
            print("收流中断：" + error.localizedDescription)
            break
        }
    }
    task.cancel(with: .goingAway, reason: nil)
    var all = Data()
    for chunk in chunks {
        all.append(chunk)
    }
    do {
        try all.write(to: URL(fileURLWithPath: outputPath))
    } catch {
        print("写文件失败：" + error.localizedDescription)
        exit(1)
    }
    print("抓到 " + String(all.count) + " 字节 → " + outputPath)
}

// MARK: - screen / compare：参照实现与最土方案对照

/// SwiftTerm 的空委托：终端模拟器只需要一个安静的实现。
final class NullDelegate: TerminalDelegate {
    func showCursor(source: Terminal) {}
    func hideCursor(source: Terminal) {}
    func send(source: Terminal, data: ArraySlice<UInt8>) {}
}

/// 参照画面：用 SwiftTerm（终端渲染库）把流渲染成屏幕文本。
func renderReference(_ bytes: [UInt8], cols: Int, rows: Int) -> [String] {
    let delegate = NullDelegate()
    let terminal = Terminal(delegate: delegate)
    terminal.resize(cols: cols, rows: rows)
    terminal.feed(buffer: bytes[...])
    var lines: [String] = []
    for row in 0..<rows {
        var line = ""
        for col in 0..<cols {
            // SwiftTerm 的空格子是 NUL 字符，取文本时要当空格处理。
            let raw = terminal.getText(col: col, row: row) ?? ""
            let text = raw.replacingOccurrences(of: String(UnicodeScalar(0)), with: "")
            line += text.isEmpty ? " " : text
        }
        lines.append(line)
    }
    return lines
}

/// 解析子命令里的 --cols / --rows / --out。
func parseOptions(_ arguments: [String]) -> (cols: Int, rows: Int, output: String?) {
    var cols = 80
    var rows = 24
    var output: String? = nil
    var index = 0
    while index < arguments.count {
        switch arguments[index] {
        case "--cols":
            cols = Int(arguments[index + 1]) ?? cols
            index += 2
        case "--rows":
            rows = Int(arguments[index + 1]) ?? rows
            index += 2
        case "--out":
            output = arguments[index + 1]
            index += 2
        default:
            index += 1
        }
    }
    return (cols, rows, output)
}

func runScreen(_ arguments: [String]) {
    guard let path = arguments.first,
          let bytes = FileManager.default.contents(atPath: path) else {
        print("读不了输入文件")
        exit(2)
    }
    let options = parseOptions(Array(arguments.dropFirst()))
    let reference = renderReference([UInt8](bytes), cols: options.cols, rows: options.rows)
    let text = reference.joined(separator: "\n") + "\n"
    if let output = options.output {
        try? text.write(toFile: output, atomically: true, encoding: .utf8)
        print("参照画面 " + String(options.cols) + "×" + String(options.rows) + " → " + output)
    } else {
        print(text, terminator: "")
    }
}

func runCompare(_ arguments: [String]) {
    guard let path = arguments.first,
          let bytes = FileManager.default.contents(atPath: path) else {
        print("读不了输入文件")
        exit(2)
    }
    let options = parseOptions(Array(arguments.dropFirst()))
    let raw = [UInt8](bytes)

    let referenceStart = Date()
    let reference = renderReference(raw, cols: options.cols, rows: options.rows)
    let referenceMilliseconds = Date().timeIntervalSince(referenceStart) * 1000

    let candidateStart = Date()
    let rendered = PlainTextTerminalRenderer.render(raw)
    let candidateMilliseconds = Date().timeIntervalSince(candidateStart) * 1000

    let fidelity = TerminalFidelity.compare(reference: reference, candidate: rendered.lines)
    // 屏幕窗口对比：参照是 24 行屏幕，候选是整段历史；
    // 把候选截到同样行数再比，才是"同一块屏幕"的公平比较。
    let tailLines = Array(rendered.lines.suffix(reference.count))
    let tailFidelity = TerminalFidelity.compare(reference: reference, candidate: tailLines)

    print("文件：" + path)
    print("流规模：" + rendered.census.summary)
    print("参照画面（SwiftTerm " + String(options.cols) + "×" + String(options.rows) + "）："
        + String(format: "%.1f", referenceMilliseconds) + " ms，"
        + "非空行 " + String(reference.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count))
    print("候选画面（最土纯文本）：" + String(format: "%.1f", candidateMilliseconds) + " ms，"
        + "非空行 " + String(rendered.lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count))
    print("还原度（整段历史对屏幕）：" + fidelity.summary)
    print("还原度（同尺寸窗口对屏幕）：" + tailFidelity.summary)

    // 吞吐：把流重复 20 次，量每秒能处理多少字节。
    let repeats = 20
    let candidateThroughputStart = Date()
    for _ in 0..<repeats {
        _ = PlainTextTerminalRenderer.render(raw)
    }
    let candidateThroughput = Double(raw.count * repeats) / Date().timeIntervalSince(candidateThroughputStart)
    let referenceThroughputStart = Date()
    for _ in 0..<repeats {
        _ = renderReference(raw, cols: options.cols, rows: options.rows)
    }
    let referenceThroughput = Double(raw.count * repeats) / Date().timeIntervalSince(referenceThroughputStart)
    print(String(format: "吞吐：最土纯文本 %.2f MB/s，SwiftTerm %.2f MB/s", candidateThroughput / 1_048_576, referenceThroughput / 1_048_576))
}

// MARK: - plain：打印最土方案渲染出来的文本

func runPlain(_ arguments: [String]) {
    guard let path = arguments.first,
          let bytes = FileManager.default.contents(atPath: path) else {
        print("读不了输入文件")
        exit(2)
    }
    let rendered = PlainTextTerminalRenderer.render([UInt8](bytes))
    for line in rendered.lines {
        print(line)
    }
}
