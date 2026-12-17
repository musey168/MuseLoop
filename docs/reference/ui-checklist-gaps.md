# 复刻清单缺项待办（票 #49）

对应清单：[ui-checklist.md](ui-checklist.md)（基准 `origin/merge-train-2`，2026-12-18）。

每条写清：缺什么、为什么没做、要不要开票。没有「以后再说」。

## A. 等合并的分支（不开新票，合并后复核）

这六项清单里是「未复刻」，但已有分支在实现。合并到基准分支后，对应清单项要改成「已复刻」，
并按 [screenshot-comparison.md](screenshot-comparison.md) 补一轮截图对比。

| 编号 | 分支 | 票 | 覆盖的清单项 | 合并后要做的事 |
| --- | --- | --- | --- | --- |
| A1 | `feat/15-split-workspace` | #15 | `components/WorkspacePanel.tsx` | 复核分屏布局、页签关闭语义，截图对比 |
| A2 | `feat/16-output-viewer` | #16 | `components/OutputViewer.tsx` | 复核「最近输出 / 全部输出」两种模式与复制，截图对比 |
| A3 | `feat/29-step-terminal` | #29 | `components/workflow/StepTerminal.tsx`、`SyncedTerminalPane.tsx` | 复核运行中读 screen、结束后读 transcript 的切换，截图对比 |
| A4 | `feat/30-events-timeline` | #30 | `components/workflow/EventsStrip.tsx`、`PlaybackTransport.tsx`、`ScrubBar.tsx`、`WorkflowTimeline.tsx`、`SyncedTerminalPane.tsx` | 复核事件回放与拖动条，截图对比 |
| A5 | `feat/32-compare-diagnostics` | #32 | `components/workflow/DiagnosticsExportButton.tsx`、`RunArtifacts.tsx`、`RunComparison.tsx` | 复核诊断导出与运行对比，截图对比 |
| A6 | `feat/34-workflow-editor` | #34 | `components/workflow/StepEditor.tsx`、`WorkflowBuilder.tsx`、`WorkflowFlow.tsx`、`WorkflowSpecViewer.tsx` | 复核编辑器的表单与流程图，截图对比 |

注意：这些分支现在都还没合进合并列车，其中几条的基线比 `origin/merge-train-2` 旧。
合并顺序由调度者决定，本票不动这些分支。

## B. 需要开新票的缺口

