# 界面文件对照清单（CAO Web UI 2.5.5）

共 57 个 `.tsx` 文件，不含测试。

核对基准：`origin/dev` = `bb3c1c4`（第三轮合并：#51 六条 + #52 B1–B14 + 收尾脚本 + DMG 安装包），
复核日期 2026-12-18，复核票 #52。
本轮统计口径对应的时点就是这个 `bb3c1c4`：上一轮基准是 `eea0d06`（第二轮复核 A1–A6），这一轮把
第三轮九个功能包（`2bd2a16` 包 01、`a90cb46` 包 02、`362eaa4` 包 03、`a5a583d` 包 04、`ef452f6` 包 05、
`aa62c9a` 包 06、`80b2e28` 包 07、`cc5c059` 包 08、`c91f0b4` 包 09）合进来之后，B1–B14 逐条按代码重核。

## 怎么读这份清单

每一项写清结论与实现位置。结论只有四种：

- **已复刻**：基准分支上就有对应实现，行为与结构对得上。
- **部分复刻**：基准分支上有对应实现，但缺 CAO 的部分行为（缺口写在「缺」里）。
- **未复刻**：基准分支上没有。缺什么写在「现状」里，处置见 [ui-checklist-gaps.md](ui-checklist-gaps.md)。
- **有意不做**：明确决定不做，理由写在后面。

路径都相对仓库根。缺项的处置见 [ui-checklist-gaps.md](ui-checklist-gaps.md)，
人工截图对比步骤见 [screenshot-comparison.md](screenshot-comparison.md)。

口径一条：有缺口就是「部分复刻」，不管缺口多小。例外只有两种——缺口是明确决定不做的（写「有意不做」），
或者缺口根本不在这个组件上（换个组件实现，写在「说明」里）。

结论统计：已复刻 35 项、部分复刻 20 项、未复刻 0 项、有意不做 2 项，合计 57 项。

第二轮是 22 / 30 / 3 / 2，这一轮把 B1–B14 涉及的 13 项从「未复刻」「部分复刻」改成「已复刻」，
四类相加仍是 57（核对脚本见 [ui-checklist-gaps.md](ui-checklist-gaps.md) 的 E 段）。

本轮结论只到代码层：按票 #52 的边界没有跑构建、没有启动 App，所以「已复刻」指的是
实现位置与行为口径在代码上对得上，画面的位置、动效这类只能眼睛看的差异仍按
[screenshot-comparison.md](screenshot-comparison.md) 走人工点验。凡是只能靠人点才能确认的，
条目里写明「待人工点验」。

## 入口（2）

- [x] `App.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WelcomeView.swift`（`WorkspaceTab` 十二个页签 + 分段 Picker）、`app/Sources/MuseLoop/MuseLoopApp.swift`（窗口与菜单栏，票 #21）
  - 缺：CAO 的左侧导航栏、Alt+N 页签快捷键、页签顺序与折叠规则；MuseLoop 另外有 CAO 没有的四个页签（模板、machine、系统页、执行与文件）
- [ ] `main.tsx` — 有意不做
  - 理由：这是浏览器入口，负责从 URL 片段里取 token 再挂 React 根节点。MuseLoop 是桌面 App，入口是 SwiftUI 的 `@main`（`app/Sources/MuseLoop/MuseLoopApp.swift`），token 一节改由本机 daemon 的通道承担，没有 URL 片段可取。

## components/（28）

- [x] `components/AgentDescription.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/SessionAgentDescriptionSheet.swift`（改单个 agent 实例描述的弹窗）、`app/Sources/MuseLoopKit/Backend/CAOAgentDescription.swift`（归一化与 64 字上限，照服务端 `normalize_description`）、入口在 `app/Sources/MuseLoop/SessionListView.swift` 的「改描述」
  - 说明：描述挂在 terminal（agent 实例）上，跟 profile 的职责说明是两回事，界面上分开标注。第三轮包 06（`aa62c9a`）合入
  - 待人工点验：弹窗的字段提示与保存后的回执
