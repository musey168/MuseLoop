import Foundation

/// Swift 源码的形状扫描（票 #80 的第 4、5、6、7、8、12 条）。
///
/// 这些坑都不是「跑一下就能看见」的，而是「代码长成某个形状时迟早会出事」：
/// 隐式 return 失效、重复声明同名成员、视图里的字面量拼接、夹具名写死、
/// 名字校验用了 Unicode 字母数字集、回车与文字合成一帧。
/// 所以这里把每个坑抽成一个能机械判定的形状，在真仓库上跑一遍。
enum PitfallSwiftScan {
    // MARK: - 第 4 条：隐式 return 失效

    /// 扫一个文件里「返回类型非 Void、函数体多于一条语句、最后一句不是 return」的函数。
    ///
    /// Swift 只有「函数体是单个表达式」时才允许省略 return；
    /// 一旦函数体多于一条语句，最后一句不是 return 就编不过。
    ///
    /// 判法（按字符走，注释与字符串先抹掉）：
    /// 1. 找 func 声明 → 参数列表的右括号 → 返回箭头 → 返回类型 → 函数体；
    /// 2. 函数体按顶层语句切开（方法链、闭包、if/else 的续行不算新语句）；
    /// 3. 语句多于一条时，最后一条必须以 return / throw / fatalError 开头。
    static func scanImplicitReturn(file: URL, root: URL) -> [PitfallScan.Violation] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let code = PitfallScan.stripCommentsAndStrings(text)
        var violations: [PitfallScan.Violation] = []
        let name = PitfallScan.relativePath(file, root: root)

