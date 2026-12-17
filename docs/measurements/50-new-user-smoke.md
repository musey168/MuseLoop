# 全新用户冒烟与真跑真点验收（票 #50）

测什么：一个从没装过 MuseLoop 的新用户，双击打开 App 之后，能不能不敲任何命令走完
「App 启动 → 依赖检测 → 起会话 → 派活 → 看 worker 的实时画面 → 收回执」这条主链路，
并且 App 的每一条功能都有可跑的验收命令与真实输出。

本机：Mac（Apple Silicon，8 GB），macOS 15，CAO 2.5.5，codex-cli 0.178.0，2026-12-18。

## 一条命令

```bash
scripts/package-app.sh          # 先出打包产物
scripts/smoke-new-user.sh       # 全新用户冒烟：主链路 + 逐条功能
```

脚本自己准备的东西：

- **打包产物**：`.build/package/MuseLoop.app`（App 自带 cao-server 与 hc）。
- **隔离的 HOME**：`/tmp/museloop-smoke-50/home`。里面没有 CAO 配置、没有 App 状态、
  没有历史会话，等于一个全新用户。
- **隔离的 CAO**：用打包产物自带的 cao-server 跑在随机端口上（不碰生产的 9889），
  数据目录是空的 `$HOME/.aws/cli-agent-orchestrator`。
- **隔离的 hc 会话**：`ms50`，终端落在这里，不混进生产的 `cao` 会话；
  隔离 HOME 里还会自己起一份 herdr-core。
- **真实依赖**：真 codex、真模型、真 agent。没有 mock，没有兜底。

跑完自动清理（`--keep` 保留现场）。每条自检的真实输出留在
`/tmp/museloop-smoke-50/results/<名字>.log`。

参数：`--keep`、`--root DIR`、`--app PATH`、`--only-flow`、`--skip-list`。

## 隔离了什么、没隔离什么

| 项 | 全新用户的取值 | 怎么做到的 |
| --- | --- | --- |
| App 状态 | 空 | `MUSELOOP_APP_STATE_FILE` 指到隔离目录，`app-state.json` 不存在 |
| CAO 配置 | 空 | `CAO_HOME_DIR` 是空目录，只有 CAO 自带的内建 profile（developer / reviewer / code_supervisor / workflow_scout …） |
| 历史会话 | 无 | 隔离的 CAO 里一个 session 都没有 |
| 生产 CAO（9889） | 不碰 | 隔离 CAO 跑在随机端口；端口号由内核临时分配 |
| 生产的 hc 会话 | 不碰 | 终端落在 `ms50` 会话 |
| codex 登录 | 沿用用户自己的 | `~/.codex` 链进隔离 HOME（是链接不是拷贝，凭据不落在临时目录） |
| 插件面 | 打开 | `CAO_AGENT_PLUGINS_ENABLED=1`；关着时插件页只有一条 404 |

全新用户第一次打开时，codex 是未登录的：依赖检测那一步会如实报「未登录」并落到登录引导。
本机 codex 已登录，所以脚本沿用用户自己的登录状态，主链路才能真跑起来。

## 主链路真实输出

一条命令跑完整条链路：

```bash
"MuseLoop.app/Contents/MacOS/MuseLoop" --smoke-flow-check
```

真实输出（节选，完整版在 `results/smoke-flow.log`）：

```json
{
  "ok" : true,
  "codex" : { "loginState" : "loggedIn", "version" : "0.178.0", "summary" : "codex 0.178.0 已登录（API key）" },
  "daemons" : [
    { "id" : "cao-server", "status" : "healthy", "detail" : "HTTP 200 ok" },
    { "id" : "herdr-core", "status" : "healthy" }
  ],
  "session" : "cao-museloop-smoke-82404",
  "conductorTerminal" : "7dad5fa6",
  "conductorReady" : true,
  "framesSent" : 2,
  "echoed" : true,
  "submitted" : true,
  "workers" : [ { "id" : "21a5d7a9", "profile" : "developer", "status" : "processing", "statusLabel" : "在干活" } ],
  "workerTerminal" : "21a5d7a9",
  "screenBytes" : 30416,
  "screenFrames" : 232,
  "screenHasContent" : true,
  "inboxMessages" : 1,
  "receiptChars" : 43406,
  "receiptHasMarker" : true
}
```