- [ ] `components/AgentPanel.tsx` — 部分复刻
  - 实现位置：建 session `app/Sources/MuseLoop/NewSessionView.swift`、终端画面 `app/Sources/MuseLoop/Terminal/TerminalDetailView.swift`、收件箱 `app/Sources/MuseLoop/InboxView.swift`、提示词预设 `app/Sources/MuseLoop/TaskDeliveryView.swift`、列表 `app/Sources/MuseLoop/SessionListView.swift`、删除 session `app/Sources/MuseLoop/SessionDeleteSheet.swift`、改描述 `app/Sources/MuseLoop/SessionAgentDescriptionSheet.swift`
  - 缺：会话列表里没有内联的输出查看器（票 #16 已做，但做在终端详情页的弹窗里）
  - 说明：删除 CAO session 与单个 agent 的描述编辑在第三轮包 06（`aa62c9a`）做完了
  - 待人工点验：删除确认框里列出的 terminal 清单与后果文案
- [x] `components/CaoMark.tsx` — 已复刻
  - 实现位置：品牌素材包 `brand/`、`app/Sources/MuseLoopKit/BrandPalette.swift`、`app/Sources/MuseLoop/WelcomeView.swift` 顶部用的 `mascot-cutout` 资源
  - 说明：CAO 的 logo 换成 MuseLoop 的品牌素材，这是规格里写明的（视觉与文案用 MuseLoop 品牌）
