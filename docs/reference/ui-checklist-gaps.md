# 复刻清单缺项待办（票 #49 起，票 #52 复核）

对应清单：[ui-checklist.md](ui-checklist.md)（基准 `origin/dev` = `bb3c1c4`，2026-12-18 复核，票 #52）。
统计口径对应这个时点：`bb3c1c4` 是第三轮合并（#51 六条 + #52 B1–B14 + 收尾脚本 + DMG 安装包），
这一轮把 B1–B14 逐条按合并后的代码重核了一遍，B 表里的 14 条全部改成「已做」。

每条写清：缺什么、为什么没做、要不要开票。没有「以后再说」。

## A. 等合并的分支（已复核，2026-12-18，票 #52；第二轮口径）

这六项原来清单里是「未复刻」，分支已经全部合进 `dev`，本轮按代码复核了结论。
复核依据的 commit 见下表；清单里的结论已按这一列改过。
按 [screenshot-comparison.md](screenshot-comparison.md) 的截图对比仍要人在有桌面会话的机器上点一遍。

| 编号 | 分支 | 票 | 覆盖的清单项 | 合入的 commit | 复核结论（2026-12-18） |
| --- | --- | --- | --- | --- | --- |
| A1 | `feat/15-split-workspace` | #15 | `components/WorkspacePanel.tsx` | `e04b7c4` | **部分复刻**：1 / 2 / 4 格、关格、focus 有了；CAO 的 session 侧栏、agent 页签、attention 标记、字号、搜索没有 |
| A2 | `feat/16-output-viewer` | #16 | `components/OutputViewer.tsx` | `e04b7c4` | **已复刻**：last / full 两种模式、复制去 ANSI、刷新、关闭都在（`Output/OutputViewerView.swift`，挂在终端详情页） |
| A3 | `feat/29-step-terminal` | #29 | `components/workflow/StepTerminal.tsx`、`SyncedTerminalPane.tsx` | `a849c4b` | StepTerminal **部分复刻**（只读、实时流 + screen / transcript 退路都有了，缺 CAO 的大号 console 变体）；SyncedTerminalPane 当时**仍未复刻**，转 B13；B13 在第三轮包 04（`a5a583d`）已做 | 
| A4 | `feat/30-events-timeline` | #30 | `components/workflow/EventsStrip.tsx`、`PlaybackTransport.tsx`、`ScrubBar.tsx`、`WorkflowTimeline.tsx`、`SyncedTerminalPane.tsx` | `dd3924b`（回放另见 `98032bf`） | PlaybackTransport / ScrubBar / WorkflowTimeline **已复刻**；EventsStrip **部分复刻**（有整页事件流，没有 CAO 那条最近三条 chip 条）；SyncedTerminalPane 转 B13（第三轮包 04 `a5a583d` 已做） |
| A5 | `feat/32-compare-diagnostics` | #32 | `components/workflow/DiagnosticsExportButton.tsx`、`RunArtifacts.tsx`、`RunComparison.tsx` | `06e339b` | 三项**全部已复刻**（诊断导出落盘 JSON、产物清单与正文、按步骤对齐的运行对比） |
| A6 | `feat/34-workflow-editor` | #34 | `components/workflow/StepEditor.tsx`、`WorkflowBuilder.tsx`、`WorkflowFlow.tsx`、`WorkflowSpecViewer.tsx` | `e04b7c4` | StepEditor / WorkflowBuilder / WorkflowSpecViewer **部分复刻**（表单、校验、保存、content_hash 冲突保护有了，clone-from、双向编辑、流程图预览没有）；WorkflowFlow 当时**仍未复刻**，转 B14；B14 在第三轮包 07（`80b2e28`）已做 | 

复核方式：只读代码（未跑构建、未启动 App），对照参考源码 `/Users/csb/Desktop/museloop-ref`（CAO v2.5.5）的同名 `.tsx` 逐个看行为口径。
结论只到代码层，画面的位置与动效仍要人工点验。

## B. 第三轮已做完的缺口（B1–B14）

这 14 条原来都挂着「开票」，第三轮九个功能包把它们全做完了，2026-12-18 按合并后的 `bb3c1c4`
逐条复核过。复核方式：只读代码（按票 #52 的边界没跑构建、没启动 App），对照参考源码
`/Users/csb/Desktop/museloop-ref`（CAO v2.5.5）的同名 `.tsx` 看行为口径。