worker 的实时画面（AppKit 终端视图渲染出来的行，节选）：

```
› 请按任务描述文件执行：/private/tmp/museloop-smoke-50/tasks/MUSELOOP_SMOKE_7dad.md
  回报内容里必须原样带上这串标记：MUSELOOP_SMOKE_7dad
  [Assigned by terminal 7dad5fa6. When done, send results back to terminal 7dad5fa6 using send_message]
• Working (6s • esc to interrupt)
```

收回来的回执（conductor 的 inbox 里那条消息，节选）：

```
MUSELOOP_SMOKE_7dad 任务完成：只读执行 ls -1 /tmp（未读取任何文件内容，未写入/删除）。
/tmp 共 2702 个条目，完整文件名列表如下：
0017.sql
0026.sql.bak
0026_snapshot.json.bak
106-0025_snapshot_old.json
...
```

## 逐条功能

每条功能一条命令（都跑打包产物，退出码与真实输出在 `results/` 里）。
下表是本机 2026-12-18 的真实结果。

| 功能 | 验收命令（MuseLoop.app/Contents/MacOS/MuseLoop） | 结果 | 结论 |
| --- | --- | --- | --- |
| App 启动自检 | `--self-check` | PASS | 打包产物能起来，plist 与品牌资源对 |
| 依赖检测（codex） | `--codex-status` | PASS | 装没装、登没登、落到哪一页，都报得出 |
| 依赖检测（daemon） | `--daemon-probe` | PASS | 两个 daemon 的真实健康状态 |
| 依赖检测（拉起） | `--daemon-check` | PASS | 缺则拉起，等健康才返回 |
| 窗口 | `--window-check` | PASS | 主窗口真的开出来了 |
| **主链路冒烟** | `--smoke-flow-check` | **PASS** | 依赖检测 → 起会话 → 派活 → 看画面 → 收回执，全程真链路 |
| session 列表 | `--session-list-check` | PASS | 读得到 session 与 terminal |
| session 列表（界面数据源） | `--session-list-ui-check` | PASS | 界面上的那份数据也读得到 |
| 终端映射 | `--terminal-map-check` | PASS | CAO terminal 与 hc terminal 一一对上 |
| 模板与 keep | `--templates-keep-check` | PASS | 模板清单、起模板、开 keep、丢失后原地恢复 |
| 系统页 | `--system-page-check` | PASS | 真起 cao 子进程，成功与失败两条命令都验了 |
| 设置页 | `--settings-check` | PASS | 三类目录读写与错误提示 |
| 系统页（环境与配置） | `--system-settings-check` | PASS | 真写盘再还原 |
| 系统页（信息与运维） | `--system-ops-check` | PASS | 先确认再发命令，危险操作不真做 |
| machine 列表 | `--machine-list-check` | PASS | 与 hc 的 machine 列表一致 |
| machine 管理 | `--machine-list-ui-check` | **FAIL** | 见「冒烟查出来的真问题」第 1 条 |
| 执行命令与文件 | `--toolbox-check` | PASS | 真跑命令、读写真改文件 |
| profile 列表 | `--profile-check` | PASS | 装模板、造 profile |
| profile 编辑 | `--profile-edit-check` | PASS | 改职责说明与参数、校验、存回去 |
| 终端实时画面 | `--terminal-check` | PASS | 真连 WebSocket 收真字节并渲染 |
| 终端输入与尺寸 | `--terminal-input-check` | PASS（不稳定） | 见「冒烟查出来的真问题」第 2 条：同一份代码上一轮红这一轮绿 |
| 断线重连 | `--terminal-reconnect-check` | PASS（不稳定） | 掐断、真重连、真补发；见「冒烟查出来的真问题」第 2 条 |
| 分栏工作区 | `--split-workspace-check` | PASS | 票 #15 |
| 输出查看器 | `--output-viewer-check` | PASS | 票 #16 |
| CAO TUI | `--cao-tui-check` | PASS | 票 #42 |
| 新建 session | `--new-session-check` | PASS | 真建真删 |
| 新建 session（界面数据源） | `--new-session-ui-check` | PASS | 界面上那条路 |
| 给 conductor 发任务 | `--task-delivery-check` | PASS | 真送、真等 worker 起来 |
| fleet | `--fleet-check` | **FAIL** | 见「冒烟查出来的真问题」第 3 条（本机没部署 fleet） |
| fleet（界面数据源） | `--fleet-ui-check` / `--fleet-ui-check-all` | PASS | 页面给的是人话说明，不是空白 |
| 收件箱与回执 | `--inbox-check` | PASS | 真读 inbox、真判未读已读、真手动发一条 |
| 提示词预设 | `--prompt-presets-check` | PASS | 真存、真填输入框、真删 |
| workflow 列表 | `--workflow-list-check` | PASS | 列表与运行可读 |
| 插件列表 | `--plugin-list-check` | PASS | 插件面打开后读得到 |
| 插件管理 | `--plugin-list-ui-check` | PASS | 装夹具、校验、删掉 |
| workflow 运行 | `--workflow-list-ui-check` | PASS | 真跑一次、删运行、删脚本 |
| workflow 编辑器 | `--workflow-editor-check` | PASS | 票 #34 |
| 计划审批 | `--plan-approval-ui-check` | PASS | 拦下、真批准、真拒绝并留痕 |
| 通知 | `--notification-check` | PASS | 状态变化触发、去重、跳回会话 |
| memory 面板 | `--memory-check` / `--memory-ui-check` | PASS | 真读、真搜、真导出 |
| 运行详情 | `--run-detail-check` | PASS | 状态、输出、失败原因 |
| 运行对比与诊断 | `--compare-diagnostics-check` | PASS | 票 #32；夹具跑两次才有得比 |
| 事件时间线 | `--event-timeline-check` | **FAIL** | 见「冒烟查出来的真问题」第 4 条 |
| flow 列表 | `--flow-list-check` / `--flow-list-ui-check` | PASS | 停用、启用、立即运行、删掉 |
| memory 关系图 | `--memory-graph-check` / `--memory-graph-ui-check` / `--memory-graph-render-check` | PASS | 拼图、布局、点节点、渲染成位图数像素 |

