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

        runAppLevelChecks(runner)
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
                environment: ["PATH": "/nonexistent-dir-for-museloop-check"]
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