- [ ] `components/ConfirmModal.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `deleteButton`（两次点击才真删）、`app/Sources/MuseLoop/SystemOpsPanes.swift` 的 `SystemConfirmationBox`、`app/Sources/MuseLoop/ProfileListView.swift` 的删除确认（键入 profile 名才放行，照 CAO 口径）
  - 缺：CAO 的「打字确认」与 details 键值表只有部分场景用到，危险操作都走二次确认
- [x] `components/CustomSelect.tsx` — 已复刻
  - 实现位置：原生 SwiftUI 控件，`app/Sources/MuseLoop/WelcomeView.swift` 的分段 Picker、`app/Sources/MuseLoop/MemoryPanelView.swift` 与 `app/Sources/MuseLoop/FlowListView.swift` 的过滤选择
- [ ] `components/DashboardHome.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/SessionListView.swift`（CAO session 与 terminal 列表 + 状态三通道、删除 session、改描述）、`app/Sources/MuseLoop/FleetView.swift`、`app/Sources/MuseLoop/DaemonStatusView.swift`
  - 缺：CAO 的 provider 全量下拉；首页列表里没有内联的输出查看器（票 #16 已做，但做在终端详情页的弹窗里）
  - 说明：删除 session 与 agent 描述编辑在第三轮包 06（`aa62c9a`）做完了
- [ ] `components/ErrorBoundary.tsx` — 有意不做
  - 理由：SwiftUI 没有组件级错误边界这一机制。MuseLoop 的做法是每个视图自己把状态写成显式的几态（idle / loading / loaded / failed），见 `app/Sources/MuseLoop/WorkflowRunDetailModel.swift`、`app/Sources/MuseLoop/SessionListModel.swift`。
  - 遗留：组件级的等价物仍然不做。App 入口那一层的兜底已经在第三轮包 05（`ef452f6`）做掉：`app/Sources/MuseLoop/CrashBoundaryView.swift` 兜住整窗内容、`app/Sources/MuseLoopKit/Logging/CrashGuard.swift` 把崩溃落盘。两者不是一回事：B7 要的是 App 入口那一层的兜底与崩溃日志，不是组件级错误边界的等价物
- [x] `components/FleetStatusCard.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/FleetView.swift` 上半、`app/Sources/MuseLoop/FleetModel.swift`（`GET /fleet/status`）
- [x] `components/FleetWorkers.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/FleetView.swift` 下半、`app/Sources/MuseLoop/FleetModel.swift`（`GET /fleet/workers`）
  - 说明：CAO Web UI 里释放 worker 与关停 fleet 也是 CLI 动作，MuseLoop 在系统页做（`app/Sources/MuseLoop/SystemOpsPanes.swift` 的 `SystemFleetPane`）
- [x] `components/FlowsPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/FlowListView.swift`（列表、新建表单、删除的二次确认、cron 预设下拉、provider 与来源过滤）、`app/Sources/MuseLoop/FlowListModel.swift`、`app/Sources/MuseLoopKit/Backend/CAOFlowSchedule.swift`（8 个 cron 预设与表达式校验）、`app/Sources/MuseLoopKit/Backend/CAOFlowFilter.swift`
  - 说明：新建、删除、cron 预设是第三轮包 03（`362eaa4`）做的，过滤下拉同包（B11）
  - 说明：筛选在前端做（列表一次取全量），CAO 是把 provider 传给服务端
  - 待人工点验：删除 flow 的后果文案（CAO 只删数据库登记、定义文件留在磁盘上）与 cron 预设顺序
- [x] `components/HealthCard.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/HealthPanelView.swift`、`app/Sources/MuseLoop/HealthPanelModel.swift`、`app/Sources/MuseLoopKit/Backend/CAOHealthProbe.swift`，挂在 `app/Sources/MuseLoop/SystemPageView.swift` 的系统页
  - 说明：第三轮包 01（`2bd2a16`）做的。服务端版本、终端后端、逐组件探针都有；组件状态分 正常 / 未安装 / 其它 三类，未安装是中性色不是故障
  - 说明：这块放在系统页（B1 定的是系统页），不在 CAO 的首页；daemon 状态面板（`DaemonStatusView.swift`）看的是两个 daemon，仍与这一项无关
  - 待人工点验：要连着真 cao-server 看一次逐组件探针；读不到时面板给的是原因与下一步，不是空白
- [x] `components/InboxPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/InboxView.swift`、`app/Sources/MuseLoop/InboxModel.swift`（状态过滤、手动发送、未读标记）
- [ ] `components/MemoryExport.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/MemoryPanelView.swift` 的导出区（作用域、scope_id、脱敏开关）、`app/Sources/MuseLoop/MemoryPanelModel.swift`（`GET /memory/export`，服务端真收 redact 参数）
  - 缺：project 的 scope_id 不能手填，只能从记忆列表里已经有的 (scope, scope_id) 里选；CAO 是自由输入 + datalist 提示
  - 说明：redact 开关在第三轮包 04（`a5a583d`）做掉了
- [x] `components/MemoryGraphView.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/MemoryGraphView.swift`、`app/Sources/MuseLoop/MemoryGraphModel.swift`（Canvas 一次画完边与节点、点节点读正文、弹簧布局、导出到 Obsidian）、`app/Sources/MuseLoopKit/Backend/CAOMemoryGraphExport.swift`（`POST /graph/memory/export`，sink=obsidian）
  - 说明：导出是第三轮包 04（`a5a583d`）做的。dest 只收相对目录名，服务端把它关在导出根目录里
  - 待人工点验：vault 落在服务端本机，App 这边只显示服务端回执的路径
- [x] `components/MemoryPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/MemoryPanelView.swift`（作用域与类型过滤、搜索、列表、导出、列表 / 关系图切换、每行删除按钮与二次确认）、`app/Sources/MuseLoop/MemoryPanelModel.swift`（`deleteMemory`）
  - 说明：删除记忆是第三轮包 04（`a5a583d`）做的。删除不可逆，确认框写清删的是哪一条；服务端这条路由要管理员权限
  - 待人工点验：删除失败时的原因显示
- [x] `components/OutputViewer.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/Output/OutputViewerView.swift`、`app/Sources/MuseLoop/Output/OutputViewerModel.swift`，入口是 `app/Sources/MuseLoop/Terminal/TerminalDetailView.swift` 的输出弹窗
  - 说明：CAO 的「Last Response / Full Output」两种模式对应 `CAOTerminalOutputMode` 的 last / full，复制走剪贴板并按开关去掉 ANSI 控制码；MuseLoop 多一个按偏移读一段的范围栏
- [x] `components/PluginsPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/PluginListView.swift`、`app/Sources/MuseLoop/PluginListModel.swift`（校验来源、已装插件、删除前列出受影响的 session）
- [x] `components/ProfileCreateModal.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileCreateView.swift`（字段按服务端 schema 渲染、实时预览、Advanced 折叠区、参数区）、`app/Sources/MuseLoop/ProfileCreateModel.swift`（`GET /agents/profiles/schema`、字段级校验、findings）、`app/Sources/MuseLoopKit/Backend/CAOProfileSchema.swift`、`app/Sources/MuseLoop/ProfileTemplateInstallView.swift`（从模板装）
  - 说明：schema 驱动的全字段表单是第三轮包 02（`a90cb46`）做的。schema 读不到时退回最小表单并说清原因，不假装有 schema
  - 待人工点验：schema 真的带字段时的表单布局与实时预览
- [x] `components/ProfileEditorModal.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileEditorView.swift`、`app/Sources/MuseLoop/ProfileEditorModel.swift`（文档原文是唯一事实源，职责说明与参数都是原文的投影，校验错误带 path 指到字段）
- [x] `components/ProfileParamsEditor.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileCreateView.swift` 的参数区（新建流程里也有）、`app/Sources/MuseLoop/ProfileEditorView.swift` 的参数行（类型、说明、必填、逐行错误）、`app/Sources/MuseLoopKit/Backend/CAOProfileParamSuggestions.swift`（从正文里 `${...}` 占位符提参数的建议）
  - 说明：参数区与占位符建议是第三轮包 02（`a90cb46`）做的
  - 待人工点验：正文里写占位符后建议条的出现时机
- [x] `components/ProfilesPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileListView.swift`（按来源分组的列表、装模板、新建、编辑、克隆、导出、导入、删除、provider 与来源过滤）、`app/Sources/MuseLoop/ProfileActionsModel.swift`（四个写操作）、`app/Sources/MuseLoopKit/Backend/CAOProfileLifecycle.swift`
  - 说明：克隆 / 导入导出 / 删除是第三轮包 02（`a90cb46`）做的，provider 过滤同包（B11）。删除要键入 profile 名才放行，确认框里列出引用它的 workflow 与 flow；服务端内置的 profile 不给删除入口
  - 待人工点验：导入前的预检提示与删除确认框的内容
- [x] `components/PromptPresets.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/TaskDeliveryView.swift` 的预设区（本地预设 + 站点只读预设，一键填进任务输入框，不自动发送）、`app/Sources/MuseLoop/TaskDeliveryModel.swift`（`GET /ui-presets.json`）、`app/Sources/MuseLoopKit/Backend/CAOUIPresets.swift`；装 profile 一侧的只读安装 chip 在 `app/Sources/MuseLoop/ProfileTemplateInstallView.swift`
  - 说明：站点只读预设是第三轮包 01（`2bd2a16`）做的。服务端没有 `ui-presets.json` 就当没有，界面照常工作
  - 待人工点验：真部署带 `ui-presets.json` 时只读项与安装 chip 的显示
- [x] `components/SettingsPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/SettingsView.swift`、`app/Sources/MuseLoop/SettingsModel.swift`（agent 目录、记忆目录、技能目录，各自独立保存）
  - 说明：CAO 面板里的 token 设置不适用，MuseLoop 走本机 daemon
- [ ] `components/StatusBadge.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/StateCueView.swift`（图标 + 文案 + 朗读短语三通道）、`app/Sources/MuseLoopKit/StateCue.swift`（状态分类、图标、字形、朗读短语、工厂），三个界面共用：`app/Sources/MuseLoop/SessionListView.swift`、`app/Sources/MuseLoop/WorkflowListView.swift`、`app/Sources/MuseLoop/WorkflowRunDetailView.swift`
  - 缺：CAO 那套脉冲动效
  - 说明：状态语义本身已经统一成三通道（第三轮包 05，`ef452f6`），颜色只是冗余层；缺的只是动效
- [x] `components/TerminalView.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/Terminal/TerminalSurface.swift`（SwiftTerm 渲染）、`app/Sources/MuseLoop/Terminal/TerminalDetailView.swift`、`app/Sources/MuseLoopKit/Terminal/`（收包、快照恢复、重连）
- [x] `components/ValidationFindings.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileEditorView.swift` 的 `rowError`（按 path 指到字段），服务端返回的 findings 原样渲染
- [ ] `components/WorkflowsPanel.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift`、`app/Sources/MuseLoop/WorkflowListModel.swift`（workflow 列表、运行列表、启动运行、删除、计划审批、新建与编辑入口）、`app/Sources/MuseLoop/WorkflowEditorView.swift`
  - 缺：运行对比（票 #32）已做，但做在运行详情页里，不在 workflow 面板这一层
  - 说明：启动时的输入表单在第三轮包 03（`362eaa4`）做掉了
- [ ] `components/WorkspacePanel.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/Terminal/SplitWorkspaceView.swift`（1 / 2 / 4 格、格焦点、关格、从菜单把 terminal 分屏打开）、`app/Sources/MuseLoop/Terminal/SplitWorkspaceModel.swift`、`app/Sources/MuseLoop/Terminal/TerminalPaneView.swift`，入口在 `app/Sources/MuseLoop/WelcomeView.swift` 的 workspace 页签
  - 缺：CAO 左边的 session 栏、agent 页签、离屏 agent 的 attention 标记（waiting / error / done）、终端字号调节、agent 搜索。CAO 的关页签 / 关格只看不删，MuseLoop 这边也是只关格不退 agent
  - 待人工点验：格数切换、关格与焦点的手感

## components/workflow/（27）

- [x] `components/workflow/DeleteRunButton.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `runRow` 删除按钮、`app/Sources/MuseLoop/WorkflowListModel.swift` 的 `deleteRun`
- [x] `components/workflow/DeleteWorkflowButton.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `workflowRow` 删除脚本
  - 说明：确认方式是两次点击，不是 CAO 的「打字确认脚本名」
- [x] `components/workflow/DiagnosticsExportButton.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunArtifactsView.swift` 的 `RunDiagnosticsSection`、`app/Sources/MuseLoop/WorkflowRunDiagnosticsModel.swift`（读 `GET /workflows/runs/{run_id}/diagnostics`，服务端已脱敏限长，App 原样落盘 JSON）
- [ ] `components/workflow/EventsStrip.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowEventTimelineView.swift`（按 seq 排的事件流，服务端声明的缺口单独一条标记）、`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的「事件流」页签
  - 缺：CAO 在控制台下面那条「最近三条事件 chip 条」，以及 chip 打开 slide-over 时间线的入口；MuseLoop 是整页页签，没有 chip 条
  - 待人工点验：事件流读的是同一条 SSE 时间线，页面布局与 CAO 不一样