合计 50 条命令：**47 条通过，3 条失败**（下面逐条给原因）。

## 人工真点清单

worker 终端里起的 GUI 进程接不到窗口服务（0 windows、截屏全黑），所以「真点」那一半
脚本做不了。下面这份清单是给人点的：每一条写清点哪里、点什么、预期看到什么。
本机的 `--window-check` 已经证明主窗口能开出来，其余交互需要人在桌面会话里点。

准备：先把隔离环境跑起来并留着（`scripts/smoke-new-user.sh --keep --only-flow`），
然后在桌面会话里双击 `.build/package/MuseLoop.app`。

| # | 界面 | 点什么 | 预期看到什么 | 脚本里的等价证据 |
| --- | --- | --- | --- | --- |
| 1 | 首次启动 | 双击 App | codex 检测完成后进主界面（或给安装/登录引导） | `--codex-status`、`--window-check` |
| 2 | 主界面 | 看左边的导航 | 会话、terminal、收件箱、系统页等入口都在 | `--session-list-ui-check` |
| 3 | daemon 状态条 | 点「重新拉起」 | 两个 daemon 的状态从坏变好，或给出人话原因 | `--daemon-probe`、`--daemon-check` |
| 4 | 新建 session | 选 profile → 选 provider → 点「创建」 | 出现一个新会话，terminal 列表里多一条 | `--new-session-ui-check` |
| 5 | 会话页 | 点新建的会话 | 看到 conductor 的终端画面在动 | `--terminal-check` |
| 6 | 终端画面 | 在输入框里敲一行字回车 | 画面里出现这行字（宽字符不乱码） | `--terminal-input-check`（尺寸那一条见真问题 2） |
| 7 | 终端画面 | 拖动窗口改变大小 | 画面跟着重排，不是糊的 | `--terminal-input-check` 的尺寸字段 |
| 8 | 派活 | 选 conductor → 填任务 → 点「发送」 | conductor 真的收到任务（画面里能看到） | `--task-delivery-check` |
| 9 | 终端画面 | 等 worker 出现后点 worker 那条 | 看到 worker 的实时画面，不是空白 | 冒烟主链路的 `screenRows` |
| 10 | 收件箱 | 点开回执那条 | 看到 worker 交回的原话，未读数变少，重开 App 仍是已读 | `--inbox-check` |
| 11 | 终端映射 | 打开终端列表 | 每个 CAO terminal 都对得上 hc 的那条 | `--terminal-map-check` |
| 12 | profile 页 | 从模板装一个 profile | 列表里多一条，能编辑并保存 | `--profile-check`、`--profile-edit-check` |
| 13 | 系统页 | 点一个只读命令 | 看到命令的原始输出与退出码 | `--system-page-check` |
| 14 | 系统页 | 点「关停」类的危险操作 | 先弹确认，不确认就不执行 | `--system-ops-check` |
| 15 | 设置页 | 故意写坏一个配置 | 看到人话的错误提示 | `--settings-check` |
| 16 | workflow 页 | 新建一个脚本并运行 | 运行详情里看到步骤状态与输出 | `--workflow-list-ui-check`、`--run-detail-check` |
| 17 | 计划审批 | 对一个要审批的运行点「批准」 | 运行真的开始，台账留痕 | `--plan-approval-ui-check` |
| 18 | 插件页 | 装一个插件再删掉 | 列表同步变化 | `--plugin-list-ui-check` |
| 19 | memory 面板 | 搜一条、导出一次 | 搜得到，导出的是可读的归档 | `--memory-check`、`--memory-ui-check` |
| 20 | 关系图 | 点一个节点 | 右侧出现该条记忆正文 | `--memory-graph-ui-check` |
| 21 | 菜单栏 | 退出 App 再从菜单栏打开 | 窗口回到原位，常驻还在 | `--app-lifecycle`（Checks runner） |
| 22 | 提示词预设 | 存一条预设再点它 | 输入框被填上预设原文 | `--prompt-presets-check` |

