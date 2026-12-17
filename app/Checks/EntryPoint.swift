import Foundation

/// 检查入口：一条条跑公开接口上的行为检查，最后汇总退出码。
@main
struct MuseLoopChecksMain {
    static func main() {
        let runner = CheckRunner()
        BrandPaletteChecks.run(runner)
        AppPackagingChecks.run(runner)
        CodexLoginChecks.run(runner)
        exit(runner.report())
    }
}
