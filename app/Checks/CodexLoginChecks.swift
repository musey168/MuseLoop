import Foundation
import MuseLoopKit

/// 票 #6：codex 登录检测与引导。
///
/// 全部跑真实 codex 可执行文件，不做 mock：
///   - 「已安装 / 已登录」用本机真实 codex 与真实登录态。
///   - 「未登录」用真实 codex + 空的 CODEX_HOME（codex 自己去报 Not logged in）。
///   - 「未安装」用空的搜索路径（真的找不到可执行文件）。
///   - 「不可用」用真实存在的 /usr/bin/false（真实退出码非 0）。
///   - 界面落点用真的 App 可执行文件跑命令行自检，不靠猜。
struct CodexLoginChecks {
    static func run(_ runner: CheckRunner) {
        let detector = CodexDetector()
        let realPath = detector.locateExecutable()

        if let path = realPath {
            runner.check("codex CLI 已安装时能读出版本") {
                let status = CodexDetector().detect()
                guard case .installed(let detectedPath, let version) = status.install else {
                    throw CheckFailure("安装状态识别错误：\(status.install)")
                }
                try requireEqual(detectedPath, path, "可执行文件路径")
                try require(!version.isEmpty, "版本号为空")
                try require(!version.hasPrefix("codex-cli"), "版本号应剥掉 codex-cli 前缀，实际 \(version)")
                try require(version.first?.isNumber == true, "版本号应以数字开头，实际 \(version)")
            }

            runner.check("已安装未登录时给出登录引导") {
                // 真实 codex + 空 CODEX_HOME：codex 自己报 Not logged in，退出码 1。
                let home = try makeTemporaryDirectory(named: "codex-home-empty")
                defer { try? FileManager.default.removeItem(at: home) }
                let emptyHomeDetector = CodexDetector(
                    explicitCandidates: [path],
                    pathEntries: [],
                    environmentOverrides: ["CODEX_HOME": home.path]
                )
                let status = emptyHomeDetector.detect()
                guard case .installed = status.install else {
                    throw CheckFailure("空 CODEX_HOME 下应仍判定为已安装，实际 \(status.install)")
                }
                try requireEqual(status.login, .notLoggedIn, "空 CODEX_HOME 下的登录状态")
                try requireEqual(onboardingDestination(for: status), .loginGuide, "未登录时的落点")
            }

            runner.check("检测过程不读取也不写入任何密钥文件") {
                let home = try makeTemporaryDirectory(named: "codex-home-secret")
                defer { try? FileManager.default.removeItem(at: home) }
                let sentinel = "SUPERSECRET-SENTINEL-VALUE"
                let authFile = home.appendingPathComponent("auth.json")
                let authContent = Data("{\"api_key\":\"\(sentinel)\"}".utf8)
                try authContent.write(to: authFile)
                let authModifiedBefore = try modificationDate(of: authFile)

                let before = try directoryListing(home)
                let status = CodexDetector(
                    explicitCandidates: [path],
                    pathEntries: [],
                    environmentOverrides: ["CODEX_HOME": home.path]
                ).detect()
                let after = try directoryListing(home)

                // App 自己不写文件。codex 自己会在 CODEX_HOME 里建 tmp 目录，
                // 那是子进程的行为，不是 App 写密钥；除它之外不允许多出任何东西。
                let added = Set(after).subtracting(Set(before))
                try requireEqual(added.subtracting(["tmp"]), [], "检测过程不应新增文件（codex 自己建的 tmp 除外）")
                try requireEqual(try Data(contentsOf: authFile), authContent, "auth.json 内容不应被改动")
                try requireEqual(try modificationDate(of: authFile), authModifiedBefore, "auth.json 的修改时间不应被改动")
                try require(!status.summary.contains(sentinel), "状态描述里不应出现密钥内容")
                try require(!status.report.executablePath.contains(sentinel), "报告里不应出现密钥内容")
                try require(!(status.report.detail ?? "").contains(sentinel), "异常详情里不应出现密钥内容")
            }

            let realStatus = CodexDetector().detect()
            if case .loggedIn(let method) = realStatus.login {
                runner.check("已登录时直接进入主界面") {
                    try requireEqual(onboardingDestination(for: realStatus), .mainInterface, "已登录时的落点")
                    try require(!method.rawValue.isEmpty, "登录方式应有可展示的名字")
                }
            } else {
                runner.skip("已登录时直接进入主界面", "本机 codex 未登录（实际 \(realStatus.login)），无法验证已登录分支")
            }
        } else {
            runner.skip("codex CLI 已安装时能读出版本", "本机找不到 codex 可执行文件")
            runner.skip("已安装未登录时给出登录引导", "本机找不到 codex 可执行文件")
            runner.skip("检测过程不读取也不写入任何密钥文件", "本机找不到 codex 可执行文件")
            runner.skip("已登录时直接进入主界面", "本机找不到 codex 可执行文件")
        }

        runner.check("未安装 codex 时给出安装引导") {
            // 空的搜索路径：真的找不到可执行文件。
            let status = CodexDetector(explicitCandidates: [], pathEntries: []).detect()
            try requireEqual(status.install, .notInstalled, "未安装时的安装状态")
            try requireEqual(status.login, .notInstalled, "未安装时的登录状态")
            try requireEqual(onboardingDestination(for: status), .installGuide, "未安装时的落点")
        }

        runner.check("codex 存在但跑不起来时给排查提示") {
            // /usr/bin/false 是真实存在的可执行文件，真实退出码 1。
            let status = CodexDetector(explicitCandidates: ["/usr/bin/false"], pathEntries: []).detect()
            guard case .unusable = status.install else {
                throw CheckFailure("应判定为不可用，实际 \(status.install)")
            }
            try requireEqual(onboardingDestination(for: status), .troubleshooting, "不可用时的落点")
        }

        runSearchPathChecks(runner)

        runAppLevelChecks(runner)
    }

