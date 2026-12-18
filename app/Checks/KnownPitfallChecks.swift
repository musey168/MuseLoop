import Foundation
import MuseLoopKit

/// 票 #80：把这一路修过的 17 个已知坑固化成永久检查（本文件负责第 1–15 条）。
///
/// 每条坑都用「能自动判定」的方式钉住：
/// - 行为类的坑（PATH、名字校验、null 解析、收件箱条数、台账并发、帧的形状、
///   断线补发）跑真实代码：真发帧、真起回环服务端、真并发写文件；
/// - 形状类的坑（脚本写法、Swift 函数形状、重复声明、字面量拼接、夹具名写死、
///   target 与 product 用错）做静态扫描，扫描要给出文件与行。
///
/// 第 16、17 条（环境缺数据时显式 SKIP）由另一个分支处理：
/// 本文件不碰 GuardCaseChecks / SilentFailure51aChecks / ProfileLifecycleChecks。
enum KnownPitfallChecks {
    static func run(_ runner: CheckRunner) {
        checkMinimumPath(runner)
        checkNegatedStatusCapture(runner)
        checkPipelineAssignment(runner)
        checkImplicitReturn(runner)
        checkDuplicateMembers(runner)
        checkLongStringConcatenation(runner)
        checkFixtureNames(runner)
        checkASCIINameValidation(runner)
        checkNullNotStringified(runner)
        checkInboxLimit(runner)
        checkApprovalLedgerConcurrency(runner)
        checkTwoFrameSubmit(runner)
        checkEnterFrameShape(runner)
        checkQueuedFramesDeliveredOnce(runner)
        checkSwiftTargetFlags(runner)
        checkModuleCacheCleanup(runner)
    }

    // MARK: - 第 1 条：GUI 启动 PATH 不全

    /// 最小 PATH（GUI 启动时就只有这么点）下，用户级安装目录也必须在搜索路径里。
    private static func checkMinimumPath(_ runner: CheckRunner) {
        runner.check("最小 PATH 下也能找到用户级安装目录（GUI 启动的老坑）") {
            let home = "/tmp/museloop-home-" + String(ProcessInfo.processInfo.processIdentifier)
            let minimalPATH = "/usr/bin:/bin:/usr/sbin:/sbin"
            let entries = ExecutableSearchPaths.defaultPathEntries(
                environment: ["PATH": minimalPATH, "HOME": home]
            )
            for name in ExecutableSearchPaths.userInstallDirectoryNames {
                let expected = home + "/" + name
                try require(
                    entries.contains(expected),
                    "最小 PATH 下没找到用户级安装目录 " + expected
                        + "；实际搜索路径：" + entries.joined(separator: ":")
                )
            }
            // PATH 里的目录必须排在前面（PATH 优先）。
            try require(
                entries.first == "/usr/bin",
                "PATH 里的目录没有排在最前面：" + entries.joined(separator: ":")
            )
            // PATH 整个都没有时，用户级目录也不能丢。
            let withoutPath = ExecutableSearchPaths.defaultPathEntries(environment: ["HOME": home])
            try require(
                withoutPath.contains(home + "/.local/bin"),
                "PATH 缺失时丢了用户级安装目录：" + withoutPath.joined(separator: ":")
            )
            // 系统级目录也要在（Homebrew 与 MacPorts）。
            for directory in ExecutableSearchPaths.systemInstallDirectories {
                try require(
                    entries.contains(directory),
                    "搜索路径里没有系统级安装目录 " + directory
                )
            }
            print("      · 最小 PATH 下的搜索路径：" + entries.joined(separator: ":"))
        }
    }

    // MARK: - 第 2 条：if ! cmd; then rc=$? 取到的是「!」的状态

