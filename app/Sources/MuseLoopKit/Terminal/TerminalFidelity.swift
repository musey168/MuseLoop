import Foundation

/// 两份终端画面之间的还原度。
///
/// 用来回答"用最土方案代替终端渲染库，画面能还原多少"。
/// 三个指标分别看字符、行和整行精确匹配，缺一不可：
/// - 字符召回率高只说明字没丢，位置可能全错；
/// - 行覆盖率高只说明大部分行能对上，其余行可能整行乱掉；
/// - 整行精确匹配才是"这块屏幕看起来一样"的硬指标。
public struct TerminalFidelity: Equatable, Sendable {
    /// 参照画面里的非空白字符总数。
    public let referenceCharacterCount: Int
    /// 候选画面里的非空白字符总数。
    public let candidateCharacterCount: Int
    /// 字符召回率：候选画面里能对上参照画面的非空白字符比例，0…1。
    public let characterRecall: Double
    /// 行覆盖率：参照画面里能整行出现在候选画面中的非空行比例，0…1。
    public let lineCoverage: Double
    /// 整行精确匹配率：参照画面里整行一字不差出现在候选画面中的非空行比例，0…1。
    public let exactLineCoverage: Double

    /// 一行人话摘要，给检查输出和测量报告用。
    public var summary: String {
        String(
            format: "字符召回 %.1f%%（%d/%d），行覆盖 %.1f%%，整行精确匹配 %.1f%%",
            characterRecall * 100,
            Int((characterRecall * Double(referenceCharacterCount)).rounded()),
            referenceCharacterCount,
            lineCoverage * 100,
            exactLineCoverage * 100
        )
    }

    /// 比较参照画面（终端渲染库渲染出来的屏幕）与候选画面（最土方案渲染出来的文本）。
    public static func compare(reference: [String], candidate: [String]) -> TerminalFidelity {
        let referenceTrimmed = reference.map(trimTrailingSpaces)
        let candidateTrimmed = candidate.map(trimTrailingSpaces)

        let referenceCharacters = Array(referenceTrimmed.joined().filter { !$0.isWhitespace })
        let candidateCharacters = Array(candidateTrimmed.joined().filter { !$0.isWhitespace })

        var candidateCharacterPool = multiset(candidateCharacters)
        var matched = 0
        for character in referenceCharacters {
            let available = candidateCharacterPool[character, default: 0]
            if available > 0 {
                candidateCharacterPool[character, default: 0] = available - 1
                matched += 1
            }
        }

        // 行覆盖：忽略空白差异后，参照的每一行都能在候选里找到。
        var normalizedCandidatePool = multiset(candidateTrimmed.map(normalize).filter { !$0.isEmpty })
        var coveredLines = 0
        for line in referenceTrimmed.map(normalize) where !line.isEmpty {
            let available = normalizedCandidatePool[line, default: 0]
            if available > 0 {
                normalizedCandidatePool[line, default: 0] = available - 1
                coveredLines += 1
            }
        }

        // 整行精确匹配：连空白都一样。
        var exactCandidatePool = multiset(candidateTrimmed.filter { !$0.isEmpty })
        var exactLines = 0
        for line in referenceTrimmed where !line.isEmpty {
            let available = exactCandidatePool[line, default: 0]
            if available > 0 {
                exactCandidatePool[line, default: 0] = available - 1
                exactLines += 1
            }
        }

        let nonEmptyReferenceLines = referenceTrimmed.filter { !$0.isEmpty }.count
        return TerminalFidelity(
            referenceCharacterCount: referenceCharacters.count,
            candidateCharacterCount: candidateCharacters.count,
            characterRecall: referenceCharacters.isEmpty ? 1 : Double(matched) / Double(referenceCharacters.count),
            lineCoverage: nonEmptyReferenceLines == 0 ? 1 : Double(coveredLines) / Double(nonEmptyReferenceLines),
            exactLineCoverage: nonEmptyReferenceLines == 0 ? 1 : Double(exactLines) / Double(nonEmptyReferenceLines)
        )
    }

    // MARK: - 内部工具

    /// 归一化：把连续空白压成一个空格，便于忽略空白差异比对行。
    private static func normalize(_ line: String) -> String {
        line.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// 去掉行尾空格。
    private static func trimTrailingSpaces(_ line: String) -> String {
        var characters = Array(line)
        while let last = characters.last, last == " " {
            characters.removeLast()
        }
        return String(characters)
    }

    /// 统计每个字符串出现的次数。
    private static func multiset<T: Hashable>(_ items: [T]) -> [T: Int] {
        var counts: [T: Int] = [:]
        for item in items {
            counts[item, default: 0] += 1
        }
        return counts
    }
}