        var searchStart = code.startIndex
        while let found = code.range(of: "func ", range: searchStart..<code.endIndex) {
            searchStart = found.upperBound
            // 「func」必须是一个独立词（不是 myfunc 或 .func）。
            if found.lowerBound > code.startIndex {
                let before = code.index(before: found.lowerBound)
                let previous = code[before]
                if previous.isLetter || previous.isNumber || previous == "_" { continue }
            }
            // @ViewBuilder 的函数由 ViewBuilder 自己拼视图，不要求 return。
            if PitfallSwiftScan.hasViewBuilder(code, before: found.lowerBound) { continue }
            // 1. 参数列表 → 返回类型 → 函数体。
            guard let parameters = PitfallSwiftScan.parameterListEnd(in: code, from: found.upperBound) else {
                continue
            }
            guard let openIndex = PitfallSwiftScan.nextBrace(in: code, from: parameters) else { continue }
            // 返回箭头必须在函数体之前：没有返回类型的函数（Void）不看。
            guard let arrow = code.range(of: "->", range: parameters..<openIndex) else { continue }
            let returnType = String(code[arrow.upperBound..<openIndex])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if returnType.isEmpty || returnType.contains("Void") || returnType.contains("()") {
                continue
            }
            guard let closeIndex = PitfallSwiftScan.matchingBrace(in: code, open: openIndex) else { continue }
            let body = String(code[code.index(after: openIndex)..<closeIndex])
            let statements = PitfallSwiftScan.topLevelStatements(in: body)
            guard statements.count >= 2 else { continue }
            let last = statements[statements.count - 1]
            let trimmed = last.trimmingCharacters(in: .whitespaces)
            let endsWell = ["return", "throw", "fatalError", "preconditionFailure", "assert"]
                .contains { trimmed.hasPrefix($0) }
            if endsWell { continue }
            // 最后一条是控制流语句（if / switch / do / guard）：
            // 返回值由它的各个分支给出，不要求语句本身写 return。
            let controlFlow = ["if ", "if{", "switch ", "do {", "do{", "guard ", "while "]
                .contains { trimmed.hasPrefix($0) }
            if controlFlow { continue }
            violations.append(
                PitfallScan.Violation(
                    file: name,
                    line: PitfallSwiftScan.lineNumber(
                        ofOffset: code.distance(from: code.startIndex, to: found.lowerBound),
                        in: code
                    ),
                    reason: "这个函数返回 " + returnType + "，函数体有 " + String(statements.count)
                        + " 条语句，最后一条不是 return（Swift 只在单表达式函数体里允许省略 return）"
                )
            )
        }
        return violations
    }

    /// 这个声明上面有没有 @ViewBuilder（ViewBuilder 的函数不用写 return）。
    static func hasViewBuilder(_ code: String, before offset: String.Index) -> Bool {
        let head = code[code.startIndex..<offset]
        let lines = head.components(separatedBy: "\n")
        // 最后一段是 func 所在行的前半段，再往前两行里找 @ViewBuilder。
        return lines.suffix(3).joined(separator: "\n").contains("@ViewBuilder")
    }

    /// 参数列表的右括号位置（找不到就返回 nil）。
    static func parameterListEnd(in code: String, from start: String.Index) -> String.Index? {
        var index = start
        while index < code.endIndex, code[index] != "(" {
            if code[index] == "{" { return nil }
            index = code.index(after: index)
        }
        var depth = 0
        while index < code.endIndex {
            let character = code[index]
            if character == "(" { depth += 1 }
            if character == ")" {
                depth -= 1
                if depth == 0 { return code.index(after: index) }
            }
            index = code.index(after: index)
        }
        return nil
    }

    /// 从 from 往后找下一个左大括号。
    static func nextBrace(in code: String, from start: String.Index) -> String.Index? {
        var index = start
        while index < code.endIndex {
            if code[index] == "{" { return index }
            // 还没到函数体就又出现了 func：这是协议里的声明，不是实现。
            if code[index] == "f", code[index...].hasPrefix("func ") { return nil }
            // 先遇到右大括号：这个声明没有函数体（协议里的要求）。
            if code[index] == "}" { return nil }
            index = code.index(after: index)
        }
        return nil
    }

    /// 与 open 处左大括号配对的右大括号位置。
    static func matchingBrace(in code: String, open: String.Index) -> String.Index? {
        var depth = 0
        var index = open
        while index < code.endIndex {
            let character = code[index]
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = code.index(after: index)
        }
        return nil
    }

    /// 函数体里的顶层语句（每个语句取它的第一行）。
    ///
    /// 方法链（.padding()）、闭包、if/else 的后半段都不算新语句。
    static func topLevelStatements(in body: String) -> [String] {
        var statements: [String] = []
        var depth = 0
        var previousEndedAtTopLevel = true
        let continuationPrefixes = [
            ".", ")", "]", ",", "?", ":", "else", "catch",
            "+", "-", "*", "/", "&&", "||", "??", "&", "|", "^", "%",
            "#"
        ]
        for rawLine in body.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let isContinuation = continuationPrefixes.contains { line.hasPrefix($0) }
            let startsStatement = depth == 0
                && previousEndedAtTopLevel
                && !line.isEmpty
                && !isContinuation
            if startsStatement {
                statements.append(line)
            }
            var lineDepth = 0
            for character in rawLine {
                if character == "{" || character == "(" || character == "[" { lineDepth += 1 }
                if character == "}" || character == ")" || character == "]" { lineDepth -= 1 }
            }
            depth += lineDepth
            previousEndedAtTopLevel = (depth == 0)
        }
        return statements
    }

    /// 某个整数偏移量在原文里的行号。
    static func lineNumber(ofOffset offset: Int, in text: String) -> Int {
        let index = text.index(text.startIndex, offsetBy: offset)
        return text[text.startIndex..<index].components(separatedBy: "\n").count
    }

    // MARK: - 第 5 条：同一类型里重复声明同名成员

    /// 扫一个文件里重复声明的成员（同名 func 的不同重载不算重复）。
    static func scanDuplicateMembers(file: URL, root: URL) -> [PitfallScan.Violation] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let code = PitfallScan.stripCommentsAndStrings(text)
        let name = PitfallScan.relativePath(file, root: root)
        var violations: [PitfallScan.Violation] = []
        var scopes: [(typeName: String, members: [Member])] = []

        let pattern = "(?m)^[ \\t]*(?:(?:public|internal|private|fileprivate|open|final|indirect|package)[ \\t]+)*(struct|class|enum|actor|extension|protocol)[ \\t]+([A-Za-z_][A-Za-z0-9_]*)"
        for match in PitfallScan.matches(pattern, in: code) {
            guard let typeRange = Range(match.range(at: 0), in: code) else { continue }
            let typeText = String(code[typeRange])
            let kind = PitfallScan.firstCapture(pattern, in: typeText, group: 1) ?? ""
            let typeName = PitfallScan.firstCapture(pattern, in: typeText, group: 2) ?? ""
            // 协议里的成员是「要求」，不是声明，不参与重复判定。
            if kind == "protocol" { continue }
            // 类型体的左大括号在类型名之后（extension Foo where ... { 也是）。
            var openIndex = typeRange.upperBound
            while openIndex < code.endIndex, code[openIndex] != "{" {
                openIndex = code.index(after: openIndex)
            }
            guard openIndex < code.endIndex else { continue }
            guard let closeIndex = matchingBrace(in: code, open: openIndex) else { continue }
            // 类型体：左大括号之后、右大括号之前。
            let scope = String(code[code.index(after: openIndex)..<closeIndex])
            let openOffset = code.distance(from: code.startIndex, to: openIndex) + 1
            var members = self.members(inScope: scope)
            for index in members.indices {
                members[index].typeName = typeName
                members[index].file = name
                members[index].line = lineNumber(ofOffset: members[index].offset + openOffset, in: text)
            }
            scopes.append((typeName, members))
        }

        // 同一个类型名（同一个文件里）合并起来看：主声明与扩展之间也算。
        var byType: [String: [Member]] = [:]
        for scope in scopes {
            byType[scope.typeName, default: []].append(contentsOf: scope.members)
        }
        for (typeName, members) in byType {
            var seen: [String: Member] = [:]
            for member in members {
                if let previous = seen[member.key] {
                    violations.append(
                        PitfallScan.Violation(
                            file: name,
                            line: member.line,
                            reason: "类型 " + typeName + " 里重复声明了 " + member.key
                                + "（第 " + String(previous.line) + " 行已经声明过）"
                        )
                    )
                } else {
                    seen[member.key] = member
                }
            }
        }
        return violations
    }

    /// 扫描结果里收集到的成员。
    private struct Member {
        /// 判定重复用的键（同名不同签名的 func 键不同）。
        var key: String
        /// 所属类型名。
        var typeName: String = ""
        /// 所属文件。
        var file: String = ""
        /// 行号。
        var line: Int = 0
        /// 在文件里的偏移。
        var offset: Int = 0
    }

    /// 收集一个类型作用域里的成员声明。
    private static func members(inScope scope: String) -> [Member] {
        var result: [Member] = []
        let memberPattern = "^[ \\t]*(?:(?:public|internal|private|fileprivate|open|final|lazy|weak|unowned|static|class|override|mutating|nonmutating|convenience|required|indirect|dynamic)[ \\t]+)*(func|var|let|case|init|subscript|typealias|associatedtype)[ \\t]+([A-Za-z_][A-Za-z0-9_]*)"
        var offset = 0
        var depth = 0
        for rawLine in scope.components(separatedBy: "\n") {
            let lineStart = offset
            offset += rawLine.count + 1
            if depth == 0 {
                if let match = PitfallScan.matches(memberPattern, in: rawLine).first,
                   let range = Range(match.range(at: 0), in: rawLine) {
                    let memberText = String(rawLine[range])
                    let kind = PitfallScan.firstCapture(memberPattern, in: memberText, group: 1) ?? ""
                    let memberName = PitfallScan.firstCapture(memberPattern, in: memberText, group: 2) ?? ""
                    let isStatic = rawLine.contains("static ") || rawLine.contains("class ")
                    // 匹配起点换算成整数偏移（scope 内的字符位置）。
                    let memberOffset = lineStart + rawLine.distance(from: rawLine.startIndex, to: range.lowerBound)
                    switch kind {
                    case "func":
                        let signature = functionSignature(in: scope, from: memberOffset)
                        result.append(Member(key: "func " + memberName + signature, offset: memberOffset))
                    case "var", "let":
                        result.append(Member(key: (isStatic ? "static var " : "var ") + memberName, offset: memberOffset))
                    case "case":
                        for caseName in caseNames(in: rawLine) {
                            result.append(Member(key: "case " + caseName, offset: memberOffset))
                        }
                    case "init":
                        result.append(Member(key: "init" + initializerSignature(in: scope, from: memberOffset), offset: memberOffset))
                    case "subscript":
                        result.append(Member(key: "subscript", offset: memberOffset))
                    case "typealias":
                        result.append(Member(key: "typealias " + memberName, offset: memberOffset))
                    case "associatedtype":
                        result.append(Member(key: "associatedtype " + memberName, offset: memberOffset))
                    default:
                        break
                    }
                }
            }
            for character in rawLine {
                if character == "{" { depth += 1 }
                if character == "}" { depth -= 1 }
            }
        }
        return result
    }

    /// 函数声明的参数部分（用来区分重载）。
    private static func functionSignature(in scope: String, from start: Int) -> String {
        let characters = Array(scope)
        guard start < characters.count else { return "()" }
        var index = start
        while index < characters.count, characters[index] != "(" {
            if characters[index] == "{" { return "()" }
            index += 1
        }
        guard index < characters.count else { return "()" }
        var depth = 0
        var collected: [Character] = []
        while index < characters.count {
            let character = characters[index]
            if character == "(" { depth += 1 }
            if character == ")" {
                depth -= 1
                if depth == 0 { break }
            }
            collected.append(character)
            index += 1
        }
        let text = String(collected)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
        return "(" + text + ")"
    }

    /// init 的参数部分。
    private static func initializerSignature(in scope: String, from start: Int) -> String {
        let characters = Array(scope)
        guard start < characters.count else { return "()" }
        var index = start
        while index < characters.count, characters[index] != "(" {
            index += 1
        }
        guard index < characters.count else { return "()" }
        var depth = 0
        var collected: [Character] = []
        while index < characters.count {
            let character = characters[index]
            if character == "(" { depth += 1 }
            if character == ")" {
                depth -= 1
                if depth == 0 { break }
            }
            collected.append(character)
            index += 1
        }
        return "(" + String(collected).replacingOccurrences(of: " ", with: "") + ")"
    }

    /// enum 的 case 名（case a, b；带关联值时只取名字，不把标签当 case）。
    private static func caseNames(in line: String) -> [String] {
        guard let range = line.range(of: "case ") else { return [] }
        let rest = String(line[range.upperBound...])
        var names: [String] = []
        var depth = 0
        var current = ""
        var parts: [String] = []
        for character in rest {
            if character == "(" || character == "[" || character == "<" { depth += 1 }
            if character == ")" || character == "]" || character == ">" { depth -= 1 }
            if character == ",", depth == 0 {
                parts.append(current)
                current = ""
                continue
            }
            current.append(character)
        }
        parts.append(current)
        for part in parts {
            var name = ""
            for character in part.trimmingCharacters(in: .whitespaces) {
                if character.isLetter || character.isNumber || character == "_" {
                    name.append(character)
                } else {
                    break
                }
            }
            if !name.isEmpty { names.append(name) }
        }
        return names
    }

    // MARK: - 第 6 条：视图里的长字面量拼接

    /// 扫视图源码里过长的字面量拼接（SwiftUI 类型检查超时的老坑）。
    static func scanLongStringConcatenation(
        file: URL,
        root: URL,
        limit: Int = 200
    ) -> [PitfallScan.Violation] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let code = PitfallScan.stripCommentsAndStrings(text)
        let name = PitfallScan.relativePath(file, root: root)
        var violations: [PitfallScan.Violation] = []
        var chainLength = 0
        var chainStartLine = 0
        var chainContinues = false

        let literalPattern = "\"(?:[^\"\\\\]|\\\\.)*\""
        for (index, rawLine) in code.components(separatedBy: "\n").enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let literalLength = PitfallScan.matches(literalPattern, in: rawLine).reduce(0) { total, match in
                guard let range = Range(match.range, in: rawLine) else { return total }
                return total + rawLine[range].count
            }
            let continues = line.hasSuffix("+") || line.hasPrefix("+")
            if literalLength == 0 && !continues {
                chainLength = 0
                chainContinues = false
                continue
            }
            if chainLength == 0 {
                chainStartLine = index + 1
            }
            chainLength += literalLength
            chainContinues = continues
            if chainLength > limit {
                violations.append(
                    PitfallScan.Violation(
                        file: name,
                        line: chainStartLine,
                        reason: "这里把 " + String(chainLength) + " 个字符的字面量拼在一起（上限 "
                            + String(limit) + "）：SwiftUI 视图里的长拼接会让类型检查超时"
                    )
                )
                chainLength = 0
                chainContinues = false
            } else if !continues {
                chainLength = 0
            }
        }
        return violations
    }

    // MARK: - 第 7 条：夹具名必须带本次运行的唯一后缀

    /// 扫写死的夹具名（并行跑检查时固定名字会互相删对方的夹具）。
    ///
    /// 判法：
    /// - 名字是「前缀常量」（名字以 Base / Prefix 结尾）时，看它有没有被拼上唯一后缀；
    /// - 名字是直接写死的完整名字时，同一句里必须有本次运行的唯一标识；
    /// - 路径（含 /）与「描述文案」（description:）不是夹具名，放过。
    static func scanFixtureNames(file: URL, root: URL) -> [PitfallScan.Violation] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let name = PitfallScan.relativePath(file, root: root)
        var violations: [PitfallScan.Violation] = []
        let lines = text.components(separatedBy: "\n")
        let literalPattern = "\"(?:[^\"\\\\]|\\\\.)*\""
        let dynamicMarkers = [
            "UUID(", "processIdentifier", "runToken", "pid", "Date(", "timestamp",
            "suffix", "index", "random", "token"
        ]

        for (index, rawLine) in lines.enumerated() {
            if PitfallScan.isCommentLine(rawLine) { continue }
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            // 「description:」后面的是描述文案，不是夹具名。
            if trimmed.contains("description:") { continue }
            guard let match = PitfallScan.matches(literalPattern, in: rawLine).first,
                  let range = Range(match.range, in: rawLine) else { continue }
            let literal = String(rawLine[range])
            let lowered = literal.lowercased()
            guard literal.contains("museloop-"),
                  lowered.contains("check") || lowered.contains("flow")
                    || lowered.contains("fixture") || lowered.contains("ticket") else { continue }
            // 带路径分隔符的是路径，不是名字。
            if literal.contains("/") { continue }

            // 前缀常量：名字本身不带后缀是正常的，但必须有人给它拼上唯一后缀。
            if let identifier = PitfallScan.firstCapture(
                "(?:let|var)\\s+([A-Za-z_][A-Za-z0-9_]*)",
                in: trimmed
            ), identifier.hasSuffix("Base") || identifier.hasSuffix("Prefix") {
                let usages = lines.enumerated().filter { $0.offset != index && $0.element.contains(identifier) }
                let hasUniqueSuffix = usages.contains { usage in
                    usage.element.contains("base:") || dynamicMarkers.contains { usage.element.contains($0) }
                }
                if hasUniqueSuffix { continue }
                violations.append(
                    PitfallScan.Violation(
                        file: name,
                        line: index + 1,
                        reason: "夹具名前缀 " + identifier + " 从来没被拼上本次运行的唯一后缀："
                            + "并行跑检查时会和别的进程撞名"
                    )
                )
                continue
            }

            // 直接写死的完整名字：同一句里必须有本次运行的唯一标识。
            let window = lines[index..<min(index + 3, lines.count)].joined(separator: " ")
            let hasUniqueSuffix = dynamicMarkers.contains { window.contains($0) }
            if hasUniqueSuffix { continue }
            violations.append(
                PitfallScan.Violation(
                    file: name,
                    line: index + 1,
                    reason: "夹具名 " + literal + " 是写死的：并行跑检查时会和别的进程撞名"
                        + "（名字里必须带上本次运行的唯一后缀）"
                )
            )
        }
        return violations
    }

    // MARK: - 第 8 条：名字校验不能拿 Unicode 字母数字集当 ASCII 用

    /// 扫「用 CharacterSet.alphanumerics 校验名字」的地方。
    static func scanNameValidationUsesAlphanumerics(file: URL, root: URL) -> [PitfallScan.Violation] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let name = PitfallScan.relativePath(file, root: root)
        var violations: [PitfallScan.Violation] = []
        for (index, rawLine) in text.components(separatedBy: "\n").enumerated() {
            if PitfallScan.isCommentLine(rawLine) { continue }
            guard rawLine.contains(".alphanumerics") else { continue }
            let lowered = rawLine.lowercased()
            guard lowered.contains("name") || lowered.contains("valid") else { continue }
            violations.append(
                PitfallScan.Violation(
                    file: name,
                    line: index +  1,
                    reason: "这里用 CharacterSet.alphanumerics 校验名字：它把中文、重音字母都算成字母数字，"
                        + "而服务端只认 ASCII（客户端放行、服务端才拒）"
                )
            )
        }
        return violations
    }

    // MARK: - 第 12 条：回车必须单独一帧、间隔至少 2 秒

    /// 扫所有「发回车」的地方：前面必须有一次文字帧，并且中间隔了至少 2 秒。
    static func scanEnterFrameShape(file: URL, root: URL) -> [PitfallScan.Violation] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let code = PitfallScan.stripCommentsAndStrings(text)
        let name = PitfallScan.relativePath(file, root: root)
        var violations: [PitfallScan.Violation] = []
        let lines = code.components(separatedBy: "\n")
        // 文件里声明的间隔常量（秒）。
        var declaredDelay: Double?
        if let value = PitfallScan.firstCapture("enterDelaySeconds[^=\\n]*=\\s*([0-9]+(?:\\.[0-9]+)?)", in: code) {
            declaredDelay = Double(value)
        }
        for (index, rawLine) in lines.enumerated() {
            guard rawLine.contains("sendInput(bytes: [0x0D])") || rawLine.contains("sendInput(bytes: [13])") else {
                continue
            }
            let windowStart = max(0, index - 15)
            let window = lines[windowStart..<index].joined(separator: "\n")
            let hasTextFrame = window.contains("sendInput(bytes: Array(")
            var delaySeconds: Double?
            if let nanoseconds = PitfallScan.firstCapture("Task\\.sleep\\(nanoseconds:\\s*([0-9_]+)", in: window) {
                delaySeconds = (Double(nanoseconds.replacingOccurrences(of: "_", with: "")) ?? 0) / 1_000_000_000
            } else if window.contains("enterDelaySeconds") {
                delaySeconds = declaredDelay
            }
            if !hasTextFrame {
                violations.append(
                    PitfallScan.Violation(
                        file: name,
                        line: index + 1,
                        reason: "这里发回车，但前面 15 行里没有一次文字帧：文字与回车必须分两帧"
                    )
                )
                continue
            }
            guard let seconds = delaySeconds else {
                violations.append(
                    PitfallScan.Violation(
                        file: name,
                        line: index + 1,
                        reason: "这里发回车，但前面 15 行里看不到等待：文字与回车之间必须隔约 2 秒"
                    )
                )
                continue
            }
            if seconds < 2.0 {
                violations.append(
                    PitfallScan.Violation(
                        file: name,
                        line: index + 1,
                        reason: "回车与文字之间只隔了 " + String(seconds) + " 秒：实测隔 500ms 时 agent 的输入框"
                            + "还没收完这行字，回车会被当成粘贴内容的一部分，提交不了"
                    )
                )
            }
        }
        return violations
    }
}