- [x] `components/workflow/FailureDetail.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `runFailureSection`（失败原因原文 + error_kind）
- [x] `components/workflow/PlanApprovalForm.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `approvalPanel`、`app/Sources/MuseLoop/WorkflowListModel.swift`、`app/Sources/MuseLoopKit/Backend/CAOWorkflowApprovalService.swift`、`app/Sources/MuseLoopKit/Backend/WorkflowApprovalLedger.swift`
- [x] `components/workflow/PlaybackTransport.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowPlaybackView.swift`（首 / 上一条 / 播放暂停 / 下一条 / 尾、倍速，播放只是按位置折叠事件，不重跑运行）
- [x] `components/workflow/RunArtifacts.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunArtifactsView.swift` 的 `RunArtifactsSection`、`app/Sources/MuseLoop/WorkflowRunArtifactsModel.swift`（读 `GET /workflows/runs/{run_id}/artifacts`，按需读正文，纯文本渲染不当作 HTML）
- [ ] `components/workflow/RunBar.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `header`（workflow 名、状态三通道、run id、层级、开始与结束时间、步骤进度、运行时长、刷新）、`app/Sources/MuseLoop/WorkflowRunDetailModel.swift`（`cancelRun`、`resumeRun`、`setFollowRunningStep`）
  - 缺：CAO 的 More 菜单（导出诊断、对比运行、删除运行三个入口收在一个菜单里）
  - 说明：计时、Cancel（带二次确认）、Resume、「跟随运行中的步骤」开关是第三轮包 06（`aa62c9a`）做的；More 菜单里的三件事本身都做了，只是不在菜单里——诊断导出与运行对比在运行详情页下方，删除运行在 workflow 列表的运行行
  - 待人工点验：取消运行的二次确认文案与恢复失败时给出的原因
- [x] `components/workflow/RunComparison.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunCompareView.swift` 的 `RunCompareSection`、`app/Sources/MuseLoop/WorkflowRunCompareModel.swift`（读 `GET /workflows/runs/{run_id}/compare?against=...`，按步骤对齐，只在一边出现的步骤显式标出 added / removed）
- [ ] `components/workflow/RunDetail.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift`、`app/Sources/MuseLoop/WorkflowRunDetailModel.swift`（运行整体状态、步骤列表、每步输出与失败原因、每步的步骤终端、运行结果面板、流程图）、`app/Sources/MuseLoop/WorkflowEventTimelineView.swift` 与 `app/Sources/MuseLoop/WorkflowPlaybackView.swift`（事件流与回放两个页签）
  - 缺：步骤控制台四个页签（Terminal / Params / Events / Output）、Result 节点、运行页底部那条事件 chip 条、slide-over 面板
  - 说明：运行结果面板（`GET /workflows/runs/{id}/result`）与流程图是第三轮包 06（`aa62c9a`）、包 07（`80b2e28`）做的
- [ ] `components/workflow/RunList.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `runSection`（状态三通道、当前步骤、详情与删除按钮）
  - 缺：列表行里的「2/3 步」进度与运行时长
  - 说明：进度与时长在第三轮包 06（`aa62c9a`）做进了运行详情页的 header，列表行本身还没有
