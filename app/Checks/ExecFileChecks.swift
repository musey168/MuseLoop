import Foundation
import MuseLoopKit

/// 票 #46 的检查：执行命令与文件读写。
/// 一律跑真实 hc，不做 mock。
///
/// 夹具自己建自己删：临时文件放在 /tmp，名字带进程号，用完删掉。
enum ExecFileChecks {
    static func run(_ runner: CheckRunner) {
        guard HCTransport.locateBinary() != nil else {
            let reason = "PATH 上找不到 hc，也找不到 herdr-core"
            runner.skip("能执行命令并拿到输出与退出码", reason)
            runner.skip("能读写文件", reason)
            runner.skip("大输出有截断提示", reason)
            runner.skip("读不存在的文件时给出原因", reason)
            return
        }

        let client = HCClient.fromEnvironment()

        runner.check("能执行命令并拿到输出与退出码") {
            try checkExec(client)
        }
        runner.check("能读写文件") {
            try checkFileRoundTrip(client)
        }
        runner.check("大输出有截断提示") {
            try checkTruncation(client)
        }
        runner.check("读不存在的文件时给出原因") {
            try checkMissingFile(client)
        }
    }

    // MARK: - 验收标准对应检查

    /// 验收标准 1：跑命令，拿到输出与退出码（非零退出码也是结果，不是错误）。
    private static func checkExec(_ client: HCClient) throws {
        let marker = "museloop-exec-" + String(ProcessInfo.processInfo.processIdentifier)
        let ok = try client.exec(
            HCExecRequest(line: "printf '" + marker + "'", cwd: "/tmp", timeout: 30)
        )
        try requireEqual(ok.exitCode ?? -1, 0, "成功命令的退出码")
        try require(
            ok.standardOutput.contains(marker),
            "命令输出里没有预期的标记，实际输出：" + ok.standardOutput
        )
        try require(ok.succeeded, "退出码 0 的命令没有算成功")
        print("      · 跑通命令：输出 " + ok.standardOutput + "，退出码 0，耗时 "
            + String(ok.durationMilliseconds) + " 毫秒")

        let failed = try client.exec(HCExecRequest(line: "exit 7", cwd: "/tmp", timeout: 30))
        try requireEqual(failed.exitCode ?? -1, 7, "非零退出码")
        try require(!failed.succeeded, "退出码 7 的命令不该算成功")
        print("      · 非零退出码也拿到了：" + String(failed.exitCode ?? -1))
    }

    /// 验收标准 2：写文件、读回来、改一处、再读回来。
    private static func checkFileRoundTrip(_ client: HCClient) throws {
        let path = "/tmp/museeloop-execfile-" + String(ProcessInfo.processInfo.processIdentifier) + ".txt"
        defer {
            try? FileManager.default.removeItem(atPath: path)
        }

        let written = try client.fileWrite(path: path, content: "alpha\nbeta\n")
        try requireEqual(written.path, path, "写完的路径")
        try requireEqual(written.bytes, 11, "写进去的字节数")
        print("      · 写了 " + written.path + "（" + String(written.bytes) + " 字节）")

        let read = try client.fileRead(path: path)
        try require(read.text.contains("alpha") && read.text.contains("beta"), "读回来的内容不对")
        try requireEqual(read.lineCount, 2, "文件行数")
        print("      · 读回来 " + String(read.lineCount) + " 行")

        let edited = try client.fileEdit(path: path, edits: [HCFileEdit(old: "beta", new: "gamma")])
        // beta（4 字）换成 gamma（5 字），整份文件从 11 字节变成 12 字节。
        try requireEqual(edited.bytes, 12, "改完的字节数")
        let after = try client.fileRead(path: path)
        try require(after.text.contains("gamma"), "改完的内容不对：" + after.text)
        try require(!after.text.contains("beta"), "改完还留着旧内容：" + after.text)
        print("      · 改完再读：" + after.text.replacingOccurrences(of: "\n", with: " / "))
    }

    /// 验收标准 3：大输出要有截断提示（服务端截断与界面截断两层都要说清楚）。
    private static func checkTruncation(_ client: HCClient) throws {
        // 服务端截断：hc 只留 stdout 的前 8 MB，超出的直接丢掉。
        let big = try client.exec(
            HCExecRequest(line: "yes abcdefghij | head -c 9000000", cwd: "/tmp", timeout: 60)
        )
        try require(big.truncated, "9 MB 输出没有被标记成截断")
        try require(big.truncationNotice != nil, "截断了却没有截断提示")
        try require(
            big.standardOutput.utf8.count <= 8 * 1024 * 1024,
            "服务端保留的输出超过了 8 MB"
        )
        print("      · 服务端截断：" + String(big.standardOutput.utf8.count) + " 字节，提示："
            + (big.truncationNotice ?? ""))

        // 界面截断：只是显示层不铺开，提示要说清截了多少。
        let policy = HCOutputPolicy(maximumCharacters: 1_000)
        let clipped = policy.clip(String(repeating: "x", count: 5_000))
        try requireEqual(clipped.text.count, 1_000, "界面上显示的字数")
        try require(clipped.notice != nil, "界面层截断了却没有提示")
        print("      · 界面截断：" + (clipped.notice ?? ""))
    }

    /// 读不存在的文件要给出原因（而不是空结果）。
    private static func checkMissingFile(_ client: HCClient) throws {
        let path = "/tmp/museeloop-no-such-file-" + String(ProcessInfo.processInfo.processIdentifier) + ".txt"
        do {
            _ = try client.fileRead(path: path)
            throw CheckFailure("读不存在的文件却成功了")
        } catch let error as HCRPCError {
            try requireEqual(error.kind, "not_found", "错误分类")
            try require(!error.readable.isEmpty, "错误没有可读说明")
            try require(!error.nextStep.isEmpty, "错误没有下一步")
            try require(
                error.nextStep.contains("文件"),
                "读不到文件的下一步要核对文件路径：" + error.nextStep
            )
            try require(
                !error.nextStep.contains("hc ls --all"),
                "读不到文件的下一步不该让人去核对 terminal：" + error.nextStep
            )
            print("      · 读不到文件的原因：" + error.description)
        }
    }
}
