import Foundation

/// 票 #7 的检查：依赖清单与 App 实际依赖必须对得上。
///
/// 清单在 docs/dependencies.md。这条检查做三件事：
/// - 表格每一行列齐全、有内容，"依据"指向的文件真的存在；
/// - app/Package.swift 里声明的外部包，清单里必须登记过；
/// - 清单里结论是"采用"的第三方库，必须真的在 app/Package.swift 里。
enum DependencyInventoryChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("依赖清单每一行都写明用途、替代方案与代价") {
            try checkRowsAreComplete()
        }
        runner.check("依赖清单的每条依据都指向真实存在的文件") {
            try checkEvidenceFilesExist()
        }
        runner.check("App 里的外部依赖都在清单里登记过") {
            try checkPackageMatchesInventory()
        }
    }

    // MARK: - 清单解析

    struct Row {
        let cells: [String]
        let lineNumber: Int

        func cell(_ name: String) -> String {
            // 列顺序与 docs/dependencies.md 的表头一致。
            let order = ["依赖", "类别", "用途", "是否必须", "标准库能否重写", "最土替代", "代价", "结论", "依据"]
            guard let index = order.firstIndex(of: name), index < cells.count else { return "" }
            return cells[index]
        }
    }

    /// 读清单里"## 清单"下面的表格行。
    static func loadRows() throws -> [Row] {
        let url = RepositoryLayout.root.appendingPathComponent("docs/dependencies.md")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw CheckFailure("缺少依赖清单：" + url.path)
        }
        var rows: [Row] = []
        var insideTable = false
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("## ") {
                insideTable = trimmed == "## 清单"
                continue
            }
            guard insideTable, trimmed.hasPrefix("|"), trimmed.hasSuffix("|") else { continue }
            let cells = trimmed
                .dropFirst()
                .dropLast()
                .split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            // 跳过表头与分隔行。
            if cells.first == "依赖" || cells.allSatisfy({ $0.allSatisfy { $0 == "-" } }) {
                continue
            }
            rows.append(Row(cells: cells, lineNumber: index + 1))
        }
        guard !rows.isEmpty else {
            throw CheckFailure("依赖清单里没有读到任何一行")
        }
        return rows
    }

    // MARK: - 验收标准对应检查

    /// 验收标准：产出依赖清单，每个依赖写明用途、替代方案与代价。
    private static func checkRowsAreComplete() throws {
        let rows = try loadRows()
        let required = ["依赖", "类别", "用途", "是否必须", "标准库能否重写", "最土替代", "代价", "结论"]
        for row in rows {
            for name in required {
                let value = row.cell(name)
                try require(
                    !value.isEmpty,
                    "清单第 " + String(row.lineNumber) + " 行的「" + name + "」是空的"
                )
            }
        }
        print("      · 清单共 " + String(rows.count) + " 条依赖，每条都写明了用途、替代方案与代价")
    }

    /// 结论要有出处：依据列指向的文件必须存在。
    private static func checkEvidenceFilesExist() throws {
        let docsDirectory = RepositoryLayout.root.appendingPathComponent("docs")
        for row in try loadRows() {
            let evidence = row.cell("依据")
            try require(!evidence.isEmpty, "清单第 " + String(row.lineNumber) + " 行没有写依据")
            // 依据里可能有多个路径，逐个查。
            for token in evidence.split(whereSeparator: { $0 == " " || $0 == "、" || $0 == "，" }) {
                let path = String(token).trimmingCharacters(in: .whitespacesAndNewlines)
                guard path.hasPrefix("docs/") || path.hasPrefix("app/") else { continue }
                let target = RepositoryLayout.root.appendingPathComponent(path)
                try require(
                    FileManager.default.fileExists(atPath: target.path),
                    "清单第 " + String(row.lineNumber) + " 行的依据文件不存在：" + path
                )
            }
        }
        _ = docsDirectory
    }

    /// App 里的外部依赖与清单必须一致。
    private static func checkPackageMatchesInventory() throws {
        let manifestURL = RepositoryLayout.root.appendingPathComponent("app/Package.swift")
        guard let manifest = try? String(contentsOf: manifestURL, encoding: .utf8) else {
            throw CheckFailure("读不了 app/Package.swift")
        }
        let declared = declaredExternalPackages(manifest)
        let rows = try loadRows()

        // 清单里登记过的包名。
        let registered = rows.map { $0.cell("依赖") }

        for url in declared.sorted() {
            let name = packageName(from: url)
            try require(
                registered.contains { $0.contains(name) },
                "app/Package.swift 引入了 " + name + "，但依赖清单里没有登记"
            )
        }

        // 结论是"采用"的第三方库，必须真的引进了。
        for row in rows {
            guard row.cell("类别") == "第三方库", row.cell("结论").hasPrefix("采用") else { continue }
            let name = row.cell("依赖")
            try require(
                declared.contains { packageName(from: $0).contains(name) || name.contains(packageName(from: $0)) },
                "清单说采用 " + name + "，但 app/Package.swift 里没有它"
            )
        }
        print("      · app/Package.swift 声明的外部包 " + String(declared.count) + " 个，与清单一致")
    }

    /// 从 Package.swift 里挑出 .package(url: "...") 的地址。
    static func declaredExternalPackages(_ manifest: String) -> [String] {
        var urls: [String] = []
        var remainder = Substring(manifest)
        while let range = remainder.range(of: ".package(url:") {
            remainder = remainder[range.upperBound...]
            guard let quote = remainder.firstIndex(of: "\"") else { break }
            remainder = remainder[remainder.index(after: quote)...]
            guard let end = remainder.firstIndex(of: "\"") else { break }
            urls.append(String(remainder[..<end]))
            remainder = remainder[remainder.index(after: end)...]
        }
        return urls
    }

    /// 从地址里取出包名（最后一段，去掉 .git）。
    static func packageName(from url: String) -> String {
        var name = url.split(separator: "/").last.map(String.init) ?? url
        if name.hasSuffix(".git") {
            name = String(name.dropLast(4))
        }
        return name
    }
}
