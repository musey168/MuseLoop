import Foundation

/// 护栏检查：模块边界 lint 与行为基线的对外行为。
/// 只跑真实行为——lint 读真实源码，基线连真实 cao-server 与 hc。
enum GuardrailChecks {
    static func run(_ runner: CheckRunner) {
        runner.check("仓库模块依赖没有循环，也没有越层依赖") {
            let result = try Shell.run(
                RepositoryLayout.root.appendingPathComponent("scripts/lint-boundaries.sh").path,
                arguments: [],
                workingDirectory: RepositoryLayout.root
            )
            try require(
                result.exitCode == 0,
                "边界 lint 报错：\n" + result.stdout + result.stderr
            )
        }

        runner.check("人为引入循环依赖时 lint 报错") {
            let fixture = try ModuleFixture.makeCyclicPackage()
            defer { try? FileManager.default.removeItem(at: fixture) }
            let result = try LintRunner.run(packageRoot: fixture)
            let output = result.stdout + result.stderr
            try require(result.exitCode != 0, "有循环依赖却没有报错，输出：" + output)
            try require(
                output.contains("Alpha") && output.contains("Beta") && output.contains("循环依赖"),
                "报错里没提到循环里的两个模块：" + output
            )
        }

        runner.check("人为引入越层依赖时 lint 报错") {
            let fixture = try ModuleFixture.makeLayeredPackage()
            defer { try? FileManager.default.removeItem(at: fixture) }
            let result = try LintRunner.run(
                packageRoot: fixture,
                rules: RepositoryLayout.root.appendingPathComponent("module-boundaries.json")
            )
            let output = result.stdout + result.stderr
            try require(result.exitCode != 0, "有越层依赖却没有报错，输出：" + output)
            try require(
                output.contains("越层依赖") && output.contains("MuseLoopKit"),
                "报错里没提到越层依赖：" + output
            )
        }

        runner.check("行为基线在真实 cao-server 与 hc 上跑绿") {
            let outcomes = LiveBaseline.run()
            for outcome in outcomes {
                switch outcome.status {
                case .pass:
                    print("      · 基线通过：\(outcome.name)（\(outcome.detail)）")
                case .skip:
                    print("      · 基线跳过：@requires-live \(outcome.name)（\(outcome.detail)）")
                case .fail:
                    print("      · 基线失败：\(outcome.name)（\(outcome.detail)）")
                }
            }
            let failures = outcomes.filter { $0.status == .fail }
            try require(
                failures.isEmpty,
                "基线有 \(failures.count) 条没过：\n" + failures.map { "\($0.name)：\($0.detail)" }.joined(separator: "\n")
            )
        }

        runner.check("pre-push 钩子拦住未绿的基线") {
            let sandbox = try HookSandbox.make()
            defer { try? FileManager.default.removeItem(at: sandbox.root) }

            // 红基线：地址指向真实 cao-server 的一个不存在的路径，健康检查拿不到 200。
            let red = try HookSandbox.push(sandbox: sandbox, environment: [
                "MUSELOOP_CAO_BASE_URL": "http://127.0.0.1:9889/museloop-no-such-path"
            ])
            let redOutput = red.stdout + red.stderr
            try require(
                red.exitCode != 0,
                "基线是红的，push 却成功了：" + redOutput
            )
            try require(
                redOutput.contains("FAIL") && redOutput.contains("健康"),
                "推送被拦下了，但没看到基线失败的输出：" + redOutput
            )

            // 绿基线：真实 cao-server 与 hc 都正常，push 必须放行。
            let green = try HookSandbox.push(sandbox: sandbox, environment: [:])
            try require(
                green.exitCode == 0,
                "基线是绿的，push 却被拦了：" + green.stdout + green.stderr
            )
        }
    }
}

/// pre-push 钩子的试验场：一个临时 hooks 目录 + 一个本地裸仓库当远端。
enum HookSandbox {
    struct Sandbox {
        let root: URL
        let hooksDirectory: URL
        let remote: URL

        init(root: URL, hooksDirectory: URL, remote: URL) {
            self.root = root
            self.hooksDirectory = hooksDirectory
            self.remote = remote
        }
    }

    /// 搭好试验场：复制真实的钩子脚本，建一个本地裸仓库当推送目标。
    static func make() throws -> Sandbox {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-hook-sandbox-" + String(ProcessInfo.processInfo.processIdentifier))
        try? FileManager.default.removeItem(at: root)
        let hooksDirectory = root.appendingPathComponent("hooks")
        let remote = root.appendingPathComponent("remote.git")
        try FileManager.default.createDirectory(at: hooksDirectory, withIntermediateDirectories: true)

        let source = RepositoryLayout.root.appendingPathComponent("scripts/git-hooks/pre-push")
        let target = hooksDirectory.appendingPathComponent("pre-push")
        try FileManager.default.copyItem(at: source, to: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)

        let initResult = try Shell.run(
            "/usr/bin/git",
            arguments: ["init", "--bare", remote.path],
            workingDirectory: root
        )
        try require(initResult.exitCode == 0, "建裸仓库失败：" + initResult.stderr)

        return Sandbox(root: root, hooksDirectory: hooksDirectory, remote: remote)
    }

    /// 用试验场里的钩子推一次。
    static func push(sandbox: Sandbox, environment: [String: String]) throws -> Shell.Result {
        try Shell.run(
            "/usr/bin/git",
            arguments: [
                "-c", "core.hooksPath=" + sandbox.hooksDirectory.path,
                "push", sandbox.remote.path, "HEAD:refs/heads/guardrail-check"
            ],
            workingDirectory: RepositoryLayout.root,
            environment: environment
        )
    }
}

/// 造一份临时的 SwiftPM 包，用来验证 lint 对坏结构的反应。
enum ModuleFixture {
    /// 造两个互相 import 的模块：Alpha -> Beta -> Alpha。
    static func makeCyclicPackage() throws -> URL {
        let root = try makePackageRoot()
        try write(root.appendingPathComponent("Sources/Alpha/Alpha.swift"), contents: "import Beta\n")
        try write(root.appendingPathComponent("Sources/Beta/Beta.swift"), contents: "import Alpha\n")
        return root
    }

    /// 造一个越层的包：MuseLoopKit 依赖 MuseLoop。
    static func makeLayeredPackage() throws -> URL {
        let root = try makePackageRoot()
        try write(root.appendingPathComponent("Sources/MuseLoopKit/Kit.swift"), contents: "import MuseLoop\n")
        try write(root.appendingPathComponent("Sources/MuseLoop/App.swift"), contents: "import Foundation\n")
        return root
    }

    private static func makePackageRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-lint-fixture-" + String(ProcessInfo.processInfo.processIdentifier))
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private static func write(_ url: URL, contents: String) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }
}

/// 调用模块边界 lint 命令行——lint 的公开接口就是这个命令。
enum LintRunner {
    static func run(packageRoot: URL, rules: URL? = nil) throws -> Shell.Result {
        var arguments = [
            "run",
            "--package-path", RepositoryLayout.root.appendingPathComponent("tools/boundary-lint").path,
            "--scratch-path", RepositoryLayout.root.appendingPathComponent(".build-tools").path,
            "boundary-lint",
            packageRoot.path
        ]
        if let rules {
            arguments.append(rules.path)
        }
        return try Shell.run(
            "/usr/bin/env",
            arguments: ["swift"] + arguments,
            workingDirectory: RepositoryLayout.root
        )
    }
}