    /// 票 fix/codex-detection-gui-path：GUI 启动时 PATH 不全，codex 在 ~/.local/bin 也要能被发现。
    ///
    /// 这些检查不依赖本机是否装了 codex：搜索路径的清单直接断言，
    /// 「搜索路径真的被用上」用临时目录里的假 codex 验证（真跑真实可执行文件）。
    private static func runSearchPathChecks(_ runner: CheckRunner) {
        runner.check("默认可执行文件搜索路径包含 PATH 之外的用户级与系统级安装目录") {
            let entries = CodexDetector.defaultPathEntries(environment: ["PATH": "/usr/bin:/bin"])
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            try require(entries.contains("/usr/bin"), "应保留 PATH 里的目录，实际 \(entries)")
            try require(entries.contains(home + "/.local/bin"), "应补上 ~/.local/bin，实际 \(entries)")
            try require(entries.contains("/opt/homebrew/bin"), "应补上 /opt/homebrew/bin，实际 \(entries)")
            try require(entries.contains("/usr/local/bin"), "应补上 /usr/local/bin，实际 \(entries)")
        }

        runner.check("注入的搜索路径真的被用来定位 codex") {
            let tempDir = try makeTemporaryDirectory(named: "codex-search-path")
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let fake = tempDir.appendingPathComponent("codex")
            let pathDump = tempDir.appendingPathComponent("child-path.txt")
            let script = """
            #!/bin/sh
            if [ -n "$FAKE_CODEX_PATH_FILE" ]; then printf '%s' "$PATH" > "$FAKE_CODEX_PATH_FILE"; fi
            case "$1" in
              --version) echo "codex-cli 0.0.0-fake"; exit 0 ;;
              login) echo "Logged in using ChatGPT"; exit 0 ;;
            esac
            exit 1
            """
            try Data(script.utf8).write(to: fake)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)

            let detector = CodexDetector(
                explicitCandidates: [],
                pathEntries: [tempDir.path],
                environmentOverrides: ["FAKE_CODEX_PATH_FILE": pathDump.path]
            )
            let status = detector.detect()
            guard case .installed(let path, let version) = status.install else {
                throw CheckFailure("应判定为已安装，实际 \(status.install)")
            }
            try requireEqual(path, fake.path, "定位到的可执行文件")
            try requireEqual(version, "0.0.0-fake", "读到的版本号")
            try requireEqual(status.login, .loggedIn(method: .chatGPT), "读到的登录状态")

            // 子进程拿到的 PATH 也必须含搜索目录，codex 自己依赖的工具才找得到。
            let childPath = try String(contentsOf: pathDump, encoding: .utf8)
            try require(childPath.contains(tempDir.path), "子进程 PATH 应含搜索目录，实际 \(childPath)")
        }

