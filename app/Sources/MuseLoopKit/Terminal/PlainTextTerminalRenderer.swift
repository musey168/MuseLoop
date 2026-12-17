import Foundation

/// 最土的终端渲染：把 PTY 原始字节还原成纯文本行。
///
/// 这是票 #7 评估出来的"最土但顶一部分"方案——不模拟光标、不解析颜色，
/// 只把转义序列丢掉、把可打印字符按行拼起来。它是终端渲染库缺席时的兜底，
/// 也是评估终端渲染库时用来对照的"下限"实现。
///
/// 已知能力边界（实测见 docs/measurements/terminal-render-fidelity.md）：
/// - 能还原纯命令行输出（没有转义定位的流）；
/// - 不能还原全屏 TUI（agent 那种带光标定位、擦行、备用屏的界面），
///   因为字符位置信息在转义序列里，丢掉就丢了。
public struct PlainTextTerminalRenderer {
    /// 渲染结果：纯文本行 + 字节流普查。
    public struct Rendered: Equatable, Sendable {
        /// 还原出来的文本行（去掉行尾空格）。
        public let lines: [String]
        /// 字节流的转义序列普查。
        public let census: TerminalStreamCensus
    }

    /// 渲染一段终端字节流。
    public static func render(_ bytes: [UInt8]) -> Rendered {
        var lines: [String] = []
        var currentLine: [Character] = []
        var column = 0
        var textRun: [UInt8] = []

        /// 把攒下的可打印字节写进当前行。
        func flushTextRun() {
            guard !textRun.isEmpty else { return }
            let text = String(decoding: textRun, as: UTF8.self)
            textRun.removeAll(keepingCapacity: true)
            for character in text {
                if column < currentLine.count {
                    currentLine[column] = character
                } else {
                    // 中间补空格：列号跳过的地方不能凭空少字。
                    while currentLine.count < column {
                        currentLine.append(" ")
                    }
                    currentLine.append(character)
                }
                column += 1
            }
        }

        /// 结束当前行。
        func commitLine() {
            flushTextRun()
            lines.append(trimTrailingSpaces(String(currentLine)))
            currentLine.removeAll(keepingCapacity: true)
            column = 0
        }

        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            switch byte {
            case 0x1B:
                flushTextRun()
                // 跳过整个转义序列：CSI 到末字节，OSC 到 BEL 或 ST，其它 ESC + 1 字节。
                if index + 1 < bytes.count, bytes[index + 1] == 0x5B {
                    var cursor = index + 2
                    while cursor < bytes.count, !(0x40...0x7E).contains(bytes[cursor]) {
                        cursor += 1
                    }
                    index = min(cursor + 1, bytes.count)
                } else if index + 1 < bytes.count, bytes[index + 1] == 0x5D {
                    var cursor = index + 2
                    while cursor < bytes.count {
                        if bytes[cursor] == 0x07 {
                            cursor += 1
                            break
                        }
                        if bytes[cursor] == 0x1B, cursor + 1 < bytes.count, bytes[cursor + 1] == 0x5C {
                            cursor += 2
                            break
                        }
                        cursor += 1
                    }
                    index = cursor
                } else {
                    index = min(index + 2, bytes.count)
                }
            case 0x0A:  // 换行
                flushTextRun()
                commitLine()
                index += 1
            case 0x0D:  // 回到行首，后面的字覆盖写
                flushTextRun()
                column = 0
                index += 1
            case 0x08:  // 退格
                flushTextRun()
                column = max(0, column - 1)
                index += 1
            case 0x09:  // 制表：补到下一个 8 的倍数
                flushTextRun()
                let next = ((column / 8) + 1) * 8
                while column < next {
                    if column < currentLine.count {
                        currentLine[column] = " "
                    } else {
                        currentLine.append(" ")
                    }
                    column += 1
                }
                index += 1
            case 0x07, 0x00:
                // 响铃与空字节：丢掉。
                index += 1
            default:
                textRun.append(byte)
                index += 1
            }
        }
        flushTextRun()
        if !currentLine.isEmpty {
            lines.append(trimTrailingSpaces(String(currentLine)))
        }

        return Rendered(lines: lines, census: TerminalStreamScanner.census(bytes))
    }

    /// 去掉行尾空格。
    private static func trimTrailingSpaces(_ line: String) -> String {
        var characters = Array(line)
        while let last = characters.last, last == " " {
            characters.removeLast()
        }
        return String(characters)
    }
}
