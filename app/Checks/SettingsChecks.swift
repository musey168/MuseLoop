import Foundation
import MuseLoopKit

/// 票 #37 的检查：设置页（agent 目录、记忆目录、技能目录）。
///
/// 一律连真实 cao-server、读真实 settings.json，不做 mock。
///
/// 安全约定：写操作只往「本次检查自己建的临时目录」写，跑完立刻把原值写回去；
/// 临时目录名字带进程号，跑完自删。真实设置在检查前后必须完全一致。
enum SettingsChecks {
    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let settings = CAOSettingsClient(client: client)
        let file = CAOSettingsFile()

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        if let serverDown {
            runner.skip("三类目录读得出来，且与 CAO 的设置数据一致", serverDown)
            runner.skip("agent 目录改完真的生效，还原后也生效", serverDown)
            runner.skip("技能目录改完真的生效，还原后也生效", serverDown)
            runner.skip("记忆目录改完真的生效，还原后也生效", serverDown)
            runner.skip("记忆开关改完 CAO 的 /settings/memory 也跟着变", serverDown)
        } else {
            runner.check("三类目录读得出来，且与 CAO 的设置数据一致") {
                try checkConsistentWithCAO(settings: settings, file: file)
            }
            runner.check("agent 目录改完真的生效，还原后也生效") {
                try checkAgentDirsRoundTrip(settings: settings)
            }
            runner.check("技能目录改完真的生效，还原后也生效") {
                try checkSkillDirsRoundTrip(settings: settings)
            }
            runner.check("记忆目录改完真的生效，还原后也生效") {
                try checkMemoryDirectoryRoundTrip(settings: settings, file: file)
            }
            runner.check("记忆开关改完 CAO 的 /settings/memory 也跟着变") {
                try checkMemorySwitchesRoundTrip(settings: settings, file: file)
            }
        }

