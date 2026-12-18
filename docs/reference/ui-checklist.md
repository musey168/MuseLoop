# 界面文件对照清单（CAO Web UI 2.5.5）

共 57 个 `.tsx` 文件，不含测试。

核对基准：`origin/merge-train-2`（合并列车分支），核对日期 2026-12-18，核对票 #49。

## 怎么读这份清单

每一项写清结论与实现位置。结论只有四种：

- **已复刻**：基准分支上就有对应实现，行为与结构对得上。
- **部分复刻**：基准分支上有对应实现，但缺 CAO 的部分行为（缺口写在「缺」里）。
- **未复刻**：基准分支上没有。括号里注明是不是已经有分支在实现、只等合并。
- **有意不做**：明确决定不做，理由写在后面。

路径都相对仓库根。缺项的处置见 [ui-checklist-gaps.md](ui-checklist-gaps.md)，
人工截图对比步骤见 [screenshot-comparison.md](screenshot-comparison.md)。

结论统计：已复刻 18 项、部分复刻 21 项、未复刻 16 项、有意不做 2 项。

## 入口（2）

- [x] `App.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WelcomeView.swift`（`WorkspaceTab` 十二个页签 + 分段 Picker）、`app/Sources/MuseLoop/MuseLoopApp.swift`（窗口与菜单栏，票 #21）
  - 缺：CAO 的左侧导航栏、Alt+N 页签快捷键、页签顺序与折叠规则；MuseLoop 另外有 CAO 没有的四个页签（模板、machine、系统页、执行与文件）
- [ ] `main.tsx` — 有意不做
  - 理由：这是浏览器入口，负责从 URL 片段里取 token 再挂 React 根节点。MuseLoop 是桌面 App，入口是 SwiftUI 的 `@main`（`app/Sources/MuseLoop/MuseLoopApp.swift`），token 一节改由本机 daemon 的通道承担，没有 URL 片段可取。

## components/（28）

- [ ] `components/AgentDescription.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileEditorView.swift`（职责说明区）、`app/Sources/MuseLoop/ProfileEditorModel.swift`
  - 缺：CAO 是给单个 agent（terminal）改一行描述；MuseLoop 只能改 profile 的职责说明
- [ ] `components/AgentPanel.tsx` — 部分复刻
  - 实现位置：建 session `app/Sources/MuseLoop/NewSessionView.swift`、终端画面 `app/Sources/MuseLoop/Terminal/TerminalDetailView.swift`、收件箱 `app/Sources/MuseLoop/InboxView.swift`、提示词预设 `app/Sources/MuseLoop/TaskDeliveryView.swift`、列表 `app/Sources/MuseLoop/SessionListView.swift`
  - 缺：内联输出查看器（票 #16）、删除 CAO session、单个 agent 的描述编辑
- [x] `components/CaoMark.tsx` — 已复刻
  - 实现位置：品牌素材包 `brand/`、`app/Sources/MuseLoopKit/BrandPalette.swift`、`app/Sources/MuseLoop/WelcomeView.swift` 顶部用的 `mascot-cutout` 资源
  - 说明：CAO 的 logo 换成 MuseLoop 的品牌素材，这是规格里写明的（视觉与文案用 MuseLoop 品牌）
