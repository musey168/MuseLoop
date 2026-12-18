import Foundation

/// profile 文档的文本层：frontmatter 的定位与改写。
///
/// profile 文档是带 YAML frontmatter 的 markdown（CAO 的形状）。
/// 这里只做「按行定位与改写」这一件事，不解析 YAML：
/// - 改写只碰目标那几行，块外的字节一个都不动；
/// - 遇到自己读不懂的写法（块标量、锚点、跨行值）就拒绝改写，把文档原样留给文本框。
public enum CAOProfileDocumentText {
    /// 一份文档的按行切分。
    public struct Lines {
        /// 每行的正文（不含行尾）。
        public var texts: [String]
        /// 每行的行尾（"\n" 或 "\r\n"；最后一行没有行尾时是空串）。
        public var eols: [String]
    }

    /// 按行切一份文档：保留行尾，区分 \n 与 \r\n。
    ///
    /// 按 unicode scalar 走（不是按 Character）：Swift 把 "\r\n" 当成**一个**
    /// Character（grapheme cluster），按 Character 迭代时永远等不到单独的 "\n"，
    /// CRLF 文档会整篇当成一行 —— 克隆/导入 CRLF 文档时 frontmatter 就定位不到，
    /// name 改不了（服务端回 400）。
    public static func split(_ text: String) -> Lines {
        var texts: [String] = []
        var eols: [String] = []
        var current: [Unicode.Scalar] = []
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                var eol = "\n"
                if current.last == "\r" {
                    current.removeLast()
                    eol = "\r\n"
                }
                texts.append(String(String.UnicodeScalarView(current)))
                eols.append(eol)
                current = []
            } else {
                current.append(scalar)
            }
        }
        texts.append(String(String.UnicodeScalarView(current)))
        eols.append("")
        return Lines(texts: texts, eols: eols)
    }

    /// 把切开的行拼回文档。
    public static func join(_ lines: Lines) -> String {
        var out = ""
        for index in lines.texts.indices {
            out += lines.texts[index]
            if index < lines.eols.count {
                out += lines.eols[index]
            }
        }
        return out
    }

    /// frontmatter 在文档里的位置。
    public struct Frontmatter {
        /// frontmatter 里的第一行在文档中的行号（"---" 的下一行）。
        public let firstLine: Int
        /// frontmatter 结束行（那行 "---"）在文档中的行号。
        public let closingLine: Int
    }

    /// 找出 frontmatter 的位置。文档没有 frontmatter 时返回 nil。
    ///
    /// 规则：文档第一行是 "---"，且后面有一行 "---" 结束它。
    public static func frontmatter(of lines: Lines) -> Frontmatter? {
        guard let first = lines.texts.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            return nil
        }
        var index = 1
        while index < lines.texts.count {
            if lines.texts[index].trimmingCharacters(in: .whitespaces) == "---" {
                return Frontmatter(firstLine: 1, closingLine: index)
            }
            index += 1
        }
        return nil
    }

    /// 一行是不是「顶格的 key: value」形式，且 key 就是给定的名字。
    ///
    /// 只认裸 key：带引号、带锚点或带标签的写法读不出来，返回 false。
    public static func isBareKeyLine(_ line: String, key: String) -> Bool {
        let prefix = key + ":"
        guard line.hasPrefix(prefix) else { return false }
        let rest = String(line.dropFirst(prefix.count))
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" || rest.first == "#" else {
            return false
        }
        return true
    }

    /// 一行是不是顶格（没有前导空白）。
    public static func isTopLevel(_ line: String) -> Bool {
        guard let first = line.first else { return true }
        return first != " " && first != "\t"
    }

    /// 一行是不是空行或注释行。
    public static func isBlankOrComment(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || trimmed.hasPrefix("#")
    }

    /// 这一行后面是不是还接着值（引号或括号没闭上）。
    ///
    /// 保守判断：读不准就当成没闭上，改写时宁可拒绝。
    public static func leavesValueOpen(_ line: String) -> Bool {
        let characters = Array(line)
        var depth = 0
        var canStart = true
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == " " || character == "\t" {
                index += 1
                continue
            }
            if character == "#" && (index == 0 || characters[index - 1] == " " || characters[index - 1] == "\t") {
                break
            }
            if canStart && (character == "\"" || character == "'") {
                let quote = character
                var cursor = index + 1
                var closed = false
                while cursor < characters.count {
                    if quote == "\"" && characters[cursor] == "\\" {
                        cursor += 2
                        continue
                    }
                    if characters[cursor] == quote {
                        if quote == "'" && cursor + 1 < characters.count && characters[cursor + 1] == "'" {
                            cursor += 2
                            continue
                        }
                        closed = true
                        break
                    }
                    cursor += 1
                }
                if !closed { return true }
                index = cursor + 1
                canStart = false
                continue
            }
            if canStart && (character == "&" || character == "!") {
                while index + 1 < characters.count && characters[index + 1] != " " && characters[index + 1] != "\t" {
                    index += 1
                }
                index += 1
                continue
            }
            if (canStart || depth > 0) && (character == "{" || character == "[") {
                depth += 1
                canStart = true
                index += 1
                continue
            }
            if depth > 0 && (character == "}" || character == "]") {
                depth -= 1
                canStart = false
                index += 1
                continue
            }
            canStart = character == ":" || character == "-" || character == "?" || (depth > 0 && character == ",")
            index += 1
        }
        return depth > 0
    }

    /// 这一行里有没有 YAML 锚点或别名（有就不能安全改写块）。
    public static func containsAnchor(_ line: String) -> Bool {
        let characters = Array(line)
        for (index, character) in characters.enumerated() where character == "&" {
            let previous = index > 0 ? characters[index - 1] : " "
            let allowedBefore = index == 0 || previous == " " || previous == "\t"
                || previous == "[" || previous == "{" || previous == ","
            if !allowedBefore { continue }
            if index + 1 < characters.count {
                let next = characters[index + 1]
                if next != " " && next != "\t" && next != "," && next != "]" && next != "}" {
                    return true
                }
            }
        }
        return false
    }

    /// 把一段文本按 YAML 的双引号规则加引号。
    public static func quoted(_ value: String) -> String {
        var out = "\""
        for character in value {
            switch character {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            default: out.append(character)
            }
        }
        return out + "\""
    }
}

