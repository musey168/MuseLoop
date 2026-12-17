import Foundation
import MuseLoopKit

/// 票 #41 的检查：系统页的信息、关停、初始化、更新、fleet worker 与 shell 编排。
///
/// 一律跑真实 `cao` 命令行，不做 mock。
/// 危险命令（关停、更新）绝不真跑：真执行分支用「拦截」证明——
/// 把 PATH 上的 `cao` 换成一个只记录参数的桩脚本，验证命令与参数一字不差。
/// 初始化只在自己起的隔离实例上真跑（`CAO_HOME_DIR` 指到临时目录），不碰本机数据库。
/// 真实依赖不在场时显式 skip，不当失败。
enum SystemOpsChecks {
    static func run(_ runner: CheckRunner) {
        let cliRunner = CAOCLIRunner()
        guard cliRunner.locateExecutable() != nil else {
            runner.skip("信息能读到并解析", "PATH 里找不到 cao 命令行")
            runner.skip("危险操作没有确认就不发命令", "PATH 里找不到 cao 命令行")
            runner.skip("危险操作确认后命令照发", "PATH 里找不到 cao 命令行")
            runner.skip("初始化真跑：隔离实例里数据库建起来了", "PATH 里找不到 cao 命令行")
            runner.skip("关停失败时给出原因", "PATH 里找不到 cao 命令行")
            runner.skip("fleet worker 没配 broker 时失败原因看得见", "PATH 里找不到 cao 命令行")
            runner.skip("shell 编排能查 terminal 状态", "PATH 里找不到 cao 命令行")
            runner.skip("shell 编排失败时给出原因", "PATH 里找不到 cao 命令行")
            runner.check("命令行层不依赖界面框架") {
                try checkLayerBoundary()
            }
            return
        }
        print("      · 真实 cao 命令行在位")

        runner.check("信息能读到并解析") {
            try checkInfo(cliRunner)
        }
        runner.check("危险操作没有确认就不发命令") {
            try checkConfirmationGate()
        }
        runner.check("危险操作确认后命令照发") {
            try checkConfirmedArgumentsRun()
        }
        runner.check("初始化真跑：隔离实例里数据库建起来了") {
            try checkIsolatedInitialize()
        }
        runner.check("关停失败时给出原因") {
            try checkShutdownFailure()
        }
        runner.check("fleet worker 没配 broker 时失败原因看得见") {
            try checkFleetFailure()
        }
        // 查状态要一个真实的 terminal：当前进程不在 CAO terminal 里就显式跳过。
        if let terminalID = ProcessInfo.processInfo.environment["CAO_TERMINAL_ID"],
           !terminalID.isEmpty {
            runner.check("shell 编排能查 terminal 状态") {
                try checkAgentStatus(terminalID: terminalID)
            }
        } else {
            runner.skip("shell 编排能查 terminal 状态", "当前进程不在 CAO terminal 里（没有 CAO_TERMINAL_ID）")
        }
        runner.check("shell 编排失败时给出原因") {
            try checkAgentFailure()
        }
        runner.check("命令行层不依赖界面框架") {
            try checkLayerBoundary()
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：信息能读到并解析。
    private static func checkInfo(_ runner: CAOCLIRunner) throws {
        let operations = CAOSystemOperations(runner: runner)
        let info = try operations.info()
        try require(!info.raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "cao info 没有输出")
        try require(info.sessionID != nil, "cao info 里没有解析出 CAO session：" + info.raw)
        try require(info.databasePath != nil, "cao info 里没有解析出数据库路径：" + info.raw)
        try require(info.activeTerminals != nil, "cao info 里没有解析出活跃 terminal 数：" + info.raw)
        try require(info.version?.isEmpty == false, "没有读到 CAO 版本")
        print(
            "      · 信息：session=" + (info.sessionID ?? "-")
                + " 活跃 terminal=" + (info.activeTerminals.map { String($0) } ?? "-")
                + " 版本=" + (info.version ?? "-")
        )
    }

    /// 验收标准 2：危险操作没有确认就不发命令。
    private static func checkConfirmationGate() throws {
        let operations = CAOSystemOperations()

        let shutdownPlan = operations.shutdownPlan(scope: .session("cao-check-41"))
        try requireEqual(shutdownPlan.risk, .destructive, "关停的风险级别")
        try require(shutdownPlan.requiresConfirmation, "关停必须要确认")
        try require(shutdownPlan.warning != nil, "关停计划要带警告")

        let initializePlan = operations.initializePlan()
        try requireEqual(initializePlan.risk, .destructive, "初始化的风险级别")
        try require(initializePlan.requiresConfirmation, "初始化必须要确认")

        let updatePlan = operations.updatePlan()
        try requireEqual(updatePlan.risk, .destructive, "更新的风险级别")
        try require(updatePlan.requiresConfirmation, "更新必须要确认")

        // 没确认就调：三个都要抛错，并且错里带命令与后果。
        let actions: [() throws -> Void] = [
            { try operations.shutdown(scope: .session("cao-check-41"), confirmed: false) },
            { try operations.initializeDatabase(confirmed: false) },
            { try operations.update(confirmed: false) }
        ]
        for action in actions {
            do {
                try action()
                throw CheckFailure("危险操作没有确认却发出去命令了")
            } catch let error as CAOOperationError {
                try require(
                    error.description.contains("需要先确认"),
                    "没确认时的报错要说清要先确认：" + error.description
                )
            }
        }
        print("      · 关停、初始化、更新：没确认时一律不发命令")
    }

    /// 验收标准 2（真执行分支，用拦截证明）：确认之后命令与参数一字不差。
    ///
    /// 桩脚本只把参数写进日志文件，不做任何真事：不杀进程、不改安装。
    private static func checkConfirmedArgumentsRun() throws {
        let stub = try StubCao()
        defer { stub.cleanUp() }
        let operations = CAOSystemOperations(runner: stub.runner())

        let shutdown = try operations.shutdown(scope: .session("cao-check-41"), confirmed: true)
        try requireEqual(shutdown.exitCode, 0, "桩命令的退出码")
        try requireEqual(
            try stub.recordedArguments(),
            ["shutdown", "--session", "cao-check-41"],
            "关停命令的参数"
        )

        _ = try operations.initializeDatabase(confirmed: true)
        try requireEqual(try stub.recordedArguments(), ["init"], "初始化命令的参数")

        _ = try operations.update(confirmed: true)
        try requireEqual(try stub.recordedArguments(), ["update"], "更新命令的参数")

        // fleet 侧的危险操作也一样：没确认不发命令，确认后才发。
        let workers = CAOWorkerOperations(runner: stub.runner())
        do {
            _ = try workers.release(workerID: "w-41", confirmed: false)
            throw CheckFailure("释放 worker 没有确认却发出去命令了")
        } catch let error as CAOOperationError {
            try require(error.description.contains("需要先确认"), "释放 worker 的报错：" + error.description)
        }
        _ = try workers.release(workerID: "w-41", confirmed: true)
        try requireEqual(try stub.recordedArguments(), ["worker", "release", "w-41"], "释放 worker 的参数")

        // shell 编排里的删 terminal 也一样。
        let agents = CAOAgentOperations(runner: stub.runner())
        do {
            _ = try agents.delete(terminalID: "abc12345", confirmed: false)
            throw CheckFailure("删 terminal 没有确认却发出去命令了")
        } catch let error as CAOOperationError {
            try require(error.description.contains("需要先确认"), "删 terminal 的报错：" + error.description)
        }
        _ = try agents.delete(terminalID: "abc12345", confirmed: true)
        try requireEqual(
            try stub.recordedArguments(),
            ["agent", "cancel", "--delete", "abc12345"],
            "删 terminal 的参数"
        )
        print("      · 确认后命令与参数一字不差（桩记录，不真跑）")
    }

    /// 验收标准 1：初始化真跑——在隔离实例上建出数据库，不碰本机的。
    private static func checkIsolatedInitialize() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-check-41-home-" + String(ProcessInfo.processInfo.processIdentifier))
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let runner = CAOCLIRunner(environmentOverrides: ["CAO_HOME_DIR": home.path], timeout: 120)
        let operations = CAOSystemOperations(runner: runner)
        let result = try operations.initializeDatabase(confirmed: true)
        try requireEqual(result.exitCode, 0, "隔离实例里 cao init 的退出码")

        let database = home.appendingPathComponent("db/cli-agent-orchestrator.db")
        try require(
            FileManager.default.fileExists(atPath: database.path),
            "隔离实例里没有建出数据库：" + database.path
        )
        print("      · 隔离实例初始化真跑：数据库建在 " + database.path)
    }

    /// 验收标准 3：失败时给出原因（关停的范围给错时，命令自己会拒绝）。
    ///
    /// 这条命令不会碰任何 session：cao 自己先校验参数就退出了。
    private static func checkShutdownFailure() throws {
        let runner = CAOCLIRunner()
        let command = CAOCLICommand(
            id: "shutdown.invalid",
            title: "关停（范围给错）",
            subtitle: "cao shutdown --all --session cao-check-41",
            arguments: ["shutdown", "--all", "--session", "cao-check-41"]
        )
        let result = try runner.run(command)
        try require(result.exitCode != 0, "注定失败的命令却退出码为 0")
        let combined = result.stderr + result.stdout
        try require(
            combined.contains("Cannot use --all and --session together"),
            "失败原因里看不到命令的拒绝理由：" + combined
        )
        try require(
            result.failureSummary.contains("退出码"),
            "失败说明里要有退出码：" + result.failureSummary
        )
        print("      · 关停失败原因看得见：" + result.failureSummary.replacingOccurrences(of: "\n", with: " "))
    }

    /// 验收标准 3：fleet 没配 broker 时，失败原因看得见。
    private static func checkFleetFailure() throws {
        let runner = CAOCLIRunner()
        let workers = CAOWorkerOperations(runner: runner)
        do {
            _ = try workers.listWorkers()
            throw CheckFailure("没配 broker 却读出了 worker 列表")
        } catch let error as CAOCLIError {
            try require(error.exitCode != 0, "失败时的退出码")
            try require(
                error.stderr.contains("No fleet configured"),
                "失败原因里看不到 broker 没配的说明：" + error.stderr
            )
            print("      · fleet 没配 broker 时看到：" + error.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// 验收标准 1：shell 编排能查 terminal 状态。
    private static func checkAgentStatus(terminalID: String) throws {
        let agents = CAOAgentOperations(runner: CAOCLIRunner())
        let result = try agents.status(terminalID: terminalID)
        try requireEqual(result.exitCode, 0, "cao agent status 的退出码")
        try require(
            result.stdout.contains("status"),
            "cao agent status 的输出里没有状态：" + result.stdout
        )
        print("      · shell 编排查到 terminal 状态：" + result.stdout.replacingOccurrences(of: "\n", with: " "))
    }

    /// 验收标准 3：shell 编排失败时给出原因。
    private static func checkAgentFailure() throws {
        let agents = CAOAgentOperations(runner: CAOCLIRunner())
        do {
            _ = try agents.status(terminalID: "deadbeef")
            throw CheckFailure("查一个不存在的 terminal 却没抛错")
        } catch let error as CAOCLIError {
            try require(error.exitCode != 0, "失败时的退出码")
            let combined = error.stderr + error.stdout
            try require(
                combined.contains("not found"),
                "失败原因里看不到找不到 terminal 的说明：" + combined
            )
            print("      · shell 编排失败原因看得见：" + combined.trimmingCharacters(in: .whitespacesAndNewlines))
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

/// 只记录参数、不做任何真事的假 `cao`。
///
/// 危险命令的真执行分支用它来证明「确认之后发的命令与参数一字不差」，
/// 不会杀进程、不会改本机安装。夹具自己建自己删，名字带进程号。
struct StubCao {
    /// 记录文件路径。
    let logPath: String
    /// 桩脚本路径。
    let scriptPath: String
    /// 临时目录。
    let directory: URL

    init() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-check-41-stub-" + String(ProcessInfo.processInfo.processIdentifier))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        self.directory = root
        self.logPath = root.appendingPathComponent("argv.log").path
        self.scriptPath = root.appendingPathComponent("cao").path
        let script = """
        #!/bin/sh
        # 每次调用先写一行分隔符，再把每个参数单独写一行：参数边界不丢。
        printf '%s\n' '--' >> "\(self.logPath)"
        for arg in "$@"; do
          printf '%s\n' "$arg" >> "\(self.logPath)"
        done
        echo "stub cao: $*"
        """
        try script.write(toFile: self.scriptPath, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: self.scriptPath)
    }

    /// 指向桩脚本的运行器。
    func runner() -> CAOCLIRunner {
        CAOCLIRunner(
            explicitCandidates: [self.scriptPath],
            pathEntries: [],
            environmentOverrides: [:],
            timeout: 20
        )
    }

    /// 桩脚本记下来的参数：最后一次调用的一组参数。
    func recordedArguments() throws -> [String] {
        try self.recordedCalls().last ?? []
    }

    /// 桩脚本记下来的每一次调用（一组参数）。
    func recordedCalls() throws -> [[String]] {
        guard let contents = try? String(contentsOfFile: self.logPath, encoding: .utf8) else {
            return []
        }
        var calls: [[String]] = []
        for line in contents.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text == "--" {
                calls.append([])
                continue
            }
            if text.isEmpty { continue }
            if calls.isEmpty { calls.append([]) }
            calls[calls.count - 1].append(text)
        }
        return calls
    }

    /// 删掉夹具。
    func cleanUp() {
        try? FileManager.default.removeItem(at: self.directory)
    }
}