- [x] `components/ConfirmModal.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `deleteButton`（两次点击才真删）、`app/Sources/MuseLoop/SystemOpsPanes.swift` 的 `SystemConfirmationBox`
  - 缺：CAO 的「打字确认」与 details 键值表只有部分场景用到，危险操作都走二次确认
- [x] `components/CustomSelect.tsx` — 已复刻
  - 实现位置：原生 SwiftUI 控件，`app/Sources/MuseLoop/WelcomeView.swift` 的分段 Picker、`app/Sources/MuseLoop/MemoryPanelView.swift` 与 `app/Sources/MuseLoop/FlowListView.swift` 的过滤选择
- [ ] `components/DashboardHome.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/SessionListView.swift`（CAO session 与 terminal 列表 + 原生状态）、`app/Sources/MuseLoop/FleetView.swift`、`app/Sources/MuseLoop/DaemonStatusView.swift`
  - 缺：内联终端输出查看器、删除 session、agent 描述编辑、CAO 的 provider 全量下拉
- [ ] `components/ErrorBoundary.tsx` — 有意不做
  - 理由：SwiftUI 没有组件级错误边界这一机制。MuseLoop 的做法是每个视图自己把状态写成显式的几态（idle / loading / loaded / failed），见 `app/Sources/MuseLoop/WorkflowRunDetailModel.swift`、`app/Sources/MuseLoop/SessionListModel.swift`。
  - 遗留：真崩了没有顶层兜底，已列入 [ui-checklist-gaps.md](ui-checklist-gaps.md)
- [x] `components/FleetStatusCard.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/FleetView.swift` 上半、`app/Sources/MuseLoop/FleetModel.swift`（`GET /fleet/status`）
- [x] `components/FleetWorkers.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/FleetView.swift` 下半、`app/Sources/MuseLoop/FleetModel.swift`（`GET /fleet/workers`）
  - 说明：CAO Web UI 里释放 worker 与关停 fleet 也是 CLI 动作，MuseLoop 在系统页做（`app/Sources/MuseLoop/SystemOpsPanes.swift` 的 `SystemFleetPane`）
- [ ] `components/FlowsPanel.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/FlowListView.swift`、`app/Sources/MuseLoop/FlowListModel.swift`（列表、启用、停用、立即运行、新建、删除、cron 预设下拉、按 provider 与来源过滤）
  - 说明：新建表单的 provider 留空时**不传这个键**（服务端只有字段**缺失**时才用自己的默认 provider，显式传值走的是校验不是默认值），默认选第一个装好的 provider；删除前有二次确认，确认文案写清「定时任务会停掉，定义文件还在磁盘上」
  - 说明（与 CAO 的有意差异）：provider 下拉把**未安装的也列出来**并标「（未安装）」；CAO Web UI 的 CustomSelect 同样列出全部 provider（未安装的带「Not installed」副标题），区别是 CAO 把未安装的置成 disabled，MuseLoop 的 SwiftUI Picker 没法逐项置灰，所以保留可选
  - 说明：flow 名按 CAO 的 `^[A-Za-z0-9_-]{1,64}$` 校验（**只认 ASCII**），客户端与服务端用同一套规则，避免客户端放行、服务端才拒
  - 缺：展开的详情面板（定义文件路径与提示词正文）
- [ ] `components/HealthCard.tsx` — 未复刻
  - 现状：没有任何界面读 `GET /health`。传输层有 `app/Sources/MuseLoopKit/Backend/CAOHealth.swift`，界面没有接。
  - 说明：daemon 状态面板（`DaemonStatusView.swift`）看的是两个 daemon，不是 CAO 的 `/health`，不算这一项
- [x] `components/InboxPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/InboxView.swift`、`app/Sources/MuseLoop/InboxModel.swift`（状态过滤、手动发送、未读标记）
- [ ] `components/MemoryExport.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/MemoryPanelView.swift` 的导出按钮、`app/Sources/MuseLoop/MemoryPanelModel.swift`（`GET /memory/export`）
  - 缺：redact（导出前抹掉看着像密钥的值）开关、project scope_id 手填
- [ ] `components/MemoryGraphView.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/MemoryGraphView.swift`、`app/Sources/MuseLoop/MemoryGraphModel.swift`（Canvas 一次画完边与节点、点节点读正文、弹簧布局）
  - 缺：导出到 Obsidian vault
- [ ] `components/MemoryPanel.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/MemoryPanelView.swift`（作用域与类型过滤、搜索、列表、导出、列表 / 关系图切换）
  - 缺：删除记忆（CAO 有）
- [ ] `components/OutputViewer.tsx` — 未复刻（`feat/16-output-viewer` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/Output/OutputViewerView.swift` 等
- [x] `components/PluginsPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/PluginListView.swift`、`app/Sources/MuseLoop/PluginListModel.swift`（校验来源、已装插件、删除前列出受影响的 session）
- [ ] `components/ProfileCreateModal.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileCreateView.swift`、`app/Sources/MuseLoop/ProfileTemplateInstallView.swift`（从模板装 + 手写名字、说明、正文）
  - 缺：按 `GET /agents/profiles/schema` 渲染全字段的 from-scratch 表单、实时预览、Advanced 折叠区
