import Foundation
import MuseLoopKit

/// 票 #40 的检查：系统页的环境变量、配置与本地启动决定。
///
/// 一律跑真实 `cao` 命令行，不做 mock。
/// 写操作只碰自建的测试键与一个可恢复的配置键，写完立刻还原。
/// 真实依赖不在场时显式 skip，不当失败。
enum SystemSettingsChecks {
    /// 写测试用的环境变量名。
    static let environmentKey = "MUSELOOP_CHECK_ENV_40"
    /// 写测试用的配置键：文件里本来就有（logging.level），还原后文件内容不变。
    static let configurationKey = "logging.level"
    /// 写测试用的配置值：写完立刻改回去。
    static let configurationProbeValue = "DEBUG"
    /// 写测试用的决策点。
    static let decisionPoint = "model.route"
    /// 写测试用的决策状态：shadow 只记录不真正路由。
    static let decisionProbeState = "shadow"

    static func run(_ runner: CheckRunner) {
        let cliRunner = CAOCLIRunner()
        guard cliRunner.locateExecutable() != nil else {
            runner.skip("环境变量能写、能读、能删", "PATH 里找不到 cao 命令行")
            runner.skip("配置能读能写", "PATH 里找不到 cao 命令行")
            runner.skip("本地启动决定的写操作真实生效", "PATH 里找不到 cao 命令行")
            runner.skip("受保护的关键配置不给写入口", "PATH 里找不到 cao 命令行")
            runner.skip("失败时能看到退出码与 stderr", "PATH 里找不到 cao 命令行")
            runner.check("命令行层不依赖界面框架") {
                try checkLayerBoundary()
            }
            return
        }

        let settings = CAOSettingsOperations(runner: cliRunner)
        let decisions = CAODecisionOperations(runner: cliRunner)

        runner.check("环境变量能写、能读、能删") {
            try checkEnvironmentRoundTrip(settings)
        }
        runner.check("配置能读能写") {
            try checkConfigurationRoundTrip(settings)
        }
        runner.check("本地启动决定的写操作真实生效") {
            try checkDecisionWriteTakesEffect(decisions)
        }
        runner.check("受保护的关键配置不给写入口") {
            try checkProtectedConfigKeyRefused(settings)
        }
        runner.check("失败时能看到退出码与 stderr") {
            try checkFailureSurfaces(settings)
        }
        runner.check("命令行层不依赖界面框架") {
            try checkLayerBoundary()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：环境变量的读、写、删可用。
    private static func checkEnvironmentRoundTrip(_ settings: CAOSettingsOperations) throws {
        // 先清理可能残留的测试键，保证起点干净。
        _ = try? settings.unsetEnvironmentVariable(key: environmentKey)
        defer { _ = try? settings.unsetEnvironmentVariable(key: environmentKey) }

        let written = try settings.setEnvironmentVariable(key: environmentKey, value: "probe-40")
        try requireEqual(written.exitCode, 0, "写环境变量的退出码")

        let read = try settings.environmentVariable(key: environmentKey)
        try requireEqual(read, "probe-40", "读回来的环境变量值")

        let listed = try settings.listEnvironmentVariables()
        try require(
            listed.contains { $0.key == environmentKey && $0.value == "probe-40" },
            "环境变量列表里没有刚写的键：" + listed.map { $0.key }.joined(separator: "、")
        )

        let removed = try settings.unsetEnvironmentVariable(key: environmentKey)
        try requireEqual(removed.exitCode, 0, "删环境变量的退出码")

        do {
            _ = try settings.environmentVariable(key: environmentKey)
            throw CheckFailure("删完之后还能读到环境变量")
        } catch let error as CAOCLIError {
            try require(error.exitCode != 0, "删完之后再读的退出码")
            try require(
                error.stderr.contains(environmentKey),
                "删完之后再读的 stderr 里没有键名：" + error.stderr
            )
        }
        print("      · 环境变量写→读→列→删→读失败，全链路真跑")
    }

    /// 验收标准 2：配置的读、写可用。
    private static func checkConfigurationRoundTrip(_ settings: CAOSettingsOperations) throws {
        let original = try settings.configurationValue(key: configurationKey)
        defer { _ = try? settings.setConfiguration(key: configurationKey, value: original) }

        let listed = try settings.listConfiguration()
        try require(
            listed.contains { $0.key == configurationKey },
            "配置列表里没有 " + configurationKey
        )

        let written = try settings.setConfiguration(key: configurationKey, value: configurationProbeValue)
        try requireEqual(written.exitCode, 0, "写配置的退出码")

        let read = try settings.configurationValue(key: configurationKey)
        try require(
            read.contains(configurationProbeValue),
            "写完读回来的配置值不对：" + read
        )

        // 真实生效：配置文件里要真的写进去了。
        let settingsPath = try configFilePath()
        let contents = (try? String(contentsOfFile: settingsPath, encoding: .utf8)) ?? ""
        try require(
            contents.contains(configurationProbeValue),
            "配置文件里没有写进去：" + settingsPath
        )

        // 还原。
        _ = try settings.setConfiguration(key: configurationKey, value: original)
        let restored = try settings.configurationValue(key: configurationKey)
        try requireEqual(restored, original, "还原后的配置值")
        print("      · 配置写→读→落盘→还原，全链路真跑（键 " + configurationKey + "）")
    }

    /// 验收标准 3：本地启动决定的写操作真实生效。
    private static func checkDecisionWriteTakesEffect(_ decisions: CAODecisionOperations) throws {
        let before = try decisions.status()
        let originalState = before.point(decisionPoint)?.state ?? "off"
        defer { _ = try? decisions.setPoint(decisionPoint, state: originalState) }

        try requireEqual(originalState, "off", "测试前的决策点状态（测试按 off→shadow→off 走）")

        let written = try decisions.setPoint(decisionPoint, state: decisionProbeState)
        try requireEqual(written.exitCode, 0, "写决策点的退出码")

        let after = try decisions.status()
        try requireEqual(
            after.point(decisionPoint)?.state,
            decisionProbeState,
            "写完再读回来的决策点状态"
        )

        // 真实生效：settings.json 里要真的写进去了。
        let settingsPath = try configFilePath()
        let contents = (try? String(contentsOfFile: settingsPath, encoding: .utf8)) ?? ""
        try require(
            contents.contains(decisionProbeState),
            "配置文件里没有写进决策状态：" + settingsPath
        )

        // 还原。
        _ = try decisions.setPoint(decisionPoint, state: originalState)
        let restored = try decisions.status()
        try requireEqual(restored.point(decisionPoint)?.state, originalState, "还原后的决策点状态")
        print("      · 决策点写→读→落盘→还原，全链路真跑（点 " + decisionPoint + "）")
    }

    /// 受保护的关键配置：写入口被挡下，且真的没写进去。
    private static func checkProtectedConfigKeyRefused(_ settings: CAOSettingsOperations) throws {
        for key in CAOSettingsOperations.protectedConfigKeys + CAOSettingsOperations.protectedConfigKeyPrefixes.map({ $0 + "x" }) {
            do {
                _ = try settings.setConfiguration(key: key, value: "probe-40")
                throw CheckFailure("受保护的配置键竟然写成功了：" + key)
            } catch let error as CAOSettingsError {
                try require(
                    error.description.contains(key),
                    "受保护键的报错里要带键名：" + error.description
                )
            }
        }
        print("      · 受保护的关键配置（终端后端、agents 目录、memory、skills 目录）全部被挡下")
    }

    /// 失败不被吞：退出码与 stderr 原文都在。
    private static func checkFailureSurfaces(_ settings: CAOSettingsOperations) throws {
        do {
            _ = try settings.environmentVariable(key: "MUSELOOP_CHECK_MISSING_40")
            throw CheckFailure("读不存在的环境变量却没抛错")
        } catch let error as CAOCLIError {
            try require(error.exitCode != 0, "失败时的退出码")
            try require(!error.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "失败时的 stderr")
            try require(error.description.contains("退出码"), "失败说明里要有退出码：" + error.description)
            print("      · 失败时看到：" + error.description)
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

    /// 统一配置文件 settings.json 的绝对路径（问 `cao config path`）。
    private static func configFilePath() throws -> String {
        let runner = CAOCLIRunner()
        let command = CAOCLICommand(
            id: "config.path",
            title: "配置文件路径",
            subtitle: "cao config path",
            arguments: ["config", "path"]
        )
        let result = try runner.runChecked(command)
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
