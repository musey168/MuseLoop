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
        if arguments.contains("--split-workspace") {
            // 只跑分屏工作区的检查（票 #15）。
            SplitWorkspaceChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--output-viewer") {
            // 只跑输出查看器的检查（票 #16）。
            OutputViewerChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--cao-tui") {
            // 只跑内置终端里 CAO 终端界面的检查（票 #42）。
            CAOTUIChecks.run(runner)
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
        if arguments.contains("--exec-file") {
            // 只跑执行命令与文件读写检查（票 #46）。
            ExecFileChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--design-foundation") {
            // 只跑设计底座（票 #56）的检查：主题系统、共享组件、离屏渲染。
            DesignFoundationChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--guard-cases") {
            // 只跑拦事故用例与静默失败专项的检查（票 #48）。
            GuardCaseChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--silent-failure-51a") {
            // 只跑票 #51 静默失败专项的第 1、3 条（自动配置不许填假账号；env list 解析不许把提示行当变量）。
            SilentFailure51aChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--terminal-map") {
            // 只跑终端映射的检查（票 #44）。
            TerminalMapChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--silent-failure-51b") {
            // 只跑票 #51 静默失败专项的第 2、4、5、6 条。
            SilentFailure51bChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--terminal-perf") {
            // 只跑终端流性能基线（票 #17）。
            TerminalPerfChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--templates-keep") {
            // 只跑 hc 模板与 keep 的检查（票 #47）。
            TemplatesKeepChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--startup-perf") {
            // 只跑启动耗时与常驻内存基线（票 #8）。
            StartupPerfChecks.run(runner)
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
        if arguments.contains("--system-ops") {
            // 只跑系统页的信息、关停、初始化、更新、fleet 与 shell 编排检查（票 #41）。
            SystemOpsChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--session-list") {
            // 只跑 session 与 terminal 列表的检查。
            SessionListChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--session-delete") {
            // 只跑删除 CAO session 与改单个 agent 描述的检查（B8）。
            SessionDeleteChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--profile-list") {
            // 只跑 profile 列表、模板安装与新建的检查（票 #23）。
            ProfileChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--settings") {
            // 只跑设置页的检查（票 #37）：三类目录的读写与错误提示。
            SettingsChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--profile-edit") {
            // 只跑 profile 编辑、参数与校验的检查（票 #24）。
            ProfileEditChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--profile-lifecycle") {
            // 只跑 profile 克隆/导出/导入/删除、schema 表单与过滤的检查（票 #52）。
            ProfileLifecycleChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--plan-approval") {
            // 只跑计划审批的检查（票 #33）。
            PlanApprovalChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--fleet") {
            // 只跑 fleet 概况与 worker 列表的检查（票 #11）。
            FleetChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--workflows") {
            // 只跑 workflow 列表、启动运行与删除的检查。
            WorkflowListChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--plugins") {
            // 只跑插件列表、校验与删除的检查（票 #36）。
            PluginChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--workflow-editor") {
            // 只跑 workflow 编辑器的检查（票 #34）。
            WorkflowEditorChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--workflow-flow") {
            // 只跑 workflow 流程图的检查（包 07 / B14）。
            WorkflowFlowChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--memory") {
            // 只跑 memory 列表、搜索与导出的检查（票 #25）。
            MemoryChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--compare-diagnostics") {
            // 只跑运行对比、诊断包导出与产物查看的检查（票 #32）。
            WorkflowCompareDiagnosticsChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--run-detail") {
            // 只跑运行详情（步骤状态、输出、失败原因）的检查。
            WorkflowRunDetailChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--run-control") {
            // 只跑运行结果面板、取消与恢复的检查（B9）。
            WorkflowRunControlChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--step-terminal") {
            // 只跑步骤终端（实时画面、与主终端一致、结束后状态）的检查。
            StepTerminalChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--event-timeline") {
            // 只跑事件流与时间线（顺序、缺口、与真实运行一致）的检查（票 #30）。
            WorkflowEventTimelineChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--replay") {
            // 只跑回放与拖动条（顺序、定位、与实时数据一致）的检查（票 #31）。
            WorkflowReplayChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--flows") {
            // 只跑 flow 列表、启用、停用与立即运行的检查（票 #35）。
            FlowListChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--flow-create-delete") {
            // 只跑 flow 的新建、删除、cron 预设与过滤的检查（票 #52 的 B4 与 B11）。
            FlowCreateDeleteChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--workflow-input-form") {
            // 只跑 workflow 启动输入表单的检查（票 #52 的 B10）。
            WorkflowInputFormChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--memory-graph") {
            // 只跑 memory 关系图的检查（票 #26）。
            MemoryGraphChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--memory-manage") {
            // 只跑 memory 删除、redact 开关与 Obsidian 导出的检查（票 B5）。
            MemoryManageChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--synced-terminal") {
            // 只跑事件选中联动步骤终端的检查（票 B13）。
            SyncedTerminalPaneChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--new-session") {
            // 只跑新建 CAO session 的检查。
            NewSessionChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--notification") {
            // 只跑通知的检查（票 #22）。
            NotificationChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--app-lifecycle") {
            // 只跑菜单栏常驻与窗口生命周期的检查（票 #21）。
            AppLifecycleChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--state-cue") {
            // 只跑状态三通道的检查（票 #52 B6）。
            StateCueChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--crash-guard") {
            // 只跑 App 级崩溃兜底的检查（票 #52 B7）。
            CrashGuardChecks.run(runner)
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
        if arguments.contains("--prompt-presets") {
            // 只跑提示词预设的检查（票 #38）。
            PromptPresetChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--health-card") {
            // 只跑系统页 health 面板的检查（票 #52 B1）。
            HealthCardChecks.run(runner)
            exit(runner.report())
        }
        if arguments.contains("--ui-presets") {
            // 只跑站点只读预设的检查（票 #52 B12）。
            UIPresetsChecks.run(runner)
            exit(runner.report())
        }
        // 票 #56：设计底座（主题系统 + 共享组件 + 离屏渲染入口）。
        DesignFoundationChecks.run(runner)
        BrandPaletteChecks.run(runner)
        AppPackagingChecks.run(runner)
        // 票 #3 的 daemon 检查与票 #5 的日志检查都要保留：两边都是真实行为检查。
        DaemonChecks.run(runner)
        LoggingChecks.run(runner)
        GuardrailChecks.run(runner)
        CAOClientChecks.run(runner)
        SessionListChecks.run(runner)
        // B8 的删除 session 与改 agent 描述检查也是真实行为检查，一并保留。
        SessionDeleteChecks.run(runner)
        // 票 #18 的新建 session 检查也要保留。
        // 票 #27 的 workflow 列表、启动运行与删除检查也要保留。
        NewSessionChecks.run(runner)
        WorkflowListChecks.run(runner)
        // 票 #36 的插件管理检查也是真实行为检查，一并保留。
        PluginChecks.run(runner)
        // 票 #33 的计划审批检查（真实 cao-server，真批准与真拒绝）。
        PlanApprovalChecks.run(runner)
        // 票 #28 的运行详情检查也要保留。
        WorkflowRunDetailChecks.run(runner)
        // B9 的运行结果面板、取消与恢复检查也是真实行为检查，一并保留。
        WorkflowRunControlChecks.run(runner)
        // 票 #32 的运行对比、诊断包导出与产物检查也要保留。
        WorkflowCompareDiagnosticsChecks.run(runner)
        // 票 #29 的步骤终端检查也要保留。
        StepTerminalChecks.run(runner)
        // 票 #30 的事件流与时间线检查也要保留。
        WorkflowEventTimelineChecks.run(runner)
        // 票 #31 的回放与拖动条检查也是真实行为检查，一并保留。
        WorkflowReplayChecks.run(runner)
        // 票 #35 的 flow 列表、启用、停用与立即运行检查也是真实行为检查，一并保留。
        FlowListChecks.run(runner)
        // 票 #52 的 B4 与 B11：flow 的新建、删除、cron 预设与过滤检查。
        FlowCreateDeleteChecks.run(runner)
        // 票 #52 的 B10：workflow 启动输入表单的检查。
        WorkflowInputFormChecks.run(runner)
        // 票 #34 的 workflow 编辑器检查（真实 cao-server，真读 spec、真校验、真保存、真跑）。
        WorkflowEditorChecks.run(runner)
        // 包 07（B14）的 workflow 流程图检查（真实 cao-server，真跑多步骤 workflow）。
        WorkflowFlowChecks.run(runner)
        // 票 #43 的 herdr-core 客户端检查也是真实行为检查，一并保留。
        HCClientChecks.run(runner)
        // 票 #45 的 machine 管理检查（真实 hc，不 mock）。
        MachineChecks.run(runner)
        // 票 #46 的执行命令与文件读写检查（真实 hc，不 mock）。
        ExecFileChecks.run(runner)
        // 票 #44 的终端映射检查也是真实行为检查，一并保留。
        TerminalMapChecks.run(runner)
        // 票 #51 第 2、4、5、6 条：静默失败专项（非法 UTF-8 提示、孤儿终端、HTTP 并发、帧的记账）。
        SilentFailure51bChecks.run(runner)
        // 票 #47 的模板与 keep 检查也是真实行为检查，一并保留。
        TemplatesKeepChecks.run(runner)
        CodexLoginChecks.run(runner)
        // 票 #39：命令行子进程层与系统页框架检查。
        CLIChecks.run(runner)
        // 票 #40：系统页的环境变量、配置与本地启动决定检查（真跑 cao 命令行）。
        SystemSettingsChecks.run(runner)
        // 票 #41：系统页的信息、运维、fleet 与 shell 编排检查（真跑 cao 命令行）。
        SystemOpsChecks.run(runner)
        // 票 #23：profile 列表、模板安装与新建的检查。
        ProfileChecks.run(runner)
        // 票 #24：profile 编辑、参数与校验的检查。
        ProfileEditChecks.run(runner)
        // 票 #52：profile 克隆/导出/导入/删除、schema 表单与过滤的检查。
        ProfileLifecycleChecks.run(runner)
        // 票 #7：终端渲染实测检查与依赖清单检查。
        TerminalRenderChecks.run(runner)
        DependencyInventoryChecks.run(runner)
        // 票 #37：设置页的检查（真实 cao-server 与真实 settings.json）。
        SettingsChecks.run(runner)
        // 票 #25：memory 列表、搜索与导出的检查。
        MemoryChecks.run(runner)
        // 票 #26：memory 关系图的检查。
        MemoryGraphChecks.run(runner)
        // 票 B5：memory 删除、redact 开关与 Obsidian 导出的检查。
        MemoryManageChecks.run(runner)
        // 票 B13：事件选中联动步骤终端的检查。
        SyncedTerminalPaneChecks.run(runner)
        // 票 #12：终端实时画面的检查（渲染与真实链路都是真跑）。
        TerminalViewChecks.run(runner)
        // 票 #21：菜单栏常驻与窗口生命周期的检查。
        AppLifecycleChecks.run(runner)
        // 票 #22：通知的检查（状态变化触发、去重、跳回会话）。
        NotificationChecks.run(runner)
        // 票 #13：终端输入与尺寸的检查（真 agent、真服务端）。
        TerminalInputChecks.run(runner)
        // 票 #19：给 conductor 发任务的检查（真 conductor、真 worker）。
        TaskDeliveryChecks.run(runner)
        // 票 #20：收件箱与回执的检查（真 cao-server、真 inbox 消息）。
        InboxChecks.run(runner)
        // 票 #14：断线重连与静默失败防护的检查（真终端、真 agent）。
        TerminalReconnectChecks.run(runner)
        // 票 #11：fleet 概况与 worker 列表的检查（真 cao-server）。
        FleetChecks.run(runner)
        // 票 #17：终端流性能基线（真终端、真渲染器、真延迟与内存数字）。
        TerminalPerfChecks.run(runner)
        // 票 #38：提示词预设的检查（真 App 状态文件、真预设存取）。
        PromptPresetChecks.run(runner)
        // 票 #52 B1：系统页 health 面板的检查（真 cao-server、真没人听的端口）。
        HealthCardChecks.run(runner)
        // 票 #52 B12：站点只读预设的检查（真 ui-presets.json、真 cao-server）。
        UIPresetsChecks.run(runner)
        // 票 #15：分屏工作区的检查（真 session、真终端、真画面）。
        SplitWorkspaceChecks.run(runner)
        // 票 #16：输出查看器的检查（真 cao-server、真终端、真 herdr-core）。
        OutputViewerChecks.run(runner)
        // 票 #8：启动耗时与常驻内存基线（真拉起打包好的 App 量数字）。
        StartupPerfChecks.run(runner)
        // 票 #42：内置终端里 CAO 终端界面的检查（真 cao tui、真伪终端）。
        CAOTUIChecks.run(runner)
        // 票 #48：拦事故用例（五个最容易悄悄算错的角落）。
        GuardCaseChecks.run(runner)
        // 票 #51 第 1、3 条：自动配置不许填假账号；env list 解析不许把提示行当变量。
        SilentFailure51aChecks.run(runner)
        // 票 #52 B6：状态语义三通道（图标 + 文案 + 朗读短语）的检查。
        StateCueChecks.run(runner)
        // 票 #52 B7：App 级崩溃兜底与崩溃日志落盘的检查。
        CrashGuardChecks.run(runner)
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