- [x] `components/ProfileEditorModal.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileEditorView.swift`、`app/Sources/MuseLoop/ProfileEditorModel.swift`（文档原文是唯一事实源，职责说明与参数都是原文的投影，校验错误带 path 指到字段）
- [ ] `components/ProfileParamsEditor.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileEditorView.swift` 的参数行（类型、说明、必填、逐行错误）
  - 缺：新建 profile 流程里的参数区、从 prompt 文本里的 ${...} 占位符提参数的建议
- [ ] `components/ProfilesPanel.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileListView.swift`、`app/Sources/MuseLoop/ProfileListModel.swift`（按来源分组的列表、装模板、新建、编辑）
  - 缺：克隆 profile、导入导出、删除 profile、按 provider 过滤
- [x] `components/PromptPresets.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoopKit/AppState/PromptPreset.swift`、`app/Sources/MuseLoopKit/AppState/PromptPresetStore.swift`、`app/Sources/MuseLoop/TaskDeliveryView.swift` 里的预设区（一键填进任务输入框，不自动发送）
- [x] `components/SettingsPanel.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/SettingsView.swift`、`app/Sources/MuseLoop/SettingsModel.swift`（agent 目录、记忆目录、技能目录，各自独立保存）
  - 说明：CAO 面板里的 token 设置不适用，MuseLoop 走本机 daemon
- [x] `components/StatusBadge.tsx` — 已复刻
  - 实现位置：各视图里的状态文案与配色，例 `app/Sources/MuseLoop/SessionListView.swift`、`app/Sources/MuseLoop/WorkflowListView.swift`、`app/Sources/MuseLoop/WorkflowRunDetailView.swift`
  - 缺：CAO 那套脉冲动效（不影响语义）
- [x] `components/TerminalView.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/Terminal/TerminalSurface.swift`（SwiftTerm 渲染）、`app/Sources/MuseLoop/Terminal/TerminalDetailView.swift`、`app/Sources/MuseLoopKit/Terminal/`（收包、快照恢复、重连）
- [x] `components/ValidationFindings.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/ProfileEditorView.swift` 的 `rowError`（按 path 指到字段），服务端返回的 findings 原样渲染
- [ ] `components/WorkflowsPanel.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift`、`app/Sources/MuseLoop/WorkflowListModel.swift`（workflow 列表、运行列表、启动运行、删除、计划审批）
  - 缺：运行的输入表单已做（见 `components/workflow/WorkflowLauncher.tsx` 一条）、运行对比（票 #32）
- [ ] `components/WorkspacePanel.tsx` — 未复刻（`feat/15-split-workspace` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/Terminal/SplitWorkspaceView.swift` 等

## components/workflow/（27）

- [x] `components/workflow/DeleteRunButton.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `runRow` 删除按钮、`app/Sources/MuseLoop/WorkflowListModel.swift` 的 `deleteRun`
- [x] `components/workflow/DeleteWorkflowButton.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `workflowRow` 删除脚本
  - 说明：确认方式是两次点击，不是 CAO 的「打字确认脚本名」
- [ ] `components/workflow/DiagnosticsExportButton.tsx` — 未复刻（`feat/32-compare-diagnostics` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/WorkflowRunDiagnosticsModel.swift` 等
- [ ] `components/workflow/EventsStrip.tsx` — 未复刻（`feat/30-events-timeline` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/WorkflowEventTimelineView.swift`
- [x] `components/workflow/FailureDetail.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `runFailureSection`（失败原因原文 + error_kind）
- [x] `components/workflow/PlanApprovalForm.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `approvalPanel`、`app/Sources/MuseLoop/WorkflowListModel.swift`、`app/Sources/MuseLoopKit/Backend/CAOWorkflowApprovalService.swift`、`app/Sources/MuseLoopKit/Backend/WorkflowApprovalLedger.swift`
- [ ] `components/workflow/PlaybackTransport.tsx` — 未复刻（`feat/30-events-timeline` 分支已实现，未合入本基准）
- [ ] `components/workflow/RunArtifacts.tsx` — 未复刻（`feat/32-compare-diagnostics` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/WorkflowRunArtifactsView.swift` 等
- [ ] `components/workflow/RunBar.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `header`（workflow 名、运行状态、run id、层级、开始与结束时间、刷新）
  - 缺：运行中计时、Cancel 与 Resume、「跟随运行中的步骤」开关、More 菜单
- [ ] `components/workflow/RunComparison.tsx` — 未复刻（`feat/32-compare-diagnostics` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/WorkflowRunCompareView.swift` 等
- [ ] `components/workflow/RunDetail.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift`、`app/Sources/MuseLoop/WorkflowRunDetailModel.swift`（运行整体状态、步骤列表、每步输出与失败原因）
  - 缺：步骤控制台四个页签、Result 节点、事件条、slide-over 面板