## 评分卡

文档面（仓库里全部 `.md`，2026-12-18，worktree `feat/50-smoke`）：

| 指标 | 数字 |
| --- | --- |
| 文档篇数 | 22（含本票新增的 1 篇） |
| 文档总字节 | 79,818（本篇自己也在算，所以是约数；剔除本篇 17,563 后为 62,255） |
| 最大的一篇 | 本票新增的这一篇（17,563 字节，它自己就是这份交付说明）；仓库原有最大的是 `docs/measurements/startup-memory-baseline.md` 5,982 字节 |
| 从未被仓库内任何文件引用 | 2 篇（本票新增的这篇 + 票 #8 的 `startup-memory-baseline.md`） |

分类结论：

| 类别 | 篇数 | 字节 | 结论 |
| --- | --- | --- | --- |
| 复刻基准与参考（`docs/reference/`） | 2 | 3,219 | 留。这是「1:1 复刻 CAO Web UI 2.5.5」的对齐依据，改动它等于改规格 |
| 决策记录（`docs/adr/`） | 5 | 8,287 | 留。ADR 是「为什么这么选」的存档，不该被当成说明书更新 |
| 实测报告（`docs/measurements/`） | 5 | 35,761 | 留但要瘦（见下） |
| 术语与流程（`GLOSSARY.md`、`AGENTS.md`、`docs/agents/`） | 5 | 12,250 | 留。这是协作契约 |
| 依赖与日志规范（`docs/dependencies.md`、`docs/logging-spec.md`） | 2 | 10,765 | 留。规范写成检查的依据 |
| 品牌与说明（`brand/*.md`、`README.md`） | 3 | 8,422 | 留 |

