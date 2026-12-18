import Foundation
import MuseLoopKit

/// 票 B5 的检查：删除记忆、导出前 redact 开关、关系图导出到 Obsidian vault。
///
/// 一律连真实的 cao-server，用真实数据：
/// - 删除：真建一条自建夹具记忆，真删掉，再确认列表里没有它；
/// - redact：真导出两次（开与关），解开归档看敏感内容是不是真的被脱敏；
/// - Obsidian 导出：真落盘，再把写出来的 Markdown 读一遍。
/// 夹具用完就删，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
enum MemoryManageChecks {
    /// 夹具键名：带进程号，别的进程不会撞。
    static let fixtureKey = "museloop-b5-" + String(ProcessInfo.processInfo.processIdentifier) + "-fixture"
    /// 夹具内容里放一个「像密钥」的赋值（服务端 secret_gate 会认它）。
    static let fixtureSecret = "museloop-fixture-value-" + String(ProcessInfo.processInfo.processIdentifier)

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let memoryClient = CAOMemoryListClient(client: client)
        let exportClient = CAOMemoryGraphExportClient(client: client.withTimeout(180))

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
            runLiveChecks(runner, client: client, memoryClient: memoryClient, exportClient: exportClient)
            return
        }

        runner.skip("删除记忆：真删一条自建夹具，列表里消失", serverDown)
        runner.skip("redact 开关：服务端真的按参数脱敏", serverDown)
        runner.skip("Obsidian 导出：真落盘，文件读得到内容", serverDown)
        runner.skip("Obsidian 导出用的是加载图时的那个作用域", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        memoryClient: CAOMemoryListClient,
        exportClient: CAOMemoryGraphExportClient
    ) {
        defer {
            // 收尾：夹具记忆真删掉（删不掉也要删，别留垃圾）。
            _ = try? memoryClient.deleteMemory(key: fixtureKey, scope: "global")
        }

        // 验收标准 1：真删一条自建夹具记忆，删完列表里就没有了。
        runner.check("删除记忆：真删一条自建夹具，列表里消失") {
            try storeFixture(client: client)
            let before = try memoryClient.listMemories(scope: "global", limit: 100)
            try require(
                before.contains { $0.key == fixtureKey },
                "夹具记忆建好了但列表里没有它，删除的前置条件不成立"
            )

            let result = try memoryClient.deleteMemory(key: fixtureKey, scope: "global")
            try requireEqual(result.action, "deleted", "服务端删记忆给的动作")
            try require(result.didDelete, "服务端没有说这条记忆被删掉了")

            let after = try memoryClient.listMemories(scope: "global", limit: 100)
            try require(
                !after.contains { $0.key == fixtureKey },
                "记忆删掉了但列表里还在"
            )

            // 再删一次要给出「找不到」的原因（不能静默成功）。
            do {
                _ = try memoryClient.deleteMemory(key: fixtureKey, scope: "global")
                throw CheckFailure("删一条已经不存在的记忆居然成功了")
            } catch let error as CAOError {
                try requireEqual(error.statusCode ?? -1, 404, "删不存在的记忆时服务端的状态码")
                try require(!error.detail.isEmpty, "删不存在的记忆时服务端没给原因")
                print("      · 夹具 " + fixtureKey + " 已删，列表里消失；再删一次服务端回 404：" + error.detail)
            }
        }

        // 验收标准 2：redact 开关服务端真的认（不是界面摆设）。
        runner.check("redact 开关：服务端真的按参数脱敏") {
            // 2a. 服务端的路由确实声明了 redact 参数。
            let openapi = try client.get("/openapi.json").jsonObject
            let paths = openapi?["paths"] as? [String: Any]
            let exportRoute = paths?["/memory/export"] as? [String: Any]
            let getPart = exportRoute?["get"] as? [String: Any]
            let parameterList = getPart?["parameters"] as? [[String: Any]] ?? []
            let parameterNames = Set(parameterList.compactMap { $0["name"] as? String })
            try require(
                parameterNames.contains("redact"),
                "服务端的 /memory/export 没有 redact 参数："
                    + parameterNames.sorted().joined(separator: ", ")
            )

            // 2b. 真导出两次：开 redact 与不开 redact，内容必须不一样。
            try storeFixture(client: client)
            let redacted = try memoryClient.export(scope: "global", redact: true)
            let plain = try memoryClient.export(scope: "global", redact: false)
            try require(redacted.data.count > 0, "开了 redact 的导出是空的")
            try require(plain.data.count > 0, "没开 redact 的导出是空的")

            let redactedFiles = try extractTar(redacted.data)
            let plainFiles = try extractTar(plain.data)
            let noteName = fixtureKey + ".md"
            let redactedNote = redactedFiles[noteName] ?? ""
            try require(!redactedNote.isEmpty, "开了 redact 的导出里没有夹具记忆：" + noteName)
            try require(
                !redactedNote.contains(fixtureSecret),
                "开了 redact 的导出里还留着敏感内容"
            )
            try require(
                redactedNote.contains("[REDACTED"),
                "开了 redact 的导出里没有脱敏标记，实际内容：" + String(redactedNote.prefix(200))
            )
            // 不开 redact 时，带密钥的话题会被服务端整个跳过（不落进归档）。
            try require(
                plainFiles[noteName] == nil,
                "没开 redact 时带密钥的夹具记忆却原样进了归档"
            )
            print("      · 服务端 /memory/export 声明了 redact 参数；开 redact 后夹具里的敏感值被换成 "
                + "[REDACTED:…]，不开 redact 时这个话题被服务端整个跳过")
        }

        // 验收标准 3：关系图真导出成 Obsidian vault，文件真落盘、内容读得到。
        runner.check("Obsidian 导出：真落盘，文件读得到内容") {
            let dest = "museloop-b5-check-" + String(ProcessInfo.processInfo.processIdentifier)
            let result = try exportClient.exportObsidian(scope: "global", dest: dest)
            try requireEqual(result.sink, "obsidian", "导出用的 sink")
            try require(!result.writtenFiles.isEmpty, "导出结果里一个文件都没有")

            var readable = 0
            for path in result.writtenFiles {
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: path) else {
                    throw CheckFailure("服务端说写了 " + path + "，但这个文件不在")
                }
                let text = try String(contentsOf: url, encoding: .utf8)
                try require(text.hasPrefix("---"), "笔记没有 YAML frontmatter：" + path)
                try require(text.contains("# "), "笔记里没有标题：" + path)
                readable += 1
            }
            print("      · 导出 " + String(result.writtenFiles.count) + " 个 Markdown 笔记到 vault「"
                + result.dest + "」，读到内容的有 " + String(readable) + " 个；第一份 "
                + (result.writtenFiles.first ?? ""))
        }

        // 验收标准 3 附带：导出用的作用域必须是「加载这张图时用的那个」，
        // 不是从图上第一个节点猜的（列表混了多个作用域时猜出来的是错的）。
        runner.check("Obsidian 导出用的是加载图时的那个作用域") {
            let global = CAOMemorySummary(key: "g1", scope: "global")
            let project = CAOMemorySummary(key: "p1", scope: "project", scopeID: "scope-1")
            let mixed = [global, project]

            // 没指定作用域、图里混了多个：说不准就不猜。
            let ambiguous = CAOMemoryExportScope.resolve(entries: mixed, filterScope: "")
            try require(ambiguous == nil, "混了多个作用域时不该猜出一个作用域")

            // 指定了作用域：就用它（归属取同作用域那条的 scope_id）。
            let picked = CAOMemoryExportScope.resolve(entries: mixed, filterScope: "global")
            try require(picked?.scope == "global", "指定 global 时导出的作用域")
            try require(picked?.scopeID == nil, "global 作用域不带归属")
            let pickedProject = CAOMemoryExportScope.resolve(entries: mixed, filterScope: "project")
            try require(pickedProject?.scope == "project", "指定 project 时导出的作用域")
            try require(pickedProject?.scopeID == "scope-1", "project 作用域的归属")

            // 没指定但图里就一个作用域：认它。
            let single = CAOMemoryExportScope.resolve(entries: [project], filterScope: "")
            try require(single?.scope == "project", "只有一个作用域时导出的作用域")
            try require(single?.scopeID == "scope-1", "只有一个作用域时的归属")
            print("      · 混了多个作用域且没指定时不猜；指定了就用它（project 带着 scope_id）")
        }
    }

    // MARK: - 辅助

    /// 建一条自建夹具记忆（真的写进 cao-server 的记忆系统）。
    private static func storeFixture(client: CAOClient) throws {
        // 先清掉同名残留（上次跑崩了的话）。
        _ = try? client.request(
            method: "DELETE",
            url: client.url(for: "/memory/" + fixtureKey + "?scope=global")
        )
        let result = try client.request(
            method: "POST",
            url: client.url(for: "/internal/memory/store"),
            json: [
                "content": "MuseLoop B5 夹具。password: " + fixtureSecret,
                "scope": "global",
                "memory_type": "project",
                "key": fixtureKey,
                "tags": "museloop,fixture"
            ]
        )
        guard result.jsonObject != nil else {
            throw CheckFailure("建夹具记忆 " + fixtureKey + " 没有返回结果")
        }
    }

    /// 把归档真的解开，返回「文件名 → 正文」。
    private static func extractTar(_ data: Data) throws -> [String: String] {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-b5-check-" + UUID().uuidString)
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
            throw CheckFailure("tar -xzf 解不开导出的归档，退出码 " + String(process.terminationStatus))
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
}
