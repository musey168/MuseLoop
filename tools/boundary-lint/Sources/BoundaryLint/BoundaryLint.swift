import Foundation

/// 模块边界 lint：读 SwiftPM 包里的真实源码，算出模块之间的 import 依赖，
/// 报出循环依赖与不允许的越层依赖。
///
/// 模块的划分跟 SwiftPM 的目录约定一致：
/// - Sources/<名字>/ 下是一个模块，模块名就是目录名；
/// - Checks/ 是检查代码，模块名固定为 MuseLoopChecks。
///
/// 命令行：
///   boundary-lint <包根目录> [规则文件]
/// 退出码：0 = 干净，1 = 有问题，2 = 用法错误。
enum BoundaryLint {
    /// 一条越层规则：from 不允许依赖 to。
    struct Rule {
        let from: String
        let to: String
        let reason: String
    }

    /// 检查模块的源码目录名。Checks 目录对应 MuseLoopChecks target。
    static let checksModuleName = "MuseLoopChecks"

    /// 扫描 packageRoot 下的源码，返回问题列表；空数组表示没有边界问题。
    static func lint(packageRoot: URL, rules: [Rule]) -> [String] {
        let modules = discoverModules(packageRoot: packageRoot)
        guard !modules.isEmpty else {
            return ["没有找到任何模块源码（\(packageRoot.path)/Sources）"]
        }
        let moduleNames = Set(modules.map(\.name))

        // 边：from 依赖 to，并记下在哪个文件里声明的。
        var edges: [String: [(to: String, file: String)]] = [:]
        for module in modules {
            var deps: [(to: String, file: String)] = []
            for file in sourceFiles(of: module) {
                for imported in importedModules(in: file) where moduleNames.contains(imported) {
                    deps.append((to: imported, file: file.lastPathComponent))
                }
            }
            edges[module.name] = deps
        }

        var findings: [String] = []
        for cycle in findCycles(in: edges) {
            let path = cycle.map(\.name).joined(separator: " → ")
            let evidence = edges[cycle[cycle.count - 1].name]?
                .first { $0.to == cycle[0].name }?.file ?? "?"
            findings.append("循环依赖：\(path)（\(evidence) 引入）")
        }

        for rule in rules {
            if edges[rule.from]?.contains(where: { $0.to == rule.to }) == true {
                let file = edges[rule.from]?.first { $0.to == rule.to }?.file ?? "?"
                findings.append("越层依赖：\(rule.from) → \(rule.to)（\(rule.reason)，\(file) 引入）")
            }
        }

        return findings
    }

    /// 读规则文件。文件不存在就当没有规则。
    static func loadRules(from url: URL) throws -> [Rule] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawRules = object["rules"] as? [[String: Any]] else {
            throw LintError("规则文件格式不对：" + url.path)
        }
        return try rawRules.map { rule in
            guard let from = rule["from"] as? String,
                  let to = rule["to"] as? String else {
                throw LintError("规则缺少 from/to：" + url.path)
            }
            return Rule(from: from, to: to, reason: rule["reason"] as? String ?? "不允许的依赖")
        }
    }

    struct LintError: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    // MARK: - 内部实现

    private struct Module {
        let name: String
        let directory: URL
    }

    private static func discoverModules(packageRoot: URL) -> [Module] {
        var modules: [Module] = []
        let sources = packageRoot.appendingPathComponent("Sources")
        if let entries = try? FileManager.default.contentsOfDirectory(
            at: sources,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for entry in entries {
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDirectory),
                      isDirectory.boolValue else { continue }
                modules.append(Module(name: entry.lastPathComponent, directory: entry))
            }
        }
        let checks = packageRoot.appendingPathComponent("Checks")
        if FileManager.default.fileExists(atPath: checks.path) {
            modules.append(Module(name: checksModuleName, directory: checks))
        }
        return modules.sorted { $0.name < $1.name }
    }

    private static func sourceFiles(of module: Module) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: module.directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append(url)
        }
        return files.sorted { $0.path < $1.path }
    }

    /// 取文件里 import 的模块名。忽略 @testable 前缀，系统模块由调用方过滤。
    private static func importedModules(in file: URL) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        var names: [String] = []
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("import ") || trimmed.hasPrefix("@testable import ") else { continue }
            let name = trimmed
                .replacingOccurrences(of: "@testable import ", with: "")
                .replacingOccurrences(of: "import ", with: "")
                .trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { names.append(name) }
        }
        return names
    }

    /// 在依赖图里找环，返回每个环上的模块（首尾同一个模块不重复列出）。
    private static func findCycles(in edges: [String: [(to: String, file: String)]]) -> [[Module]] {
        var cycles: [[Module]] = []
        var visited: Set<String> = []
        var stack: [Module] = []
        var onStack: Set<String> = []

        func visit(_ module: Module) {
            visited.insert(module.name)
            stack.append(module)
            onStack.insert(module.name)
            for edge in edges[module.name] ?? [] {
                let next = Module(name: edge.to, directory: URL(fileURLWithPath: "/"))
                if onStack.contains(edge.to) {
                    if let start = stack.firstIndex(where: { $0.name == edge.to }) {
                        cycles.append(Array(stack[start...]))
                    }
                } else if !visited.contains(edge.to) {
                    visit(next)
                }
            }
            _ = stack.popLast()
            onStack.remove(module.name)
        }

        for name in edges.keys.sorted() {
            let module = Module(name: name, directory: URL(fileURLWithPath: "/"))
            if !visited.contains(module.name) { visit(module) }
        }
        return cycles
    }
}

// MARK: - 命令行入口

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 1 else {
    FileHandle.standardError.write(Data("用法：boundary-lint <包根目录> [规则文件]\n".utf8))
    exit(2)
}

let packageRoot = URL(fileURLWithPath: arguments[0]).standardizedFileURL
let rulesURL = arguments.count >= 2
    ? URL(fileURLWithPath: arguments[1]).standardizedFileURL
    : nil

do {
    let rules = try rulesURL.map { try BoundaryLint.loadRules(from: $0) } ?? []
    let findings = BoundaryLint.lint(packageRoot: packageRoot, rules: rules)
    if findings.isEmpty {
        print("模块边界 lint 通过：\(packageRoot.path) 没有循环依赖，没有越层依赖")
        exit(0)
    }
    for finding in findings {
        print("模块边界 lint 报错：" + finding)
    }
    exit(1)
} catch {
    FileHandle.standardError.write(Data("模块边界 lint 跑不起来：\(error)\n".utf8))
    exit(2)
}
