import Foundation
import MuseLoopKit

/// 票 #39 的检查：命令行子进程层与系统页框架。
///
/// 一律跑真实 cao 命令行，不做 mock。真实依赖不在场时显式 skip，不当失败。
enum CLIChecks {
    static func run(_ runner: CheckRunner) {
        let cliRunner = CAOCLIRunner()

        // 真实 cao 命令行在不在场：不在场就把依赖它的用例显式跳过。
        guard let executable = cliRunner.locateExecutable() else {
            runner.skip("只读命令能跑通并解析出结果", "PATH 里找不到 cao 命令行")
            runner.skip("命令失败时能看到 stderr 与退出码", "PATH 里找不到 cao 命令行")
            runner.skip("cao 的 JSON 输出能解析成条目", "PATH 里找不到 cao 命令行")
            runner.check("解析失败时不吞错，原文与原因都留着") {
                try checkParserKeepsEverything()
            }
            runner.check("找不到 cao 时给出可读错误与下一步") {
                try checkMissingExecutable()
            }
            runner.check("命令行层不依赖界面框架") {
                try checkLayerBoundary()
            }
            return
        }
        print("      · 真实 cao 命令行：" + executable)

        runner.check("只读命令能跑通并解析出结果") {
            try checkReadOnlyCommand(cliRunner)
        }
        runner.check("命令失败时能看到 stderr 与退出码") {
            try checkFailureSurfaces(cliRunner)
        }
        runner.check("cao 的 JSON 输出能解析成条目") {
            try checkJSONOutput(cliRunner)
        }
        runner.check("解析失败时不吞错，原文与原因都留着") {
            try checkParserKeepsEverything()
        }
        runner.check("找不到 cao 时给出可读错误与下一步") {
            try checkMissingExecutable()
        }
        runner.check("命令行层不依赖界面框架") {
            try checkLayerBoundary()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：能跑通一个只读命令并显示结果。
    private static func checkReadOnlyCommand(_ runner: CAOCLIRunner) throws {
        let command = CAOCLICommandCatalog.systemPageCommands.first { $0.id == "info" }
            ?? CAOCLICommand(id: "info", title: "当前编排信息", subtitle: "cao info", arguments: ["info"])
        let result = try runner.run(command)
        try requireEqual(result.exitCode, 0, "cao info 的退出码")
        try require(!result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "cao info 没有输出")
        try require(result.stderr.isEmpty || result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "cao info 成功时不该有 stderr：" + result.stderr)

        let parsed = CAOCLIOutputParser.parse(result.stdout)
        try requireEqual(parsed.format, .keyValue, "cao info 输出的解析形态")
        try require(parsed.entries.count >= 2, "cao info 解析出的条目太少：" + String(parsed.entries.count))
        try require(parsed.entries.contains { $0.key == "Session ID" }, "cao info 的输出里没有 Session ID：" + parsed.raw)
        try requireEqual(parsed.raw, result.stdout, "解析后原文必须一字不改")
        print("      · cao info 解析出条目：" + parsed.entries.map { $0.key }.joined(separator: "、"))
    }

    /// 验收标准 2：命令失败时显示 stderr 与退出码。
    private static func checkFailureSurfaces(_ runner: CAOCLIRunner) throws {
        // 读一个不存在的环境变量：这条命令注定失败，且不改变任何状态。
        let command = CAOCLICommand(
            id: "env.get.missing",
            title: "读取不存在的环境变量",
            subtitle: "cao env get 一个不存在的变量",
            arguments: ["env", "get", "MUSELOOP_CLI_CHECK_MISSING"]
        )
        let result = try runner.run(command)
        try require(result.exitCode != 0, "注定失败的命令却退出码为 0")
        try require(!result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "失败的命令没有 stderr")

        let summary = result.failureSummary
        try require(summary.contains("退出码"), "失败说明里要有退出码：" + summary)
        try require(summary.contains(String(result.exitCode)), "失败说明里的退出码不对：" + summary)
        try require(summary.contains("MUSELOOP_CLI_CHECK_MISSING"), "失败说明里要能看到 stderr 原文：" + summary)

        // 抛错版本也要带退出码与 stderr。
        do {
            _ = try runner.runChecked(command)
            throw CheckFailure("注定失败的命令却没抛错")
        } catch let error as CAOCLIError {
            try requireEqual(error.exitCode, result.exitCode, "抛出的错里的退出码")
            try require(error.stderr.contains("MUSELOOP_CLI_CHECK_MISSING"), "抛出的错里没有 stderr 原文")
            try require(!error.operationError.usage.isEmpty, "抛出的错要带用法")
            try require(!error.operationError.nextStep.isEmpty, "抛出的错要带下一步")
            print("      · 失败时看到：" + error.description)
        }
    }

    /// cao 有些命令直接输出 JSON（decisions status），这类输出要能解析成条目。
    private static func checkJSONOutput(_ runner: CAOCLIRunner) throws {
        let command = CAOCLICommandCatalog.systemPageCommands.first { $0.id == "decisions.status" }
            ?? CAOCLICommand(id: "decisions.status", title: "本地决策状态", subtitle: "cao decisions status", arguments: ["decisions", "status"])
        let result = try runner.run(command)
        try requireEqual(result.exitCode, 0, "cao decisions status 的退出码")
        let parsed = CAOCLIOutputParser.parse(result.stdout)
        try requireEqual(parsed.format, .json, "cao decisions status 的解析形态")
        try require(parsed.isStructured, "cao decisions status 没解析出条目")
        try requireEqual(parsed.raw, result.stdout, "解析后原文必须一字不改")
        print("      · decisions status 解析出条目：" + parsed.entries.map { $0.key }.joined(separator: "、"))
    }

    /// 验收标准 3：解析不吞错。
    private static func checkParserKeepsEverything() throws {
        // 看着像 JSON 却坏掉的输出：原文一字不改留着，并说清没认出来的原因。
        let broken = "{\"points\": {\"model.route\": "
        let parsedBroken = CAOCLIOutputParser.parse(broken)
        try requireEqual(parsedBroken.raw, broken, "解析失败时原文必须一字不改")
        try require(parsedBroken.parseNote != nil, "解析失败要说明原因")
        try require(parsedBroken.entries.isEmpty, "解析失败不该编出条目")

        // 普通文本：逐行留着，不改内容。
        let plain = "第一行没有冒号\n第二行也没有"
        let parsedPlain = CAOCLIOutputParser.parse(plain)
        try requireEqual(parsedPlain.format, .plain, "普通文本的解析形态")
        try requireEqual(parsedPlain.lines.count, 2, "普通文本的行数")
        try requireEqual(parsedPlain.raw, plain, "普通文本的原文")

        // 空输出：说清「没有输出」，不留空条目。
        let parsedEmpty = CAOCLIOutputParser.parse("   \n  ")
        try require(parsedEmpty.entries.isEmpty, "空输出不该有条目")
        try require(parsedEmpty.parseNote != nil, "空输出要说明原因")

        // 键值形态：一行一个键值。
        let parsedKeyValue = CAOCLIOutputParser.parse("Database path: /tmp/x.db\nSession ID: cao-test")
        try requireEqual(parsedKeyValue.format, .keyValue, "键值文本的解析形态")
        try requireEqual(parsedKeyValue.entries.count, 2, "键值条目数")
        try requireEqual(parsedKeyValue.entries[1].key, "Session ID", "键名")
        print("      · 解析形态：坏 JSON 保留原文并说明原因，普通文本逐行保留，空输出说明原因")
    }

    /// 找不到 cao 时给出可读错误与下一步。
    private static func checkMissingExecutable() throws {
        let runner = CAOCLIRunner(explicitCandidates: [], pathEntries: [], timeout: 5)
        let command = CAOCLICommand(id: "info", title: "当前编排信息", subtitle: "cao info", arguments: ["info"])
        do {
            _ = try runner.run(command)
            throw CheckFailure("PATH 里没有 cao 却跑成功了")
        } catch let error as OperationError {
            try require(!error.location.isEmpty, "错误要写清错在哪")
            try require(!error.usage.isEmpty, "错误要写清正确用法")
            try require(!error.nextStep.isEmpty, "错误要写清下一步")
            try require(!error.cause.isEmpty, "错误要写清底层原因")
            try require(error.cause.contains("找不到 cao"), "错误原因要说清找不到 cao：" + error.cause)
            print("      · 找不到 cao 时：" + error.description)
        }
    }

    /// 边界护栏：命令行层是纯逻辑层，不能 import 界面框架。
    private static func checkLayerBoundary() throws {
        let directory = RepositoryLayout.appPackageRoot.appendingPathComponent("Sources/MuseLoopKit/CLI")
        let fileManager = FileManager.default
        let files = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        try require(!files.isEmpty, "命令行层目录是空的：" + directory.path)
        for file in files where file.pathExtension == "swift" {
            let source = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            for forbidden in ["import SwiftUI", "import AppKit"] {
                try require(
                    !source.contains(forbidden),
                    file.lastPathComponent + " 里出现了 " + forbidden + "：命令行层不能依赖界面框架"
                )
            }
        }
        print("      · 命令行层共 " + String(files.count) + " 个文件，都没有 import 界面框架")
    }
}
