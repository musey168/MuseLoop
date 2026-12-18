import Foundation
import MuseLoopKit

/// 票 #25 的检查：memory 列表、搜索与导出。
///
/// 一律连真实的 cao-server，用真实的记忆数据：
/// - 列表与 CAO 自己的命令行（cao memory list --all）逐条对账；
/// - 搜索用真实记忆里的关键词，命中要能对上列表里的条目；
/// - 导出真的落盘并用系统的 tar 解开看条目。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum MemoryChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let memoryClient = CAOMemoryListClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        guard let serverDown else {
            runLiveChecks(runner, memoryClient: memoryClient)
            return
        }

        runner.skip("列表与 CAO 的记忆数据一致", serverDown)
        runner.skip("搜索结果与列表对得上", serverDown)
        runner.skip("能导出记忆并真的解开", serverDown)
        runner.skip("搜不到时空态明确", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(_ runner: CheckRunner, memoryClient: CAOMemoryListClient) {
        // 验收标准 1：列表与 CAO 的记忆数据一致。
        runner.check("列表与 CAO 的记忆数据一致") {
            let entries = try memoryClient.listMemories(limit: 100)
            try require(!entries.isEmpty, "真实 cao-server 上一条记忆都没有，没法对账")
            for entry in entries {
                try require(!entry.key.isEmpty, "有一条记忆缺键")
                try require(!entry.scope.isEmpty, "记忆 " + entry.key + " 缺作用域")
                try require(!entry.memoryType.isEmpty, "记忆 " + entry.key + " 缺类型")
            }
            // 与 CAO 自己的命令行逐条对账（另一个独立的数据面）。
            let cliKeys = try cliMemoryKeys()
            try require(!cliKeys.isEmpty, "cao memory list --all 没有输出任何记忆")
            let ourKeys = Set(entries.map { $0.key })
            let missing = ourKeys.subtracting(cliKeys)
            try require(missing.isEmpty, "API 里有这些记忆，CAO 命令行里没有：" + missing.sorted().joined(separator: ", "))
            let cliOnly = cliKeys.subtracting(ourKeys)
            try require(
                cliOnly.isEmpty || entries.count == 100,
                "CAO 命令行里有这些记忆，API 列表里没有：" + cliOnly.sorted().joined(separator: ", ")
            )
            print("      · API 读到 " + String(entries.count) + " 条，与 cao memory list --all 的 " + String(cliKeys.count) + " 条逐条对得上")
        }

        // 验收标准 2：搜索结果正确（命中要能对上列表里的条目）。
        runner.check("搜索结果与列表对得上") {
            let entries = try memoryClient.listMemories(limit: 100)
            let keyword = try searchKeyword(entries: entries)
            let hits = memoryClient.filter(entries, query: keyword)
            try require(!hits.isEmpty, "用真实关键词 " + keyword + " 搜不到任何记忆")
            let known = Set(entries.map { $0.key })
            for hit in hits {
                try require(
                    known.contains(hit.key),
                    "搜出的 " + hit.key + " 不在列表里"
                )
                try require(
                    hit.key.lowercased().contains(keyword.lowercased()),
                    "命中的 " + hit.key + " 里没有关键词 " + keyword
                )
            }
            print("      · 关键词 " + keyword + " 搜到 " + String(hits.count) + " 条，全部命中真实记忆")
        }

        // 验收标准 3：能导出记忆（真的落盘并解开）。
        runner.check("能导出记忆并真的解开") {
            let entries = try memoryClient.listMemories(limit: 100)
            guard let first = entries.first else {
                throw CheckFailure("没有真实记忆可导出")
            }
            // 全局作用域不带 scope_id。
            let global = try memoryClient.export(scope: "global")
            try require(global.data.count > 0, "导出的全局归档是空的")
            try require(isGzip(global.data), "导出的归档不是 gzip 文件")
            let globalPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "museloop-check-memory-global-" + String(UUID().uuidString.prefix(8)) + ".tar.gz"
                )
            try global.data.write(to: globalPath, options: .atomic)
            let globalEntries = try tarListing(path: globalPath.path)
            try require(!globalEntries.isEmpty, "导出的全局归档里一个条目都没有")

            // 项目作用域必须带 scope_id。
            if first.scope == "project", let scopeID = first.scopeID {
                let project = try memoryClient.export(scope: "project", scopeID: scopeID)
                try require(project.data.count > 0, "导出的项目归档是空的")
                try require(isGzip(project.data), "导出的项目归档不是 gzip 文件")
                let projectPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                    "museloop-check-memory-project-" + String(UUID().uuidString.prefix(8)) + ".tar.gz"
                )
                try project.data.write(to: projectPath, options: .atomic)
                let projectEntries = try tarListing(path: projectPath.path)
                try require(!projectEntries.isEmpty, "导出的项目归档里一个条目都没有")
                print("      · 全局归档 " + String(global.data.count) + " 字节（" + String(globalEntries.count) + " 个条目），项目归档 " + String(project.data.count) + " 字节（" + String(projectEntries.count) + " 个条目）")
            } else {
                print("      · 全局归档 " + String(global.data.count) + " 字节（" + String(globalEntries.count) + " 个条目）")
            }
        }

        // 验收标准 3 附带：私有作用域导出要被服务端拒绝（错误要看得见）。
        runner.check("导出私有作用域时给出原因") {
            do {
                _ = try memoryClient.export(scope: "session")
                throw CheckFailure("导出 session 作用域居然成功了，服务端应当拒绝")
            } catch let error as CAOError {
                try require(error.statusCode == 400, "服务端拒绝私有作用域应当回 400，实际是 " + String(describing: error.statusCode))
                try require(!error.detail.isEmpty, "服务端拒绝时没有给出原因")
                print("      · 服务端拒绝导出 session 作用域：" + error.detail)
            }
        }

        // 验收标准 4：空态明确。
        runner.check("搜不到时空态明确") {
            let entries = try memoryClient.listMemories(limit: 100)
            let hits = memoryClient.filter(entries, query: "zzz-not-a-real-memory")
            try require(hits.isEmpty, "乱搜也搜出东西了：" + hits.map { $0.key }.joined(separator: ", "))
            // 空态是界面状态机里明确的一态，不是一片空白。
            let state = CAOMemoryListState.resolve(entryCount: 0, errorMessage: nil, isLoading: false)
            try requireEqual(state, CAOMemoryListState.empty, "空结果的界面状态")
            let failed = CAOMemoryListState.resolve(entryCount: 0, errorMessage: "读不到", isLoading: false)
            try requireEqual(failed, CAOMemoryListState.failed("读不到"), "读失败时的界面状态")
            print("      · 乱搜 0 条，空态与错误态都明确")
        }
    }

    // MARK: - 辅助

    /// 调 CAO 自己的命令行要记忆列表（另一个独立的数据面，用来对账）。
    private static func cliMemoryKeys() throws -> Set<String> {
        let process = Process()
        // 用 env 找 cao：不写死路径（brew / 本地安装的位置不一样）。
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["cao", "memory", "list", "--all"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        var keys = Set<String>()
        for line in text.split(separator: "\n") {
            // 表格行形如：key scope type tags updated。
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard parts.count >= 2 else { continue }
            let scope = parts[1]
            guard ["global", "project", "session", "agent", "federated"].contains(scope) else { continue }
            keys.insert(parts[0])
        }
        return keys
    }

    /// 从真实列表里挑一个能搜到的关键词。
    private static func searchKeyword(entries: [CAOMemorySummary]) throws -> String {
        for entry in entries {
            let words = entry.key.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            if let longest = words.max(by: { $0.count < $1.count }), longest.count >= 4 {
                return String(longest)
            }
        }
        guard let first = entries.first else {
            throw CheckFailure("真实 cao-server 上没有记忆")
        }
        return first.key
    }

    /// 是不是 gzip 归档（头两个字节 1f 8b）。
    private static func isGzip(_ data: Data) -> Bool {
        data.count >= 2 && data[data.startIndex] == 0x1f && data[data.startIndex + 1] == 0x8b
    }

    /// 用系统的 tar 列出归档里的条目（真解包，不猜）。
    private static func tarListing(path: String) throws -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-tzf", path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CheckFailure("tar -tzf 解不开导出的归档，退出码 " + String(process.terminationStatus))
        }
        return String(data: data, encoding: .utf8)?
            .split(separator: "\n")
            .map(String.init) ?? []
    }
}