| 编号 | 原来缺什么 | 现在在哪 | 合入的 commit | 复核日期 | 清单里的结论 |
| --- | --- | --- | --- | --- | --- |
| B1 | 首页上的 `/health` 卡片：逐组件探针（终端后端、provider CLI 是否装了、服务端版本） | `HealthPanelView.swift`、`HealthPanelModel.swift`、`MuseLoopKit/Backend/CAOHealthProbe.swift`，挂在系统页 | 包 01 `2bd2a16` | 2026-12-18 | `components/HealthCard.tsx` → 已复刻（放在系统页，不在首页） |
| B2 | profile 的克隆、导入导出、删除 | `ProfileActionsModel.swift`、`ProfileListView.swift`、`MuseLoopKit/Backend/CAOProfileLifecycle.swift` | 包 02 `a90cb46` | 2026-12-18 | `components/ProfilesPanel.tsx` → 已复刻 |
| B3 | 新建 profile 的 schema 驱动表单：全字段、实时预览、Advanced 折叠区、参数区 | `ProfileCreateView.swift`、`ProfileCreateModel.swift`、`MuseLoopKit/Backend/CAOProfileSchema.swift` | 包 02 `a90cb46` | 2026-12-18 | `components/ProfileCreateModal.tsx`、`components/ProfileParamsEditor.tsx` → 已复刻 |
| B4 | flow 的新建、删除、cron 预设下拉 | `FlowListView.swift`、`FlowListModel.swift`、`MuseLoopKit/Backend/CAOFlowSchedule.swift` | 包 03 `362eaa4` | 2026-12-18 | `components/FlowsPanel.tsx` → 已复刻 |
| B5 | 记忆的删除、导出前 redact 开关、关系图导出到 Obsidian vault | `MemoryPanelView.swift`、`MemoryPanelModel.swift`、`MemoryGraphModel.swift`、`MuseLoopKit/Backend/CAOMemoryGraphExport.swift` | 包 04 `a5a583d` | 2026-12-18 | `components/MemoryPanel.tsx`、`components/MemoryGraphView.tsx` → 已复刻；`components/MemoryExport.tsx` → 仍部分复刻（scope_id 不能手填） |
| B6 | 状态语义统一成「图标 + 文案 + 屏幕阅读器短语」三通道 | `MuseLoopKit/StateCue.swift`、`StateCueView.swift`，会话列表 / workflow 列表 / 运行详情共用 | 包 05 `ef452f6` | 2026-12-18 | `components/workflow/stateCues.tsx` → 已复刻；`components/StatusBadge.tsx` → 仍部分复刻（CAO 的脉冲动效没做） |
| B7 | App 级崩溃兜底 + 崩溃日志落盘 | `CrashBoundaryView.swift`（兜住整窗内容）、`MuseLoopKit/Logging/CrashGuard.swift`（落盘） | 包 05 `ef452f6` | 2026-12-18 | `components/App.tsx` 仍部分复刻（左侧导航栏等）；`components/ErrorBoundary.tsx` 仍「有意不做」，但 App 级兜底这条不再悬着 |
| B8 | 删除 CAO session、给单个 agent 改描述 | `SessionDeleteSheet.swift`、`SessionAgentDescriptionSheet.swift`、`MuseLoopKit/Backend/CAOAgentDescription.swift`、入口 `SessionListView.swift` | 包 06 `aa62c9a` | 2026-12-18 | `components/AgentDescription.tsx` → 已复刻；`components/AgentPanel.tsx`、`components/DashboardHome.tsx` → 仍部分复刻（列表里没有内联输出；首页没有 provider 全量下拉） |
| B9 | 运行详情补齐：运行级结果面板、Cancel 与 Resume、跟随运行中的步骤、进度与运行时长 | `WorkflowRunDetailView.swift`、`WorkflowRunDetailModel.swift`、`MuseLoopKit/Backend/CAOWorkflowRunResult.swift` | 包 06 `aa62c9a` | 2026-12-18 | `components/workflow/RunResultPanel.tsx` → 已复刻；`RunBar.tsx`、`RunList.tsx`、`RunDetail.tsx`、`runPageParts.tsx` → 仍部分复刻（More 菜单、列表行的进度与时长、四个页签、slide-over、agent 头像） |
| B10 | workflow 启动时的输入表单（按声明的 inputs 生成可编辑键值行） | `WorkflowListView.swift` 的「带输入运行…」与输入表单、`WorkflowListModel.swift`、`MuseLoopKit/Backend/CAOWorkflowInputForm.swift` | 包 03 `362eaa4` | 2026-12-18 | `components/workflow/WorkflowLauncher.tsx` → 仍部分复刻（输入草稿不持久化） |
| B11 | profile 与 flow 的过滤下拉（按 provider、按来源筛） | `ProfileListView.swift` / `ProfileListModel.swift`、`FlowListView.swift`、`MuseLoopKit/Backend/CAOFlowFilter.swift` | 包 02 `a90cb46`（profile）、包 03 `362eaa4`（flow） | 2026-12-18 | 并进 `components/ProfilesPanel.tsx`、`components/FlowsPanel.tsx` → 已复刻（筛选在前端做，CAO 在服务端） |
| B12 | CAO 的「站点只读预设」`ui-presets.json` | `TaskDeliveryView.swift`、`TaskDeliveryModel.swift`、`MuseLoopKit/Backend/CAOUIPresets.swift`；装 profile 一侧的只读 chip 在 `ProfileTemplateInstallView.swift` | 包 01 `2bd2a16` | 2026-12-18 | `components/PromptPresets.tsx` → 已复刻 |
| B13 | 时间线选中某个事件时联动显示那一步的终端 | `Terminal/SyncedTerminalPaneView.swift`、`MuseLoopKit/Backend/CAOSyncedTerminalPane.swift` | 包 04 `a5a583d` | 2026-12-18 | `components/workflow/SyncedTerminalPane.tsx` → 已复刻 |
| B14 | workflow 流程图（编排器节点 → 步骤节点 → 带调用类型的连线） | `WorkflowFlowView.swift`、`MuseLoopKit/Workflow/WorkflowFlowGraph.swift`，编辑器与运行页共用 | 包 07 `80b2e28` | 2026-12-18 | `components/workflow/WorkflowFlow.tsx` → 已复刻（`StepRail.tsx` 仍部分复刻：竖向 stepper 连线、每步时长与 agent 名没有） |

