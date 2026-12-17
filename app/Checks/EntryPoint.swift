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
        if arguments.contains("--cao-client") {
            // 只跑 CAO 客户端检查：验收时不用等整套护栏。
            CAOClientChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--terminal-view") {
            // 只跑终端实时画面的检查。
            TerminalViewChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--terminal-input") {
            // 只跑终端输入与尺寸的检查（票 #13）。
            TerminalInputChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--terminal-reconnect") {
            // 只跑断线重连与静默失败防护的检查（票 #14）。
            TerminalReconnectChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--hc-client") {
            // 只跑 herdr-core 客户端检查（票 #43）。
            HCClientChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--machines") {
            // 只跑 machine 管理检查（票 #45）。
            MachineChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--terminal-map") {
            // 只跑终端映射的检查（票 #44）。
            TerminalMapChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--terminal-render") {
            // 只跑终端渲染的实测检查：验收时不用等整套护栏。
            TerminalRenderChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--dependencies") {
            // 只跑依赖清单检查。
            DependencyInventoryChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--cli-layer") {
            // 只跑命令行子进程层与系统页框架的检查。
            CLIChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--system-settings") {
            // 只跑系统页的环境变量、配置与本地启动决定检查（票 #40）。
            SystemSettingsChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--session-list") {
            // 只跑 session 与 terminal 列表的检查。
            SessionListChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--profile-list") {
            // 只跑 profile 列表、模板安装与新建的检查（票 #23）。
            ProfileChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--plan-approval") {
            // 只跑计划审批的检查（票 #33）。
            PlanApprovalChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--workflows") {
            // 只跑 workflow 列表、启动运行与删除的检查。
            WorkflowListChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--workflow-editor") {
            // 只跑 workflow 编辑器的检查（票 #34）。
            WorkflowEditorChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--memory") {
            // 只跑 memory 列表、搜索与导出的检查（票 #25）。
            MemoryChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--memory-graph") {
            // 只跑 memory 关系图的检查（票 #26）。
            MemoryGraphChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--new-session") {
            // 只跑新建 CAO session 的检查。
            NewSessionChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--app-lifecycle") {
            // 只跑菜单栏常驻与窗口生命周期的检查（票 #21）。
            AppLifecycleChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--inbox") {
            // 只跑收件箱与回执的检查（票 #20）。
            InboxChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--task-delivery") {
            // 只跑「给 conductor 发任务」的检查（票 #19）。
            TaskDeliveryChecks.run(runner)
            exit(runner.report())
        }
        BrandPaletteChecks.run(runner)
        AppPackagingChecks.run(runner)
        // 票 #3 的 daemon 检查与票 #5 的日志检查都要保留：两边都是真实行为检查。
        DaemonChecks.run(runner)
        LoggingChecks.run(runner)
        GuardrailChecks.run(runner)
        CAOClientChecks.run(runner)
        SessionListChecks.run(runner)
        // 票 #18 的新建 session 检查也要保留。
        // 票 #27 的 workflow 列表、启动运行与删除检查也要保留。
        NewSessionChecks.run(runner)
        WorkflowListChecks.run(runner)
        // 票 #33 的计划审批检查（真实 cao-server，真批准与真拒绝）。
        PlanApprovalChecks.run(runner)
        // 票 #34 的 workflow 编辑器检查（真实 cao-server，真读 spec、真校验、真保存、真跑）。
        WorkflowEditorChecks.run(runner)
        // 票 #43 的 herdr-core 客户端检查也是真实行为检查，一并保留。
        HCClientChecks.run(runner)
        // 票 #45 的 machine 管理检查（真实 hc，不 mock）。
        MachineChecks.run(runner)
        // 票 #44 的终端映射检查也是真实行为检查，一并保留。
        TerminalMapChecks.run(runner)
        CodexLoginChecks.run(runner)
        // 票 #39：命令行子进程层与系统页框架检查。
        CLIChecks.run(runner)
        // 票 #40：系统页的环境变量、配置与本地启动决定检查（真跑 cao 命令行）。
        SystemSettingsChecks.run(runner)
        // 票 #23：profile 列表、模板安装与新建的检查。
        ProfileChecks.run(runner)
        // 票 #7：终端渲染实测检查与依赖清单检查。
        TerminalRenderChecks.run(runner)
        DependencyInventoryChecks.run(runner)
        // 票 #25：memory 列表、搜索与导出的检查。
        MemoryChecks.run(runner)
        // 票 #26：memory 关系图的检查。
        MemoryGraphChecks.run(runner)
        // 票 #12：终端实时画面的检查（渲染与真实链路都是真跑）。
        TerminalViewChecks.run(runner)
        // 票 #21：菜单栏常驻与窗口生命周期的检查。
        AppLifecycleChecks.run(runner)
        // 票 #13：终端输入与尺寸的检查（真 agent、真服务端）。
        TerminalInputChecks.run(runner)
        // 票 #19：给 conductor 发任务的检查（真 conductor、真 worker）。
        TaskDeliveryChecks.run(runner)
        // 票 #20：收件箱与回执的检查（真 cao-server、真 inbox 消息）。
        InboxChecks.run(runner)
        // 票 #14：断线重连与静默失败防护的检查（真终端、真 agent）。
        TerminalReconnectChecks.run(runner)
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