    /// 脚本里不许出现「if ! cmd; then rc=$?」这种取不到真实退出码的写法。
    private static func checkNegatedStatusCapture(_ runner: CheckRunner) {
        runner.check("脚本里没有「if ! cmd; then rc=$?」这种写法（退出码必须真取）") {
            var violations: [PitfallScan.Violation] = []
            for file in shellScripts() {
                violations += negatedStatusCaptureViolations(in: file)
            }
            try require(
                violations.isEmpty,
                "有 " + String(violations.count) + " 处写了「if ! cmd; then rc=$?」："
                    + "取到的是「!」的状态（恒为 0），真实退出码拿不到：\n"
                    + PitfallScan.describe(violations)
            )
            // 扫描器本身要认得这个形状：拿旧写法做样本，必须被抓出来。
            let fixture = try makeTempScript(
                name: "negated-status",
                content: """
                #!/usr/bin/env bash
                set -euo pipefail
                if ! command -v codex >/dev/null 2>&1; then
                  rc=$?
                  exit "$rc"
                fi
                """
            )
            defer { try? FileManager.default.removeItem(at: fixture) }
            let caught = negatedStatusCaptureViolations(in: fixture)
            try require(
                !caught.isEmpty,
                "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了"
            )
            print("      · 扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
        }
    }

    /// 扫一个脚本里的「if ! cmd; then … $? … fi」。
    private static func negatedStatusCaptureViolations(in file: URL) -> [PitfallScan.Violation] {
        let lines = PitfallScan.lines(of: file)
        var violations: [PitfallScan.Violation] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if PitfallScan.isShellCommentLine(line) || (!trimmed.hasPrefix("if !") && !trimmed.contains("if !")) {
                index += 1
                continue
            }
            // 找到这个 if 的 fi，看里面有没有拿 $? 当退出码。
            var cursor = index
            var depth = 0
            var usesStatus = false
            while cursor < lines.count {
                let current = lines[cursor].trimmingCharacters(in: .whitespaces)
                if !PitfallScan.isShellCommentLine(lines[cursor]) {
                    if current.hasPrefix("if ") || current.hasPrefix("if ") {
                        depth += 1
                    } else if current.hasPrefix("fi") {
                        depth -= 1
                        if depth <= 0 { break }
                    } else if current.contains("$?") {
                        usesStatus = true
                    }
                }
                cursor += 1
            }
            if usesStatus {
                violations.append(
                    PitfallScan.Violation(
                        file: PitfallScan.relativePath(file, root: RepositoryLayout.root),
                        line: index + 1,
                        reason: "这里在「if ! cmd」里读 $?：取到的是「!」的状态（恒为 0），"
                            + "应该写成「cmd || rc=$?」"
                    )
                )
                index = cursor
                continue
            }
            index += 1
        }
        return violations
    }

    // MARK: - 第 3 条：X=$(cmd | tail -1) 在 pipefail 下会静默退出

