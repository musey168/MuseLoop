import Foundation
import MuseLoopKit

/// 票 #32 的检查：运行对比、诊断包导出与产物查看。
///
/// 一律跑真实 cao-server：真建 workflow、真跑运行、真对比、真导出、真读产物。
/// 用完把夹具、运行与临时文件都删掉，不给别人的 CAO 留垃圾。
/// 跑不了真实依赖的用例显式 skip，不做 mock。
///
/// 自给自足：夹具名带进程号与随机后缀（多个 worker 并行跑不会互相踩），
/// 诊断包导出到本次检查自己建的临时目录，跑完删掉。
enum WorkflowCompareDiagnosticsChecks {
    /// 主夹具前缀：一步 alpha。
    static let mainFixtureBase = "museloop-t32-main-fixture"
    /// 另一个夹具前缀：一步 beta（用来造出「只在一边有」的差异）。
    static let otherFixtureBase = "museloop-t32-other-fixture"

    /// 主夹具源码模板：声明 report 输入（产物路由要的就是这种输入）。
    static let mainSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 32 的对比夹具（主）
    mode: sequential
    inputs:
      report: {type: string, required: true}
    steps:
      - id: alpha
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: PASS"
    """

    /// 另一个夹具源码模板：步骤 id 与主夹具不同。
    static let otherSourceTemplate = """
    name: __FIXTURE_NAME__
    description: MuseLoop 票 32 的对比夹具（另一个）
    mode: sequential
    inputs:
      report: {type: string, required: true}
    steps:
      - id: beta
        provider: codex
        agent: reviewer
        prompt: "Reply with exactly: PASS"
    """

    static func run(_ runner: CheckRunner) {
        let client = CAOClient.fromEnvironment()
        let compareClient = CAOWorkflowCompareClient(client: client)
        let diagnosticsClient = CAOWorkflowDiagnosticsClient(client: client)
        let artifactsClient = CAOWorkflowArtifactsClient(client: client)
        let listClient = CAOWorkflowListClient(client: client)

        // 真实 cao-server 在不在场：不在场就把依赖它的用例显式跳过。
        var serverDown: String? = nil
        do {
            _ = try client.health()
        } catch let error as OperationError {
            serverDown = "cao-server 连不上（" + client.baseURL.absoluteString + "）：" + error.cause
        } catch {
            serverDown = "cao-server 健康检查异常：" + String(describing: error)
        }

        guard let serverDown else {
            runLiveChecks(
                runner,
                client: client,
                listClient: listClient,
                compareClient: compareClient,
                diagnosticsClient: diagnosticsClient,
                artifactsClient: artifactsClient
            )
            return
        }

        runner.skip("能对比两次运行的差异", serverDown)
        runner.skip("能导出诊断包", serverDown)
        runner.skip("能查看产物", serverDown)
    }

    /// 真实依赖在场时的检查。
    private static func runLiveChecks(
        _ runner: CheckRunner,
        client: CAOClient,
        listClient: CAOWorkflowListClient,
        compareClient: CAOWorkflowCompareClient,
        diagnosticsClient: CAOWorkflowDiagnosticsClient,
        artifactsClient: CAOWorkflowArtifactsClient
    ) {
        // 夹具名带进程号：多个 worker 并行跑时不会互相删对方的夹具。
        let pid = ProcessInfo.processInfo.processIdentifier
        let mainBase = mainFixtureBase + "-" + String(pid)
        let otherBase = otherFixtureBase + "-" + String(pid)

        var mainFixtureName = ""
        var otherFixtureName = ""
        var createdMain = false
        var createdOther = false
        var runIDs: [String] = []
        // 产物文件与诊断包目录都在本次检查自己的临时目录里，跑完删掉。
        let workDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-t32-check-" + String(pid))
        // 产物文件必须直接放在产物根目录（临时目录）下，CAO 的产物路由只认这一层。
        let reportFile = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("museloop-t32-report-" + String(pid) + ".md")
        let diagnosticsDirectory = workDirectory.appendingPathComponent("diagnostics")

        defer {
            // 收尾：运行、夹具、临时文件都真实删掉。
            for runID in runIDs {
                _ = try? listClient.deleteRun(runID: runID)
            }
            if createdOther {
                WorkflowFixtures.delete(client: client, name: otherFixtureName)
            }
            if createdMain {
                WorkflowFixtures.delete(client: client, name: mainFixtureName)
            }
            if FileManager.default.fileExists(atPath: workDirectory.path) {
                try? FileManager.default.removeItem(at: workDirectory)
            }
            // 产物文件直接放在临时目录下，得单独删掉，不留给下一次。
            if FileManager.default.fileExists(atPath: reportFile.path) {
                try? FileManager.default.removeItem(at: reportFile)
            }
        }

        // 产物文件先写好：产物路由只认产物目录下的 .md 文件。
        do {
            try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
            let body = "# MuseLoop 票 32 产物\n真实报告正文\n"
            try body.write(to: reportFile, atomically: true, encoding: .utf8)
        } catch {
            runner.skip("能查看产物", "临时产物文件写不出来：" + describe(error))
            runner.skip("能对比两次运行的差异", "临时产物文件写不出来：" + describe(error))
            runner.skip("能导出诊断包", "临时产物文件写不出来：" + describe(error))
            return
        }

        // 夹具先备好：建不起来（权限、上游限制）就显式跳过依赖它的检查，不算失败。
        var fixtureReason: String? = nil
        do {
            mainFixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: mainBase,
                sourceTemplate: mainSourceTemplate,
                tier: "yaml"
            )
            createdMain = true
        } catch {
            fixtureReason = "主夹具建不起来：" + describe(error)
        }
        var otherReason: String? = nil
        do {
            otherFixtureName = try WorkflowFixtures.ensure(
                client: client,
                base: otherBase,
                sourceTemplate: otherSourceTemplate,
                tier: "yaml"
            )
            createdOther = true
        } catch {
            otherReason = "另一个夹具建不起来：" + describe(error)
        }

        if let fixtureReason {
            runner.skip("能对比两次运行的差异", fixtureReason)
            runner.skip("能导出诊断包", fixtureReason)
            runner.skip("能查看产物", fixtureReason)
            return
        }
        if let otherReason {
            runner.skip("能对比两次运行的差异", otherReason)
        }

        // 真跑三次：主夹具两次（步骤对齐），另一个夹具一次（步骤只在一边有）。
        var mainRunIDs: [String] = []
        var otherRunID: String?
        if otherReason == nil {
            runner.check("能对比两次运行的差异") {
                for _ in 0..<2 {
                    let ack = try listClient.submitRun(
                        workflowName: mainFixtureName,
                        inputs: ["report": reportFile.path]
                    )
                    mainRunIDs.append(ack.runID)
                    runIDs.append(ack.runID)
                    let finished = try waitForRunFinished(
                        runID: ack.runID,
                        listClient: listClient,
                        timeout: 240
                    )
                    try require(finished, "运行 " + ack.runID + " 没在 240 秒内结束")
                }
                let ack = try listClient.submitRun(
                    workflowName: otherFixtureName,
                    inputs: ["report": reportFile.path]
                )
                otherRunID = ack.runID
                runIDs.append(ack.runID)
                let finished = try waitForRunFinished(
                    runID: ack.runID,
                    listClient: listClient,
                    timeout: 240
                )
                try require(finished, "运行 " + ack.runID + " 没在 240 秒内结束")

                // 同一个夹具跑两次：步骤两边都有。
                let aligned = try compareClient.fetchComparison(
                    runID: mainRunIDs[0],
                    against: mainRunIDs[1]
                )
                try requireEqual(aligned.baselineRunID, mainRunIDs[0], "对比里的基线运行标识")
                try requireEqual(aligned.compareRunID, mainRunIDs[1], "对比里的对比运行标识")
                try requireEqual(aligned.steps.count, 1, "对齐后的步骤数")
                let alphaStep = aligned.steps[0]
                try requireEqual(alphaStep.stepID, "alpha", "对齐后的步骤 id")
                try requireEqual(alphaStep.status, "aligned", "同一次夹具两次运行的对齐状态")
                try require(alphaStep.baseline != nil, "基线那一边没有内容")
                try require(alphaStep.compare != nil, "对比那一边没有内容")

                // 与另一个夹具比：步骤只在一边有，必须显式标出来，不静默丢掉。
                let differ = try compareClient.fetchComparison(
                    runID: mainRunIDs[0],
                    against: otherRunID ?? ""
                )
                try requireEqual(differ.steps.count, 2, "两次不同夹具对比的步骤数")
                let removed = differ.steps.first { $0.stepID == "alpha" }
                let added = differ.steps.first { $0.stepID == "beta" }
                try require(removed != nil, "对比结果里没有基线那一步（alpha）")
                try require(added != nil, "对比结果里没有对比那一步（beta）")
                try requireEqual(removed?.status ?? "", "removed", "只在基线有的步骤状态")
                try requireEqual(added?.status ?? "", "added", "只在对比有的步骤状态")
                try require(!differ.isIdentical, "两次不同夹具的运行被判成完全一样")
                try require(!differ.differentSteps.isEmpty, "对比结果里没有标出有差别的步骤")
                print("      · 同夹具两次运行：步骤两边都有；对不同夹具：alpha 只在基线、beta 只在对比")
            }
        }

        // 验收标准 2：能导出诊断包。
        if !mainRunIDs.isEmpty {
            runner.check("能导出诊断包") {
                let runID = mainRunIDs[0]
                let bundle = try diagnosticsClient.fetchDiagnostics(runID: runID)
                try requireEqual(bundle.specID, mainFixtureName, "诊断包里的 spec 标识")
                try require(!bundle.specContentHash.isEmpty, "诊断包里没有 spec 内容哈希")
                try require(bundle.eventCount > 0, "诊断包里没有事件")
                try require(!bundle.stepOutcomes.isEmpty, "诊断包里没有步骤结果")
                try require(bundle.inputs.contains("report"), "诊断包里没有这次运行的输入：" + bundle.inputs)

                let written = try CAODiagnosticsExporter.export(
                    bundle: bundle,
                    runID: runID,
                    to: diagnosticsDirectory
                )
                try require(FileManager.default.fileExists(atPath: written.path), "诊断包没有落盘")
                let text = try String(contentsOf: written, encoding: .utf8)
                try require(!text.isEmpty, "导出的诊断包是空的")
                let parsed = try JSONSerialization.jsonObject(with: Data(text.utf8))
                try require(parsed is [String: Any], "导出的诊断包不是 JSON 对象")
                let object = (parsed as? [String: Any]) ?? [:]
                try requireEqual(object["spec_id"] as? String ?? "", mainFixtureName, "导出文件里的 spec 标识")
                print("      · 诊断包已导出 " + written.path + "（" + String(text.count) + " 字，"
                    + String(bundle.eventCount) + " 条事件，" + String(bundle.stepOutcomes.count) + " 个步骤结果）")
            }
        } else {
            runner.skip("能导出诊断包", "没有真跑出来的运行")
        }

        // 验收标准 3：能查看产物。
        if !mainRunIDs.isEmpty {
            runner.check("能查看产物") {
                let runID = mainRunIDs[0]
                let refs = try artifactsClient.fetchArtifacts(runID: runID)
                try require(!refs.isEmpty, "产物清单是空的")
                let report = refs.first { $0.input == "report" }
                try require(report != nil, "产物清单里没有 report 输入")
                try require(report?.available == true, "产物 report 现在读不到")
                let expected = try Data(contentsOf: reportFile)
                try requireEqual(report?.size ?? -1, expected.count, "产物大小")

                let artifact = try artifactsClient.fetchArtifact(runID: runID, input: "report")
                try requireEqual(artifact.input, "report", "读到的产物输入名")
                try requireEqual(artifact.size, expected.count, "读到的产物大小")
                try require(artifact.content.contains("真实报告正文"), "读到的产物正文不对：" + artifact.content)
                print("      · 产物 report 可读（" + String(artifact.content.count) + " 字，路径 " + artifact.path + "）")
            }
        } else {
            runner.skip("能查看产物", "没有真跑出来的运行")
        }
    }

    /// 轮询运行列表，等某个运行结束（不再 running）。
    private static func waitForRunFinished(
        runID: String,
        listClient: CAOWorkflowListClient,
        timeout: TimeInterval
    ) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let runs = try listClient.fetchRuns(limit: 50)
            if let row = runs.first(where: { $0.runID == runID }) {
                if row.isFinished {
                    print("      · 运行 " + runID + " 已结束（状态 " + row.stateDisplayName + "）")
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return false
    }

    /// 把错误翻成人话。
    private static func describe(_ error: Error) -> String {
        if let caoError = error as? CAOError { return caoError.description }
        if let operationError = error as? OperationError { return operationError.description }
        return String(describing: error)
    }
}

