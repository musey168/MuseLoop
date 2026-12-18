import Foundation

/// 静态扫描的共用工具（票 #80）。
///
/// 这一路踩过的坑里有好几个是「代码形状」上的坑（脚本里某种写法、Swift 里某种函数形状）。
/// 形状类的坑只能靠扫描判定，所以这里把「找文件、读行、定位违规、说人话」这几件事
/// 收在一处，让每个坑的检查只写自己那一条规则。
enum PitfallScan {
    /// 一条违规：文件、行号、为什么违规。
    struct Violation: CustomStringConvertible, Equatable {
        /// 相对仓库根的路径。
        let file: String
        /// 行号（从 1 起）。
        let line: Int
        /// 为什么违规（人话）。
        let reason: String

        var description: String { file + ":" + String(line) + "：" + reason }
    }

    /// 仓库根下所有某扩展名的文件（跳过 .git、.build 这类不该扫的目录）。
    static func files(in root: URL, pathExtension ext: String) -> [URL] {
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            return []
        }
        var result: [URL] = []
        for case let url as URL in walker {
            let name = url.lastPathComponent
            if name == ".git" || name == ".build" || name == ".swiftpm" || name == "node_modules" {
                walker.skipDescendants()
                continue
            }
            if url.pathExtension == ext { result.append(url) }
        }
        return result.sorted { $0.path < $1.path }
    }

    /// 相对仓库根的路径（报告里给人看的）。
    static func relativePath(_ url: URL, root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath) else { return filePath }
        return String(filePath.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    /// 读一个文件的全部行。
    static func lines(of url: URL) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n")
    }

    /// 这一行整行是不是注释。
    static func isCommentLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("//") || trimmed.hasPrefix("*") || trimmed.hasPrefix("/*")
    }

    /// 这一行整行是不是 shell 注释（# 开头）。
    ///
    /// 脚本里把旧写法写在注释里提醒人，是正常做法；扫描不能把注释当成违规。
    static func isShellCommentLine(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("#")
    }

    /// 把注释与字符串内容抹掉，只留结构（长度与行号都保持不变）。
    ///
    /// 扫描 Swift 源码时必须先做这一步：注释里写着 `if ! cmd; then rc=$?` 不算违规，
    /// 字符串里的括号也不该影响花括号配对。
    static func stripCommentsAndStrings(_ text: String) -> String {
        var output = ""
        output.reserveCapacity(text.count)
        var index = text.startIndex
        var inLineComment = false
        var inBlockComment = false
        var inString = false
        var escaped = false
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if inLineComment {
                if character == "\n" {
                    inLineComment = false
                    output.append(character)
                } else {
                    output.append(" ")
                }
                index = next
                continue
            }
            if inBlockComment {
                if character == "*", next < text.endIndex, text[next] == "/" {
                    inBlockComment = false
                    output.append("  ")
                    index = text.index(after: next)
                    continue
                }
                output.append(character == "\n" ? "\n" : " ")
                index = next
                continue
            }
            if inString {
                if escaped {
                    escaped = false
                    output.append(" ")
                } else if character == "\\" {
                    escaped = true
                    output.append(" ")
                } else if character == "\"" {
                    inString = false
                    output.append(character)
                } else {
                    output.append(character == "\n" ? "\n" : " ")
                }
                index = next
                continue
            }
            if character == "/", next < text.endIndex, text[next] == "/" {
                inLineComment = true
                output.append("  ")
                index = text.index(after: next)
                continue
            }
            if character == "/", next < text.endIndex, text[next] == "*" {
                inBlockComment = true
                output.append("  ")
                index = text.index(after: next)
                continue
            }
            if character == "\"" {
                inString = true
                output.append(character)
                index = next
                continue
            }
            output.append(character)
            index = next
        }
        return output
    }

    /// 正则匹配（缓存无所谓，检查跑得少）。
    static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range)
    }

    /// 第一个正则匹配的第 capture 组（没有就返回 nil）。
    static func firstCapture(_ pattern: String, in text: String, group: Int = 1) -> String? {
        guard let result = matches(pattern, in: text).first, result.numberOfRanges > group else { return nil }
        let range = result.range(at: group)
        guard range.location != NSNotFound, let converted = Range(range, in: text) else { return nil }
        return String(text[converted])
    }

    /// 把违规列表说成人话（超过 limit 条只说前 limit 条，剩下的给个总数）。
    static func describe(_ violations: [Violation], limit: Int = 8) -> String {
        if violations.isEmpty { return "没有违规" }
        let head = violations.prefix(limit).map(\.description).joined(separator: "\n")
        if violations.count > limit {
            return head + "\n…… 另有 " + String(violations.count - limit) + " 条"
        }
        return head
    }
}