    /// 开了 pipefail 的脚本里，不许把管道结果直接赋值给变量。
    private static func checkPipelineAssignment(_ runner: CheckRunner) {
        runner.check("脚本里没有把管道结果直接赋值给变量（pipefail 下会静默退出）") {
            var violations: [PitfallScan.Violation] = []
            for file in shellScripts() {
                violations += pipelineAssignmentViolations(in: file)
            }
            try require(
                violations.isEmpty,
                "有 " + String(violations.count) + " 处把管道结果直接赋值给变量："
                    + "set -e -o pipefail 下这一步会静默退出：\n"
                    + PitfallScan.describe(violations)
            )
            // 扫描器本身要认得这个形状。
            let fixture = try makeTempScript(
                name: "pipeline-assignment",
                content: """
                #!/usr/bin/env bash
                set -euo pipefail
                OUT=$(printf 'a\\nb\\n' | tail -1)
                echo "$OUT"
                """
            )
            defer { try? FileManager.default.removeItem(at: fixture) }
            let caught = pipelineAssignmentViolations(in: fixture)
            try require(
                !caught.isEmpty,
                "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了"
            )
            print("      · 扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
        }
    }

    /// 扫一个脚本里的「变量=$( … | … )」。
    private static func pipelineAssignmentViolations(in file: URL) -> [PitfallScan.Violation] {
        let lines = PitfallScan.lines(of: file)
        // 只有开了 pipefail 的脚本才有这个坑。
        let usesPipefail = lines.contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("set ") && trimmed.contains("pipefail")
        }
        guard usesPipefail else { return [] }
        var violations: [PitfallScan.Violation] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if PitfallScan.isShellCommentLine(line) {
                index += 1
                continue
            }
            let assignmentPattern = "^[A-Za-z_][A-Za-z0-9_]*=\\$\\("
            guard trimmed.range(of: assignmentPattern, options: .regularExpression) != nil else {
                index += 1
                continue
            }
            // 收集这一条赋值（含跨行的）。
            var depth = 0
            var collected: [String] = []
            var cursor = index
            while cursor < lines.count {
                let current = lines[cursor]
                collected.append(current)
                for character in current {
                    if character == "(" { depth += 1 }
                    if character == ")" { depth -= 1 }
                }
                if depth <= 0 { break }
                cursor += 1
            }
            let text = collected.joined(separator: " ")
            if text.contains("|") {
                violations.append(
                    PitfallScan.Violation(
                        file: PitfallScan.relativePath(file, root: RepositoryLayout.root),
                        line: index + 1,
                        reason: "这里把管道结果直接赋值给变量：set -o pipefail 时这一步会静默退出，"
                            + "应该先跑命令、再单独取结果"
                    )
                )
            }
            index = max(cursor, index) + 1
        }
        return violations
    }

    // MARK: - 第 4 条：Swift 隐式 return 失效

    /// 全仓扫：返回类型非 Void、函数体多于一条语句、最后一句不是 return 的函数。
    private static func checkImplicitReturn(_ runner: CheckRunner) {
        runner.check("全仓没有「隐式 return 失效」的函数形状（返回非 Void 且最后一句不是 return）") {
            var violations: [PitfallScan.Violation] = []
            var scanned = 0
            for file in swiftFiles() {
                scanned += 1
                violations += PitfallSwiftScan.scanImplicitReturn(file: file, root: RepositoryLayout.root)
            }
            try require(
                violations.isEmpty,
                "扫了 " + String(scanned) + " 个 Swift 文件，发现 " + String(violations.count) + " 处：\n"
                    + PitfallScan.describe(violations)
            )
            // 扫描器本身要认得这个旧写法：拿样本喂给它，必须被抓出来。
            let sample = try makeTempSwift(
                name: "implicit-return",
                content: """
                func sampleBroken() -> Int {
                    let value = 1
                    value + 1
                }
                """
            )
            let caught = PitfallSwiftScan.scanImplicitReturn(file: sample, root: RepositoryLayout.root)
            try require(!caught.isEmpty, "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了")
            print("      · 扫了 " + String(scanned) + " 个 Swift 文件，没有这种形状；"
                + "扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
        }
    }

    // MARK: - 第 5 条：同一类型里重复声明同名成员

    /// 全仓扫：同一个类型里重复声明的同名成员（isOpen 那次）。
    private static func checkDuplicateMembers(_ runner: CheckRunner) {
        runner.check("全仓没有重复声明的同名成员（同一类型里只允许声明一次）") {
            var violations: [PitfallScan.Violation] = []
            var scanned = 0
            for file in swiftFiles() {
                scanned += 1
                violations += PitfallSwiftScan.scanDuplicateMembers(file: file, root: RepositoryLayout.root)
            }
            try require(
                violations.isEmpty,
                "扫了 " + String(scanned) + " 个 Swift 文件，发现 " + String(violations.count) + " 处重复声明：\n"
                    + PitfallScan.describe(violations)
            )
            let sample = try makeTempSwift(
                name: "duplicate-member",
                content: """
                struct SampleType {
                    var isOpen: Bool
                    var isOpen: Bool
                }
                """
            )
            let caught = PitfallSwiftScan.scanDuplicateMembers(file: sample, root: RepositoryLayout.root)
            try require(!caught.isEmpty, "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了")
            print("      · 扫了 " + String(scanned) + " 个 Swift 文件，没有重复声明；"
                + "扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
        }
    }

    // MARK: - 第 6 条：SwiftUI 长字符串拼接导致类型检查超时

    /// 扫视图源码里过长的字面量拼接。
    private static func checkLongStringConcatenation(_ runner: CheckRunner) {
        runner.check("视图里没有过长的字面量拼接（SwiftUI 类型检查超时的老坑）") {
            var violations: [PitfallScan.Violation] = []
            var scanned = 0
            for file in viewFiles() {
                scanned += 1
                violations += PitfallSwiftScan.scanLongStringConcatenation(
                    file: file,
                    root: RepositoryLayout.root
                )
            }
            try require(
                violations.isEmpty,
                "扫了 " + String(scanned) + " 个视图文件，发现 " + String(violations.count) + " 处长拼接：\n"
                    + PitfallScan.describe(violations)
            )
            let longText = String(repeating: "长", count: 150)
            let sample = try makeTempSwift(
                name: "long-string",
                content: "let caption = \"" + longText + "\" + \"" + longText + "\"\n"
            )
            let caught = PitfallSwiftScan.scanLongStringConcatenation(file: sample, root: RepositoryLayout.root)
            try require(!caught.isEmpty, "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了")
            print("      · 扫了 " + String(scanned) + " 个视图文件，没有过长的字面量拼接；"
                + "扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
        }
    }

    // MARK: - 第 7 条：夹具名必须带本次运行的唯一后缀

    /// 扫写死的夹具名。
    private static func checkFixtureNames(_ runner: CheckRunner) {
        runner.check("夹具名都带本次运行的唯一后缀（并行跑检查不会互相删夹具）") {
            var violations: [PitfallScan.Violation] = []
            var scanned = 0
            for file in swiftFiles() {
                // 扫描器自己的文件里放着「旧写法样本」的字面量，不算违规。
                if file.lastPathComponent == "KnownPitfallChecks.swift" { continue }
                scanned += 1
                violations += PitfallSwiftScan.scanFixtureNames(file: file, root: RepositoryLayout.root)
            }
            try require(
                violations.isEmpty,
                "扫了 " + String(scanned) + " 个 Swift 文件，发现 " + String(violations.count) + " 处写死的夹具名：\n"
                    + PitfallScan.describe(violations)
            )
            let sample = try makeTempSwift(
                name: "fixed-fixture",
                content: """
                let fixtureName = "museloop-ticket99-fixture"
                """
            )
            let caught = PitfallSwiftScan.scanFixtureNames(file: sample, root: RepositoryLayout.root)
            try require(!caught.isEmpty, "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了")
            print("      · 扫了 " + String(scanned) + " 个 Swift 文件，夹具名都带唯一后缀；"
                + "扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
        }
    }

    // MARK: - 第 8 条：名字校验必须与服务端同规则（ASCII）

    /// 名字校验只认 ASCII（服务端只认 ASCII，客户端不能放行中文与重音字母）。
    private static func checkASCIINameValidation(_ runner: CheckRunner) {
        runner.check("名字校验只认 ASCII（与服务端同一套规则）") {
            // 规则本身：ASCII 通过，中文、重音字母、数学字母都不通过。
            try require(CAOFlowName.isValid("my-flow_1"), "ASCII 的名字被判成不合法")
            try require(!CAOFlowName.isValid("测试flow"), "中文名被判成合法")
            try require(!CAOFlowName.isValid("café"), "带重音字母的名字被判成合法")
            try require(!CAOFlowName.isValid("Ｆｌｏｗ"), "全角字母被判成合法")
            try require(!CAOFlowName.isValid("flow name"), "带空格的名字被判成合法")
            try require(
                !CAOFlowName.isValid(String(repeating: "a", count: 65)),
                "65 个字符的名字被判成合法"
            )
            // 静态扫描：不允许再拿 CharacterSet.alphanumerics 校验名字。
            var violations: [PitfallScan.Violation] = []
            for file in swiftFiles() {
                violations += PitfallSwiftScan.scanNameValidationUsesAlphanumerics(
                    file: file,
                    root: RepositoryLayout.root
                )
            }
            try require(
                violations.isEmpty,
                "有 " + String(violations.count) + " 处拿 CharacterSet.alphanumerics 校验名字：\n"
                    + PitfallScan.describe(violations)
            )
            print("      · 名字校验与服务端同一套规则（ASCII），源码里没有 Unicode 字母数字集校验")
        }
    }

    // MARK: - 第 9 条：错误体里的 null 不能变成字符串

    /// 解析错误体时，null 不能被字符串化成 "<null>"（那会造出一个假 plan_id）。
    private static func checkNullNotStringified(_ runner: CheckRunner) {
        runner.check("错误体里的 null 不会被字符串化成假标识（plan_id 不能变成 \"<null>\"）") {
            let body = """
            {"detail":{"kind":"plan_identity_unavailable","plan_id":null,"message":"冻结失败"}}
            """
            let parsed = CAOError.parse(body: Data(body.utf8))
            try require(
                parsed.meta["plan_id"] == nil,
                "null 的 plan_id 变成了字符串：" + (parsed.meta["plan_id"] ?? "")
            )
            for (key, value) in parsed.meta {
                try require(
                    value != "<null>" && value.lowercased() != "null",
                    "错误体里的 " + key + " 变成了字符串 " + value
                )
            }
            // 真出现 null 的响应里，也不该有能拿去批准的假标识。
            let planID = parsed.meta["plan_id"] ?? ""
            try require(planID.isEmpty, "null 的 plan_id 不是空字符串：" + planID)
            print("      · null 保持为「没有这个值」，没有被字符串化")
        }
    }

    // MARK: - 第 10 条：收件箱默认 limit 不能截断

    /// 客户端读收件箱时必须读到服务端上限，否则未读数会少算。
    private static func checkInboxLimit(_ runner: CheckRunner) {
        runner.check("收件箱默认一次读到服务端上限（limit 不会被截断，未读数不会少算）") {
            let server = PitfallFakeServer()
            defer { server.stop() }
            let baseURL = try server.start()
            let client = CAOClient(baseURL: baseURL, token: nil, timeout: 10)
            _ = try CAOInboxClient(client: client).fetchMessages(terminalID: "pitfall-1")
            let inboxRequests = server.requestLines.filter { $0.contains("/inbox/messages") }
            try require(
                !inboxRequests.isEmpty,
                "客户端没有真的请求收件箱接口（请求行：" + server.requestLines.joined(separator: " | ") + "）"
            )
            let request = inboxRequests[0]
            let limitValue = PitfallScan.firstCapture("limit=([0-9]+)", in: request) ?? ""
            try require(
                !limitValue.isEmpty,
                "请求里没有 limit 参数：" + request
            )
            try require(
                Int(limitValue) == CAOInboxClient.serverLimit,
                "limit 是 " + limitValue + "，服务端上限是 " + String(CAOInboxClient.serverLimit)
                    + "：读少了未读数就会少算"
            )
            print("      · 收件箱请求：" + request)
        }
    }

    // MARK: - 第 11 条：审批台账并发写不能丢记录

    /// N 个并发写必须全部落盘。
    private static func checkApprovalLedgerConcurrency(_ runner: CheckRunner) {
        runner.check("审批台账并发写不丢记录（32 个并发写全部落盘）") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("museloop-pitfall-ledger-" + String(ProcessInfo.processInfo.processIdentifier))
            try? FileManager.default.removeItem(at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let fileURL = directory.appendingPathComponent("approvals.json")
            let ledger = WorkflowApprovalLedger(fileURL: fileURL)

            let total = 32
            let failures = NSMutableArray()
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: total) { index in
                let decision = WorkflowApprovalDecision.make(
                    planID: "plan-" + String(index),
                    decision: index % 2 == 0 ? .approved : .rejected,
                    workflowName: "pitfall",
                    note: String(index),
                    now: Date()
                )
                do {
                    try ledger.record(decision)
                } catch {
                    lock.lock()
                    failures.add(String(describing: error))
                    lock.unlock()
                }
            }
            try require(
                failures.count == 0,
                "有 " + String(failures.count) + " 次写失败："
                    + failures.compactMap { $0 as? String }.joined(separator: " | ")
            )
            let recorded = ledger.decisions()
            try require(
                recorded.count == total,
                "写了 " + String(total) + " 条，台账里只剩 " + String(recorded.count) + " 条：并发写丢了记录"
            )
            let planIDs = Set(recorded.map(\.planID))
            try require(
                planIDs.count == total,
                "台账里有重复的 plan：并发写把记录覆盖了"
            )
            print("      · 32 个并发写全部落盘：" + String(recorded.count) + " 条")
        }
    }

    // MARK: - 第 12 条：文字与回车必须分两帧、间隔约 2 秒

    /// 真发一次任务：服务端只收到两帧（文字一帧、回车一帧），且间隔约 2 秒。
    private static func checkTwoFrameSubmit(_ runner: CheckRunner) {
        checkAsync(runner, "文字与回车分两帧送、间隔约 2 秒（真发一次，服务端只收到两帧）") {
            let task = "pitfall 两帧检查 " + String(ProcessInfo.processInfo.processIdentifier)
            let server = PitfallFakeServer()
            defer { server.stop() }
            let baseURL = try server.start()
            server.screenText = CAOTaskDelivery.echoToken(for: task) + " Working("
            let client = CAOClient(baseURL: baseURL, token: nil, timeout: 10)
            let delivery = CAOTaskDelivery(client: client)
            let result = await delivery.deliver(task: task, toTerminalID: "pitfall-1")

            let frames = server.frames
            try require(
                frames.count == 2,
                "服务端收到 " + String(frames.count) + " 帧（应该是两帧：文字一帧、回车一帧）："
                    + frames.map(\.data).joined(separator: " / ")
            )
            try require(
                frames[0].data == task,
                "第一帧不是任务文字：" + frames[0].data
            )
            try require(
                frames[1].data == "\r",
                "第二帧不是回车（合成一帧会被当成粘贴，agent 不提交）：" + frames[1].data
            )
            let gap = frames[1].at.timeIntervalSince(frames[0].at)
            try require(
                gap >= 1.8,
                "两帧之间只隔了 " + String(format: "%.2f", gap) + " 秒（实测要隔约 2 秒，"
                    + "隔 500ms 时 agent 的输入框还没收完这行字）"
            )
            try requireEqual(result.framesSent, 2, "投递结果里的帧数")
            try require(result.echoed, "投递结果说没看到画面里有这段任务：" + String(describing: result.failureReason))
            try require(result.submitted, "投递结果说没观察到提交：" + result.submittedEvidence)
            print("      · 两帧间隔 " + String(format: "%.2f", gap) + " 秒，第一帧是文字、第二帧是回车")
        }
    }

    /// 静态扫描：所有发回车的地方都是「文字一帧 + 隔至少 2 秒 + 回车一帧」。
    private static func checkEnterFrameShape(_ runner: CheckRunner) {
        runner.check("所有发回车的地方都是两帧、间隔至少 2 秒（静态扫描）") {
            var violations: [PitfallScan.Violation] = []
            var scanned = 0
            for file in PitfallScan.files(
                in: RepositoryLayout.appPackageRoot.appendingPathComponent("Sources"),
                pathExtension: "swift"
            ) {
                scanned += 1
                violations += PitfallSwiftScan.scanEnterFrameShape(file: file, root: RepositoryLayout.root)
            }
            try require(
                violations.isEmpty,
                "扫了 " + String(scanned) + " 个 Swift 文件，发现 " + String(violations.count) + " 处回车写法不对：\n"
                    + PitfallScan.describe(violations)
            )
            let sample = try makeTempSwift(
                name: "one-frame-enter",
                content: """
                func sampleEnter(session: Any) {
                    session.sendInput(bytes: [0x0D])
                }
                """
            )
            let caught = PitfallSwiftScan.scanEnterFrameShape(file: sample, root: RepositoryLayout.root)
            try require(!caught.isEmpty, "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了")
            print("      · 扫了 " + String(scanned) + " 个 Swift 文件，回车写法都合规；"
                + "扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
        }
    }

    // MARK: - 第 13 条：断线期间排队的帧，重连后必须恰好送达一次

    /// 真断线、真重连：排队的帧不多不少，各一次。
    private static func checkQueuedFramesDeliveredOnce(_ runner: CheckRunner) {
        checkAsync(runner, "断线期间排队的帧重连后恰好送达一次（不丢、不重）") {
            let server = PitfallFakeServer()
            defer { server.stop() }
            let baseURL = try server.start()
            let client = CAOClient(baseURL: baseURL, token: nil, timeout: 10)
            let coordinator = TerminalStreamCoordinator(
                terminalID: "pitfall-1",
                client: client,
                policy: TerminalReconnectPolicy(
                    baseDelay: 0.2,
                    maxDelay: 1.0,
                    multiplier: 1.5,
                    jitterRatio: 0,
                    maxAttempts: 0,
                    pingInterval: 15,
                    pongTimeout: 10,
                    stallThreshold: 120
                )
            )
            coordinator.start()
            defer { coordinator.stop() }

            // 等连上。
            try await waitUntil(timeout: 10) { coordinator.state == .connected }
            try require(coordinator.state == .connected, "连不上假服务端：" + coordinator.state.displayText)

            // 掐断连接：客户端会看到断线。
            server.dropCurrentConnection()
            try await waitUntil(timeout: 10) { coordinator.state != .connected }
            try require(
                coordinator.state != .connected,
                "掐断连接后客户端还以为是连着的"
            )

            // 断线期间发三帧：它们应该排队。
            let payloads = ["pitfall-1", "pitfall-2", "pitfall-3"]
            for payload in payloads {
                coordinator.sendInput(text: payload)
            }
            try require(
                coordinator.queuedFrameCount == payloads.count,
                "断线期间排队的帧数不对：" + String(coordinator.queuedFrameCount)
                    + "（应该是 " + String(payloads.count) + "）"
            )

            // 等重连并补发。
            try await waitUntil(timeout: 20) {
                coordinator.state == .connected && coordinator.queuedFrameCount == 0
            }
            try require(
                coordinator.state == .connected,
                "重连没成功：" + coordinator.state.displayText
            )
            try require(
                coordinator.queuedFrameCount == 0,
                "重连后还有 " + String(coordinator.queuedFrameCount) + " 帧没补发"
            )

            // 每帧恰好一次。
            let delivered = server.frames.map(\.data)
            for payload in payloads {
                let count = delivered.filter { $0 == payload }.count
                try require(
                    count == 1,
                    "帧 " + payload + " 送了 " + String(count) + " 次（必须恰好一次）"
                )
            }
            try require(
                coordinator.deliveredFrameCount == payloads.count,
                "连接管家记账送了 " + String(coordinator.deliveredFrameCount) + " 帧，应该是 "
                    + String(payloads.count) + " 帧"
            )
            print("      · 断线后排队的 " + String(payloads.count) + " 帧重连后各送了一次，"
                + "服务端共收到 " + String(server.frames.count) + " 帧")
        }
    }

    // MARK: - 第 14 条：target 必须用 --target，不能用 --product

    /// swift build 对 target 只能用 --target（MuseLoopChecks 是 executableTarget，不是 product）。
    private static func checkSwiftTargetFlags(_ runner: CheckRunner) {
        runner.check("脚本里对 target 用 --target（没有把 target 名当 product 传给 swift build）") {
            let packageFile = RepositoryLayout.appPackageRoot.appendingPathComponent("Package.swift")
            let package = try String(contentsOf: packageFile, encoding: .utf8)
            let products = Set(productNames(in: package))
            let targets = Set(targetNames(in: package))
            let summary = "product：" + products.sorted().joined(separator: ",")
                + "；target：" + targets.sorted().joined(separator: ",")
            try require(
                !targets.isEmpty && !products.isEmpty,
                "从 Package.swift 里没解析出 product 与 target（" + summary + "）"
            )
            var violations: [PitfallScan.Violation] = []
            for file in shellScripts() {
                violations += swiftTargetFlagViolations(in: file, products: products, targets: targets)
            }
            try require(
                violations.isEmpty,
                "有 " + String(violations.count) + " 处把 target 名当 product 传：\n"
                    + PitfallScan.describe(violations)
            )
            // 旧写法样本：把 executableTarget 的名字当 product 传给 swift build，必须被抓出来。
            let sample = try makeTempScript(
                name: "product-for-target",
                content: """
                #!/usr/bin/env bash
                set -euo pipefail
                swift build --package-path app --product MuseLoopChecks
                """
            )
            let caught = swiftTargetFlagViolations(in: sample, products: products, targets: targets)
            try require(!caught.isEmpty, "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了")
            let caughtText = caught.map(\.description).joined(separator: "；")
            print("      · " + summary + "；脚本里用法都对")
            print("      · 扫描器在旧写法样本上抓到了：" + caughtText)
        }
    }

    /// 扫一个脚本里「把 target 名当 product 传给 swift build」的写法。
    ///
    /// MuseLoopChecks 是 executableTarget，不是 product：对 target 必须用 --target。
    private static func swiftTargetFlagViolations(
        in file: URL,
        products: Set<String>,
        targets: Set<String>
    ) -> [PitfallScan.Violation] {
        var violations: [PitfallScan.Violation] = []
        for (index, rawLine) in PitfallScan.lines(of: file).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !PitfallScan.isShellCommentLine(rawLine) else { continue }
            guard let name = PitfallScan.firstCapture("--product" + BS + "s+([A-Za-z0-9_]+)", in: line) else {
                continue
            }
            guard targets.contains(name), !products.contains(name) else { continue }
            violations.append(
                PitfallScan.Violation(
                    file: PitfallScan.relativePath(file, root: RepositoryLayout.root),
                    line: index + 1,
                    reason: "这里用 --product " + name + "：它是 executableTarget，不是 product，"
                        + "对 target 必须用 --target"
                )
            )
        }
        return violations
    }

    /// 扫一个脚本里「挪了 .build 却没有清 ModuleCache」的写法。
    ///
    /// 只有「把 .build 目录整个换掉」才算挪动：从 .build 里往外拷文件不算。
    private static func moduleCacheViolations(in file: URL) -> [PitfallScan.Violation] {
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let movesBuildDir = PitfallScan.matches(
            "(?:mv|cp -[Ra]|rsync -a)[^" + BS + "n]*" + BS + ".build(?:/|" + BS + "\"|" + BS + "s|$)",
            in: text
        ).isEmpty == false
        guard movesBuildDir else { return [] }
        guard text.contains("ModuleCache") else {
            return [
                PitfallScan.Violation(
                    file: PitfallScan.relativePath(file, root: RepositoryLayout.root),
                    line: 1,
                    reason: "这个脚本挪了 .build 目录，却没有处理 ModuleCache："
                        + "pcm 里写死了旧路径，挪完必须清掉"
                )
            ]
        }
        return []
    }

    /// 从 Package.swift 里读出 products 的名字。
    private static func productNames(in package: String) -> [String] {
        let pattern = "\\.(?:executable|library)\\(\\s*name:\\s*\"([A-Za-z0-9_]+)\""
        return PitfallScan.matches(pattern, in: package).compactMap { match in
            guard let range = Range(match.range(at: 1), in: package) else { return nil }
            return String(package[range])
        }
    }

    /// 从 Package.swift 里读出 targets 的名字。
    private static func targetNames(in package: String) -> [String] {
        let pattern = "\\.(?:executableTarget|target)\\(\\s*name:\\s*\"([A-Za-z0-9_]+)\""
        return PitfallScan.matches(pattern, in: package).compactMap { match in
            guard let range = Range(match.range(at: 1), in: package) else { return nil }
            return String(package[range])
        }
    }

    // MARK: - 第 15 条：换 scratch 目录必须清 ModuleCache

    /// 挪过 .build 之后必须清掉 ModuleCache（pcm 里写死了旧路径）。
    private static func checkModuleCacheCleanup(_ runner: CheckRunner) {
        runner.check("换 scratch 目录会清掉 ModuleCache（pcm 里写死的旧路径不会再被读到）") {
            let swapScript = RepositoryLayout.root.appendingPathComponent("scripts/swap-build-dir.sh")
            try require(
                FileManager.default.fileExists(atPath: swapScript.path),
                "缺少 scripts/swap-build-dir.sh：换 scratch 目录的规矩没有地方落地"
            )
            // 真跑一次换目录的步骤：换完以后 ModuleCache 必须没了。
            let workspace = FileManager.default.temporaryDirectory
                .appendingPathComponent("museloop-pitfall-build-" + String(ProcessInfo.processInfo.processIdentifier))
            try? FileManager.default.removeItem(at: workspace)
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: workspace) }
            let fresh = workspace.appendingPathComponent("fresh")
            let target = workspace.appendingPathComponent(".build")
            let moduleCache = target.appendingPathComponent("arm64-apple-macosx/debug/ModuleCache")
            try FileManager.default.createDirectory(at: moduleCache, withIntermediateDirectories: true)
            try Data("旧 pcm".utf8).write(to: moduleCache.appendingPathComponent("old.pcm"))
            try FileManager.default.createDirectory(at: fresh, withIntermediateDirectories: true)
            try Data("新产物".utf8).write(to: fresh.appendingPathComponent("artifact.bin"))

            let result = try Shell.run(
                swapScript.path,
                arguments: [fresh.path, target.path],
                workingDirectory: RepositoryLayout.root
            )
            try require(
                result.exitCode == 0,
                "换目录脚本没跑成功：" + result.stdout + result.stderr
            )
            try require(
                !FileManager.default.fileExists(atPath: moduleCache.path),
                "换完目录以后 ModuleCache 还在：pcm 里写死的旧路径会让编译失败"
            )
            try require(
                FileManager.default.fileExists(atPath: target.appendingPathComponent("artifact.bin").path),
                "换完目录以后新的产物不见了"
            )
            // 静态扫描：凡是挪了 .build 的脚本，都必须处理 ModuleCache。
            var violations: [PitfallScan.Violation] = []
            for file in shellScripts() {
                violations += moduleCacheViolations(in: file)
            }
            try require(
                violations.isEmpty,
                "有 " + String(violations.count) + " 处挪了 .build 却没清 ModuleCache：\n"
                    + PitfallScan.describe(violations)
            )
            // 旧写法样本：挪了 .build 却不清 ModuleCache，必须被抓出来。
            let sample = try makeTempScript(
                name: "swap-without-module-cache",
                content: """
                #!/usr/bin/env bash
                set -euo pipefail
                mv "$FRESH_DIR" "$ROOT/.build"
                """
            )
            let caught = moduleCacheViolations(in: sample)
            try require(!caught.isEmpty, "扫描器没认出旧写法（样本没被抓出来），扫描器自己坏了")
            print("      · 扫描器在旧写法样本上抓到了：" + caught.map(\.description).joined(separator: "；"))
            print("      · 换完目录以后 ModuleCache 已被清掉：" + result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: - 共用工具

    /// 正则里的一个反斜杠（拼正则串时用）。
    private static let BS = String(UnicodeScalar(92)!)

    /// 仓库里所有 shell 脚本（含没有 .sh 后缀的 pre-push 钩子）。
    private static func shellScripts() -> [URL] {
        var files = PitfallScan.files(in: RepositoryLayout.root, pathExtension: "sh")
        let hook = RepositoryLayout.root.appendingPathComponent("scripts/git-hooks/pre-push")
        if FileManager.default.fileExists(atPath: hook.path) {
            files.append(hook)
        }
        return files
    }

    /// 仓库里所有 Swift 源码（检查目录与 App 源码都算）。
    private static func swiftFiles() -> [URL] {
        var files: [URL] = []
        files += PitfallScan.files(
            in: RepositoryLayout.appPackageRoot.appendingPathComponent("Sources"),
            pathExtension: "swift"
        )
        files += PitfallScan.files(
            in: RepositoryLayout.appPackageRoot.appendingPathComponent("Checks"),
            pathExtension: "swift"
        )
        return files
    }

    /// 视图源码（SwiftUI 界面那部分）。
    private static func viewFiles() -> [URL] {
        PitfallScan.files(
            in: RepositoryLayout.appPackageRoot.appendingPathComponent("Sources/MuseLoop"),
            pathExtension: "swift"
        )
    }

    /// 写一个临时脚本（当扫描器的样本用）。
    private static func makeTempScript(name: String, content: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-pitfall-fixture-" + String(ProcessInfo.processInfo.processIdentifier))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name + ".sh")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// 跑一条异步检查：CheckRunner 的接口是同步的，这里用一个信号量把异步体跑完。
    private static func checkAsync(
        _ runner: CheckRunner,
        _ name: String,
        _ body: @escaping () async throws -> Void
    ) {
        runner.check(name) {
            let box = PitfallAsyncBox()
            let semaphore = DispatchSemaphore(value: 0)
            Task {
                do {
                    try await body()
                } catch {
                    box.error = error
                }
                semaphore.signal()
            }
            semaphore.wait()
            if let error = box.error { throw error }
        }
    }

    /// 异步检查里传错误用的盒子（跨线程，所以加锁）。
    private final class PitfallAsyncBox {
        private let lock = NSLock()
        private var stored: Error?
        var error: Error? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return stored
            }
            set {
                lock.lock()
                stored = newValue
                lock.unlock()
            }
        }
    }

    /// 写一个临时 Swift 样本（当扫描器的「旧写法」样本用）。
    private static func makeTempSwift(name: String, content: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("museloop-pitfall-sample-" + String(ProcessInfo.processInfo.processIdentifier))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name + ".swift")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// 等一个条件成立（最多等 timeout 秒）。
    private static func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }
}
