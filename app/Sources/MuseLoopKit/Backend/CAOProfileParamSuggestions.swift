import Foundation

/// 从正文里的 ${...} 占位符提参数建议。
///
/// 规则照 CAO Web UI 2.5.5 的 profileParams.ts（suggestParams）：
/// - 占位符形如 ${NAME}；
/// - 已经被 shell 赋值（NAME=）的、以及名字像密钥的（KEY/TOKEN/SECRET/PASSWORD）都跳过；
/// - 名字不合参数名规则、或已经被现有参数覆盖的，也跳过。
public enum CAOProfileParamSuggestions {
    /// 从正文里读出来的建议。
    public struct Result: Equatable, Sendable {
        /// 按首次出现顺序排的占位符名。
        public let names: [String]
        /// 因为像密钥而跳过的个数。
        public let skippedSecrets: Int

        public init(names: [String] = [], skippedSecrets: Int = 0) {
            self.names = names
            self.skippedSecrets = skippedSecrets
        }
    }

    /// 占位符：${NAME}。
    private static let placeholderPattern = "\\$\\{([A-Za-z_][A-Za-z0-9_]*)\\}"
    /// shell 赋值：行首或空白/分号后的 NAME=。
    private static let assignmentPattern = "(?:^|[\\s;])([A-Za-z_][A-Za-z0-9_]*)="
    /// 像密钥的名字。
    private static let secretPattern = "KEY|TOKEN|SECRET|PASSWORD"

    /// 从正文里提参数建议。
    ///
    /// - Parameters:
    ///   - text: 正文（系统提示词）。
    ///   - rows: 已经有的参数行（同名的不再提）。
    public static func suggest(text: String, rows: [CAOProfileParamRow]) -> Result {
        let assigned = shellAssignments(in: text)
        let covered = rows.map { $0.name.lowercased() }.filter { !$0.isEmpty }
        var seen: Set<String> = []
        var names: [String] = []
        var skippedSecrets = 0
        for name in placeholderNames(in: text) {
            if seen.contains(name) { continue }
            seen.insert(name)
            if assigned.contains(name) { continue }
            if name.range(of: secretPattern, options: .regularExpression) != nil {
                skippedSecrets += 1
                continue
            }
            let lower = name.lowercased()
            guard CAOProfileParams.isValidName(lower) else { continue }
            if covered.contains(where: { lower == $0 || lower.hasSuffix("_" + $0) }) { continue }
            if names.count >= CAOProfileParams.maxRows { break }
            names.append(name)
        }
        return Result(names: names, skippedSecrets: skippedSecrets)
    }

    /// 正文里出现的占位符名（按首次出现顺序，去重）。
    private static func placeholderNames(in text: String) -> [String] {
        var names: [String] = []
        var seen: Set<String> = []
        for name in captures(in: text, pattern: placeholderPattern, group: 1) {
            if seen.insert(name).inserted { names.append(name) }
        }
        return names
    }

    /// 正文里被 shell 赋值过的变量名。
    private static func shellAssignments(in text: String) -> Set<String> {
        var names: Set<String> = []
        for name in captures(in: text, pattern: assignmentPattern, group: 1) {
            names.insert(name)
        }
        return names
    }

    /// 取正则的第 group 个捕获（从头到尾，按出现顺序）。
    private static func captures(in text: String, pattern: String, group: Int) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > group else { return nil }
            let captured = match.range(at: group)
            guard captured.location != NSNotFound else { return nil }
            guard let swiftRange = Range(captured, in: text) else { return nil }
            return String(text[swiftRange])
        }
    }
}
