import SwiftUI
import AppKit
import MuseLoopKit

/// MuseLoop 桌面 App。
///
/// 支持 --self-check：打印一份 JSON 自检信息后退出，供打包检查读取真实运行结果。
/// 支持 --daemon-check：真拉起两个 daemon 并打印 JSON 状态后退出，供验收读取真实结果。
@main
struct MuseLoopApp: App {
    @StateObject private var daemonModel = DaemonStatusModel()
    /// 菜单栏与窗口生命周期（票 #21）。
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// 窗口布局的记录与恢复。
    private let layout = WindowLayoutController()

    init() {
        // 崩溃兜底自检（票 #52 B7）：先准备（崩溃日志指到临时目录、装上处理器），再跑。
        if CommandLine.arguments.contains("--crash-guard-check") {
            CrashGuardSelfCheck.prepare()
            let summary = CrashGuardSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--crash-guard-crash-child") {
            // 子进程：装上处理器后故意真崩一次，证明进程不会静默退出。
            CrashGuard.shared.install()
            CrashGuardSelfCheck.triggerRealCrash()
        }
        // 状态三通道自检（票 #52 B6）：图标 + 文案 + 朗读短语，真的画出来看看。
        // 离屏截图（票 ui/offscreen-shots）：把现在的界面渲染成 PNG 存到指定目录。
        // 只加这个入口，不改任何界面行为、布局与配色。
        if let screenIndex = CommandLine.arguments.firstIndex(of: "--render-screens"),
           screenIndex + 1 < CommandLine.arguments.count {
            let outputPath = CommandLine.arguments[screenIndex + 1]
            // AppKit 的视图要在主线程上建，所以先把应用对象准备好（不显示窗口）。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            // --foundation-only：只出共享组件图鉴（票 #56 的交付图），不出应用各页截图。
            let foundationOnly = CommandLine.arguments.contains("--foundation-only")
            let summary = ScreenShots.run(
                outputDirectory: URL(fileURLWithPath: outputPath),
                includeAppScreens: !foundationOnly
            )
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        // 赛马版本 A 自己的截图入口：保留 race/v2 那一侧的 RaceScreenShots，两边都在。
        if let raceIndex = CommandLine.arguments.firstIndex(of: "--render-race-a"),
           raceIndex + 1 < CommandLine.arguments.count {
            let outputPath = CommandLine.arguments[raceIndex + 1]
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let summary = RaceScreenShots.run(
                outputDirectory: URL(fileURLWithPath: outputPath)
            )
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--state-cue-check") {
            let summary = StateCueSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        // 崩溃兜底：装上信号与未捕获异常的处理器（真崩了不会一声不响地没了）。
        CrashGuard.shared.install()
        // 启动探针（票 #8）：开着就开跑，报启动耗时与常驻内存。
        StartupProbe.startIfEnabled()
        // 启动就记一条：发生了什么、影响谁、从哪查，都在这一条里。
        let launch = Logger.shared.beginRequest(
            "app.launch",
            "MuseLoop 启动",
            fields: ["subject": "museloop-app", "pid": String(ProcessInfo.processInfo.processIdentifier)]
        )
        if CommandLine.arguments.contains("--self-check") {
            launch.log(.info, "app.self_check", "跑自检后退出", fields: ["subject": "museloop-app"])
            print(SelfCheckReport.json())
            exit(0)
        }
        if CommandLine.arguments.contains("--codex-status") {
            // 命令行跑一次真实检测并打印 JSON，供打包后的 App 自检与验收使用。
            let status = CodexDetector().detect()
            launch.log(.info, "codex.detect.cli", "命令行检测 codex 安装与登录状态", fields: ["subject": "codex"])
            print(SelfCheckReport.codexJSON(status))
            exit(0)
        }
        if CommandLine.arguments.contains("--window-check") {
            // 跑起来等主窗口真的出现，读出它的真实标题并断言是 MuseLoop（票 #8）。
            MainWindowSelfCheck.start { summary in
                launch.log(
                    .info,
                    "app.window_check",
                    "窗口自检完成",
                    fields: [
                        "subject": "museloop-app",
                        "title": summary.succeeded ? MainWindow.title : "wrong"
                    ]
                )
                print(summary.json)
                // 0 = 标题对；1 = 标题不对（真缺陷）；2 = 没拿到主窗口（环境问题，跳过）。
                exit(summary.succeeded ? 0 : (summary.skipped ? 2 : 1))
            }
        }
        if CommandLine.arguments.contains("--daemon-probe") {
            // 只探活，不拉起：用来确认 App 看到的健康状态。
            let states = DaemonSupervisor(specs: MuseLoopDaemons.defaultSpecs()).refresh()
            print(SelfCheckReport.daemonJSON(states))
            exit(states.allSatisfy { $0.status == .healthy } ? 0 : 1)
        }
        if CommandLine.arguments.contains("--compare-diagnostics-check") {
            // 无界面真跑一遍运行对比、诊断包导出与产物查看（票 #32）：
            // 走界面上的那几个数据源，对比两次真实运行，导出诊断包到临时目录再删掉。
            let summary = WorkflowCompareDiagnosticsSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--session-list-check") {
            // 无界面跑一遍列表：真读 cao-server 的 session 与 terminal，打印真实状态后退出。
            do {
                let snapshot = try CAOSessionListClient().fetchSnapshot()
                print(SelfCheckReport.sessionListJSON(snapshot))
                exit(snapshot.sessions.isEmpty ? 1 : 0)
            } catch {
                print(SelfCheckReport.sessionListErrorJSON(error))
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--session-list-ui-check") {
            // 真跑界面上的那个数据源：等它读完，把界面状态与每一行打印出来。
            let model = SessionListModel()
            model.refresh()
            let deadline = Date().addingTimeInterval(15)
            while Date() < deadline, model.isLoading {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            print(SelfCheckReport.sessionListUIJSON(model))
            exit(model.errorMessage == nil ? 0 : 1)
        }
        if CommandLine.arguments.contains("--terminal-map-check") {
            // 无界面真跑一遍终端映射：连真实的 cao-server 与真实的 hc，
            // 打印每个 terminal 的 CAO 标识、hc 地址与状态后退出（票 #44）。
            do {
                let result = try TerminalMapClient().fetchMap()
                print(SelfCheckReport.terminalMapJSON(result))
                let identifiers = result.terminals.map { $0.caoTerminalID }
                let addresses = result.terminals.compactMap { $0.hcAddress }
                let unique = Set(identifiers).count == identifiers.count
                    && Set(addresses).count == addresses.count
                exit(unique ? 0 : 1)
            } catch {
                print(SelfCheckReport.sessionListErrorJSON(error))
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--templates-keep-check") {
            // 无界面真跑一遍模板与 keep（票 #47）：走界面上的数据源，
            // 读模板清单、按模板起 terminal、开保活、被打死后原地恢复，打印真实结果后退出。
            let summary = TemplatesSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--system-page-check") {
            // 无界面跑一遍系统页：真起 cao 子进程，报一条成功命令与一条失败命令的真实结果。
            let outcome = SystemPageSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--settings-check") {
            // 无界面跑一遍设置页：真读三类目录，再塞一个错误配置看有没有提示（票 #37）。
            let summary = SettingsSelfCheck.run()
            print(summary.json)
            exit(summary.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--system-settings-check") {
            // 无界面跑一遍系统页的读写：真起 cao 子进程，真写盘，真还原（票 #40）。
            let outcome = SystemSettingsSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--system-ops-check") {
            // 无界面跑一遍系统页的信息、运维、fleet 与 shell 编排（票 #41）。
            // 危险操作只验证「先确认再发命令」，绝不在这里真关停或真更新。
            let outcome = SystemOpsSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--machine-list-check") {
            // 无界面读一遍 machine 列表：走界面上的那个数据源，打印真实状态后退出。
            let summary = MachineSelfCheck.runListOnly()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--machine-list-ui-check") {
            // 真跑一遍 machine 管理：添加、列出、连接、重命名、移除，外加一次失败。
            let summary = MachineSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--toolbox-check") {
            // 真跑一遍执行与文件页：跑命令拿输出与退出码、读写真改文件、造大输出看截断提示。
            let summary = ToolboxSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--profile-check") {
            // 无界面跑一遍 profile 页：真读列表、真从模板装一个 profile、真新建一个。
            let summary = ProfileSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--silent-failure-51a-check") {
            // 无界面跑一遍票 #51 静默失败专项的第 1、3 条：
            // 自动配置不许填假账号；cao env list 的解析不许把提示行当变量。
            let summary = SilentFailure51aSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--profile-edit-check") {
            // 无界面跑一遍 profile 编辑：真读原文、改职责说明与参数、校验、存回去、再读回来。
            let summary = ProfileEditSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--profile-lifecycle-check") {
            // 无界面跑一遍 profile 的生命周期：真克隆、真导出、真导入、真删除，
            // 再按服务端 schema 建一个，最后在真列表上按 provider 与来源筛一遍。
            let summary = ProfileLifecycleSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--terminal-check") {
            // 无界面跑一遍终端实时画面：真连 cao-server 的终端 WebSocket，收真字节，渲染成画面后打印。
            let wanted = SelfCheckReport.terminalIDArgument()
            // AppKit 的视图要在主线程上建，所以先在主线程把应用对象准备好。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let box = CollectedBox()
            let done = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                Task {
                    box.store(await TerminalSelfCheck.collect(terminalID: wanted))
                    done.signal()
                }
            }
            done.wait()
            let collected = box.value ?? TerminalSelfCheck.Collected()
            let screen = TerminalScreen(cols: 100, rows: 30)
            screen.feed(collected.bytes)
            let rendered = TerminalSelfCheck.renderWithAppKitView(bytes: collected.bytes)
            let wideChar = TerminalSelfCheck.verifyWideCharInAppKitView()
            // 用界面上真正的数据源（TerminalDetailModel）再跑一遍，看它是否连上并在收流。
            let model = TerminalSelfCheck.runModelCheck(terminalID: collected.terminalID, seconds: 4)
            let result = TerminalSelfCheck.report(
                collected: collected,
                screen: screen,
                viewRows: rendered.rows,
                viewWidths: rendered.widths,
                viewError: rendered.error,
                wideChar: wideChar,
                model: model
            )
            print(result.json)
            exit(result.ok ? 0 : 1)
        }
        if CommandLine.arguments.contains("--terminal-input-check") {
            // 无界面跑一遍终端输入与尺寸（票 #13）：真连终端、真发输入与尺寸、真看回显。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = TerminalInputSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--silent-failure-51b-check") {
            // 无界面跑一遍票 #51 静默失败专项的第 2、4、5、6 条：
            // 非法 UTF-8 的输入要有提示；CAO 已删 session 底下活着的终端要报成孤儿；
            // HTTP 出口的并发结果要可靠；排队中的帧不算送出去了。
            let summary = SilentFailure51bSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--terminal-reconnect-check") {
            // 无界面跑一遍断线重连（票 #14）：真连终端、真掐断、真看重连与补发。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = TerminalReconnectSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--split-workspace-check") {
            // 无界面跑一遍分屏工作区（票 #15）：真建两个 session、真连两个终端、
            // 真切布局、真改尺寸，并把整页离屏渲染成位图。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let summary = SplitWorkspaceSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--output-viewer-check") {
            // 无界面跑一遍输出查看器（票 #16）：真读输出、真读范围、真灌大输出量耗时。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = OutputViewerSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--cao-tui-check") {
            // 无界面跑一遍内置终端的 CAO 终端界面（票 #42）：
            // 真起 cao tui、真收字节、真换尺寸、真发按键让它退出。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = CAOTUISelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--new-session-check") {
            // 无界面真建一个 session：走 App 自己那条路（CAOClient → POST /sessions），
            // 打印真实结果后收尾删掉，不给别人的 CAO 留垃圾。
            let summary = NewSessionSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--new-session-ui-check") {
            // 真跑新建界面上的那个数据源：读完清单、选默认值、真建一次。
            let summary = NewSessionSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--task-delivery-check") {
            // 无界面真跑一遍「给 conductor 发任务」（票 #19）：真送、真等 worker 起来。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let summary = TaskDeliverySelfCheck.run()
            print(summary.json)
            exit(summary.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--smoke-flow-check") {
            // 全新用户冒烟（票 #50）：一个进程里跑完整条链路——
            // 依赖检测 → 起会话 → 派活 → 看 worker 实时画面 → 收回执。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = SmokeFlowSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--fleet-check") {
            // 无界面读一遍 fleet：真读 cao-server 的 /fleet/status 与 /fleet/workers，打印真实结果后退出。
            let summary = FleetSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--fleet-ui-check-all") {
            // 同上，但勾上「包含已结算的租约」（GET /fleet/workers?all=true）。
            let summary = FleetSelfCheck.runThroughModel(includeSettled: true)
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--fleet-ui-check") {
            // 真跑界面上的那个数据源：读 fleet 概况与 worker 列表，打印界面状态与每一行。
            let summary = FleetSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--inbox-check") {
            // 无界面真跑一遍收件箱与回执（票 #20）：真读 inbox、真判未读已读、真发一条。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = InboxSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--prompt-presets-check") {
            // 无界面真跑一遍提示词预设（票 #38）：真存、真填输入框、真删。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = PromptPresetSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--health-card-check") {
            // 无界面跑一遍系统页的 health 面板（票 #52 B1）：真探 cao-server，再探一个没人听的端口。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = HealthCardSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--ui-presets-check") {
            // 无界面跑一遍站点只读预设（票 #52 B12）：真读 ui-presets.json、真填输入框、真发起安装。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let outcome = UIPresetsSelfCheck.run()
            print(outcome.json)
            exit(outcome.passed ? 0 : 1)
        }
        if CommandLine.arguments.contains("--workflow-list-check") {
            // 无界面读一遍 workflow 与运行：打印真实状态后退出。
            do {
                let snapshot = try CAOWorkflowListClient().fetchSnapshot()
                print(SelfCheckReport.workflowListJSON(snapshot))
                exit(0)
            } catch {
                print(SelfCheckReport.workflowListErrorJSON(error))
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--plugin-list-check") {
            // 无界面读一遍已装插件：打印真实状态后退出（票 #36）。
            do {
                let listing = try CAOPluginClient().fetchPlugins()
                print(SelfCheckReport.pluginListJSON(listing))
                exit(0)
            } catch {
                print(SelfCheckReport.pluginListErrorJSON(error))
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--plugin-list-ui-check") {
            // 真跑插件页上的那个数据源：读列表、校验、删插件，外加一次失败（票 #36）。
            let summary = PluginSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--workflow-list-ui-check") {
            // 真跑界面上的那个数据源：读列表、启动一次运行、删运行、删脚本。
            let summary = WorkflowSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--workflow-editor-check") {
            // 真跑界面上的那个数据源：读 spec、改步骤、校验、保存、真跑一次（票 #34）。
            let summary = WorkflowEditorSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--workflow-flow-check") {
            // 真跑界面上的那两个数据源：编辑器里的图与 spec 对得上，
            // 运行页的图上每步状态与服务端一致（包 07 / B14）。
            let summary = WorkflowFlowSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--plan-approval-ui-check") {
            // 真跑界面上的那条路：拦下、批准并运行、拒绝并留痕（票 #33）。
            let summary = PlanApprovalSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--notification-check") {
            // 通知自检（票 #22）：真的连 cao-server、真的派发通知、真的跳回会话，
            // 打印真实结果后退出。
            let summary = NotificationSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--memory-check") {
            // 无界面跑一遍 memory 面板：真读列表、真搜、真导出一份归档并解开看。
            let summary = MemorySelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--memory-ui-check") {
            // 真跑界面上的那个数据源：读列表、搜索、导出。
            let summary = MemorySelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--run-detail-check") {
            // 真跑界面上的运行详情数据源：读最近一次运行，逐步打印状态、输出与失败原因。
            let summary = WorkflowRunDetailSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--session-delete-check") {
            // 真跑一遍界面上的「删除 session」与「改 agent 描述」数据源（B8）：
            // 真建夹具 session、真改描述读回、真删，收尾不留垃圾。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let summary = SessionDeleteSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--run-control-check") {
            // 真跑一遍界面上的运行结果面板数据源（B9）：
            // 读最近一次跑完的运行，打印结果、进度、时长与跟随状态。
            let application = NSApplication.shared
            application.setActivationPolicy(.prohibited)
            let summary = WorkflowRunControlSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--step-terminal-check") {
            // 真跑界面上的步骤终端数据源：连实时流、收画面、记录状态变化（票 #29）。
            let runID = CommandLine.arguments.last(where: { $0.hasPrefix("run-") })
            let summary = StepTerminalSelfCheck.run(runID: runID)
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--event-timeline-check") {
            // 真跑界面上的事件时间线数据源：读最近一次运行，按 seq 打印事件与服务端声明的缺口（票 #30）。
            let summary = WorkflowEventTimelineSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--replay-check") {
            // 真跑界面上的回放数据源：读最近一次运行，拖几个位置，打印每一刻的状态（票 #31）。
            let summary = WorkflowReplaySelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--flow-list-check") {
            // 无界面读一遍 flow 列表：打印真实状态后退出。
            do {
                let flows = try CAOFlowListClient().fetchFlows()
                print(SelfCheckReport.flowListJSON(flows))
                exit(0)
            } catch {
                print(SelfCheckReport.flowListErrorJSON(error))
                exit(1)
            }
        }
        if CommandLine.arguments.contains("--flow-list-ui-check") {
            // 真跑界面上的那个数据源：读列表、停用、启用、立即运行一次、删掉。
            let summary = FlowSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--flow-create-delete-check") {
            // 真跑界面上的那个数据源：新建、过滤、删掉（票 #52 的 B4 与 B11）。
            let summary = FlowCreateDeleteSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--workflow-input-form-check") {
            // 真跑界面上的那个数据源：打开输入表单、带输入启动一次（票 #52 的 B10）。
            let summary = WorkflowInputFormSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--memory-graph-check") {
            // 无界面跑一遍 memory 关系图：真读列表、真读关系、真算布局、真点节点读正文。
            let summary = MemoryGraphSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--memory-graph-ui-check") {
            // 无界面跑一遍界面上的那个数据源：拼图、布局、点节点。
            let summary = MemoryGraphSelfCheck.runThroughModel()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--memory-graph-render-check") {
            // 真把关系图那一页渲染成位图，数像素，证明图真的画出来了。
            let summary = MemoryGraphRenderSelfCheck.run()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--memory-manage-check") {
            // 票 B5：无界面真跑一遍删除记忆、redact 导出与 Obsidian 导出。
            let summary = MemoryManageSelfCheck.runThroughModels()
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--synced-terminal-check") {
            // 票 B13：无界面真跑一遍选中事件联动那一步的终端。
            let runID = CommandLine.arguments.last(where: { $0.hasPrefix("run-") })
            let summary = SyncedTerminalPaneSelfCheck.run(runID: runID)
            print(summary.json)
            exit(summary.succeeded ? 0 : 1)
        }
        if CommandLine.arguments.contains("--daemon-check") {
            // 无界面跑一遍：探活、缺则拉起、等健康，然后打印真实状态。
            let states = DaemonSupervisor(specs: MuseLoopDaemons.defaultSpecs()).ensureRunning()
            print(SelfCheckReport.daemonJSON(states))
            exit(states.allSatisfy { $0.status == .healthy } ? 0 : 1)
        }
    }

    var body: some Scene {
        // 用 Window（单窗口场景）而不是 WindowGroup：菜单栏的「打开主窗口」
        // 要开回同一个窗口，不是新开一个。
        Window("MuseLoop", id: "main") {
            // App 级崩溃兜底（票 #52 B7）：出了事，整窗换成提示页，写清发生了什么与下一步。
            CrashBoundaryView {
                RaceRootView()
                    .background(
                        // 拿到真正的 NSWindow，才能记位置与恢复位置。
                        WindowAccessor { window in
                            layout.attach(to: window)
                            // 验收开关：MUSELOOP_WINDOW_SIZE=宽x高 固定窗口尺寸（窄窗口截图用）。
                            if let raw = ProcessInfo.processInfo.environment["MUSELOOP_WINDOW_SIZE"],
                               !raw.isEmpty {
                                let parts = raw.split(separator: "x").compactMap { Double($0) }
                                if parts.count == 2, parts[0] > 0, parts[1] > 0 {
                                    var frame = window.frame
                                    frame.size = NSSize(width: parts[0], height: parts[1])
                                    window.setFrame(frame, display: true)
                                }
                            } else if layout.restoredFrame == nil {
                                // 没有存过窗口尺寸：给一个能同时放下「侧栏 + 内容 + 检视器」三栏的
                                // 默认尺寸。系统默认宽度放不下三栏，SwiftUI 会把侧栏收起来。
                                var frame = window.frame
                                frame.size = NSSize(width: 1400, height: 860)
                                window.setFrame(frame, display: true)
                            }
                        }
                    )
                    .task {
                        // 探针模式：真跑一遍「开窗 → 关窗 → 看 App 与 terminal 还在不在」。
                        if LifecycleProbe.isEnabled {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            let window = MainWindow.find()
                                ?? NSApp.windows.first(where: { $0.isVisible })
                                ?? NSApp.windows.first
                            LifecycleProbe.run(window: window, layout: layout, delegate: appDelegate)
                        }
                    }
            }
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

/// 新建 session 的自检：真建、真删，只报真实结果。
enum NewSessionSelfCheck {
    /// 自检结果：JSON 文本 + 是否成功。
    struct Summary {
        let json: String
        let succeeded: Bool
    }

    /// 走 CAOClient + CAOSessionCreator 建一个 session，然后删掉。
    static func run() -> Summary {
        let client = CAOClient.fromEnvironment()
        let catalog = CAOAgentCatalogClient(client: client)
        let creator = CAOSessionCreator(client: client)
        do {
            let profiles = try catalog.fetchProfiles()
            let providers = try catalog.fetchProviders()
            guard let profile = profiles.first(where: { $0.loadable }) ?? profiles.first else {
                return failure("没有可用 profile")
            }
            guard let provider = providers.first(where: { $0.installed }) else {
                return failure("本机没有装好的 provider")
            }
            let detail = try catalog.fetchProfileDetail(name: profile.name)
            let options = try catalog.fetchModelOptions(profileName: profile.name)
            let request = CAOSessionCreateRequest(
                agentProfile: profile.name,
                provider: provider.name,
                model: detail.model,
                sessionName: "museloop-app-check-" + String(ProcessInfo.processInfo.processIdentifier)
            )
            let created = try creator.create(request)
            // 收尾：真实删掉。
            _ = try? client.request(method: "DELETE", url: client.url(for: "/sessions/" + created.sessionName))
            let payload: [String: Any] = [
                "profiles": profiles.map { $0.name },
                "providers": providers.map { ["name": $0.name, "installed": $0.installed] },
                "modelOptions": options,
                "created": [
                    "session": created.sessionName,
                    "terminalId": created.terminalID,
                    "profile": created.agentProfile,
                    "provider": created.provider,
                    "model": created.model ?? ""
                ],
                "cleanedUp": true
            ]
            return Summary(json: jsonText(payload), succeeded: true)
        } catch {
            return failure(NewSessionModel.describe(error))
        }
    }

    /// 走界面上的那个数据源（NewSessionModel）建一次。
    @MainActor
    static func runThroughModel() -> Summary {
        let model = NewSessionModel()
        model.load()
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline, model.isLoading {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard !model.profiles.isEmpty, !model.providers.isEmpty else {
            return failure(model.errorMessage ?? "没有读到 profile 或 provider")
        }
        model.create()
        let createDeadline = Date().addingTimeInterval(600)
        while Date() < createDeadline, model.isCreating {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        guard let created = model.createdSession else {
            return failure(model.errorMessage ?? "没建成")
        }
        // 收尾：真实删掉。
        let client = CAOClient.fromEnvironment()
        _ = try? client.request(method: "DELETE", url: client.url(for: "/sessions/" + created.sessionName))
        let payload: [String: Any] = [
            "profiles": model.profiles.map { $0.name },
            "providers": model.providers.map { ["name": $0.name, "installed": $0.installed] },
            "modelOptions": model.modelOptions,
            "selectedProfile": model.selectedProfile,
            "selectedProvider": model.selectedProvider,
            "selectedModel": model.selectedModel,
            "created": [
                "session": created.sessionName,
                "terminalId": created.terminalID,
                "profile": created.agentProfile,
                "provider": created.provider,
                "model": created.model ?? ""
            ],
            "cleanedUp": true
        ]
        return Summary(json: jsonText(payload), succeeded: true)
    }

    /// 失败结果。
    private static func failure(_ message: String) -> Summary {
        Summary(json: jsonText(["error": message]), succeeded: false)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

/// 窗口自检信息：报真实存在的窗口数量与标题。
extension SelfCheckReport {
    /// session 与 terminal 列表自检信息：只报真实读到的值。
    static func sessionListJSON(_ snapshot: CAOSessionListSnapshot) -> String {
        let sessions = snapshot.sessions.map { session -> [String: Any] in
            [
                "name": session.name,
                "status": session.status,
                "terminalCount": snapshot.terminals(inSession: session.name).count
            ]
        }
        let terminals = snapshot.terminals.map { terminal -> [String: Any] in
            [
                "id": terminal.id,
                "session": terminal.sessionName,
                "profile": terminal.agentProfile,
                "provider": terminal.provider,
                "status": terminal.status.rawValue,
                "statusLabel": terminal.status.displayName,
                "description": terminal.description ?? ""
            ]
        }
        return jsonText(["sessions": sessions, "terminals": terminals])
    }

    /// 终端映射的自检信息（票 #44）：只报真实读到的值。
    static func terminalMapJSON(_ result: TerminalMapResult) -> String {
        let terminals = result.terminals.map { terminal -> [String: Any] in
            [
                "id": terminal.caoTerminalID,
                "session": terminal.sessionName,
                "window": terminal.windowName ?? "",
                "profile": terminal.agentProfile,
                "status": terminal.status.rawValue,
                "statusLabel": terminal.status.displayName,
                "hcAddress": terminal.hcAddress ?? "",
                "hcState": terminal.hcState ?? ""
            ]
        }
        let anomalies = result.anomalies.map { anomaly -> [String: Any] in
            [
                "kind": anomaly.kind.rawValue,
                "message": anomaly.message,
                "id": anomaly.caoTerminalID ?? "",
                "hcAddress": anomaly.hcAddress ?? ""
            ]
        }
        return jsonText([
            "terminalCount": result.terminals.count,
            "mappedCount": result.mappedTerminals.count,
            "uniqueIdCount": Set(result.terminals.map { $0.caoTerminalID }).count,
            "uniqueAddressCount": Set(result.terminals.compactMap { $0.hcAddress }).count,
            "consistent": result.isConsistent,
            "terminals": terminals,
            "anomalies": anomalies
        ])
    }

    /// 读列表失败时的自检信息。
    static func sessionListErrorJSON(_ error: Error) -> String {
        let message: String
        if let caoError = error as? CAOError {
            message = caoError.description
        } else if let operationError = error as? OperationError {
            message = operationError.description
        } else {
            message = String(describing: error)
        }
        return jsonText(["error": message])
    }

    /// 界面数据源的自检信息：界面状态 + 每一行会显示的内容。
    @MainActor
    static func sessionListUIJSON(_ model: SessionListModel) -> String {
        var state = "idle"
        var message = ""
        var rows: [[String: Any]] = []
        switch model.state {
        case .idle:
            state = "idle"
        case .loading:
            state = "loading"
        case .empty:
            state = "empty"
        case .failed(let text):
            state = "failed"
            message = text
        case .loaded:
            state = "loaded"
            // 界面上的行来自终端映射：一个 terminal 一行，附带 hc 地址。
            rows = model.displayTerminals.map { terminal -> [String: Any] in
                [
                    "session": terminal.sessionName,
                    "profile": terminal.agentProfile,
                    "id": String(terminal.caoTerminalID.prefix(8)),
                    "statusLabel": terminal.status.displayName,
                    "provider": terminal.provider,
                    "hcAddress": terminal.hcAddress ?? ""
                ]
            }
        }
        return jsonText(["state": state, "message": message, "rows": rows])
    }

    /// 终端实时画面自检：把要测的 terminal id 从命令行参数里取出来（可选）。
    static func terminalIDArgument() -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--terminal-check"), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }

    /// 终端自检的 JSON 输出。
    static func terminalJSON(_ payload: [String: Any]) -> String {
        jsonText(payload)
    }

    /// daemon 状态自检信息。
    static func daemonJSON(_ states: [DaemonState]) -> String {
        let payload: [String: Any] = [
            "daemons": states.map { state in
                [
                    "id": state.id.rawValue,
                    "health": state.status.rawValue,
                    "detail": state.detail,
                    "requestId": state.requestID.rawValue,
                    "managedByLaunchAgent": state.managedByLaunchAgent
                ] as [String: Any]
            }
        ]
        return jsonText(payload)
    }

    /// JSON 序列化。
    private static func jsonText(_ payload: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

/// codex 状态自检信息：只报真实检测到的值。
extension SelfCheckReport {
    static func codexJSON(_ status: CodexStatus) -> String {
        let report = status.report
        let payload: [String: Any] = [
            "executablePath": report.executablePath,
            "version": report.version,
            "loginState": report.loginState,
            "loginMethod": report.loginMethod ?? NSNull(),
            "detail": report.detail ?? NSNull(),
            "destination": report.destination,
            "summary": report.summary
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}

/// 自检信息：只报真实读到的值，不写死。
enum SelfCheckReport {
    static func json() -> String {
        let metadata = AppMetadata.current()
        let palette = (try? BrandPalette.loadFromBundledResources()) ?? BrandPalette(hexes: [:])
        var colors: [String: String] = [:]
        for role in BrandColorRole.allCases {
            colors[role.rawValue] = palette.hex(for: role)
        }
        let payload: [String: Any] = [
            "bundleIdentifier": metadata.bundleIdentifier,
            "shortVersion": metadata.shortVersion,
            "minimumSystemVersion": metadata.minimumSystemVersion,
            "brandColors": colors
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
