# 编排栈方案：paseo → CAO + herdr-core

> 记录时间：2026-12-17（会话内调研产出）
> 状态：方案已定，待执行
> 关联：本文是"目标/现状/约束/验收/组件清单"的定稿记录；执行产物（profile、模板、配置、脚本）另立文件。

---

## 目标（我的复述）

你要把现在这套「paseo 太重、agent 干着干着跑题/忘事」的编排体系换成一套**更轻、更稳**的：

- **大脑**是一个便宜可靠的调度角色，负责分解、派活、验收、纠偏，**不写代码**；
- **工人**是 codex CLI，真正实现；
- **编排层**要提供：角色契约、结构化委派、持久任务状态、跨会话记忆、独立复核门——这些是治「跑题/幻觉/忘事」的关键；
- **执行层**用你已有的 herdr-core，进程保活、状态用原生事件而不是正则猜；
- **界面**你自己在浏览器里看，随时能看画面、知道谁在等谁；
- 模型只用 **minimax-cn 的 M3.1-Flash 和 M4**（key 已经在环境里），codex 那侧另算；
- 目标结果是：**卸载 paseo（10.4G / 630MB 常驻）后，能力不降反升，token 花在写代码上而不是花在"想起自己在干嘛"上**。

## 现状（实测，非推测）

- **在用**：paseo 0.21.4（`Paseo.app` 576MB + `~/.paseo` **9.8G**，其中 `worktrees` 7.5G 是你真实的 git worktree；常驻 ~630MB，Electron 多进程 + Daemon + Supervisor + plugin×3 + node-pty terminal-worker）
- **已装可用**：herdr-core `hc` 0.1.23（daemon 在跑，session `default`，远端机 `shuning-test` 已连）、`Herdr.app`（61MB）、codex CLI 0.178.0、pi 1.10.0
- **未装**：tmux、cao、omp、herdr(TUI)
- **模型**：`minimax-cn/MiniMax-M3.1-Flash` 与 `minimax-cn/MiniMax-M4` 已启用；`MINIMAX_CN_API_KEY`、`MINIMAX_API_KEY` 已在环境变量里（→ omp 的 `minimax-cn` provider 可直接用）
- **当前这个 pi 会话就跑在 hc 的终端 t169 里**（`HC_TERMINAL_ID=t169`）
- **pi 的 MCP 配置是空的**（`pi mcp list` = 无；`~/.pi/agent/mcp.json`、`~/.pi/mcp.json` 都不存在）→ paseo 的 MCP 是它启动 agent 时注入的，所以卸载 paseo 不会留下坏配置，但也意味着结构化编排工具会一并消失
- **源码级结论**：CAO 的 provider 是硬编码 14 个白名单（无 pi）；`terminal.backend=herdr-app` 时 **不需要 tmux**（factory 惰性导入 + health 不探测 tmux；仅 `libtmux` 作为 Python 库会被装上）；CAO 的 herdr-app 后端要求 `hc` ≥0.1.21 ✅

## 约束

1. **pi 不写代码**，只做调度/验收/纠偏（或按最终决策让 pi 退出编排核心）
2. **只允许用 minimax-cn 的 M3.1-Flash 与 M4**；codex 侧另计预算
3. **不能再引入 Electron 级重量**（paseo 的 576MB app + 插件体系是反面教材）
4. **不装 tmux**（herdr-app 后端已满足）
5. **不 fork CAO**（除非你明确要求走自写 PiProvider 的路）
6. **保留** herdr-core + Herdr.app + codex CLI + 你现有的 minimax 凭据
7. **必须保住** paseo 现在能做的事：派活、追加指令、看状态、收结果、多机（`shuning-test`）、角色模板、worktree 隔离
8. **卸载 paseo 时不能误伤** `~/.paseo/worktrees` 里 7.5G 的真实代码（要用 `git worktree remove` 正规清理）
9. `~/paseo-orchestration`（33M，board-sync）是你自己的东西，不在卸载范围内

## 验收（怎么算完成）

