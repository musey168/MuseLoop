import Foundation
import MuseLoopKit

/// 票 #81：多语言（zh-Hans + en-US）的静态检查。
///
/// 机械规则：
/// 1. 视图层（app/Sources/MuseLoop/）不许出现硬编码中文字面量，命中就报文件与行；
/// 2. 代码里用到的每个 key 都必须在 String Catalog 里，且 zh-Hans / en-US 都有译文；
/// 3. zh-Hans 与 en-US 的占位符个数必须一致（%@ / %d 之类），不许漏格式化；
/// 4. 目录必须真的被打包成 .lproj，运行时按语言取得到译文。
///
/// 豁免写在 Checks/LocalizationAllowlist.txt 里：每条都带原因，不许静默放行。
enum LocalizationChecks {
    static let quote = Character(UnicodeScalar(34)!)
    static let backslash = Character(UnicodeScalar(92)!)
    static let newline = Character(UnicodeScalar(10)!)
    static let tab = Character(UnicodeScalar(9)!)

    /// 允许出现在视图层的中文字面量。
    static let allowlistURL = RepositoryLayout.appPackageRoot
        .appendingPathComponent("Checks/LocalizationAllowlist.txt")

    /// String Catalog 的位置。
    static let catalogURL = RepositoryLayout.appPackageRoot
        .appendingPathComponent("Sources/MuseLoopKit/Localization/Localizable.xcstrings")

    /// 视图层源码目录（静态检查的硬编码中文规则只看这里）。
    static let sourcesURL = RepositoryLayout.appPackageRoot
        .appendingPathComponent("Sources/MuseLoop")

    /// 逻辑层源码目录（目录完整性要算上这里的 L10n 调用）。
    static let kitSourcesURL = RepositoryLayout.appPackageRoot
        .appendingPathComponent("Sources/MuseLoopKit")

