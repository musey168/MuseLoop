import Foundation

/// 终端字节流的转义序列普查结果。
///
/// 票 #7 用它回答一个问题：真实终端流里到底有多少是需要终端模拟器才能理解的指令。
/// 计数是流本身的客观属性，不依赖任何渲染实现，所以可以当回归基准用。
public struct TerminalStreamCensus: Equatable, Sendable {
    /// 流的字节总数。
    public let totalBytes: Int
    /// 可打印文本（UTF-8 文本字节）占的字节数。
    public let printableTextBytes: Int
    /// CSI 序列个数（ESC [ ... 末字节）。
    public let csiCount: Int
    /// OSC 序列个数（ESC ] ... BEL 或 ST）。
    public let oscCount: Int
    /// 其它 ESC 序列个数（ESC + 单字节）。
    public let otherEscapeCount: Int
    /// CSI 末字节分类计数，键是末字节字符，例如 "m"（SGR）、"H"（光标定位）、"K"（擦行）。
    public let csiByFinalByte: [String: Int]

    /// 转义序列总数。
    public var escapeSequenceCount: Int { csiCount + oscCount + otherEscapeCount }

    /// 转义序列占流的比例，0…1。
    public var escapeByteRatio: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(escapeSequenceCount) / Double(totalBytes)
    }

    /// 一行人话摘要，给检查输出和测量报告用。
    public var summary: String {
        let csiDetail = csiByFinalByte
            .sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value)" }
            .joined(separator: " ")
        return "字节 \(totalBytes)，可打印文本 \(printableTextBytes) 字节，"
            + "转义序列 \(escapeSequenceCount) 个（CSI \(csiCount)、OSC \(oscCount)、其它 \(otherEscapeCount)）"
            + (csiDetail.isEmpty ? "" : "，CSI 分类 [" + csiDetail + "]")
    }
}

/// 终端字节流的转义序列扫描器。
///
/// 只做一件事：把字节流里的转义序列分类计数，不解释语义。
/// 状态机按 VT/ANSI 的字节结构走：
/// - ESC [ 开头是 CSI，直到遇到 0x40…0x7E 的末字节；
/// - ESC ] 开头是 OSC，直到 BEL(0x07) 或 ST(ESC 反斜杠)；
/// - 其余 ESC + 一个字节是短序列。
public struct TerminalStreamScanner {
    /// 扫一遍流，返回普查结果。
    public static func census(_ bytes: [UInt8]) -> TerminalStreamCensus {
        var csiByFinalByte: [String: Int] = [:]
        var csiCount = 0
        var oscCount = 0
        var otherEscapeCount = 0
        var printableTextBytes = 0

        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            guard byte == 0x1B else {
                // 0x20…0x7E 是 ASCII 可打印；0x80 以上按 UTF-8 多字节处理。
                if byte >= 0x20 || byte >= 0x80 {
                    printableTextBytes += 1
                }
                index += 1
                continue
            }

            // ESC 之后没有内容：流被截断，按短序列处理。
            guard index + 1 < bytes.count else {
                otherEscapeCount += 1
                index += 1
                continue
            }

            let next = bytes[index + 1]
            if next == 0x5B {  // ESC [  → CSI
                var cursor = index + 2
                while cursor < bytes.count, !(0x40...0x7E).contains(bytes[cursor]) {
                    cursor += 1
                }
                if cursor < bytes.count {
                    let finalByte = String(UnicodeScalar(bytes[cursor]))
                    csiByFinalByte[finalByte, default: 0] += 1
                    csiCount += 1
                    index = cursor + 1
                } else {
                    // 没等到末字节：按截断的 CSI 记一次。
                    csiCount += 1
                    index = bytes.count
                }
            } else if next == 0x5D {  // ESC ]  → OSC
                var cursor = index + 2
                var closed = false
                while cursor < bytes.count {
                    if bytes[cursor] == 0x07 {
                        cursor += 1
                        closed = true
                        break
                    }
                    if bytes[cursor] == 0x1B, cursor + 1 < bytes.count, bytes[cursor + 1] == 0x5C {
                        cursor += 2
                        closed = true
                        break
                    }
                    cursor += 1
                }
                oscCount += 1
                index = closed ? cursor : bytes.count
            } else {
                otherEscapeCount += 1
                index += 2
            }
        }

        return TerminalStreamCensus(
            totalBytes: bytes.count,
            printableTextBytes: printableTextBytes,
            csiCount: csiCount,
            oscCount: oscCount,
            otherEscapeCount: otherEscapeCount,
            csiByFinalByte: csiByFinalByte
        )
    }
}