- [x] `components/workflow/RunResultPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `resultSection`（最终状态、结束时间、报告路径、警告、失败信封、每步输出）、`app/Sources/MuseLoop/WorkflowRunDetailModel.swift` 的 `loadResult`、`app/Sources/MuseLoopKit/Backend/CAOWorkflowRunResult.swift`
  - 说明：运行级结果面板是第三轮包 06（`aa62c9a`）做的；报告产物清单另在 `app/Sources/MuseLoop/WorkflowRunArtifactsView.swift`（票 #32）
  - 待人工点验：运行还没结束时这一块显示的是「还没结束，结束后才有结果」
- [x] `components/workflow/ScrubBar.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowPlaybackView.swift` 的 `WorkflowScrubBar`（每个事件一个刻度，缺口用另一种颜色更粗的刻度，尾部缺口钉在最右端）
- [ ] `components/workflow/StepConsole.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `stepView`，有「输出」与「回答」两块，另有 `app/Sources/MuseLoop/Terminal/StepTerminalView.swift` 的只读终端画面直接挂在步骤里
  - 缺：Terminal / Params / Events 三个页签（终端是直接摆出来，不是页签）、Copy 按钮、运行中的步骤默认停在 Terminal
- [ ] `components/workflow/StepEditor.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowEditorView.swift` 的 `stepCard`（步骤标识、provider、profile、call 类型、指令、重试次数、失败后怎么办、参数行）、`app/Sources/MuseLoopKit/Workflow/WorkflowDraft.swift`
  - 缺：CAO 里按搜索找 profile 并克隆、参数按 profile 声明分成「profile 声明的」与「自由填的」两段且必填的排前面、Advanced 折叠区、值前后空格只警告不拦、复制步骤
