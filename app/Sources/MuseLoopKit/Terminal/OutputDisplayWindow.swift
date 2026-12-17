import Foundation

/// 一段输出在界面上显示的窗口。
///
/// 为什么要有窗口：终端输出可能有几 MB，一次性把整段塞进 SwiftUI 的
/// Text 会让主线程卡住（排版要按字符走一遍）。所以界面只显示尾部
/// 固定大小的一段，并把「前面被省掉多少」明说，让用户知道还有上文。
public struct OutputDisplayWindow: Equatable, Sendable {
    /// 显示用的文字（尾部窗口）。
    public let text: String
    /// 原始内容的总字节数。
    public let totalBytes: Int
    /// 窗口里实际显示的字节数。
    public let shownBytes: Int
    /// 前面被省掉的字节数。
    public let droppedBytes: Int

    public init(text: String, totalBytes: Int, shownBytes: Int, droppedBytes: Int) {
        self.text = text
        self.totalBytes = totalBytes
        self.shownBytes = shownBytes
        self.droppedBytes = droppedBytes
    }

    /// 是不是被截断过（前面有内容没显示）。
    public var isTruncated: Bool {
        droppedBytes > 0
    }

    /// 界面上的一句话说明。
    public var summaryText: String {
        if !isTruncated {
            return "共 " + String(totalBytes) + " 字节，全部显示"
        }
        return "共 " + String(totalBytes) + " 字节，显示最后 " + String(shownBytes)
            + " 字节（前面 " + String(droppedBytes) + " 字节用范围读取看）"
    }
}

/// 造显示窗口、剥 ANSI 控制码、按字节切范围。
///
/// 都是纯函数：不碰网络、不碰界面，方便直接检查。
public enum OutputDisplay {
    /// 界面默认显示多少字节。
    public static let defaultMaxBytes = 128 * 1024

    /// 取尾部窗口。
    ///
    /// - Parameters:
    ///   - text: 原始文字。
    ///   - maxBytes: 最多显示多少字节。
    /// - Returns: 显示窗口（含被省掉的字节数）。
    public static func makeWindow(
        from text: String,
        maxBytes: Int = OutputDisplay.defaultMaxBytes
    ) -> OutputDisplayWindow {
        let total = text.utf8.count
        guard maxBytes > 0, total > maxBytes else {
            return OutputDisplayWindow(text: text, totalBytes: total, shownBytes: total, droppedBytes: 0)
        }
        // 先按字节切尾巴，再用 UTF-8 容错解码，避免切在多字节字符中间。
        let bytes = Array(text.utf8)
        let tail = Array(bytes.suffix(maxBytes))
        var decoded = String(decoding: tail, as: UTF8.self)
        // 切在行中间不好看：丢掉第一行之前那半行。
        if let firstNewline = decoded.firstIndex(of: "\n") {
            decoded = String(decoded[decoded.index(after: firstNewline)...])
        }
        let shown = decoded.utf8.count
        return OutputDisplayWindow(
            text: decoded,
            totalBytes: total,
            shownBytes: shown,
            droppedBytes: total - shown
        )
    }

    /// 按字节切一段出来（范围读取的本地切片）。
    ///
    /// 偏移超出末尾时返回空字符串（跟服务端一个脾气）。
    ///
    /// - Parameters:
    ///   - text: 原始文字。
    ///   - offset: 起始字节偏移。
    ///   - length: 最多取多少字节。
    public static func slice(
        from text: String,
        offset: Int,
        length: Int
    ) -> String {
        guard offset >= 0, length > 0 else { return "" }
        let bytes = Array(text.utf8)
        guard offset < bytes.count else { return "" }
        let end = min(bytes.count, offset + length)
        return String(decoding: Array(bytes[offset..<end]), as: UTF8.self)
    }

    /// 去掉 ANSI 控制码（颜色、光标移动之类）。
    ///
    /// 与复刻基准 CAO Web UI 的 OutputViewer 同一套规则：CSI 序列与
    /// OSC 序列都去掉，其余原样保留。
    public static func strippingANSI(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            guard character == "\u{1B}" else {
                result.append(character)
                index += 1
                continue
            }
            // CSI：ESC [ 若干参数 一个结尾字母
            if index + 1 < characters.count, characters[index + 1] == "[" {
                var cursor = index + 2
                while cursor < characters.count, !isANSIFinal(characters[cursor]) {
                    cursor += 1
                }
                index = min(cursor + 1, characters.count)
                continue
            }
            // OSC：ESC ] ... BEL 或 ESC ] ... ESC \
            if index + 1 < characters.count, characters[index + 1] == "]" {
                var cursor = index + 2
                while cursor < characters.count {
                    if characters[cursor] == "\u{07}" {
                        cursor += 1
                        break
                    }
                    if characters[cursor] == "\u{1B}", cursor + 1 < characters.count,
                       characters[cursor + 1] == "\\" {
                        cursor += 2
                        break
                    }
                    cursor += 1
                }
                index = cursor
                continue
            }
            // 其它两字节转义：整个丢掉。
            index = min(index + 2, characters.count)
        }
        return result
    }

    /// CSI 序列的结尾字母。
    private static func isANSIFinal(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard scalars.count == 1, let scalar = scalars.first else { return false }
        return (scalar.value >= 0x40 && scalar.value <= 0x5A)
            || (scalar.value >= 0x61 && scalar.value <= 0x7A)
    }
}
