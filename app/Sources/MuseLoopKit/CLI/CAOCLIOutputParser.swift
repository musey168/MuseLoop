import Foundation

/// 解析 cao 命令行的文本输出。
///
/// CAO 命令行没有 --json 这类稳定机器格式：多数命令输出纯文本
/// （例如 "Session ID: xxx"），少数命令（例如 decisions status）直接输出 JSON。
/// 所以这里按三种形态认：
/// - JSON 对象或数组：解析成键值条目；
/// - 一行 "键: 值" 的文本：解析成键值条目；
/// - 其余：按纯文本行保留。
///
/// 关键约定：解析不吞错。认不出来时原文一字不改地留着，
/// 并在 parseNote 里写清为什么没认出来，绝不丢内容、绝不假装解析成功。
public enum CAOCLIOutputParser {
    /// 输出形态。
    public enum Format: String, Sendable, Equatable {
        /// JSON 对象或数组。
        case json
        /// 一行一个 "键: 值"。
        case keyValue
        /// 纯文本行。
        case plain
    }

    /// 一条键值。
    public struct Entry: Sendable, Equatable {
        /// 键名。
        public let key: String
        /// 值。
        public let value: String

        public init(key: String, value: String) {
            self.key = key
            self.value = value
        }
    }

    /// 解析结果。
    public struct Parsed: Sendable, Equatable {
        /// 认出来的形态。
        public let format: Format
        /// 键值条目（纯文本形态时为空）。
        public let entries: [Entry]
        /// 原文按行切开（空行已去掉）。
        public let lines: [String]
        /// 原文，一字不改。
        public let raw: String
        /// 解析说明：认不出来或降级时写清原因；一切正常时为空。
        public let parseNote: String?

        public init(
            format: Format,
            entries: [Entry],
            lines: [String],
            raw: String,
            parseNote: String?
        ) {
            self.format = format
            self.entries = entries
            self.lines = lines
            self.raw = raw
            self.parseNote = parseNote
        }

        /// 是不是解析出了结构化条目。
        public var isStructured: Bool {
            !self.entries.isEmpty
        }
    }

    /// 解析一段输出。永远不抛异常：解析不了就退回纯文本并写明原因。
    public static func parse(_ text: String) -> Parsed {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if trimmed.isEmpty {
            return Parsed(
                format: .plain,
                entries: [],
                lines: [],
                raw: text,
                parseNote: "命令没有输出任何内容"
            )
        }

        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if let data = text.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) {
                return Parsed(
                    format: .json,
                    entries: entries(from: object),
                    lines: lines,
                    raw: text,
                    parseNote: nil
                )
            }
            // 看着像 JSON 却解析不了：内容原样留着，并说清没认出来的原因。
            return Parsed(
                format: .plain,
                entries: [],
                lines: lines,
                raw: text,
                parseNote: "输出看着像 JSON 但解析失败，已按纯文本原样保留"
            )
        }

        let keyValues = keyValueEntries(lines: lines)
        if !keyValues.isEmpty {
            return Parsed(format: .keyValue, entries: keyValues, lines: lines, raw: text, parseNote: nil)
        }
        return Parsed(format: .plain, entries: [], lines: lines, raw: text, parseNote: nil)
    }

    /// 从 JSON 对象或数组里取键值条目。
    private static func entries(from object: Any) -> [Entry] {
        if let dictionary = object as? [String: Any] {
            return dictionary.keys.sorted().compactMap { key in
                guard let value = dictionary[key] else { return nil }
                return Entry(key: key, value: describe(value))
            }
        }
        if let array = object as? [Any] {
            return array.enumerated().compactMap { index, item in
                if let dictionary = item as? [String: Any] {
                    let text = dictionary.keys.sorted()
                        .map { key in key + "=" + describe(dictionary[key] ?? NSNull()) }
                        .joined(separator: " ")
                    return Entry(key: "[" + String(index) + "]", value: text)
                }
                return Entry(key: "[" + String(index) + "]", value: describe(item))
            }
        }
        return [Entry(key: "output", value: describe(object))]
    }

    /// 把 JSON 值翻成一行文本。
    private static func describe(_ value: Any) -> String {
        if value is NSNull { return "" }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        if let dictionary = value as? [String: Any] {
            return dictionary.keys.sorted()
                .map { key in key + "=" + describe(dictionary[key] ?? NSNull()) }
                .joined(separator: " ")
        }
        if let array = value as? [Any] {
            return array.map { describe($0) }.joined(separator: " ")
        }
        return String(describing: value)
    }

    /// 从 "键: 值" 的行里取键值。不是这个形态的行不算数。
    private static func keyValueEntries(lines: [String]) -> [Entry] {
        var entries: [Entry] = []
        for line in lines {
            guard let separator = line.firstIndex(of: ":") else { continue }
            let key = String(line[line.startIndex..<separator]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            entries.append(Entry(key: key, value: value))
        }
        // 全部行都认得才算键值形态，否则退回纯文本（避免把一半行当结构、一半丢掉）。
        return entries.count == lines.count ? entries : []
    }
}