        // 这两条不依赖 cao-server：本地校验与服务端错误的呈现方式。
        runner.check("错误配置有提示：本地校验拦下不存在的目录") {
            try checkLocalValidation()
        }
        runner.check("错误配置有提示：服务端拒绝时保留服务端原文") {
            try checkServerErrorSurfaced(settings: settings)
        }
    }

    // MARK: - 夹具

    /// 本次检查用的临时根目录（名字带进程号，跑完自删）。
    private static func makeFixture() throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-settings-check-" + String(ProcessInfo.processInfo.processIdentifier))
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in ["agents", "skills", "memory"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(name),
                withIntermediateDirectories: true
            )
        }
        return root
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 3：与 CAO 的设置数据一致。
    ///
    /// 做法：同一台真实 cao-server 上，一边读 HTTP 接口，一边读 CAO 自己的 settings.json，
    /// 两边逐字段比对；再用 CAO 自己的命令行（`cao config get`）读一次做第三方对照。
    private static func checkConsistentWithCAO(settings: CAOSettingsClient, file: CAOSettingsFile) throws {
        let agentDirs = try settings.fetchAgentDirs()
        let skillDirs = try settings.fetchSkillDirs()
        let memory = try settings.fetchMemory()
        let contents = try file.read()

        // agent 目录：settings.json 里 nested 优先、flat 兜底（与 CAO 的读法一样）。
        let agentsSection = contents["agents"] as? [String: Any] ?? [:]
        let flatAgentDirs = contents["agent_dirs"] as? [String: String] ?? [:]
        let nestedAgentDirs = agentsSection["dirs"] as? [String: String] ?? [:]
        let expectedAgentDirs = nestedAgentDirs.isEmpty ? flatAgentDirs : nestedAgentDirs
        for (provider, path) in agentDirs.providerDirs {
            try requireEqual(expectedAgentDirs[provider] ?? "", path, "agent 目录（provider " + provider + "）")
        }
        let expectedExtra = (agentsSection["extra_dirs"] as? [String])
            ?? (contents["extra_agent_dirs"] as? [String])
            ?? []
        try requireEqual(Set(expectedExtra), Set(agentDirs.extraDirs), "额外 agent 目录")

        // 技能目录。
        let skillsSection = contents["skills"] as? [String: Any] ?? [:]
        let expectedSkillExtra = (skillsSection["extra_dirs"] as? [String])
            ?? (contents["extra_skill_dirs"] as? [String])
            ?? []
        try requireEqual(Set(expectedSkillExtra), Set(skillDirs.extraDirs), "额外技能目录")
        try require(!skillDirs.skillsDir.isEmpty, "全局技能目录为空")

        // 记忆开关：settings.json 的 memory 段与 /settings/memory 对得上。
        let memorySection = contents["memory"] as? [String: Any] ?? [:]
        if let enabled = memorySection["enabled"] as? Bool {
            try requireEqual(enabled, memory.enabled, "记忆总开关")
        }

        // 第三方对照：CAO 自己的命令行读同一个键，值必须一样。
        let runner = CAOCLIRunner()
        guard let executable = runner.locateExecutable() else {
            print("      · 跳过第三方对照：PATH 里没有 cao 命令行")
            return
        }
        let command = CAOCLICommand(
            id: "config.get.agents.dirs",
            title: "agent 目录",
            subtitle: "cao config get agents.dirs",
            arguments: ["config", "get", "agents.dirs"]
        )
        let result = try runner.run(command)
        try requireEqual(result.exitCode, 0, "cao config get agents.dirs 的退出码")
        let parsed = CAOCLIOutputParser.parse(result.stdout)
        let cliDirs = parsed.entries.first { $0.key == "codex" }?.value ?? ""
        try requireEqual(cliDirs, agentDirs.directory(for: "codex"), "cao 命令行读到的 codex agent 目录")
        print("      · HTTP 接口、settings.json 与 cao 命令行三处一致")
    }

    /// 验收标准 1（agent 目录）：改到临时目录后 CAO 真的认，还原后也认。
    private static func checkAgentDirsRoundTrip(settings: CAOSettingsClient) throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let original = try settings.fetchAgentDirs()
        let temporary = fixture.appendingPathComponent("agents").path
        let extra = fixture.appendingPathComponent("agents-extra").path
        try FileManager.default.createDirectory(atPath: extra, withIntermediateDirectories: true)
        defer { try? restoreAgentDirs(settings: settings, original: original) }

        // 改：provider 目录指向临时目录，额外目录加一个临时目录，停用其中一个。
        var providerDirs: [String: String] = [:]
        for provider in original.sortedProviders {
            providerDirs[provider] = temporary
        }
        let updated = try settings.updateAgentDirs(
            providerDirs: providerDirs,
            extraDirs: original.extraDirs + [extra],
            disabledDirs: [temporary]
        )
        try requireEqual(updated.directory(for: "codex"), temporary, "改完后 codex 的 agent 目录")
        try require(updated.extraDirs.contains(extra), "改完后额外目录里没有临时目录")
        try require(updated.disabledDirs.contains(temporary), "改完后停用列表里没有临时目录")

        // 再读一次（不是用返回值，是重新问服务端）：真的写进去了。
        let reread = try settings.fetchAgentDirs()
        try requireEqual(reread.directory(for: "codex"), temporary, "重新读到的 codex agent 目录")
        try require(reread.extraDirs.contains(extra), "重新读到的额外目录里没有临时目录")

        // 还原：把原值写回去，再读一次确认还原成功。
        try restoreAgentDirs(settings: settings, original: original)
        let restored = try settings.fetchAgentDirs()
        try requireEqual(restored.providerDirs, original.providerDirs, "还原后的 agent 目录")
        try requireEqual(Set(restored.extraDirs), Set(original.extraDirs), "还原后的额外目录")
        try requireEqual(Set(restored.disabledDirs), Set(original.disabledDirs), "还原后的停用目录")
        print("      · agent 目录改成临时目录后 CAO 认了，还原后也认")
    }

    /// 验收标准 1（技能目录）：改到临时目录后 CAO 真的认，还原后也认。
    private static func checkSkillDirsRoundTrip(settings: CAOSettingsClient) throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let original = try settings.fetchSkillDirs()
        let extra = fixture.appendingPathComponent("skills").path
        defer { try? restoreSkillDirs(settings: settings, original: original) }

        let updated = try settings.updateSkillDirs(extraDirs: original.extraDirs + [extra])
        try require(updated.extraDirs.contains(extra), "改完后额外技能目录里没有临时目录")
        let reread = try settings.fetchSkillDirs()
        try require(reread.extraDirs.contains(extra), "重新读到的额外技能目录里没有临时目录")

        try restoreSkillDirs(settings: settings, original: original)
        let restored = try settings.fetchSkillDirs()
        try requireEqual(Set(restored.extraDirs), Set(original.extraDirs), "还原后的额外技能目录")
        print("      · 技能目录改成临时目录后 CAO 认了，还原后也认")
    }

    /// 验收标准 1（记忆目录）：记忆库目录写进去后 CAO 认，还原后也认。
    private static func checkMemoryDirectoryRoundTrip(settings: CAOSettingsClient, file: CAOSettingsFile) throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let originalMemory = (try file.read())["memory"] as? [String: Any]
        let temporary = fixture.appendingPathComponent("memory").path
        defer { try? restoreMemorySection(file: file, original: originalMemory) }

        let updated = try settings.updateMemoryDirectory(vaultRoot: temporary, vaultEnabled: true)
        try requireEqual(updated.vaultRoot, temporary, "写完读回的记忆库目录")
        let reread = try settings.fetchMemoryDirectory()
        try requireEqual(reread.vaultRoot, temporary, "重新读到的记忆库目录")

        // 第三方对照：CAO 自己的命令行读 memory.vault，配置非法时它会报错。
        let runner = CAOCLIRunner()
        if let executable = runner.locateExecutable() {
            let command = CAOCLICommand(
                id: "config.get.memory.vault",
                title: "记忆库目录",
                subtitle: "cao config get memory.vault",
                arguments: ["config", "get", "memory.vault"]
            )
            let result = try runner.run(command)
            try requireEqual(result.exitCode, 0, "cao config get memory.vault 的退出码（配置非法时 CAO 会报错）")
            try require(result.stdout.contains(temporary), "CAO 读到的记忆库目录不是刚写进去的那个")
            // CAO 把记忆库配置判为非法时会悄悄禁用它（vaults 变成空数组），
            // 所以这里还要确认 vaults 里真的有刚写进去的那个目录。
            try require(result.stdout.contains("\"root\""), "CAO 没有认这个记忆库配置：" + result.stdout)
        }

        try restoreMemorySection(file: file, original: originalMemory)
        let restored = try settings.fetchMemoryDirectory()
        let originalRoot = ((originalMemory?["vault"] as? [String: Any])?["vaults"] as? [[String: Any]])?
            .first?["root"] as? String ?? ""
        try requireEqual(restored.vaultRoot, originalRoot, "还原后的记忆库目录")
        print("      · 记忆库目录写进 settings.json 后 CAO 认了，还原后也认")
    }

    /// 验收标准 1（记忆开关）：写完 CAO 的 /settings/memory 跟着变。
    private static func checkMemorySwitchesRoundTrip(settings: CAOSettingsClient, file: CAOSettingsFile) throws {
        let originalMemory = (try file.read())["memory"] as? [String: Any]
        let original = try settings.fetchMemory()
        defer { try? restoreMemorySection(file: file, original: originalMemory) }

        let flipped = !original.enabled
        let updated = try settings.updateMemory(enabled: flipped, learningEnabled: original.learningEnabled)
        try requireEqual(updated.enabled, flipped, "写完 /settings/memory 返回的记忆总开关")
        let reread = try settings.fetchMemory()
        try requireEqual(reread.enabled, flipped, "重新读到的记忆总开关")

        try restoreMemorySection(file: file, original: originalMemory)
        let restored = try settings.fetchMemory()
        try requireEqual(restored.enabled, original.enabled, "还原后的记忆总开关")
        print("      · 记忆开关写进 settings.json 后，CAO 的 /settings/memory 立刻跟着变")
    }

    /// 验收标准 2：本地校验拦下不存在的目录，并给出人话。
    private static func checkLocalValidation() throws {
        let missing = NSTemporaryDirectory() + "/museloop-settings-missing-" + String(ProcessInfo.processInfo.processIdentifier)
        let validation = CAOSettingsClient.validateDirectory(missing, label: "额外技能目录")
        try require(!validation.isValid, "不存在的目录没有被拦下")
        try require(!validation.message.isEmpty, "没有给出错误说明")
        try require(validation.message.contains("不存在"), "错误说明里没说清是「不存在」：" + validation.message)

        let relative = CAOSettingsClient.validateDirectory("relative/path", label: "额外 agent 目录")
        try require(!relative.isValid, "相对路径没有被拦下")
        try require(relative.message.contains("绝对路径"), "错误说明里没说清是「绝对路径」：" + relative.message)

        let empty = CAOSettingsClient.validateDirectory("   ", label: "额外 agent 目录")
        try require(!empty.isValid, "空目录没有被拦下")

        // 记忆库目录：与 CAO 主目录重叠的配置 CAO 会拒绝，客户端要提前拦下并说清楚。
        let caoHome = CAOSettingsFile().homeDirectory
        let memoryRoot = caoHome + "/memory"
        let overlapped = CAOSettingsClient.validateMemoryRoot(
            caoHome,
            caoHome: caoHome,
            memoryRoot: memoryRoot
        )
        try require(!overlapped.isValid, "与 CAO 主目录重叠的记忆库目录没有被拦下")
        try require(overlapped.message.contains("重叠"), "错误说明里没说清是「重叠」：" + overlapped.message)
        let home = CAOSettingsClient.validateMemoryRoot(
            NSHomeDirectory(),
            caoHome: caoHome,
            memoryRoot: memoryRoot
        )
        try require(!home.isValid, "用户主目录没有被拦下")
    }

    /// 验收标准 2：服务端拒绝时，服务端的原文要能显示出来。
    private static func checkServerErrorSurfaced(settings: CAOSettingsClient) throws {
        do {
            // 故意发错类型：CAO 会用 422 拒掉，detail 里有原因。
            let result = try settings.client.post("/settings/skill-dirs", json: ["extra_dirs": "不是数组"])
            throw CheckFailure("服务端没有拒绝错类型的请求，返回了：" + result.text)
        } catch let error as CAOError {
            try require(!error.detail.isEmpty, "服务端拒绝了请求，但没有给出错误说明")
            let text = CAODirectorySettingsError.describe(error)
            try require(!text.isEmpty, "错误没有翻成人话")
            print("      · 服务端原文：" + error.detail.replacingOccurrences(of: "\n", with: " / "))
        }
    }

    // MARK: - 还原

    /// 把 agent 目录还原成原来的值。
    private static func restoreAgentDirs(settings: CAOSettingsClient, original: CAOAgentDirsSettings) throws {
        _ = try settings.updateAgentDirs(
            providerDirs: original.providerDirs,
            extraDirs: original.extraDirs,
            disabledDirs: original.disabledDirs
        )
    }

    /// 把技能目录还原成原来的值。
    private static func restoreSkillDirs(settings: CAOSettingsClient, original: CAOSkillDirsSettings) throws {
        _ = try settings.updateSkillDirs(extraDirs: original.extraDirs)
    }

    /// 把 settings.json 的 memory 段还原成原来的内容。
    private static func restoreMemorySection(file: CAOSettingsFile, original: [String: Any]?) throws {
        try file.update { root in
            if let original {
                root["memory"] = original
            } else {
                root.removeValue(forKey: "memory")
            }
        }
    }
}