    static func run(_ runner: CheckRunner) {
        let allowlist = loadAllowlist()
        let sources = swiftFiles(in: sourcesURL)
        let allSources = sources + swiftFiles(in: kitSourcesURL)

        runner.check("视图层没有硬编码中文字面量") {
            let violations = scanForHardcodedChinese(sources: sources, allowlist: allowlist)
            guard violations.isEmpty else {
                let head = violations.prefix(20).map { "  " + $0 }
                let detail = head.joined(separator: String(newline))
                let more = violations.count > 20 ? "（还有 " + String(violations.count - 20) + " 条）" : ""
                let summary = "命中 " + String(violations.count) + " 处硬编码中文："
                throw CheckFailure(summary + String(newline) + detail + more)
            }
        }

        let catalog = loadCatalog()

        runner.check("代码里用到的 key 都在 String Catalog 里") {
            let used = collectKeyUsage(sources: allSources).keys
            var missing: [String] = []
            for key in used.sorted() {
                guard let entry = catalog[key] else {
                    missing.append(key)
                    continue
                }
                let zh = entry.localizations?["zh-Hans"]?.stringUnit?.value ?? ""
                let en = entry.localizations?["en-US"]?.stringUnit?.value ?? ""
                if zh.isEmpty || en.isEmpty {
                    missing.append(key + "（缺 zh-Hans 或 en-US 译文）")
                }
            }
            try require(missing.isEmpty, "目录里缺 " + String(missing.count) + " 条：" + missing.prefix(10).joined(separator: ", "))
            try require(!used.isEmpty, "没扫到任何 L10n 调用，说明扫描规则本身坏了")
        }

        runner.check("zh-Hans 与 en-US 的占位符个数一致") {
            var bad: [String] = []
            for key in catalog.keys.sorted() {
                guard let entry = catalog[key] else { continue }
                let zh = entry.localizations?["zh-Hans"]?.stringUnit?.value ?? ""
                let en = entry.localizations?["en-US"]?.stringUnit?.value ?? ""
                if placeholderCount(zh) != placeholderCount(en) {
                    bad.append(key + "：zh " + String(placeholderCount(zh)) + " 个占位符，en " + String(placeholderCount(en)) + " 个")
                }
            }
            try require(bad.isEmpty, bad.prefix(10).joined(separator: "；"))
        }

        runner.check("en-US 译文里没有中文残留，也没有裸占位符") {
            let usage = collectKeyUsage(sources: allSources)
            var chinese: [String] = []
            var placeholder: [String] = []
            for key in catalog.keys.sorted() {
                guard let entry = catalog[key] else { continue }
                let en = entry.localizations?["en-US"]?.stringUnit?.value ?? ""
                let zh = entry.localizations?["zh-Hans"]?.stringUnit?.value ?? ""
                if containsChinese(en) { chinese.append(key) }
                // 只有 L10n.f 的文案才允许带 %@，其余的不许把占位符露到界面上。
                if !usage.formatKeys.contains(key), en.contains("%") || zh.contains("%") {
                    placeholder.append(key)
                }
            }
            try require(chinese.isEmpty, "英文译文里还有中文：" + chinese.prefix(10).joined(separator: ", "))
            try require(placeholder.isEmpty, "占位符会直接露在界面上：" + placeholder.prefix(10).joined(separator: ", "))
        }

        runner.check("英文复数：1 用单数，其余用复数") {
            let one = L10n.plural(1, "%d item", "%d items")
            let many = L10n.plural(2, "%d item", "%d items")
            if L10n.language == "en" {
                try requireEqual(one, "1 item", "英文单数")
                try requireEqual(many, "2 items", "英文复数")
            } else {
                try requireEqual(one, "1 条", "中文单数")
                try requireEqual(many, "2 条", "中文复数")
            }
        }

        runner.check("String Catalog 被打包成 .lproj，运行时取得到译文") {
            let bundle = MuseLoopResources.bundle
            let localizations = bundle.localizations
            try require(localizations.contains("zh-Hans"), "资源包里没有 zh-Hans：" + localizations.joined(separator: ", "))
            try require(localizations.contains("en"), "资源包里没有 en：" + localizations.joined(separator: ", "))
            guard let zhPath = bundle.path(forResource: "zh-Hans", ofType: "lproj"),
                  let enPath = bundle.path(forResource: "en", ofType: "lproj")
            else {
                throw CheckFailure("资源包里没有 zh-Hans.lproj / en.lproj（bundle=" + bundle.bundlePath + "）")
            }
            let zhBundle = Bundle(path: zhPath)
            let enBundle = Bundle(path: enPath)
            let sample = "Cancel"
            let zhValue = zhBundle?.localizedString(forKey: sample, value: "", table: nil) ?? ""
            let enValue = enBundle?.localizedString(forKey: sample, value: "", table: nil) ?? ""
            try requireEqual(zhValue, "取消", "zh-Hans 译文")
            try requireEqual(enValue, "Cancel", "en-US 译文")
        }

        runner.check("按系统语言选语言：中文系统走 zh-Hans，英文系统走 en") {
            let bundle = MuseLoopResources.bundle
            let preferred = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: Locale.preferredLanguages)
            try require(!preferred.isEmpty, "按系统语言没能选出语言（bundle=" + bundle.localizations.joined(separator: ", ") + "）")
            let sampleKey = "Cancel"
            let sampleValue = L10n.s(sampleKey)
            print("      · 当前进程解析到的语言：" + L10n.language
                  + "；样本值 = " + sampleValue)
            // 系统语言（中文系统 zh-Hans，英文系统 en）与 App 自己的语言覆盖都要能落到目录里的语言。
            let wantsChinese = Locale.preferredLanguages.contains { $0.hasPrefix("zh") }
            if wantsChinese {
                try require(preferred.contains("zh-Hans"), "中文系统选到了 " + preferred.joined(separator: ", "))
            } else {
                try require(preferred.contains("en"), "英文系统选到了 " + preferred.joined(separator: ", "))
            }
            // 运行时取到的值必须与目录里这个语言的译文一致。
            guard let entry = catalog[sampleKey] else {
                throw CheckFailure("目录里没有样本 key：" + sampleKey)
            }
            let catalogLanguage = L10n.language == "en" ? "en-US" : L10n.language
            let expected = entry.localizations?[catalogLanguage]?.stringUnit?.value ?? ""
            try require(!expected.isEmpty, "目录里没有 " + L10n.language + " 译文")
            try requireEqual(sampleValue, expected, "运行时取到的值与目录里 " + catalogLanguage + " 的译文")
        }
    }

    // MARK: - 目录

    struct CatalogEntry: Decodable {
        struct Unit: Decodable {
            let state: String?
            let value: String?
        }
        struct Localization: Decodable {
            let stringUnit: Unit?
        }
        let extractionState: String?
        let localizations: [String: Localization]?
    }

    struct CatalogRoot: Decodable {
        let strings: [String: CatalogEntry]
    }

    static func loadCatalog() -> [String: CatalogEntry] {
        guard let data = try? Data(contentsOf: catalogURL),
              let root = try? JSONDecoder().decode(CatalogRoot.self, from: data)
        else {
            return [:]
        }
        return root.strings
    }

    /// 目录里 %@、%d 这类占位符的个数。
    static func placeholderCount(_ text: String) -> Int {
        var count = 0
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "%" {
                let next = text.index(after: index)
                if next < text.endIndex, text[next] != "%" {
                    count += 1
                    index = next
                }
            }
            index = text.index(after: index)
        }
        return count
    }

    // MARK: - 豁免

    struct Allowlist {
        /// 整文件豁免：文件名后缀 -> 原因。
        var files: [String: String] = [:]
        /// 单条字面量豁免：字面量内容 -> 原因。
        var literals: [String: String] = [:]
    }

    static func loadAllowlist() -> Allowlist {
        var allowlist = Allowlist()
        guard let text = try? String(contentsOf: allowlistURL, encoding: .utf8) else {
            return allowlist
        }
        for rawLine in text.split(separator: newline, omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: tab, maxSplits: 2).map(String.init)
            guard parts.count == 3 else { continue }
            switch parts[0] {
            case "file": allowlist.files[parts[1]] = parts[2]
            case "literal": allowlist.literals[parts[1]] = parts[2]
            default: break
            }
        }
        return allowlist
    }

    // MARK: - 扫描

    static func swiftFiles(in directory: URL) -> [URL] {
        guard let walker = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        return walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
    }

    /// 扫出源码里的中文字面量，返回 "文件:行 内容" 列表。
    static func scanForHardcodedChinese(sources: [URL], allowlist: Allowlist) -> [String] {
        var violations: [String] = []
        for file in sources {
            let name = file.lastPathComponent
            var fileExempt = false
            for suffix in allowlist.files.keys where name.hasSuffix(suffix) {
                fileExempt = true
            }
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for literal in chineseLiterals(in: text) {
                if fileExempt { continue }
                if allowlist.literals[literal.content] != nil { continue }
                let line = text.prefix(literal.offset).reduce(into: 0) { count, character in
                    if character == newline { count += 1 }
                } + 1
                let relative = file.path.replacingOccurrences(of: RepositoryLayout.appPackageRoot.path + "/", with: "")
                violations.append(relative + ":" + String(line) + "  " + literal.snippet)
            }
        }
        return violations
    }

    struct Literal {
        let content: String
        /// 字面量起始处在文本里的字符下标。
        let offset: Int
        let snippet: String
    }

    /// 扫出源码里的字符串字面量（跳过注释），挑出含中文的。
    ///
    /// 注释与字符串的区别自己扫：遇到 // 或 /* 就跳过，遇到引号就是字面量。
    static func chineseLiterals(in source: String) -> [Literal] {
        let characters = Array(source)
        var result: [Literal] = []
        var index = 0
        while index < characters.count {
            let character = characters[index]
            // 行注释
            if character == "/", index + 1 < characters.count, characters[index + 1] == "/" {
                while index < characters.count, characters[index] != newline { index += 1 }
                continue
            }
            // 块注释
            if character == "/", index + 1 < characters.count, characters[index + 1] == "*" {
                index += 2
                while index + 1 < characters.count, !(characters[index] == "*" && characters[index + 1] == "/") {
                    index += 1
                }
                index = min(index + 2, characters.count)
                continue
            }
            // 多行字符串（三个引号）
            if character == quote, index + 2 < characters.count,
               characters[index + 1] == quote, characters[index + 2] == quote {
                index += 3
                while index + 2 < characters.count,
                      !(characters[index] == quote && characters[index + 1] == quote && characters[index + 2] == quote) {
                    index += 1
                }
                index = min(index + 3, characters.count)
                continue
            }
            // 单行字符串
            if character == quote {
                let start = index
                var content = ""
                var snippet = String(quote)
                var cursor = index + 1
                var closed = false
                while cursor < characters.count {
                    let current = characters[cursor]
                    if current == backslash {
                        content.append(current)
                        snippet.append(current)
                        if cursor + 1 < characters.count {
                            content.append(characters[cursor + 1])
                            snippet.append(characters[cursor + 1])
                        }
                        cursor += 2
                        continue
                    }
                    if current == quote {
                        snippet.append(current)
                        cursor += 1
                        closed = true
                        break
                    }
                    if current == newline { break }
                    content.append(current)
                    snippet.append(current)
                    cursor += 1
                }
                index = cursor
                if closed, containsChinese(content) {
                    result.append(Literal(content: content, offset: start, snippet: snippet))
                }
                continue
            }
            index += 1
        }
        return result
    }

    static func containsChinese(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x4E00...0x9FFF, 0x3000...0x303F, 0xFF00...0xFFEF:
                return true
            default:
                continue
            }
        }
        return false
    }

    /// 代码里用到的 L10n key 与用法。
    struct KeyUsage {
        var keys: Set<String> = []
        /// 用 L10n.f 取的 key：这类文案允许带 %@ 占位符。
        var formatKeys: Set<String> = []
    }

    /// 代码里用到的 L10n key。
    /// 代码里用到的 L10n key。
    static func collectKeyUsage(sources: [URL]) -> KeyUsage {
        var usage = KeyUsage()
        for file in sources {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            var search = text.startIndex
            while let found = text.range(of: "L10n.", range: search..<text.endIndex) {
                search = found.upperBound
                let rest = text[found.upperBound...]
                // s 是普通文案；f 与 plural 的参数是带占位符的文案。
                let isFormat = rest.hasPrefix("f(")
                let isPlural = rest.hasPrefix("plural(")
                guard rest.hasPrefix("s(") || isFormat || isPlural else { continue }
                let arguments = callArguments(String(rest))
                for key in stringLiterals(in: arguments) where !key.isEmpty {
                    usage.keys.insert(key)
                    if isFormat || isPlural { usage.formatKeys.insert(key) }
                }
            }
        }
        return usage
    }

    /// 取一次调用的参数部分（配平括号里的内容）。
    /// 取一次调用的参数部分（配平括号里的内容；字符串里的括号不算）。
    static func callArguments(_ text: String) -> String {
        var depth = 0
        var index = text.startIndex
        var inString = false
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if character == backslash {
                    index = text.index(after: index)
                    if index < text.endIndex { index = text.index(after: index) }
                    continue
                }
                if character == quote { inString = false }
                index = text.index(after: index)
                continue
            }
            if character == quote {
                inString = true
                index = text.index(after: index)
                continue
            }
            if character == "(" {
                depth += 1
                index = text.index(after: index)
                continue
            }
            if character == ")" {
                depth -= 1
                index = text.index(after: index)
                if depth == 0 { return String(text[text.startIndex..<index]) }
                continue
            }
            index = text.index(after: index)
        }
        return text
    }

    /// 取一段文本里的所有字符串字面量，按 Swift 字面量的规则解义。
    /// 取一段文本里的所有字符串字面量，按 Swift 字面量的规则解义。
    static func stringLiterals(in text: String) -> [String] {
        var result: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index] == quote else {
                index = text.index(after: index)
                continue
            }
            var key = ""
            index = text.index(after: index)
            while index < text.endIndex {
                let character = text[index]
                if character == backslash {
                    let next = text.index(after: index)
                    guard next < text.endIndex else { break }
                    switch text[next] {
                    case "n": key.append(newline)
                    case "t": key.append(tab)
                    case "r": key.append(Character(UnicodeScalar(13)!))
                    case "\\": key.append(backslash)
                    case "\"": key.append(quote)
                    default: key.append(text[next])
                    }
                    index = text.index(after: next)
                    continue
                }
                if character == quote { break }
                key.append(character)
                index = text.index(after: index)
            }
            if index < text.endIndex { index = text.index(after: index) }
            result.append(key)
        }
        return result
    }
}