- [x] `components/workflow/StepOutput.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `outputBlock`（结构化输出按 JSON 展开，回答带截断提示）
- [ ] `components/workflow/StepRail.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `stepSection`（步骤状态、尝试次数、失败原因）
  - 缺：竖向 stepper 连线、Result 节点、每步时长、每步的 agent 名
- [ ] `components/workflow/StepTerminal.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/Terminal/StepTerminalView.swift`、`app/Sources/MuseLoop/Terminal/StepTerminalModel.swift`，挂在 `app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的每一步里；`app/Sources/MuseLoopKit/Backend/CAOStepTerminal.swift`
  - 说明：口径与 CAO 一致，只读——不发输入帧、不改终端尺寸。步骤在跑时先接终端的实时流，连不上退回只读轮询 screen，步骤结束后读 transcript
  - 缺：CAO 的大号 console 变体（满屏、「只读」字样、上滚后给「跳到最新」）；MuseLoop 的步骤终端是步骤卡片里的一块
  - 待人工点验：运行中看实时画面、结束后看存档的切换
- [x] `components/workflow/SyncedTerminalPane.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/Terminal/SyncedTerminalPaneView.swift`、`app/Sources/MuseLoopKit/Backend/CAOSyncedTerminalPane.swift`，挂在运行详情的事件流页签（`app/Sources/MuseLoop/WorkflowRunDetailView.swift`）
  - 说明：第三轮包 04（`a5a583d`）做的。三支口径与 CAO 一致：事件带字节窗口就按那段读、事件带 step_id 就显示那一步的终端（复用 `StepTerminalModel`，全程只读）、运行级事件就说没有终端
  - 说明：服务端现在还没填 offset 字段（一直是 null），那一支是留着接的
  - 待人工点验：选中事件后下方终端是否跟着换
- [ ] `components/workflow/WorkflowBuilder.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowEditorView.swift`、`app/Sources/MuseLoop/WorkflowEditorModel.swift`，入口是 `app/Sources/MuseLoop/WorkflowListView.swift` 的「新建」与每行的「编辑」
  - 说明：表单 + spec 预览 + 服务端校验 + 保存都在，保存带读到的 content_hash（别人改过就 409，不覆盖）；编辑器改不了的 workflow 会只读打开并列出挡路的字段
  - 缺：clone-from（从存着的 YAML workflow 复制一份新建）、手写 YAML 后再改回表单的双向编辑、CAO 那段「YAML workflow 做不到的事」的提示
  - 说明：流程图预览是第三轮包 07（`80b2e28`）做的：编辑器里同时画「文件里已有的 spec 图」与「当前草稿的图」
  - 待人工点验：草稿图与保存后的 spec 图是否一致
- [x] `components/workflow/WorkflowFlow.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowFlowView.swift`、`app/Sources/MuseLoopKit/Workflow/WorkflowFlowGraph.swift`（编排器节点 → 各步骤节点 → 带调用类型的连线；保留的调用类型画虚线并标「还没建成」），编辑器与运行页共用这一个组件
  - 说明：第三轮包 07（`80b2e28`）做的。步骤状态用图标 + 字形 + 文案三样表示，颜色只是补充
  - 待人工点验：编辑器草稿图、编辑器 spec 图、运行页图三张是否一致
- [ ] `components/workflow/WorkflowLauncher.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的「带输入运行…」与输入表单、`app/Sources/MuseLoop/WorkflowListModel.swift`（`openInputForm`、按声明生成的键值行）、`app/Sources/MuseLoopKit/Backend/CAOWorkflowInputForm.swift`
  - 缺：输入草稿的持久化（表单关掉再开就没了）
  - 说明：按声明的 inputs 生成可编辑键值行是第三轮包 03（`362eaa4`）做的；审批本身已有独立面板，不缺