        // GUI（Finder / LaunchServices）启动的 App 拿到的 PATH 只有系统目录。
        // 本机没把 codex 装在 ~/.local/bin 时这条没法定，不装软件来凑通过。
        let userHome = FileManager.default.homeDirectoryForCurrentUser.path
        let localBin = userHome + "/.local/bin"
        if !FileManager.default.isExecutableFile(atPath: localBin + "/codex") {
            runner.skip("GUI 的最小 PATH 下也能找到 ~/.local/bin 里的 codex", "本机 ~/.local/bin 下没有 codex")
        } else {
            runner.check("GUI 的最小 PATH 下也能找到 ~/.local/bin 里的 codex") {
                let minimal = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
                let entries = CodexDetector.defaultPathEntries(environment: minimal)
                let detector = CodexDetector(explicitCandidates: [], pathEntries: entries)
                try requireEqual(detector.locateExecutable(), localBin + "/codex", "最小 PATH 下定位到的 codex")
            }
        }
    }

    /// 界面落点的真跑验证：用真的 App 可执行文件跑命令行自检，看它报的落点对不对。
    private static func runAppLevelChecks(_ runner: CheckRunner) {
        guard let appBinary = appBinaryURL else {
            runner.skip("App 命令行自检：未安装时落到安装引导", "找不到 App 可执行文件（先跑 swift run MuseLoopChecks）")
            runner.skip("App 命令行自检：未登录时落到登录引导", "找不到 App 可执行文件（先跑 swift run MuseLoopChecks）")
            runner.skip("App 命令行自检：已登录时落到主界面", "找不到 App 可执行文件（先跑 swift run MuseLoopChecks）")
            return
        }

        runner.check("App 命令行自检：未安装 codex 时落到安装引导，且不崩溃") {
            let result = try Shell.run(
                appBinary.path,
                arguments: ["--codex-status"],
                workingDirectory: RepositoryLayout.root,
                // 用显式覆盖把搜索路径限定成一个不存在的目录：
                // 现在默认路径含 ~/.local/bin，只改 PATH 已经不能保证「找不到」。
                environment: [
                    "PATH": "/nonexistent-dir-for-museloop-check",
                    ExecutableSearchPaths.overrideEnvironmentKey: "/nonexistent-dir-for-museloop-check"
                ]
            )
            try requireEqual(result.exitCode, 0, "退出码")
            let payload = try Shell.jsonObject(result.stdout)
            try requireEqual(payload["destination"] as? String, "installGuide", "未安装时的落点")
            try requireEqual(payload["loginState"] as? String, "notInstalled", "未安装时的登录状态")
        }

        runner.check("App 命令行自检：已安装未登录时落到登录引导，且不崩溃") {
            let home = try makeTemporaryDirectory(named: "codex-home-app")
            defer { try? FileManager.default.removeItem(at: home) }
            let path = try requireRealCodexPath()
            let result = try Shell.run(
                appBinary.path,
                arguments: ["--codex-status"],
                workingDirectory: RepositoryLayout.root,
                environment: ["CODEX_HOME": home.path, "PATH": path]
            )
            try requireEqual(result.exitCode, 0, "退出码")
            let payload = try Shell.jsonObject(result.stdout)
            try requireEqual(payload["destination"] as? String, "loginGuide", "未登录时的落点")
            try requireEqual(payload["loginState"] as? String, "notLoggedIn", "未登录时的登录状态")
        }

        runner.check("App 命令行自检：已登录时落到主界面，且不崩溃") {
            let path = try requireRealCodexPath()
            let result = try Shell.run(
                appBinary.path,
                arguments: ["--codex-status"],
                workingDirectory: RepositoryLayout.root
            )
            try requireEqual(result.exitCode, 0, "退出码")
            let payload = try Shell.jsonObject(result.stdout)
            let destination = payload["destination"] as? String ?? ""
            if destination == "mainInterface" {
                try requireEqual(payload["loginState"] as? String, "loggedIn", "已登录时的登录状态")
            } else {
                throw CheckFailure("本机 codex 未登录（落点 \(destination)），无法验证已登录分支")
            }
            try require(!path.isEmpty, "codex 路径不应为空")
        }
    }

    /// 真实 codex 所在目录（作为 PATH 传给子进程）。
    private static func requireRealCodexPath() throws -> String {
        guard let executable = CodexDetector().locateExecutable() else {
            throw CheckFailure("本机找不到 codex 可执行文件")
        }
        return (executable as NSString).deletingLastPathComponent
    }

    /// App 可执行文件：Checks 与 App 是同一个构建目录下的兄弟文件。
    private static var appBinaryURL: URL? {
        let checks = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let candidate = checks.deletingLastPathComponent().appendingPathComponent("MuseLoop")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate : nil
    }

    /// 建一个临时目录。
    private static func makeTemporaryDirectory(named name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 目录里的文件名列表（排序），用来判断有没有被写入或删掉。
    private static func directoryListing(_ url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }

    /// 文件的最后修改时间，用来判断有没有被写过。
    private static func modificationDate(of url: URL) throws -> Date {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let date = attributes[.modificationDate] as? Date else {
            throw CheckFailure("读不到 " + url.path + " 的修改时间")
        }
        return date
    }
}
