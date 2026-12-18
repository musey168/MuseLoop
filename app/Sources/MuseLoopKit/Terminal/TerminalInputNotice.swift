import Foundation

/// 终端输入里「字节没原样送到」的提示（票 #51 第 2 条）。
///
/// 事实：终端协议发的是**文本帧**，服务端按 UTF-8 编码后写进 PTY。
/// 所以客户端这边遇到非法 UTF-8（例如某些终端发来的裸 0xFF 字节）时，
/// 字节会被替换成 U+FFFD 才送出去 —— agent 那边收到的是「�」，
/// 而用户完全不知道自己的字被换了。
///
/// 以前的做法只有一行日志（`terminal.input.lossy`），界面上一个字都没有：
/// 这就是静默失败。现在这件事必须让人看见，并且说清下一步怎么办。
public enum TerminalInputNotice {
    /// 发生了什么。
    public static let lossyTitle = "这段输入里有字节无法原样送达，已被替换成 U+FFFD"
    /// 下一步怎么办。
    public static let lossyNextStep = "改用 UTF-8 文本输入（复制粘贴文字），不要往终端发二进制字节"

    /// 由一次输入转换算出要显示的提示。
    ///
    /// - Parameter conversion: 输入字节的转换结果。
    /// - Returns: 无损时返回 nil（没什么要提示的）；有字节被替换时返回一句人话 + 下一步。
    public static func notice(for conversion: TerminalInputCodec.Conversion) -> String? {
        guard !conversion.lossless else { return nil }
        return lossyTitle + "。下一步：" + lossyNextStep + "。"
    }
}
