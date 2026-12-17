import Foundation

/// 检查入口：一条条跑公开接口上的行为检查，最后汇总退出码。
@main
struct MuseLoopChecksMain {
    static func main() {
        let arguments = Set(CommandLine.arguments.dropFirst())
        if arguments.contains("--baseline") {
            exit(runBaseline())
        }
        let runner = CheckRunner()
        BrandPaletteChecks.run(runner)
        AppPackagingChecks.run(runner)
        // 票 #3 的 daemon 检查与票 #5 的日志检查都要保留：两边都是真实行为检查。
        DaemonChecks.run(runner)
        LoggingChecks.run(runner)
        GuardrailChecks.run(runner)
        exit(runner.report())
    }

    /// 只跑行为基线：连真实 cao-server 与 hc，有红的就返回非零。
    private static func runBaseline() -> Int32 {
        var failed = 0
        for outcome in LiveBaseline.run() {
            switch outcome.status {
            case .pass:
                print("PASS  " + outcome.name + "：" + outcome.detail)
            case .skip:
                print("SKIP  @requires-live " + outcome.name + "：" + outcome.detail)
            case .fail:
                failed += 1
                print("FAIL  " + outcome.name + "：" + outcome.detail)
            }
        }
        return failed == 0 ? 0 : 1
    }
}