| 编号 | 缺什么 | 为什么没做 | 关联清单项 | 开票建议 |
| --- | --- | --- | --- | --- |
| B1 | 首页上的 `/health` 卡片：CAO 的逐组件探针（终端后端、provider CLI 是否装了、服务端版本） | 传输层已有 `CAOHealth.swift`，但 CAO 的 health 路由与 MuseLoop 现有的 daemon 探活是重复的：daemon 面板看的是两个常驻进程的健康，不是 CAO 服务的组件探针。要先定清楚这块信息放在系统页还是首页 | `components/HealthCard.tsx` | 开票，中优先级，范围：系统页加一块只读 health 面板 |
| B2 | profile 面板的克隆、导入导出、删除 profile | 这三个都是写操作。删除 profile 会影响已经引用它的 workflow，克隆会复制 frontmatter 里的名字，导入导出涉及文件格式，一件都做不完整就会留下坏数据。本票不改产品行为 | `components/ProfilesPanel.tsx` | 开票，中优先级，范围：profile 的克隆 / 导入导出 / 删除，带二次确认 |
| B3 | 新建 profile 的 schema 驱动表单：按 `GET /agents/profiles/schema` 渲染全部字段、实时预览、Advanced 折叠区、新建时的参数区 | 现有新建界面只写名字、说明与正文，服务端 schema 里剩下的字段一概没有入口。字段是从服务端拿的，界面得跟着 schema 走，这不是一个控件的事 | `components/ProfileCreateModal.tsx`、`components/ProfileParamsEditor.tsx` | 开票，中优先级，范围：新建 profile 的全字段表单与参数区 |
| B4 | flow 的新建、删除、cron 预设下拉 | 现有界面只有读、启用、停用、立即运行。新建 flow 要写 schedule 与命令，删除 flow 会停掉定时任务，两个都不是能顺手加的按钮 | `components/FlowsPanel.tsx` | 开票，低优先级，范围：flow 的新建与删除 |
| B5 | memory 的删除记忆、导出前的 redact 开关、关系图导出到 Obsidian vault | 删除记忆不可逆；redact 要服务端配合确认参数语义；Obsidian vault 导出是另一个格式的落地文件 | `components/MemoryPanel.tsx`、`components/MemoryGraphView.tsx`、`components/MemoryExport.tsx` | 开票，中优先级，范围：记忆的删除与导出选项 |
| B6 | 状态语义统一成「图标 + 文案 + 屏幕阅读器短语」三通道 | 现在各视图的状态是「文案 + 颜色」，颜色是唯一线索。这条要跨会话列表、workflow 列表、运行详情三处一起改，本票只做核对不碰产品行为 | `components/workflow/stateCues.tsx`、`components/StatusBadge.tsx` | 开票，中优先级，范围：状态语义统一 + 无障碍朗读 |
| B7 | 顶层崩溃兜底 | SwiftUI 没有组件级错误边界，视图崩了会直接退出进程。现在的做法是每个视图自己管显式状态，但兜不住渲染期的崩溃 | `components/ErrorBoundary.tsx` | 开票，低优先级，范围：App 级兜底与崩溃日志落盘 |
| B8 | 会话管理补齐：删除 CAO session、给单个 agent 改描述 | 删除 session 会连它的 terminal 一起没；单 agent 描述是 CAO 的 `AgentDescription`，与 profile 的职责说明是两回事，容易混 | `components/AgentPanel.tsx`、`components/DashboardHome.tsx`、`components/AgentDescription.tsx` | 开票，中优先级，范围：删除 session 与单 agent 描述 |
| B9 | 运行详情补齐：运行级结果面板、Cancel 与 Resume、「跟随运行中的步骤」、进度与运行时长 | 这些都要 CAO 运行接口的额外能力：`GET /workflows/runs/{id}/result` 的面板、运行取消与恢复、步骤跟随开关。Cancel 与 Resume 还带审批语义，容易出错 | `components/workflow/RunBar.tsx`、`RunList.tsx`、`RunResultPanel.tsx`、`RunDetail.tsx`、`runPageParts.tsx` | 开票，中优先级，范围：运行详情页补齐 |
| B10 | workflow 启动时的输入表单（按声明的 inputs 生成可编辑键值行） | 现在「运行」按钮不带输入，等于只跑默认输入。声明式 workflow 的 inputs 有类型与默认值，表单要按 workflow 的声明生成 | `components/workflow/WorkflowLauncher.tsx` | 开票，中优先级，范围：启动输入表单 |
| B11 | profile 与 flow 的过滤下拉（按 provider、按来源筛） | 这是纯界面筛选，但每个列表的数据源现在一次性全取，筛选放前端还是后端要先定 | `components/ProfilesPanel.tsx`、`components/FlowsPanel.tsx` | 开票，低优先级，可并进 B2 / B4 |

## C. 有意不做的两项

| 清单项 | 决定 | 理由 | 什么时候再议 |
| --- | --- | --- | --- |
| `main.tsx` | 不做 | 浏览器入口与 URL 片段取 token。MuseLoop 是桌面 App，token 走本机 daemon | 不再议，除非将来出 Web 版 |
| `components/ErrorBoundary.tsx` | 不做组件级等价物 | SwiftUI 没有这个机制；改为每个视图显式状态 | 顶层兜底见 B7 |

## D. 风险

- 上面 16 项「未复刻」里，15 项等 A1–A6 的分支合并就会变成「已复刻」。合并顺序若变，结论要重核。
- 票 #34（编辑器）与票 #32（运行对比）合并后，`components/workflow/` 一节的「部分复刻」项里有多半会变成「已复刻」，本票的统计口径要跟着更新。
- 本票的统计是 `origin/merge-train-2` 这个时点的快照，不是终态。