- [ ] `components/workflow/RunList.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的 `runSection`
  - 缺：「2/3 步」的进度、运行时长实时跳动
- [ ] `components/workflow/RunResultPanel.tsx` — 部分复刻
  - 实现位置：每步输出在 `app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `outputBlock`
  - 缺：运行级结果面板（`GET /workflows/runs/{id}/result`）与报告产物
- [ ] `components/workflow/ScrubBar.tsx` — 未复刻（`feat/30-events-timeline` 分支已实现，未合入本基准）
- [ ] `components/workflow/StepConsole.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `stepView`，只有「输出」与「回答」两块
  - 缺：Terminal / Params / Events 三个页签、Copy 按钮、运行中的步骤默认停在 Terminal
- [ ] `components/workflow/StepEditor.tsx` — 未复刻（`feat/34-workflow-editor` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/WorkflowEditorView.swift` 等
- [x] `components/workflow/StepOutput.tsx` — 已复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `outputBlock`（结构化输出按 JSON 展开，回答带截断提示）
- [ ] `components/workflow/StepRail.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `stepSection`（步骤状态、尝试次数、失败原因）
  - 缺：竖向 stepper 连线、Result 节点、每步时长、每步的 agent 名
- [ ] `components/workflow/StepTerminal.tsx` — 未复刻（`feat/29-step-terminal` 分支已实现，未合入本基准）
  - 分支实现：`app/Sources/MuseLoop/Terminal/StepTerminalView.swift`、`app/Sources/MuseLoopKit/Backend/CAOStepTerminal.swift`
- [ ] `components/workflow/SyncedTerminalPane.tsx` — 未复刻（依赖事件时间线，随 `feat/30-events-timeline` 一起）
- [ ] `components/workflow/WorkflowBuilder.tsx` — 未复刻（`feat/34-workflow-editor` 分支已实现，未合入本基准）
- [ ] `components/workflow/WorkflowFlow.tsx` — 未复刻（`feat/34-workflow-editor` 分支已实现，未合入本基准）
- [ ] `components/workflow/WorkflowLauncher.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowListView.swift` 的输入表单面板与「带输入运行…」按钮、`app/Sources/MuseLoop/WorkflowListModel.swift` 的 `openInputForm` 与 `runWithInputs`、`app/Sources/MuseLoopKit/Backend/CAOWorkflowInputForm.swift`（按声明的 inputs 生成可编辑键值行、按声明类型换算）
  - 缺：草稿持久化（localStorage）、运行 id 自填、bool 用勾选框
  - 说明：bool 与 int 的换算比 CAO Web UI 严（CAO 把非 true 的 bool 当 false，MuseLoop 直接标错并拦住启动），这是有意差异不是 bug：服务端会按声明类型校验（400），先在界面上拦住能少跑一次
- [ ] `components/workflow/WorkflowSpecViewer.tsx` — 未复刻（`feat/34-workflow-editor` 分支已实现，未合入本基准）
- [ ] `components/workflow/WorkflowTimeline.tsx` — 未复刻（`feat/30-events-timeline` 分支已实现，未合入本基准）
- [ ] `components/workflow/runPageParts.tsx` — 部分复刻
  - 实现位置：`app/Sources/MuseLoop/WorkflowRunDetailView.swift` 的 `header`（状态 chip 文案、run id、层级、开始与结束时间）
  - 缺：slide-over 面板、时钟、agent 头像
- [ ] `components/workflow/stateCues.tsx` — 部分复刻
  - 实现位置：状态在 `app/Sources/MuseLoop/WorkflowRunDetailView.swift`、`app/Sources/MuseLoop/SessionListView.swift` 里以「文案 + 颜色」呈现
  - 缺：每个状态独立的图标、屏幕阅读器短语（颜色不是唯一线索这条还没做到位）