| # | 验收项 | 判定方式 |
|---|---|---|
| A1 | 调度闭环 | conductor 收到一个真实需求 → 自动分解 → 派给 ≥1 个 codex worker → 回收结构化回执（文件路径 + diff + 自测结果）→ conductor 验收放行/打回，全程无需人工介入 |
| A2 | 不跑题/不忘事 | 跑一个跨 ≥20 步的真实任务：TASKS.md 每步回写、无跳步、无重复劳动；同一任务重复 3 次，产物一致 |
| A3 | 幻觉拦截 | 故意在 worker 产物里埋 1 个 bug，独立 reviewer 必须拦下（3/3） |
| A4 | 进程保活 | 关掉 herdr-app 窗口 / 退出终端，worker 继续跑；`hc ls` 能看到；重连后能继续读输出与发指令 |
| A5 | 状态判定准确 | 不出现"已完成被当成 running"或"idle 被当成 working"；herdr-app 上每个 worker 的状态标签与实际一致（人工抽查 20 次） |
| A6 | 隔离 | 两个并行 worker 各自 worktree，互不污染；合并冲突由人工裁决 |
| A7 | 多机 | 在 `shuning-test` 上起一个 codex worker，能派活、能收回执 |
| A8 | 资源 | 常驻内存 ≤ 300MB、磁盘占用 ≤ 500MB（paseo 是 630MB / 10.4G）；paseo 已卸载且 `ps` 无残留、10.4G 回收 |
| A9 | token | 同一任务的编排层开销 ≤ 总 token 的 20%（对比 paseo 同任务实测），且脑侧只用 M4/Flash |
| A10 | 界面 | 浏览器里能同时看到：所有 worker 的状态、当前任务账本、某个 worker 的实时画面与输出 |

## 最终组件清单（全部层，含状态）

| 层 | 职责 | 组件 | 说明 | 成本/备注 |
|---|---|---|---|---|
| L6 界面 | 看画面 + 跟脑对话 | **herdr-app** + **CAO Web UI**（:9889） | herdr-app 看终端画面/布局；CAO Web UI 看 session/agent/flow/profile | 都已装/随 CAO 附赠，**无 Electron、无 Node** |
| L5 编排 | profile/委派/状态/记忆/复核门 | **CAO**（Python 3.11+，`uv tool install`） | profiles、assign/handoff/send_message、memory(5 scope)、skills、ephemeral、tool restrictions | `terminal.backend=herdr-app` → **不需要 tmux**；cao-server 常驻（估 100–300MB，未实测） |
| L4 执行/终端 | 跑进程、保活、注键、状态事件 | **herdr-core `hc` 0.1.23** | CAO 用 herdr-app 后端接它；状态用 hc 原生事件（idle/done/blocked） | 已装；CAO 另需 `hc` 在 PATH ✅；CAO 用独立 hc session（默认名 `cao`），herdr-app 需 `hc machine add --session cao` 才能显示 CAO 终端 |
| L3 脑 | 分解/派活/验收/纠偏 | **omp（Oh My Pi）+ minimax-cn**：模型 **MiniMax-M4** 当脑与放行、**MiniMax-M3.1-Flash** 当分诊/回执整理 | CAO 官方 `omp` provider；`minimax-cn` 环境变量可平移现有 key；profile 规则：**只委派、不写码、每步回写 TASKS.md** | 需 `uv tool install oh-my-pi`（npm 亦可）+ 迁移 `MINIMAX_CN_API_KEY`；比 pi 多一个 CLI，但换来 CAO 原生支持 |
| L2 工人 | 写代码 | **codex CLI 0.178.0** | 每任务一个终端；交回固定格式产出（路径 + diff + 自测结果） | 已装；codex 自身模型账单另计 |
| L1 状态与记忆 | 防忘事、可追溯 | **TASKS.md**（本次任务实时账本）+ **CAO memory**（跨会话长期事实/决策，自动注入）+ **每任务 worktree** | 三者分工：TASKS.md 写"第几步没做"；memory 写"这个项目怎么干活的"；worktree 隔离 | 零额外成本；TASKS.md 靠模板+规约强制回写 |
| L0 模型 | 谁用哪档 | **minimax-cn/MiniMax-M4**（脑 + 最终放行 + reviewer）、**minimax-cn/MiniMax-M3.1-Flash**（分诊/回执整理/状态汇报）、codex 自身模型（实现） | Flash 干搬运，M4 干判断 | minimax-cn 凭据已在环境变量 ✅；codex 侧另计 |
| L-1 隔离 | 并行不打架 | **git worktree**（每任务一个） | 命名约定 `../wt/<slug>` | 零成本；卸载 paseo 前先正规清理它那 7.5G |
| 接入 | 控制面 | **cao-ops-mcp**（外部启停/读输出）+ **cao-mcp-server**（in-session，conductor 用 assign/handoff/send_message） | 两个都要，职责不同 | 均为现成，不用自己写 |