清单位置：都在 `origin/dev` = `bb3c1c4` 上复核的，改判前后的四类计数见 [ui-checklist.md](ui-checklist.md) 文首与本文 D 段。

## C. 有意不做的两项

| 清单项 | 决定 | 理由 | 什么时候再议 |
| --- | --- | --- | --- |
| `main.tsx` | 不做 | 浏览器入口与 URL 片段取 token。MuseLoop 是桌面 App，token 走本机 daemon | 不再议，除非将来出 Web 版 |
| `components/ErrorBoundary.tsx` | 不做组件级等价物 | SwiftUI 没有这个机制；改为每个视图显式状态 | 顶层兜底（B7）在第三轮包 05 做了 App 级的，与这个组件无关 |

## D. 风险

票 #52 一共过了三轮，每轮改了什么分开记，别混着看。

### 第一轮：按代码复核 A1–A6（初稿）

- A1–A6 六个分支已全部合进 `dev`，清单里原来 16 项「未复刻」只剩 3 项：
  `components/HealthCard.tsx`（B1）、`components/workflow/SyncedTerminalPane.tsx`（B13）、`components/workflow/WorkflowFlow.tsx`（B14）。
- 计数从 18 / 21 / 16 / 2 变成 26 / 26 / 3 / 2，合计仍是 57。
- 这一轮只动了 A1–A6 覆盖的 15 个条目，加上受影响的几个「部分复刻」条目（AgentPanel、DashboardHome、
  WorkflowsPanel、RunDetail、StepConsole）的缺口文字。
- B 表新增 B12 / B13 / B14。

### 第二轮：统一口径（有缺口即部分复刻）

- 文首定了口径：有缺口就是「部分复刻」，不管缺口多小；例外只有「有意不做」与「缺口不在本组件上」。
- 据此改判的有 4 项：`components/workflow/StepTerminal.tsx`（缺大号 console 变体）、`components/PromptPresets.tsx`
  （缺部署方只读预设）、`components/ConfirmModal.tsx`（缺打字确认与 details 键值表）、`components/StatusBadge.tsx`（缺脉冲动效）。
- 计数从 26 / 26 / 3 / 2 变成 22 / 30 / 3 / 2，合计仍是 57。

### 第三轮：基线与文档一致性

- 基线从 `d2a28ff` 前进到 `eea0d06`（票 #54，只改 `HCError.swift` 与两个自检文件，不碰这 57 个界面组件），
  结论不变，统计口径对应 `eea0d06` 这个时点。
- B7 的关联清单项原来指向「有意不做」的 `components/ErrorBoundary.tsx`，自相矛盾；改成指向 `components/App.tsx`，
  并写清 B7 要的是 App 入口那一层的兜底，不是组件级错误边界的等价物。
- 计数不变：22 / 30 / 3 / 2，合计 57。

### 第四轮：功能包收口（B1–B14 做完，基准 `bb3c1c4`）

