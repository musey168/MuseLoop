import Foundation
import MuseLoopKit

/// 票 B5 的自检：无界面真跑一遍「删除记忆、redact 导出、Obsidian 导出」。
///
/// 走界面上那两个数据源（MemoryPanelModel 与 MemoryGraphModel），
/// 连真实的 cao-server：真建一条自建夹具记忆、真删它、
/// 真导出两次（开与不开 redact）并解开看、真把关系图导出成 Obsidian vault。
/// 夹具用完就删。
enum MemoryManageSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 夹具键名：带进程号，别的进程不会撞。
    static let fixtureKey = "museloop-b5-selfcheck-" + String(ProcessInfo.processInfo.processIdentifier)
    /// 夹具里的「像密钥的赋值」：服务端 secret_gate 会认它（用来验 redact 真生效）。
    static let fixtureSecret = "museloop-selfcheck-value-" + String(ProcessInfo.processInfo.processIdentifier)

    /// 走界面上那两个数据源跑一遍。
    @MainActor
    static func runThroughModels() -> Summary {
        let client = CAOClient.fromEnvironment()
        let panel = MemoryPanelModel(memoryClient: CAOMemoryListClient(client: client))
        let graph = MemoryGraphModel(
            graphClient: CAOMemoryGraphClient(client: client),
            exportClient: CAOMemoryGraphExportClient(client: client.withTimeout(180))
        )

        // 先建夹具（真的写进 cao-server）。
        do {
            try storeFixture(client: client)
        } catch {
            return Summary(json: jsonText(["error": describe(error)]), succeeded: false)
        }
        defer {
            // 收尾：夹具记忆真删掉。
            _ = try? CAOMemoryListClient(client: client).deleteMemory(key: fixtureKey, scope: "global")
        }

        // 读列表，等夹具出现在列表里。
        panel.refresh()
        let listDeadline = Date().addingTimeInterval(20)
        while Date() < listDeadline, panel.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard panel.errorMessage == nil else {
            return Summary(json: jsonText(["error": panel.errorMessage ?? "读列表失败"]), succeeded: false)
        }
        guard let fixture = panel.entries.first(where: { $0.key == fixtureKey }) else {
            return Summary(json: jsonText(["error": "列表里没有夹具记忆 " + fixtureKey]), succeeded: false)
        }

        // 删除：先「选中要删的那一条」，再确认（与界面上的一步不多）。
        panel.requestDeletion(of: fixture)
        guard panel.pendingDeletion?.key == fixtureKey else {
            return Summary(json: jsonText(["error": "删除前没有记住要删哪一条"]), succeeded: false)
        }
        panel.confirmDeletion()
        let deleteDeadline = Date().addingTimeInterval(20)
        while Date() < deleteDeadline, panel.isDeleting {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        if let failure = panel.actionErrorMessage {
            return Summary(json: jsonText(["error": failure]), succeeded: false)
        }
        let stillThere = panel.entries.contains { $0.key == fixtureKey }

        // redact 导出：开与不开各导一次，解开看敏感内容。
        var redactReport: [String: Any] = [:]
        do {
            let memoryClient = CAOMemoryListClient(client: client)
            let redacted = try memoryClient.export(scope: "global", redact: true)
            let plain = try memoryClient.export(scope: "global", redact: false)
            let redactedFiles = try extractTar(redacted.data)
            let plainFiles = try extractTar(plain.data)
            let note = fixtureKey + ".md"
            let redactedNote = redactedFiles[note] ?? ""
            redactReport = [
                "redactedArchiveBytes": redacted.data.count,
                "plainArchiveBytes": plain.data.count,
                "fixtureInRedactedArchive": !redactedNote.isEmpty,
                "secretRemovedInRedactedArchive": !redactedNote.isEmpty && !redactedNote.contains(fixtureSecret),
                "redactionMarkerPresent": redactedNote.contains("[REDACTED"),
                "fixtureInPlainArchive": plainFiles[note] != nil
            ]
        } catch {
            redactReport = ["error": describe(error)]
        }

        // Obsidian 导出：真落盘，再读一份笔记的内容。
        var obsidianReport: [String: Any] = [:]
        do {
            let entries = try CAOMemoryListClient(client: client).listMemories(scope: "global", limit: 20)
            graph.reload(entries: entries)
            let graphDeadline = Date().addingTimeInterval(30)
            while Date() < graphDeadline, graph.isLoading {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            let dest = "museloop-b5-selfcheck-" + String(ProcessInfo.processInfo.processIdentifier)
            // 用图上记住的作用域导出（不是随手写一个）。
            guard let scope = graph.exportScope else {
                obsidianReport = ["error": "这张图没有记住导出用的作用域"]
                throw OperationError(
                    location: "memory 自检导出 Obsidian",
                    usage: "导出前图上要记住一个作用域",
                    nextStep: "先按作用域过滤记忆列表，再导出",
                    cause: "图里混了多个作用域，导出让服务端拒绝"
                )
            }
            graph.exportToObsidian(scope: scope.scope, scopeID: scope.scopeID, dest: dest)
            let exportDeadline = Date().addingTimeInterval(180)
            while Date() < exportDeadline, graph.isExportingVault {
                RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            }
            if let failure = graph.exportErrorMessage {
                obsidianReport = ["error": failure]
            } else {
                let files = graph.exportMessage ?? ""
                obsidianReport = [
                    "message": files,
                    "scope": graph.exportScopeDisplayName
                ]
            }
        } catch {
            obsidianReport = ["error": describe(error)]
        }

        let payload: [String: Any] = [
            "fixtureKey": fixtureKey,
            "deleted": !stillThere,
            "deleteMessage": panel.actionMessage ?? "",
            "redact": redactReport,
            "obsidian": obsidianReport
        ]
        let succeeded = !stillThere
            && (redactReport["redactionMarkerPresent"] as? Bool ?? false)
            && (obsidianReport["message"] != nil)
        return Summary(json: jsonText(payload), succeeded: succeeded)
    }

    /// 建一条自建夹具记忆。
    private static func storeFixture(client: CAOClient) throws {
        _ = try? client.request(
            method: "DELETE",
            url: client.url(for: "/memory/" + fixtureKey + "?scope=global")
        )
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/internal/memory/store"),
            json: [
                "content": "MuseLoop B5 自检夹具。password: " + fixtureSecret,
                "scope": "global",
                "memory_type": "project",
                "key": fixtureKey,
                "tags": "museloop,selfcheck"
            ]
        )
        guard result.jsonObject != nil else {
            throw OperationError(
                location: "memory 自检建夹具 POST /internal/memory/store",
                usage: "建夹具记忆要返回 JSON",
                nextStep: "确认 cao-server 正常，再跑一次自检",
                cause: "响应正文不是 JSON 对象"
            )
        }
    }

    /// 把归档真的解开，返回「文件名 → 正文」。
    private static func extractTar(_ data: Data) throws -> [String: String] {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-b5-selfcheck-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let archive = directory.appendingPathComponent("bundle.tar.gz")
        try data.write(to: archive, options: .atomic)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xzf", archive.path, "-C", directory.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw OperationError(
                location: "解开导出的归档 " + archive.path,
                usage: "导出的归档是 gzip 压缩的 tar，tar -xzf 应该能解开",
                nextStep: "检查归档是否完整，再重试",
                cause: "tar 退出码 " + String(process.terminationStatus)
            )
        }
        var files: [String: String] = [:]
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        for url in contents where url.lastPathComponent != "bundle.tar.gz" {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            files[url.lastPathComponent] = text
        }
        return files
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