/// profile 文档的「职责说明」（frontmatter 里的 description）。
public enum CAOProfileDescription {
    /// 读 frontmatter 里的职责说明。
    ///
    /// 文档没有 description 键、或者写成读不懂的形式（块标量、多处重复）时返回 nil。
    public static func read(in text: String) -> String? {
        let lines = CAOProfileDocumentText.split(text)
        guard let frontmatter = CAOProfileDocumentText.frontmatter(of: lines) else { return nil }
        var found: String?
        for index in frontmatter.firstLine..<frontmatter.closingLine {
            let line = lines.texts[index]
            guard CAOProfileDocumentText.isBareKeyLine(line, key: "description") else { continue }
            if found != nil { return nil }
            found = inlineValue(of: line, key: "description")
        }
        return found
    }

    /// 把职责说明改成新值。
    ///
    /// - 新值为空：删掉 description 那一行。
    /// - 文档没有 description：在 frontmatter 里补一行。
    /// - 遇到读不懂的写法（块标量、重复键）：拒绝改写，文档原样返回。
    public static func set(_ value: String, in text: String) -> CAOProfileTextEdit {
        var lines = CAOProfileDocumentText.split(text)
        guard let frontmatter = CAOProfileDocumentText.frontmatter(of: lines) else {
            return .refused("这份文档没有 frontmatter，职责说明只能直接改文本")
        }
        var target: Int?
        for index in frontmatter.firstLine..<frontmatter.closingLine {
            let line = lines.texts[index]
            guard CAOProfileDocumentText.isBareKeyLine(line, key: "description") else { continue }
            if target != nil {
                return .refused("frontmatter 里有多个 description，改不了")
            }
            target = index
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let target {
            let existing = inlineValue(of: lines.texts[target], key: "description")
            if existing == nil {
                return .refused("这一行的写法读不出来（比如块标量），职责说明只能直接改文本")
            }
            if trimmed.isEmpty {
                lines.texts.remove(at: target)
                lines.eols.remove(at: target)
                return .applied(CAOProfileDocumentText.join(lines))
            }
            lines.texts[target] = "description: " + CAOProfileDocumentText.quoted(trimmed)
            return .applied(CAOProfileDocumentText.join(lines))
        }

        if trimmed.isEmpty {
            return .applied(text)
        }
        // 没有 description：在 name 那一行后面补一行，没有 name 就补在 frontmatter 末尾。
        var insertAt = frontmatter.closingLine
        for index in frontmatter.firstLine..<frontmatter.closingLine {
            if CAOProfileDocumentText.isBareKeyLine(lines.texts[index], key: "name") {
                insertAt = index + 1
                break
            }
        }
        let eol = insertAt < lines.eols.count ? lines.eols[insertAt] : "\n"
        lines.texts.insert("description: " + CAOProfileDocumentText.quoted(trimmed), at: insertAt)
        lines.eols.insert(eol, at: insertAt)
        return .applied(CAOProfileDocumentText.join(lines))
    }

    /// 一行 `key: value` 里的值：去掉行尾注释与引号。
    ///
    /// 块标量（| 或 >）读不出来，返回 nil。
    private static func inlineValue(of line: String, key: String) -> String? {
        let prefix = key + ":"
        guard line.hasPrefix(prefix) else { return nil }
        var rest = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty { return "" }
        if rest.hasPrefix("|") || rest.hasPrefix(">") { return nil }
        if rest.hasPrefix("\"") || rest.hasPrefix("'") {
            let quote = rest.first!
            var index = rest.index(after: rest.startIndex)
            var out = ""
            while index < rest.endIndex {
                let character = rest[index]
                if character == "\\" && quote == "\"" {
                    let next = rest.index(after: index)
                    if next < rest.endIndex {
                        out.append(rest[next])
                        index = rest.index(after: next)
                        continue
                    }
                }
                if character == quote { break }
                out.append(character)
                index = rest.index(after: index)
            }
            return out
        }
        // 裸值：去掉行尾的注释。
        if let hash = rest.range(of: " #") {
            rest = String(rest[rest.startIndex..<hash.lowerBound])
        }
        return rest.trimmingCharacters(in: .whitespaces)
    }
}

/// 一次文本改写的结果。
public enum CAOProfileTextEdit: Equatable, Sendable {
    /// 改成了：后面是新的文档全文。
    case applied(String)
    /// 改不了：后面是人话原因。
    case refused(String)

    /// 改成了就取新文档，否则取 nil。
    public var text: String? {
        if case .applied(let value) = self { return value }
        return nil
    }

    /// 改不了的原因。
    public var refusalReason: String? {
        if case .refused(let reason) = self { return reason }
        return nil
    }
}