- 基线从 `eea0d06` 前进到 `bb3c1c4`（第三轮合并：#51 六条 + #52 B1–B14 + 收尾脚本 + DMG 安装包）。
- B1–B14 逐条按合并后的代码重核，B 表 14 条全部标成「已做」，写清实现位置、合入的 commit 与复核日期。
- 清单改判 13 项（10 项从「部分复刻」改、3 项从「未复刻」改）：
  `components/HealthCard.tsx`、`components/workflow/SyncedTerminalPane.tsx`、`components/workflow/WorkflowFlow.tsx`
  从「未复刻」改；`components/AgentDescription.tsx`、`components/FlowsPanel.tsx`、`components/MemoryGraphView.tsx`、
  `components/MemoryPanel.tsx`、`components/ProfileCreateModal.tsx`、`components/ProfileParamsEditor.tsx`、
  `components/ProfilesPanel.tsx`、`components/PromptPresets.tsx`、`components/workflow/RunResultPanel.tsx`、
  `components/workflow/stateCues.tsx` 从「部分复刻」改。
- 计数从 22 / 30 / 3 / 2 变成 35 / 20 / 0 / 2，合计仍是 57。
- 这一轮没改产品代码，只改 `docs/reference/` 下的三份文档；按票 #52 的边界没有跑构建、没有启动 App。

### 剩下的风险

- 本次结论是代码层复核（票 #52 的边界是不跑构建、不启动 App）。截图对比仍要人在有桌面会话的机器上点，
  清单里标了「待人工点验」的条目就是等这一步的。
- 这次的统计是 `origin/dev` = `bb3c1c4` 这个时点的快照，后面再合分支要重核。
- 未复刻归零不代表全对上了：还有 20 项「部分复刻」，每项的缺口都写在清单里；这些缺口要么开新票，要么按口径继续记着。

## E. 核对脚本

清单的条目数、四类计数相加、与参考源码的文件名对照，用下面这段脚本核。
跑法（脚本不入库，见本段末尾的说明）：

    python3 /tmp/check_checklist.py docs/reference/ui-checklist.md /Users/csb/Desktop/museloop-ref

```python
#!/usr/bin/env python3
"""核对 ui-checklist.md：条目数、四类计数相加、57 个 tsx 文件名与参考源码一致。"""
import io, re, sys, os

CHECKLIST = sys.argv[1]
REF = sys.argv[2]

text = io.open(CHECKLIST, encoding='utf-8').read()

# 1. 条目：`- [x] `xxx.tsx` — 结论`
item_re = re.compile(r'^- \[[ x]\] `([^`]+)` — (.+)$', re.M)
items = [(m.group(1), m.group(2)) for m in item_re.finditer(text)]

cats = ['已复刻', '部分复刻', '未复刻', '有意不做']
counts = {c: 0 for c in cats}
unknown = []
for name, verdict in items:
    hit = [c for c in cats if verdict.startswith(c)]
    if not hit:
        unknown.append((name, verdict))
    else:
        counts[hit[0]] += 1

print('条目数            :', len(items))
for c in cats:
    print('%-14s:' % c, counts[c])
print('四类相加          :', sum(counts.values()))
print('结论无法归类的条目:', unknown if unknown else '无')

# 2. 参考源码里的 tsx（排除测试）
ref_files = set()
for root, dirs, files in os.walk(os.path.join(REF, 'web', 'src')):
    for f in files:
        if f.endswith('.tsx') and not re.search(r'(test|spec)\.tsx$', f):
            ref_files.add(os.path.relpath(os.path.join(root, f), os.path.join(REF, 'web', 'src')))

listed = set(n for n, _ in items)
print('参考源码 tsx 数   :', len(ref_files))
print('清单里的文件名数  :', len(listed))
print('清单多出来的      :', sorted(listed - ref_files) or '无')
print('清单漏掉的        :', sorted(ref_files - listed) or '无')

ok = (len(items) == 57 and sum(counts.values()) == 57 and not unknown
      and listed == ref_files and len(ref_files) == 57)
print('核对结果          :', '通过' if ok else '不通过')
sys.exit(0 if ok else 1)
```

脚本放在 `/tmp` 跑（不入库：`scripts/` 下已经有不少脚本，再加一个只有本票用得上的脚本不合这条目的规矩）。
2026-12-18 在 `bb3c1c4` 上的真实输出：

```
条目数            : 57
已复刻           : 35
部分复刻         : 20
未复刻           : 0
有意不做         : 2
四类相加          : 57
结论无法归类的条目: 无
参考源码 tsx 数   : 57
清单里的文件名数  : 57
清单多出来的      : 无
清单漏掉的        : 无
核对结果          : 通过
```