- [ ] `components/workflow/WorkflowSpecViewer.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowEditorView.swift` 的 `specPreview`（编辑器右侧的 spec 正文，只读态显示文件原文）、`app/Sources/MuseLoop/WorkflowEditorModel.swift`
  - 缺：CAO 是独立的弹窗，带 Python 语法高亮、复制、放大与自动换行；MuseLoop 是编辑器里的一块只读文本，没有高亮与独立弹窗
- [x] `components/workflow/WorkflowTimeline.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowEventTimelineView.swift`（事件按 seq 排、服务端声明的缺口单独一条）、`app/Sources/MuseLoop/WorkflowPlaybackView.swift`（同一条时间线的回放读法）、`app/Sources/MuseLoop/WorkflowPlaybackModel.swift`
  - 说明：缺口是服务端声明的，不从序号推；回放只是把同一条时间线折叠到某个位置，不重跑运行
- [ ] `components/workflow/runPageParts.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `header`（状态 chip 文案、run id、层级、开始与结束时间、运行中每秒跳的时长）
  - 缺：slide-over 面板、agent 头像
  - 说明：CAO 的「时钟」这一支做成了运行详情的时长显示（`elapsedText`），口径一样，位置不同
- [x] `components/workflow/stateCues.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoopKit/StateCue.swift`（状态分类、图标、字形、朗读短语、工厂）、`app/Sources/MuseLoop/StateCueView.swift`（图标 / 纯文本两种形态 + `.accessibilityLabel` 朗读短语 + 悬停提示），会话列表、workflow 列表、运行详情三处共用
  - 说明：第三轮包 05（`ef452f6`）做的。颜色只是第四层冗余，不是唯一线索
  - 待人工点验：图标与朗读短语在真机上是否都出得来（系统辅助功能设置会影响到朗读通道）