**明确排除**：paseo（含其 7.5G worktrees，需正规清理）、tmux、pi-web（只对 pi 会话有用）、herdr(TUI) 后端、CAO 的 fork/自写 PiProvider。

## 我不确定的地方（调研结论 + 自行处理方式，不再回问）

1. **L3 脑用 omp 还是 pi** → **已定：omp**。理由：CAO 官方支持 `omp` provider；omp 文档确认支持 `minimax` / `minimax-cn` / `minimax-code-cn`（`MINIMAX_CN_API_KEY` 已就位）；omp 与 pi 同源同机制，配置可平移；换来 CAO 全套编排能力（assign/handoff/flows/memory/skills/复核门）。pi 保留为 CAO 外部的观察者（`cao-ops-mcp`），**不作为第二个脑**。
2. CAO 的 `cao-server` 实际常驻内存（估 100–300MB，未实测）→ 验收 A8 阈值按 Phase 1 实测值回填，不预设。
3. omp 的 minimax-cn 模型 id/参数与 pi 是否完全一致 → Phase 1 安装后核对 `omp --version` 与模型目录，不一致则以 omp 自带目录为准并回写本文 L0。
4. herdr-app 显示 CAO 终端的方式（`hc machine add --session cao`；CAO 自己的 hc session 与日常 `default` session 是两套）→ Phase 2 实操确认。
5. codex 侧预算是否也切到 minimax（codex 支持自定义 OpenAI 兼容端点）→ 默认**不切**，codex 用其自带额度；A9 只约束脑侧。

## 执行顺序

### Phase 0 — 记录基线（不装任何东西）
- 用 paseo 跑一个中等任务，记录：耗时、总 token、编排层 token 占比、产物 → 作为 A9 与 A2 的对照基线
- `du -sh ~/.paseo/*` 存档；`git worktree list` 存档 paseo 的 7.5G worktrees 清单

### Phase 1 — 装 CAO + omp，接 herdr 后端
- `uv tool install git+https://github.com/awslabs/cli-agent-orchestrator.git@main --upgrade`；`uv tool install oh-my-pi`（或 npm）
- `cao config set terminal.backend herdr-app`；确认 `/health` 的 `terminal_backend == "herdr-app"`、`components["herdr-core"] == "ok"`
- omp 配 minimax-cn（复用 `MINIMAX_CN_API_KEY`），核对模型目录
- 实测 `cao-server` 常驻内存，回填 A8 阈值

### Phase 2 — 三个 profile + 回执契约
- `supervisor`（omp + M4）：只分解/派活/验收，不写码；每步回写 TASKS.md；放行前必过 reviewer
- `developer`（codex）：每任务一个 worktree，交回固定格式回执（路径 + diff + 自测结果）
- `reviewer`（omp + M4 或 Flash，先用 M4）：只读 diff，出 通过/打回 + 理由
- herdr-app 里 `hc machine add --session cao`，确认 CAO 终端可见

### Phase 3 — 端到端试点
- 真实需求跑通 A1；TASKS.md 模板落地；跑 3 次一致性测试（A2）；埋 bug 测 reviewer（A3）

### Phase 4 — 多机与保活
- `shuning-test` 上起 codex worker（A7）；关窗口/断连验证保活（A4、A5）

### Phase 5 — 卸载 paseo
1. `git worktree list` 核对每个 paseo worktree 是否已合并/需要保留 → 需要保留的先 `git worktree remove` 或转移
2. 退出 Paseo.app，确认 `ps aux | grep -i paseo` 无残留（daemon 由 app 拉起）
3. 删除 `/Applications/Paseo.app`、`~/.paseo`（worktrees 已清空后）、`~/.local/bin/paseo`
4. `ls ~/Library/LaunchAgents | grep -i paseo` 确认无登录项；`launchctl list | grep -i paseo` 清残留
5. **不动** `~/paseo-orchestration`（33M，board-sync）
6. 复核磁盘回收（A8）

## 复盘（执行完成后回填）

| 项 | 实测 | 结论 |
|---|---|---|
| 常驻内存 | | |
| 磁盘占用 | | |
| 编排层 token 占比（对比基线） | | |
| A1–A10 通过情况 | | |
| 踩坑与修正 | | |
