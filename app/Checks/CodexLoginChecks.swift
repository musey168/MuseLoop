import Foundation
import MuseLoopKit

/// 票 #6：codex 登录检测与引导。
///
/// 全部跑真实 codex 可执行文件，不做 mock：
///   - 「已安装 / 已登录」用本机真实 codex 与真实登录态。
///   - 「未登录」用真实 codex + 空的 CODEX_HOME（codex 自己去报 Not logged in）。
///   - 「未安装」用空的搜索路径（真的找不到可执行文件）。
///   - 「不可用」用真实存在的 /usr/bin/false（真实退出码非 0）。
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

                let before = try directoryListing(home)
                let status = CodexDetector(
                    explicitCandidates: [path],
                    pathEntries: [],
                    environmentOverrides: ["CODEX_HOME": home.path]
                ).detect()
                let after = try directoryListing(home)

                try requireEqual(after, before, "检测过程不应新增或删除文件")
                try requireEqual(try Data(contentsOf: authFile), authContent, "auth.json 不应被改动")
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
}
