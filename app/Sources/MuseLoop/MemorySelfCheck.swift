import Foundation
import MuseLoopKit

/// 票 #25 的自检：无界面真跑一遍 memory 面板的读、搜、导出。
///
/// 一律连真实的 cao-server，用真实记忆数据；导出的归档落到临时目录并真的解开看一眼。
enum MemorySelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 走 Backend 的客户端真跑一遍：列表、搜索、导出。
    static func run() -> Summary {
        let client = CAOMemoryListClient()
        do {
            let entries = try client.listMemories(limit: 100)
            let hits = client.filter(entries, query: Self.searchKeyword(entries: entries))
            let export = try exportAndVerify(client: client, entries: entries)
            let payload: [String: Any] = [
                "listCount": entries.count,
                "keys": entries.map { $0.key },
                "scopes": Array(Set(entries.map { $0.scope })).sorted(),
                "searchKeyword": Self.searchKeyword(entries: entries),
                "searchCount": hits.count,
                "searchKeys": hits.map { $0.key },
                "exportFile": export.path,
                "exportBytes": export.bytes,
                "exportEntries": export.entries
            ]
            return Summary(json: jsonText(payload), succeeded: true)
        } catch {
            return Summary(json: jsonText(["error": describe(error)]), succeeded: false)
        }
    }

    /// 走界面上的那个数据源（MemoryPanelModel）跑一遍：读列表、搜索、导出。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = MemoryPanelModel()
        model.refresh()
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline, model.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard model.errorMessage == nil, !model.entries.isEmpty else {
            return Summary(
                json: jsonText(["error": model.errorMessage ?? "没有读到记忆"]),
                succeeded: false
            )
        }
        let keyword = Self.searchKeyword(entries: model.entries)
        model.searchText = keyword
        model.search()
        let searchDeadline = Date().addingTimeInterval(20)
        while Date() < searchDeadline, model.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard model.errorMessage == nil else {
            return Summary(json: jsonText(["error": model.errorMessage ?? "搜索失败"]), succeeded: false)
        }
        // 导出：用列表里真实出现过的第一个作用域与归属。
        guard let target = model.exportTargets.first else {
            return Summary(json: jsonText(["error": "列表里没有可导出的作用域"]), succeeded: false)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-memory-selfcheck-" + target.scope + ".tar.gz")
        model.export(scope: target.scope, scopeID: target.scopeID, to: url)
        let exportDeadline = Date().addingTimeInterval(30)
        while Date() < exportDeadline, model.isExporting {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard model.actionErrorMessage == nil else {
            return Summary(json: jsonText(["error": model.actionErrorMessage ?? "导出失败"]), succeeded: false)
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        let payload: [String: Any] = [
            "state": "loaded",
            "listCount": model.entries.count,
            "keys": model.entries.map { $0.key },
            "searchKeyword": keyword,
            "searchCount": model.searchHits.count,
            "searchKeys": model.searchHits.map { $0.key },
            "exportScope": target.scope,
            "exportScopeID": target.scopeID ?? "",
            "exportFile": url.path,
            "exportBytes": bytes,
            "exportMessage": model.actionMessage ?? ""
        ]
        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 导出一个作用域，然后真的把归档解开看一眼（tar -tzf）。
    private static func exportAndVerify(
        client: CAOMemoryListClient,
        entries: [CAOMemorySummary]
    ) throws -> (path: String, bytes: Int, entries: [String]) {
        guard let first = entries.first else {
            throw OperationError(
                location: "memory 自检导出",
                usage: "导出前得先有一条真实记忆",
                nextStep: "先在 CAO 里记一条记忆，再跑自检",
                cause: "记忆列表是空的"
            )
        }
        let result = try client.export(scope: first.scope, scopeID: first.scopeID)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "museloop-memory-selfcheck-" + result.scope + "-"
                    + String(UUID().uuidString.prefix(8)) + ".tar.gz"
            )
        try result.data.write(to: url, options: .atomic)
        let listed = try tarListing(path: url.path)
        return (url.path, result.data.count, listed)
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
            throw OperationError(
                location: "解开导出的归档 " + path,
                usage: "导出的归档是 gzip 压缩的 tar，tar -tzf 应该能列出条目",
                nextStep: "检查导出文件是否完整，再重试",
                cause: "tar 退出码 " + String(process.terminationStatus)
            )
        }
        return String(data: data, encoding: .utf8)?
            .split(separator: "\n")
            .map(String.init) ?? []
    }

    /// 从真实列表里挑一个能搜到的关键词。
    ///
    /// 取第一条记忆键里最长的一段小写字母（>= 4 个字符），保证是记忆里真有的词。
    private static func searchKeyword(entries: [CAOMemorySummary]) -> String {
        for entry in entries {
            let words = entry.key.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            if let longest = words.max(by: { $0.count < $1.count }), longest.count >= 4 {
                return String(longest)
            }
        }
        return entries.first?.key ?? "museloop"
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