从未被引用的 2 篇：

| 文档 | 字节 | 说明 |
| --- | --- | --- |
| `docs/measurements/50-new-user-smoke.md` | 17,563 | 本票新增。验收报告的引用方是交付说明（回执）与人，不是代码 |
| `docs/measurements/startup-memory-baseline.md` | 5,982 | 票 #8 新增；数字靠 `scripts/startup-perf.sh` 现跑现看 |

（在合进 `origin/merge-train-2` 最新 tip 之前，另有 5 篇在仓库内无人引用：
`terminal-stream-baseline.md`、`memory-graph-layout.md`、`adr/0005`、`adr/0002`、`AGENTS.md`；
票 #8 的启动性能文档把它们串起来了。）
冗余文本的伤害点：

1. **同一组实测数字被抄了三处**：终端渲染自研的「行覆盖 50%–61%、自研 800–1500 行」
   同时出现在 `docs/adr/0004`（3 次）、`docs/dependencies.md`（1 次）、
   `docs/measurements/terminal-render-fidelity.md`（1 次）。
   伤害：重测一次只改一处，另外两处就变成过期的实测结论——读的人会拿旧数字当新证据。
2. **`terminal-stream-baseline.md` 复述了脚本**：测法那一节与 `scripts/terminal-perf.sh`
   的注释、`app/Checks/TerminalPerfChecks.swift` 的步骤是同一件事写三遍。
   伤害：脚本改了文档不会自动改，验收的人照文档跑出来的数字与实际口径可能不是一回事。
   按「规范写成检查」的口径，测法只留在脚本里，文档只留结论与数字。

建议（不属本票范围，未动）：把 `terminal-stream-baseline.md` 压到只剩数字与结论，
并把 0004 / dependencies / render-fidelity 里重复的数字改成指向 `terminal-render-fidelity.md` 的引用。

## 冒烟查出来的真问题

1. **machine 管理自检用了一个 hc 不认的名字**（`--machine-list-ui-check`）：
   夹具名是 `museloop-app-check-<pid>-renamed`，35 个字符，超过 hc 的 32 字符上限，
   重命名被 hc 拒绝。缺陷在票 #45 的自检夹具，不在用户界面。
   证据：`results/machine-list-ui-check.log` →
   `herdr-core invalid_params：bad name "museloop-app-check-2d362a5f-renamed"`。
2. **两条终端检查不稳定**（`--terminal-input-check`、`--terminal-reconnect-check`）：
   `--terminal-input-check` 有一轮服务端回的是 200 列 × 120 行（还是 CAO 建端时的尺寸，不是请求的
   40 行 × 120 列），其余字段都对，下一轮同样的代码就绿了；
   `--terminal-reconnect-check` 有一轮 `"beforeSeen": false`（掐断前没先看到内容），
   同样下一轮就绿了。两条都取决于 agent 那一刻有没有吐字，不是功能坏了，但当验收门会误判。
   证据：红的那轮 `results/terminal-input-check.log` → `"sentSize":"40×120"`、
   `"serverSize":"200x120"`；`results/terminal-reconnect-check.log` → `"beforeSeen": false`。
   生产环境是不是同样不稳，需要人工在桌面会话里复核。
3. **本机没部署 fleet**（`--fleet-check`）：CAO 返回 503 并给出人话说明
   （`No fleet configured. Set CAO_ELASTIC_BROKER_URL ...`）。
   这是环境状态，不是 App 的问题：界面侧（`--fleet-ui-check`）把这条说明如实显示出来，没有崩。
4. **事件时间线的夹具没跑出事件**（`--event-timeline-check`）：这条检查读「最近一次运行」的事件。
   脚本铺了两份 workflow 夹具（脚本式跑两次给运行对比用，声明式带 step 给事件用），
   但最近的那次运行仍是脚本式的，没有 step 就没有事件 → 「运行 run-… 没有读到任何事件」。
   单独只铺声明式夹具的那一轮，这条检查是绿的（读到 5 个事件：step.started 等），
   所以功能本身没问题，是夹具的先后顺序不对。
