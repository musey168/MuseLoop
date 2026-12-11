# LoopX（GitHub `loopx-project/loopx`）全量功能清单

**定位**：本机优先、运行时中立的「长程 Agent 控制平面」——宿主提供模型与工具，LoopX 把 Goal、决策、任务归属与证据跨会话持久化。

**架构分层**：接入面（CLI 136 顶层命令 / MCP 4 类 / HTTP status·chat·dash / Tauri 桌面 / Workbench）→ 能力契约层（`loopx/capabilities/`，25 个内置 capability）→ 控制平面层（`loopx/control_plane/`，TypeScript 优先）→ 扩展层（`loopx/extensions/`，3 个捆绑扩展）→ 宿主适配层（`loopx/hosts/` + `loopx/*_goal_mode/`，22 个 agent_type）→ 状态与数据层（`.loopx/` + 全局注册表 + 文件/SQLite 权威 + run history + quota 账本）。

**技术栈**：Python ≥3.11（`pyproject.toml:16`）；Node.js ≥24.21.0（`package.json:8`）；TypeScript ≥6.0.3；npm workspaces；Rust + Tauri 2。

> 调研对象：GitHub `loopx-project/loopx`，commit `0168320`（浅克隆于 `/tmp/loopx-r1`）。
> 调研方式：只读源码 + 实跑 CLI（`PYTHONPATH=/tmp/loopx-r1 python3.13 -m loopx.entrypoint ...`）交叉验证。**本文件只做盘点，不含任何实现代码。**
> 「关键源码位置」均为相对该仓库根的 `路径:行号`；行数以该 commit 为准。
> 术语约定：本文件的「LoopX」一律指**被调研的 GitHub 项目**；本项目（`museloop`）在「与 museloop 重叠」列中以「museloop」指代。

## 0. 定位展开与运行前提

**定位（完整）**：LoopX 是一个本机优先、运行时中立的「长程 Agent 控制平面」——宿主（Host）提供模型与工具，LoopX 负责把 Goal、决策、任务归属与证据跨会话持久化，让 Agent 团队在可比预算下交付可验证成果（`AGENTS.md:3-8`）。

**架构分层（自外向内）**：
1. **接入面**：CLI（`loopx`，**136 个顶层命令 / 492 条 CLI 路径**）、MCP server（4 类）、HTTP 服务（status / chat / dash）、桌面 App（Tauri）、Workbench（daemon + web + 扩展）。
2. **能力契约层**：`loopx/capabilities/`（**25 个内置 capability**，各带 protocol / smoke / provider 声明）。
3. **控制平面层**：`loopx/control_plane/`（TypeScript 优先，1052 文件 / 349,954 行）：goals / todos / work_items / quota / scheduler / coordination / turn_driver / agents / collaboration / runtime / status / presentation / oar。
4. **扩展层**：`loopx/extensions/`（扩展清单 + 生命周期 + 3 个捆绑扩展）。
5. **宿主适配层**：`loopx/hosts/` + `loopx/*_goal_mode/`（**22 个 agent_type**）。
6. **状态与数据层**：`.loopx/` 目录 + 全局注册表 + 文件/SQLite 权威 + run history + quota 账本。

**技术栈与运行前提（以源码为准）**：

- Python `>=3.11`（`pyproject.toml:16` `requires-python = ">=3.11"`；`pyproject.toml` `[tool.mypy] python_version = "3.11"`）。
- Node.js `>=24.21.0`（`package.json:8` `engines.node = ">=24.21.0"`；`pyproject.toml:12` 项目描述亦写明 requires Node.js 24.21.0+）。TypeScript 控制平面用 `--experimental-strip-types` 直接执行 `.ts`（`loopx/entrypoint.py:113`）。
- 运行时依赖极轻：仅 Windows 装 `tzdata`（`pyproject.toml:21`）。可选 extras：`mcp==1.30.0`、`tiktoken==0.12.0`、`resvg-py`、`pillow`、`defusedxml`、`jsonschema`、`pyyaml`、`docker`（仅测试）、`deepseek-harness-sdk`。
- TypeScript `^6.0.3`（`package.json:29`）；npm workspaces（`apps/workbench/package.json:11`）；Rust + Tauri 2 桌面壳（`apps/desktop/loopx-control-plane/src-tauri/tauri.conf.json:1`）。
- 打包：`setuptools==83.0.0`（`pyproject.toml:4`），入口 `loopx = loopx.entrypoint:main`，另 4 个 console script（`pyproject.toml:87-93`）。

## 0.1 规模档判据（以源码行数佐证）

| 档 | 判据 |
|---|---|
| **S** | ≤100 行，单文件单函数 |
| **M** | 100–500 行，单模块 |
| **L** | 500–3000 行，单模块或同主题多文件 |
| **XL** | >3000 行，或横跨多个包/目录 |

基线实测（`find` + `wc -l`，不含 `node_modules`）：`loopx/control_plane/` 1052 文件 / 349,954 行；`loopx/capabilities/` 488 / 196,386；`apps/workbench/packages/` 1051 / 294,031；`apps/presentation/dashboard/` 379 / 73,619；`loopx/extensions/` 142 / 65,787；`loopx/cli_commands/` 171 / 57,931；`loopx/chat/` 53 / 21,610；`loopx/hosts/` 45 / 18,541；`apps/desktop/` 25 / 16,520；`loopx/control_plane/oar/` 11 / 7,871。

## 0.2 口径与已知偏差（与任务书的差异，源码为准）

- CLI 清单来自实跑 `argparse` 树（`loopx/cli.py:223` `build_parser()`）：**136 个顶层命令 + 356 个子命令 = 492 条 CLI 路径**。`todo` / `quota` 属「动作词型」命令：`todo` 12 个动作（`loopx/cli_commands/todo_argument_validation.py:165`），`quota` 16 个动作（`loopx/cli_commands/quota_registration.py:46`）。
- 内置 capability **25 个**（`loopx/capabilities/catalog.py:57` `BUILTIN_CAPABILITIES`；`loopx capability list --format json` 实际返回 25 条）。任务书写的「26 个」与源码不符，本文件按源码 25 个记录。
- `apps/workbench/packages/` 实际 **9 个 package**（workspace glob `packages/*`，`apps/workbench/package.json:11`）。任务书写的「11 个」与源码不符。
- 本机 Python 3.14.6 的 `pyexpat` 动态库损坏，无法导入 `plistlib`；实跑 CLI 改用 Homebrew Python 3.13，行为等价（仅影响本机，不影响 LoopX 结论）。

## 0.3 一级模块索引

| 字母 | 一级模块 | 条目数 |
|---|---|---|
| A | CLI 接入、状态与运维诊断 | 54 |
| B | CLI Goal / Task / Quota 生命周期 | 63 |
| C | CLI 协作、通道与外部投影 | 58 |
| D | CLI 能力、评测、研究与内容 | 79 |
| E | MCP 工具面 | 36 |
| F | 内置 Capability 合约 | 25 |
| G | 宿主适配与 Goal Mode | 32 |
| H | 扩展体系 | 23 |
| I | UI 与常驻服务表面 | 30 |
| J | 状态、数据与权威存储 | 24 |
| K | 配置、环境变量与功能开关 | 22 |
| L | 工程化、验证与发布 | 30 |
| **合计** | | **476** |

## A. CLI 接入、状态与运维诊断

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-A01 | A | `loopx version` | 打印当前 LoopX 版本号（唯一免加载路径）。 | CLI | `loopx/cli_commands/version.py:29` | 无 | S | 核心 | `loopx version` 输出 `loopx 2.4.2` | 部分—museloop 也有版本命令，能力等同 |
| LX-A02 | A | `loopx commands` | 输出按组组织的命令参考（Start here / Daily operator / Loop driver / Setup / Maintainer）。 | CLI | `loopx/help_surface.py:17` | 无 | M | 可裁 | `loopx commands` 覆盖 5 组入口说明 | 部分—museloop 有 `museloop --help`，形态相近 |
| LX-A03 | A | `loopx doctor` | 检查安装、PATH、发布快照、skills 与导入健康度。 | CLI | `loopx/cli_commands/doctor.py:20` | Git（本机探测） | L | 核心 | `loopx doctor --format json` 返回 ok 且各段齐全 | 部分—museloop 无同等 doctor，museloop 需自建 |
| LX-A04 | A | `loopx check` | 契约 + 公私边界扫描：泄漏规则、凭据模式、Todo 契约、注册表一致性。 | CLI | `loopx/contract.py:1639`、`loopx/cli_commands/status_registration.py:11` | Git | XL | 核心 | `loopx check` 对脏仓库/泄漏 fixture 返回非零并列出风险项 | 是—两边的「契约/边界门禁」职责重叠，museloop 必须重做 |
| LX-A05 | A | `loopx status` | 汇总当前 Goal、门禁、注意力队列与下一步动作。 | CLI | `loopx/cli_commands/status_registration.py:31` | 无 | L | 核心 | `loopx status --format json` 给出 goals/gates/next_action | 是—状态汇总视图是 museloop 核心定位 |
| LX-A06 | A | `loopx diagnose` | 针对单个 Goal 构建紧凑证据包（行为异常时用）。 | CLI | `loopx/cli_commands/status_registration.py:94` | 无 | L | 核心 | `loopx diagnose --goal-id X` 返回证据包且不写状态 | 是—同 LX-A05 |
| LX-A07 | A | `loopx review-packet` | 渲染交接/评审包，附带宿主投影的 replan 上下文。 | CLI | `loopx/cli_commands/status_registration.py:125` | 无 | M | 可裁 | `loopx review-packet --goal-id X --format json` 可解析 | 部分—museloop 有 handoff 上下文但非同一契约 |
| LX-A08 | A | `loopx global-summary` | 跨项目全局状态汇总。 | CLI | `loopx/cli_commands/summary_all_registration.py:56` | 无 | M | 可裁 | `loopx global-summary --format json` 返回全局切片 | 部分 |
| LX-A09 | A | `loopx global-gates` | 汇总全局门禁（阻塞项 / 用户闸口）。 | CLI | `loopx/cli_commands/summary_all_registration.py:75` | 无 | M | 可裁 | 返回 gates 列表 | 部分 |
| LX-A10 | A | `loopx global-todos` | 汇总全局 Todo（含跨 Goal 未完成项）。 | CLI | `loopx/cli_commands/summary_all_registration.py:89` | 无 | M | 可裁 | 返回 todos 列表 | 部分 |
| LX-A11 | A | `loopx global-risks` | 汇总全局风险项（来源权威、漂移等）。 | CLI | `loopx/cli_commands/summary_all_registration.py:103` | 无 | M | 可裁 | 返回 risks 列表 | 部分 |
| LX-A12 | A | `loopx global-lifecycle` | 汇总全局 Goal 生命周期状态。 | CLI | `loopx/cli_commands/summary_all_registration.py:125` | 无 | M | 可裁 | 返回 lifecycle 列表 | 部分 |
| LX-A13 | A | `loopx goal-portfolio` | 跨显式选择的多个 Goal 读取有界、来源可追溯的证据。 | CLI | `loopx/cli_commands/summary_all_registration.py:30` | 无 | L | 可裁 | `loopx goal-portfolio --goal-id A --goal-id B` 返回带来源的对比 | 部分—museloop 无跨 Goal 证据汇总 |
| LX-A14 | A | `loopx bootstrap` | 创建项目本地状态（Goal + 注册表 + 目录骨架）。 | CLI | `loopx/cli_commands/bootstrap_connect.py:21` | 无 | L | 核心 | `loopx bootstrap --project .` 生成 `.loopx/registry.json` | 部分—museloop 无项目状态初始化概念 |
| LX-A15 | A | `loopx connect` | 把已有项目接入 LoopX（与 bootstrap 同注册表）。 | CLI | `loopx/cli_commands/bootstrap_connect.py:21` | 无 | L | 核心 | `loopx connect --project .` 幂等 | 部分 |
| LX-A16 | A | `loopx agent-onboard` | 为指定 agent_type 生成宿主循环激活包（22 种宿主类型）。 | CLI | `loopx/cli_commands/starter_bootstrap_registration.py:16` | 各宿主 CLI | L | 核心 | `loopx agent-onboard --agent-type codex-cli --project .` 输出激活包 | 部分—museloop 有 provider 注册但语义不同 |
| LX-A17 | A | `loopx bootstrap-command-pack` | 生成更底层的手工宿主交接包（不依赖 agent_type 目录）。 | CLI | `loopx/cli_commands/starter_bootstrap_registration.py:54` | 无 | M | 可裁 | 输出可复制的 task body | 部分 |
| LX-A18 | A | `loopx start-goal` | 启动或续接一个具体长程 Goal（含 `--guided` 外壳回退预览）。 | CLI | `loopx/cli_commands/start_goal.py:194` | 无 | XL | 核心 | `loopx start-goal --goal-text "..."` 写入 Goal 状态并返回下一步 | 是—museloop 的 workflow 启动路径重叠 |
| LX-A19 | A | `loopx new-project-prompt` | 生成可复制的项目连接提示词。 | CLI | `loopx/cli_commands/starter_bootstrap_registration.py:116` | 无 | S | 可裁 | 输出 prompt 文本 | 部分 |
| LX-A20 | A | `loopx codex-cli-bootstrap-message` | 生成可见 Codex CLI TUI 的安装引导文案。 | CLI | `loopx/cli_commands/starter_bootstrap_registration.py:132` | Codex CLI | S | 可选 | 输出 message 文本 | 部分—宿主专属 |
| LX-A21 | A | `loopx demo` | 本地演示数据填充（不接真实宿主）。 | CLI | `loopx/cli_commands/starter.py:38` | 无 | M | 可裁 | `loopx demo` 产生可读 demo 状态 | 否—museloop 无等价演示面 |
| LX-A22 | A | `loopx first-run-report` | 打印本地首次运行回执与可选公开反馈 issue 链接。 | CLI | `loopx/cli_commands/first_run_report.py:58` | GitHub（可选反馈链接） | S | 可裁 | 输出回执 JSON | 否 |
| LX-A23 | A | `loopx usage-ping` | 查看/开关默认开启的基础用量统计，并给出精确 payload。 | CLI | `loopx/cli_commands/usage_ping.py:40` | 无（本地） | M | 可裁 | `loopx usage-ping status` 返回 payload 且 `disable` 生效 | 否—museloop 无遥测开关 |
| LX-A24 | A | `loopx ready-score` | 对安装/状态/quota/调度器/Todo/证据做就绪度评分（不写 badge）。 | CLI | `loopx/cli_commands/ready_score.py:27` | 无 | M | 可裁 | `loopx ready-score --goal-id X` 返回分数与缺口 | 部分 |
| LX-A25 | A | `loopx host-mode-plan` | 按意图与宿主能力选择安全宿主模式（visible / isolated headless / gateway / timer / hybrid）。 | CLI | `loopx/cli_commands/host_mode_plan.py:25` | 无 | L | 核心 | `loopx host-mode-plan --goal-id X --intent Y` 返回模式与预览命令 | 部分—museloop 无宿主模式选择层 |
| LX-A26 | A | `loopx preset list` | 列出新手安全与需显式 opt-in 的高级循环启动包。 | CLI | `loopx/cli_commands/preset.py:49`、`loopx/presets.py:202` | 无 | S | 可裁 | 返回 5 个 preset（daily-triage / changelog-draft / pr-watch / ci-sweeper / dependency-sweeper） | 否 |
| LX-A27 | A | `loopx preset show` | 展开单个 preset 的完整启动包。 | CLI | `loopx/cli_commands/preset.py:49` | 无 | S | 可裁 | `loopx preset show daily-triage` 返回明细 | 否 |
| LX-A28 | A | `loopx project-skill`（status/install/uninstall/sync） | 把发布方拥有的 skill 装进选定项目的宿主 surface。 | CLI | `loopx/capabilities/project_skill_delivery/cli.py:68` | 各宿主 HOME | M | 可裁 | install 后 status 显示 installed，uninstall 可回滚 | 部分—museloop 有插件安装但无 skill 交付语义 |
| LX-A29 | A | `loopx workflow-skills` | 检查/安装/卸载打包的用户级 LoopX workflow skills。 | CLI | `loopx/cli_commands/workflow_skills.py:20` | 无 | M | 可裁 | 安装后 `skills/` 下出现对应目录 | 部分 |
| LX-A30 | A | `loopx slash-commands` | 刷新宿主 slash-command 提示与 skill 文件（surface 可选：codex/claude-code/opencode/gemini/cursor/zcode/agy/kiro/pi/antigravity）。 | CLI | `loopx/cli_commands/slash_commands.py:21`、`loopx/hosts/slash_command_surfaces.py:23` | 各宿主 HOME | L | 可裁 | `loopx slash-commands --install --surface codex` 生成命令 facade | 部分—museloop 有 MCP/命令门面但载体不同 |
| LX-A31 | A | `loopx update`（check/plan/apply） | 显式应用归档更新（CLI 与 macOS App）。 | CLI | `loopx/cli_commands/support_control_update.py:66` | GitHub Releases | L | 可裁 | `update check` 返回当前/最新版本，`apply` 幂等 | 部分 |
| LX-A32 | A | `loopx upgrade` | 一条命令同时升级 CLI 与已安装的 macOS App。 | CLI | `loopx/cli_commands/support_control_update.py:66` | GitHub Releases | M | 可裁 | 升级后版本号变化 | 部分 |
| LX-A33 | A | `loopx upgrade-plan` | 规划默认 heartbeat 升级传播范围。 | CLI | `loopx/cli_commands/support_control_promotion.py:74` | 无 | M | 可裁 | 输出传播计划且不写 | 部分 |
| LX-A34 | A | `loopx promotion-gate` | 晋级门禁开关/预览。 | CLI | `loopx/cli_commands/support_control_promotion.py:43` | 无 | M | 可裁 | 返回门禁状态 | 部分 |
| LX-A35 | A | `loopx promotion-readiness record` | 在共享运行时账本中记录发布域的 canary 就绪证据。 | CLI | `loopx/cli_commands/support_control_promotion.py:57` | 无 | M | 可裁 | 记录后可被 readiness 读取 | 部分 |
| LX-A36 | A | `loopx configuration-backup`（export/compare/verify/restore） | 导出、比对、校验、恢复配置快照。 | CLI | `loopx/cli_commands/configuration_backup.py:13` | 无 | L | 可裁 | export→compare→restore 往返一致 | 部分—museloop 无配置备份面 |
| LX-A37 | A | `loopx backup-state` | 备份本机运行时状态。 | CLI | `loopx/cli_commands/support_control_backup.py:28` | 无 | M | 可裁 | 生成归档并可校验 | 部分 |
| LX-A38 | A | `loopx migrate-local-state` | 预览本地状态路径迁移与回执绑定回滚，执行前停止写入者。 | CLI | `loopx/cli_commands/registry_admin_lifecycle.py:56` | 无 | L | 可裁 | dry-run 预览路径，apply 后旧路径标记 inert | 部分 |
| LX-A39 | A | `loopx migrate-state` | 旧版状态迁移入口（保留兼容词表）。 | CLI | `loopx/cli_commands/registry_admin_lifecycle.py:144` | 无 | M | 可裁 | 与 LX-A38 行为一致 | 部分 |
| LX-A40 | A | `loopx archive-runtime` | 归档本机运行时根目录。 | CLI | `loopx/cli_commands/registry_admin_lifecycle.py:67` | 无 | M | 可裁 | 归档后可 restore | 部分 |
| LX-A41 | A | `loopx uninstall-project` | 卸载项目本地 LoopX 状态。 | CLI | `loopx/cli_commands/registry_admin_lifecycle.py:106` | 无 | M | 可裁 | 目标目录清理且不误删其它项目 | 部分 |
| LX-A42 | A | `loopx sync-global` | 把项目状态合并进共享全局注册表。 | CLI | `loopx/cli_commands/registry_admin_lifecycle.py:132` | 无 | L | 可裁 | 合并后全局注册表包含新 Goal | 部分 |
| LX-A43 | A | `loopx retire-global-goal` | 安全退役显式命名的孤儿全局 Goal 路由。 | CLI | `loopx/cli_commands/registry_admin_lifecycle.py:87` | 无 | M | 可裁 | 退役后全局查询不再返回该 Goal | 部分 |
| LX-A44 | A | `loopx registry` | 检查注册表内的 Goal 与适配器声明（可按 id/关键字筛选）。 | CLI | `loopx/cli_runtime.py:401` | 无 | M | 可裁 | `loopx registry --query x` 返回命中 Goal 行 | 部分 |
| LX-A45 | A | `loopx registry-boundary` | 把注册表文件分类为 local-only / global-local / public projection / public fixture。 | CLI | `loopx/cli_runtime.py:408` | Git | M | 核心 | 对 fixture 注册表返回 `github_push_allowed=false` | 部分—公私边界是 museloop 定位核心 |
| LX-A46 | A | `loopx register-agent` | 注册一个自动化 Agent 到注册表。 | CLI | `loopx/cli_commands/registry_admin.py:456` | 无 | M | 核心 | 注册后 `loopx agent-directory` 能看到该 Agent | 部分 |
| LX-A47 | A | `loopx bind-agent-thread` | 把一个稳定的宿主 thread 绑定到已注册 Agent。 | CLI | `loopx/cli_commands/registry_admin.py:484` | 无 | M | 核心 | 绑定后 `resolve-agent-thread` 返回同一 Goal | 部分 |
| LX-A48 | A | `loopx unbind-agent-thread` | 解除单个 thread 绑定（不注销 Agent / peer 会话）。 | CLI | `loopx/cli_commands/registry_admin.py:540` | 无 | S | 可裁 | 解绑后 resolve 返回 unbound | 部分 |
| LX-A49 | A | `loopx resolve-agent-thread` | 从不透明 id 或 Codex task 深链解析出精确的 thread 绑定（只读）。 | CLI | `loopx/cli_commands/registry_admin_thread_resolution.py:48` | 无 | M | 核心 | 解析成功返回 goal_id/agent_id 且不写状态 | 部分 |
| LX-A50 | A | `loopx resolve-peer-route` | 解析一个已存在 peer 的精确宿主路由，便于派发工作。 | CLI | `loopx/cli_commands/registry_admin_thread_resolution.py:70` | 无 | M | 可裁 | 返回 route 且不启动任务 | 部分 |
| LX-A51 | A | `loopx configure-goal` | 配置单个 Goal 的验收基础、模式与开关（typed 配置所有者）。 | CLI | `loopx/cli_commands/registry_admin_configure.py:22` | 无 | L | 核心 | 配置后 `goal-acceptance` 读到新值 | 是—决策配置是 museloop 核心 |
| LX-A52 | A | `loopx dsh-launch` | 用本机存储的 provider 凭据启动 DeepSeek Harness，凭据不出现在 argv 或输出。 | CLI | `loopx/cli_commands/dsh_launch.py:17` | DeepSeek Harness | M | 可选 | 进程 argv 无明文凭据 | 部分—宿主专属 |
| LX-A53 | A | `loopx presentation`（package/rollback/verify-readback） | 打包、回滚并校验 provider 中立的静态展示产物。 | CLI | `loopx/cli_commands/presentation.py:55` | 无 | L | 可裁 | package→verify-readback 一致，rollback 可回退 | 部分 |
| LX-A54 | A | `loopx research-checkpoint` | 显式捕获、校验或接管一个密封 checkpoint（经 Goal 与原生 Host 所有者）。 | CLI | `loopx/cli_commands/research_checkpoint.py:12` | 无 | L | 可裁 | 捕获后可校验 digest | 部分—museloop 无研究 checkpoint 语义 |

## B. CLI Goal / Task / Quota 生命周期

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-B01 | B | `loopx todo list` | 列出当前 Agent 可见的 Todo（支持 thin/summary/归档过滤）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 核心 | `loopx todo list --role agent` 返回当前未完成项 | 是—Todo 生命周期是 museloop 核心 |
| LX-B02 | B | `loopx todo receipt` / `result-read` | 读取一次已提交操作回执 / 一次结果内容（不重新执行）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | S | 核心 | 用 `--operation-id` 可读到原回执 | 是 |
| LX-B03 | B | `loopx todo plan` | 由 Agent 生成一个待审批的 Todo 预览。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 核心 | 预览不含写入，approve 后才落库 | 是 |
| LX-B04 | B | `loopx todo plan-batch` | 批量计划（支持 `--schema` 静态模式，不读 Goal 状态）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 可裁 | `--schema` 不触碰状态文件 | 部分 |
| LX-B05 | B | `loopx todo project-markdown` | 按 provider revision 回写项目 Markdown 视图（需 `--execute`）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 可裁 | 未加 `--execute` 时只预览 | 部分 |
| LX-B06 | B | `loopx todo claim` | 认领一个 Todo（带 claim_operation_id 与 TTL，支持 task-lease 幂等键）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 核心 | claim 返回 operation_id，可用于后续 complete | 是 |
| LX-B07 | B | `loopx todo add` | 新建 Todo（优先级、任务类、能力要求、阻塞关系、监控节奏等）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | L | 核心 | add 后 list 可见，且 `--unblocks-todo-id` 生效 | 是 |
| LX-B08 | B | `loopx todo complete` | 完成并结算 Todo（证据、决策出口、后继 Todo、vision 补齐）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | L | 核心 | complete 需 claim_operation_id；重复提交幂等 | 是 |
| LX-B09 | B | `loopx todo supersede` | 用后继 Todo 原子取代当前 Todo 并退役旧项。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 可裁 | supersede 后旧项为 retired，后继可运行 | 部分 |
| LX-B10 | B | `loopx todo archive-completed` | 归档已完成 Todo（受 max-active-done 限制，需 `--execute`）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 可裁 | 归档后状态文件体积下降且历史可查 | 部分 |
| LX-B11 | B | `loopx todo update` | 更新 Todo 可变字段（含 claim 续期、监控条件、resume_when）。 | CLI | `loopx/cli_commands/todo_argument_validation.py:165` | 无 | M | 核心 | update 后重新 list 可见新值 | 是 |
| LX-B12 | B | `loopx quota status` | 展示各 Agent 的算力配额状态（可按 detail section 展开）。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | L | 核心 | `quota status --format json` 返回各组配额 | 部分—museloop 无配额模型 |
| LX-B13 | B | `loopx quota plan` | 展示下一轮（Turn）分组建议。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 核心 | 返回 plan 且不启动 Turn | 部分 |
| LX-B14 | B | `loopx quota should-run` | 判定下一轮 Agent 是否应当执行（是否执行的核心闸门）。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | XL | 核心 | `should-run` 返回 RUN/NOTIFY/IDLE 且附证据 | 部分—调度决策语义重叠但契约不同 |
| LX-B15 | B | `loopx quota receipt` | 读取一次精确的已提交 guard 回执（不含 admission）。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 可裁 | 用 decision hash 可精确读回 | 部分 |
| LX-B16 | B | `loopx quota context-read` | 从原始捕获中做有界恢复读取（无需 guard）。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 可裁 | 返回原始捕获片段 | 部分 |
| LX-B17 | B | `loopx quota context-project` | 以 digest 绑定的 quota 捕获呈现原生全量/增量上下文，含全量回退。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 可裁 | digest 不匹配时报错而非降级 | 部分 |
| LX-B18 | B | `loopx quota context-hook` / `context-config` | 原生 Codex 生命周期 IO hook（opt-in）与 hook/恢复配置读取。 | CLI | `loopx/cli_commands/quota_registration.py:38` | Codex App | M | 可裁 | hook 需显式开启 | 部分 |
| LX-B19 | B | `loopx quota context-prune` | 裁剪过期上下文条目。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 可裁 | prune 后上下文体积下降 | 部分 |
| LX-B20 | B | `loopx quota replan-view` | 读取决策上下文用于打开 replan 写入格式（review/writeback/acceptance/explore 阶段）。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 可裁 | 非法阶段被拒绝 | 部分 |
| LX-B21 | B | `loopx quota monitor-poll` | 无消耗的静默轮询证据（monitor observation）。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 可裁 | 轮询不产生 spend 记录 | 部分 |
| LX-B22 | B | `loopx quota scheduler-ack` / `scheduler-ack-current` / `scheduler-fail-current` | 记录 Codex App RRULE 成功状态或抑制重复失败对。 | CLI | `loopx/cli_commands/quota_registration.py:38` | Codex App | M | 可裁 | ack 后调度器不再提示 | 部分—宿主专属 |
| LX-B23 | B | `loopx quota spend-slot` / `void-slot` | 配额槽位记账与无破坏性冲正。 | CLI | `loopx/cli_commands/quota_registration.py:38` | 无 | M | 核心 | void 后账本余额回补且留痕 | 部分 |
| LX-B24 | B | `loopx turn plan` | 基于实时 LoopX 状态规划一次受治理的外部宿主 Turn（不启动 Agent、不写状态）。 | CLI | `loopx/cli_commands/turn_registration.py:108` | 无 | L | 核心 | plan 输出 envelope 且状态文件 mtime 不变 | 部分 |
| LX-B25 | B | `loopx turn managed-step` | 执行一个受治理的托管步骤（自动 claim/执行/结算）。 | CLI | `loopx/cli_commands/turn_registration.py:127` | 宿主 Agent | L | 核心 | 步骤结束后 Todo 状态与回执一致 | 部分 |
| LX-B26 | B | `loopx turn run-once` | 对指定宿主跑一次 Turn（`--host` 选择适配器，如 dsh）。 | CLI | `loopx/cli_commands/turn_registration.py:176` | 宿主 Agent | XL | 核心 | 返回 `loopx_turn_result_v0` 且不重复结算 | 部分 |
| LX-B27 | B | `loopx turn inspect-journal` | 检查 Turn 事务日志（用于恢复诊断）。 | CLI | `loopx/cli_commands/turn_registration.py:55` | 无 | M | 可裁 | 可读出中断点 | 部分 |
| LX-B28 | B | `loopx turn submit-controller-input` | 向 Turn 控制器提交一份输入（如用户回答闸口）。 | CLI | `loopx/cli_commands/turn_registration.py:96` | 无 | M | 可裁 | 提交后控制器可继续 | 部分 |
| LX-B29 | B | `loopx task-lease` | 宿主/适配器执行所有权协议（普通任务用 todo claim）。 | CLI | `loopx/cli_commands/task_lease.py:111` | 无 | L | 可裁 | lease 具备版本栅栏与幂等键 | 部分 |
| LX-B30 | B | `loopx handoff` | 准备、检视或接管一次显式的跨 Agent Todo 交接。 | CLI | `loopx/cli_commands/todo_continuation.py:97` | 无 | L | 核心 | 交接产生 receiver 可读片段 | 部分 |
| LX-B31 | B | `loopx handoff-mode` | 配置交接模式策略（独立交接 / 同 Agent 非交付）。 | CLI | `loopx/cli_commands/handoff_mode.py:70` | 无 | M | 可裁 | 模式改变后续 complete 的策略 | 部分 |
| LX-B32 | B | `loopx goal-lifecycle` | 预览、停止或恢复一个 Goal（不删历史/Todo/证据）。 | CLI | `loopx/cli_commands/goal_lifecycle.py:21` | 无 | M | 核心 | 停止后 status 显示 paused 且历史仍在 | 是 |
| LX-B33 | B | `loopx goal-actions` | Goal 级动作（与 Todo 级动作分离）。 | CLI | `loopx/cli_commands/goal_actions.py:20` | 无 | M | 可裁 | 动作返回可执行提示 | 是 |
| LX-B34 | B | `loopx goal-acceptance` | 配置、检视或校验一个版本化的 Goal 验收基础。 | CLI | `loopx/cli_commands/goal_acceptance.py:25` | 无 | L | 核心 | 验收基础可版本化且可校验 | 是 |
| LX-B35 | B | `loopx goal-direction` | 检视或显式配置 Goal 的物质基础（写操作需 `--execute`）。 | CLI | `loopx/cli_commands/goal_direction.py:12` | 无 | M | 可裁 | 未加 `--execute` 不写 | 是 |
| LX-B36 | B | `loopx goal-amendment-proposal` / `amendment-proposal` | 生成并记录 Goal 修订提案。 | CLI | `loopx/cli_commands/goal_amendment_proposal.py:234` | 无 | M | 可裁 | 提案可被 accept/reject | 部分 |
| LX-B37 | B | `loopx shared-goal-alignment` / `goal-alignment` | 跨 Agent 共享 Goal 的目标对齐与冲突检测。 | CLI | `loopx/cli_commands/shared_goal_alignment.py:205` | 无 | L | 可裁 | 对齐结果可被 status 引用 | 部分 |
| LX-B38 | B | `loopx authority-shadow` | 已退役的 post-commit 权威观察面（只读残留）。 | CLI | `loopx/cli_commands/authority_shadow.py:96` | 无 | M | 可裁 | 只读且不再写新观察 | 部分—museloop 无此层 |
| LX-B39 | B | `loopx authority-archive`（inspect/upgrade/restore-receipt/plan-migration/migrate/export/verify/restore/audit） | 权威存储的归档、迁移、导出、校验、恢复与审计。 | CLI | `loopx/cli_commands/authority_archive.py:19` | 无 | XL | 核心 | export→restore 往返一致，audit 报告差异 | 部分 |
| LX-B40 | B | `loopx coordination-shadow`（inspect/inspect-source/qualify/read-candidate/promote/bootstrap/rollback/recover-promotion/prepare-import/apply-import/recover-import） | 默认关闭的 Stage 2C 文件影子（事务绑定的协调影子）。 | CLI | `loopx/cli_commands/coordination_shadow.py:26` | 无 | XL | 可裁 | 默认关闭；显式 bootstrap 后可 inspect/rollback | 部分 |
| LX-B41 | B | `loopx automation-cadence` | 配置自动化节奏（心跳/轮询间隔）。 | CLI | `loopx/cli_commands/automation_cadence.py:37` | 无 | M | 可裁 | 节奏写入后 heartbeat prompt 变化 | 部分 |
| LX-B42 | B | `loopx project register` | 注册一个持久 Project 并绑定前台 Goal。 | CLI | `loopx/cli_commands/project.py:24` | 无 | L | 核心 | 注册后 `project resolve` 可解析 | 部分 |
| LX-B43 | B | `loopx project bind-session` / `unbind-session` | 绑定/解绑 Project 与前台会话。 | CLI | `loopx/cli_commands/project.py:24` | 无 | M | 可裁 | 绑定后 `project resolve` 返回会话 | 部分 |
| LX-B44 | B | `loopx project recreate-goal` | 重建 Project 前台 Goal（保留历史）。 | CLI | `loopx/cli_commands/project.py:24` | 无 | M | 可裁 | 重建后历史仍可查 | 部分 |
| LX-B45 | B | `loopx project resolve` | 解析 Project → Goal → Agent 路由。 | CLI | `loopx/cli_commands/project.py:24` | 无 | M | 核心 | 返回唯一解析结果 | 部分 |
| LX-B46 | B | `loopx checkpoint-context` | 生成 Goal 上下文的可持久 checkpoint（供重规划读取）。 | CLI | `loopx/cli_commands/project_lifecycle.py:22` | 无 | L | 核心 | checkpoint 含 digest 且可回读 | 部分 |
| LX-B47 | B | `loopx refresh-state` | 刷新投影状态（不重写权威）。 | CLI | `loopx/cli_commands/project_lifecycle_refresh_state.py:76` | 无 | L | 核心 | refresh 后 status 投影与权威一致 | 是 |
| LX-B48 | B | `loopx read-only-map` | 输出只读的项目/Goal 结构图。 | CLI | `loopx/cli_commands/project_lifecycle.py:36` | 无 | M | 可裁 | 返回结构图且无写入 | 部分 |
| LX-B49 | B | `loopx reward` | 奖励/效用投影（dry-run 与 append 分开）。 | CLI | `loopx/cli_commands/project_lifecycle.py:79` | 无 | M | 可裁 | append 需显式调用 | 部分 |
| LX-B50 | B | `loopx operator-gate` | 操作者闸口（人工确认点）。 | CLI | `loopx/cli_commands/project_lifecycle.py:146` | 无 | M | 核心 | 闸口未确认时 should-run 返回 NOTIFY | 是 |
| LX-B51 | B | `loopx history` | 读取紧凑的运行历史（按 Goal 索引）。 | CLI | `loopx/cli_commands/history.py:33` | 无 | L | 核心 | `history --goal-id X` 返回 run 列表 | 部分—museloop 无 run history 概念 |
| LX-B52 | B | `loopx history trajectory-hygiene` | 从紧凑历史测量控制器密度与归因缺口（不读原始会话）。 | CLI | `loopx/cli_commands/history.py:33` | 无 | M | 可裁 | 返回密度/缺口指标 | 部分 |
| LX-B53 | B | `loopx native-child` | 子 Agent（native child）命令面。 | CLI | `loopx/capabilities/multi_subagent/cli.py:17` | 宿主 Agent | M | 可裁 | 子 Agent 事件可回收 | 部分—museloop 的 worker 编排类似 |
| LX-B54 | B | `loopx turn` 的 turn-envelope 契约 | Turn 信封：进入/退出的有界上下文与预算。 | CLI | `loopx/control_plane/quota/turn_envelope.ts` | 无 | XL | 核心 | envelope 含预算与引用，可审计 | 部分 |
| LX-B55 | B | task-lease 生命周期（acquire/proof/state） | 租约获取、证明与状态机（含 epoch 栅栏）。 | CLI/内部 | `loopx/control_plane/coordination/task_lease_acquire.ts` | 无 | XL | 核心 | 并发 acquire 只有一个成功 | 部分 |
| LX-B56 | B | Todo 终态生命周期与后继派生 | Todo 终态判定与 successor 派生。 | CLI/内部 | `loopx/control_plane/coordination/todo_terminal_lifecycle.ts`、`todo_successor_derivation.ts` | 无 | XL | 核心 | 终态不可回退（除显式恢复） | 是 |
| LX-B57 | B | 语义 replan 守卫合并 | replan 前的 capability/语义守卫合并与校验。 | CLI/内部 | `loopx/control_plane/quota/semantic_replan_guard.ts` | 无 | L | 核心 | 缺守卫时拒绝 replan | 部分 |
| LX-B58 | B | 阶段-换页（stage-then-swap）上下文切换 | 历史工作集上下文切换策略。 | CLI/内部 | `loopx/control_plane/quota/stage_then_swap.ts` | 无 | L | 可裁 | 切换后旧工作集不再注入 | 部分 |
| LX-B59 | B | 阻塞等待与重试策略 | 阻塞原因、等待与重试（blocked-wait / blocked-retry）。 | CLI/内部 | `loopx/control_plane/quota/blocked_wait.ts`、`blocked_retry.ts` | 无 | L | 核心 | 高优先级阻塞时仍选安全回退 | 部分 |
| LX-B60 | B | 槽位记账与结算 | slot accounting、spend commit、void commit、结算顺序。 | CLI/内部 | `loopx/control_plane/quota/slot_accounting.ts`、`spend_commit.ts`、`settlement.py` | 无 | XL | 核心 | 重复结算幂等且账本平衡 | 部分 |
| LX-B61 | B | 自适应子 Agent 容量 | adaptive_children：按宿主能力动态设定子 Agent 上限。 | CLI/内部 | `loopx/control_plane/quota/adaptive_children.ts` | 宿主 Agent | M | 可裁 | 容量随宿主能力变化 | 部分 |
| LX-B62 | B | 未结算宿主 Turn 恢复 | unsettled_host_turn / unsettled_host_turn_recovery。 | CLI/内部 | `loopx/control_plane/quota/unsettled_host_turn.ts` | 宿主 Agent | L | 可裁 | 中断后能识别并恢复未结算 Turn | 部分 |
| LX-B63 | B | 执行准备与损失收口 | execution_preparation / execution_loss_closeout。 | CLI/内部 | `loopx/control_plane/quota/execution_preparation.ts` | 无 | L | 可裁 | 失败执行能生成损失收口记录 | 部分 |

## C. CLI 协作、通道与外部投影

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-C01 | C | `loopx delegation` | 跨 Agent 委派：列出/检查/启动/等待/停止原始委派操作。 | CLI | `loopx/cli_commands/delegation.py:17` | 宿主 Agent | XL | 核心 | 委派后原始 operation 可被读回；超时重试复用同一 id | 部分—museloop 的 worker 编排同域但无幂等 operation 语义 |
| LX-C02 | C | `loopx goal-channel setup` | 为一个 Goal 建立并校验 provider 通道绑定。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark / Miaoda | L | 可裁 | setup 后 `goal-channel doctor` 通过 | 部分 |
| LX-C03 | C | `loopx goal-channel attach` | 把通道挂到已有 Goal。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark | M | 可裁 | attach 后目标可见 | 部分 |
| LX-C04 | C | `loopx goal-channel target add` / `target list` | 通道目标（群/会话）的新增与列举。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark | M | 可裁 | 添加后 list 可见 | 部分 |
| LX-C05 | C | `loopx goal-channel configure` | 配置通道路由规则与投递参数。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark | M | 可裁 | 配置可被 doctor 校验 | 部分 |
| LX-C06 | C | `loopx goal-channel doctor` | 通道健康检查（凭据、群绑定、回读）。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark | M | 可裁 | doctor 报告缺失项 | 部分 |
| LX-C07 | C | `loopx goal-channel sync` | 把 Goal 状态同步到通道（进度、门禁、待办）。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark | M | 可裁 | sync 后群消息与投影一致 | 部分 |
| LX-C08 | C | `loopx goal-channel notify-gate` | 门禁通知（只通知，不授权）。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark | M | 可裁 | 通知发出后可读回 | 部分 |
| LX-C09 | C | `loopx goal-channel prepare-operation` | 准备一次需人工确认的通道操作（类型化意图）。 | CLI | `loopx/cli_commands/goal_channel_operation.py:106` | Lark | L | 可裁 | 预览含发送者/接收者/载荷 | 部分 |
| LX-C10 | C | `loopx goal-channel deliver-operation` | 执行已准备的操作并回读。 | CLI | `loopx/cli_commands/goal_channel_operation.py:106` | Lark | L | 可裁 | 执行后返回发送回执 | 部分 |
| LX-C11 | C | `loopx goal-channel inspect-operation` / `consume-operation` / `report-operation` | 检视、消费并上报通道操作状态。 | CLI | `loopx/cli_commands/goal_channel_operation.py:106` | Lark | M | 可裁 | 操作状态机可推进 | 部分 |
| LX-C12 | C | `loopx goal-channel runtime setup/doctor/trigger/status/disable` | 通道运行时（自动投递触发器）的生命周期。 | CLI | `loopx/cli_commands/goal_channel_runtime.py:21` | Lark | L | 可裁 | disable 后不再自动投递 | 部分 |
| LX-C13 | C | `loopx goal-channel upgrade` | 升级通道 provider 绑定与契约版本。 | CLI | `loopx/cli_commands/goal_channel.py:61` | Lark | S | 可裁 | 升级后契约版本更新 | 部分 |
| LX-C14 | C | `loopx manager-inbox` | 读取来源绑定的 Manager 上下文并记录接收 Agent 的决策。 | CLI | `loopx/cli_commands/manager_inbox.py:215` | 无 | L | 可裁 | 决策写入后可在 inbox 历史查到 | 部分 |
| LX-C15 | C | `loopx lark-inbox drain` | 排空已采集的 Lark 事件（项目反馈）。 | CLI | `loopx/cli_commands/lark_inbox.py:123` | Lark | L | 可裁 | drain 后事件状态变为已消费 | 否—museloop 无 Lark |
| LX-C16 | C | `loopx lark-inbox ingest` / `history-catch-up` | 注入事件与历史补齐。 | CLI | `loopx/cli_commands/lark_inbox.py:123` | Lark | L | 可裁 | 补齐后历史连续无缺口 | 否 |
| LX-C17 | C | `loopx lark-inbox collector-plan/install/route-reconcile/status/run` | 事件采集器：计划、安装、路由对账、状态、运行。 | CLI | `loopx/cli_commands/lark_inbox.py:123` | Lark | XL | 可裁 | collector-run 后状态更新 | 否 |
| LX-C18 | C | `loopx lark-inbox material-read` / `material-verify` | 读取并校验材料（附件/链接证据）。 | CLI | `loopx/cli_commands/lark_inbox.py:123` | Lark | M | 可裁 | verify 校验 digest | 否 |
| LX-C19 | C | `loopx lark-inbox ack` / `reply` / `send` | 确认、回复、发送消息。 | CLI | `loopx/cli_commands/lark_inbox.py:123` | Lark | M | 可裁 | 回复有回执 | 否 |
| LX-C20 | C | `loopx lark-inbox material-review` / `processing` / `reaction-complete` | 材料评审、处理态、表情完成态。 | CLI | `loopx/cli_commands/lark_inbox.py:123` | Lark | M | 可裁 | 状态机可推进 | 否 |
| LX-C21 | C | `loopx lark-kanban schema` / `config` / `use` | 看板表结构、配置与选用。 | CLI | `loopx/cli_commands/lark_kanban.py:60` | Lark Base | M | 可裁 | schema 可导出 | 否 |
| LX-C22 | C | `loopx lark-kanban setup` / `doctor` | 看板创建准备与健康检查。 | CLI | `loopx/cli_commands/lark_kanban.py:60` | Lark Base | L | 可裁 | doctor 通过 | 否 |
| LX-C23 | C | `loopx lark-kanban plan-create` / `create-board` | 规划并创建 Base 看板。 | CLI | `loopx/cli_commands/lark_kanban.py:60` | Lark Base | L | 可裁 | 建板后返回 board id | 否 |
| LX-C24 | C | `loopx lark-kanban seed-task` / `seed-cases` | 播种任务与用例。 | CLI | `loopx/cli_commands/lark_kanban.py:60` | Lark Base | M | 可裁 | 播种后看板有行 | 否 |
| LX-C25 | C | `loopx lark-kanban sync-loopx-todos` / `sync-projection` | 把 LoopX Todo 与控制平面投影同步到看板。 | CLI | `loopx/cli_commands/lark_kanban.py:60` | Lark Base | L | 可裁 | 同步保持 lineage | 否 |
| LX-C26 | C | `loopx lark-kanban heartbeat` | 心跳触发的非阻塞看板动作。 | CLI | `loopx/cli_commands/lark_kanban.py:60` | Lark Base | M | 可裁 | 心跳不阻塞 Agent 泳道 | 否 |
| LX-C27 | C | `loopx lark-bridge` | 通过运行中的 Chat 服务列出与管理原生飞书/Lark 连接。 | CLI | `loopx/cli_commands/lark_bridge.py:11` | Lark | M | 可选 | 列出的连接可启停 | 否 |
| LX-C28 | C | `loopx agent-directory` | 产出本机、Goal 域内的 peer Agent 目录（可交接目标）。 | CLI | `loopx/cli_commands/agent_directory.py:18` | 无 | M | 核心 | 目录条目含能力与观测 | 部分 |
| LX-C29 | C | `loopx agent-context` | 读取某个 Agent 的运行上下文（身份、能力、目标）。 | CLI | `loopx/cli_commands/agent_context.py:16` | 无 | M | 可裁 | 返回结构化上下文 | 部分 |
| LX-C30 | C | `loopx agent-capabilities` | 检查或纠正已注册 Agent 的实测运行能力。 | CLI | `loopx/cli_commands/agent_capabilities.py:7` | 无 | M | 核心 | 纠正后 quota 决策采用新能力 | 部分 |
| LX-C31 | C | `loopx remote-authority inspect` | 读取已配置的远端权威探针 Todo 并报告安全诊断（不授权执行）。 | CLI | `loopx/cli_commands/remote_authority.py:10` | 远端 HTTP | M | 可裁 | 检查明确返回「未授予执行权」 | 部分 |
| LX-C32 | C | 远端权威网关与 HTTP 契约 | remote_authority_gateway / remote_authority_http / remote_authority_contract。 | HTTP/内部 | `loopx/control_plane/coordination/remote_authority_gateway.ts` | 远端服务 | L | 可裁 | 网关拒绝未授权执行 | 部分 |
| LX-C33 | C | 协调投影与文件权威账本 | coordination_projection / file_authority_journal / authority_state_log。 | 内部 | `loopx/control_plane/coordination/coordination_projection.ts` | 无 | XL | 核心 | 投影可由权威重放得到 | 部分 |
| LX-C34 | C | 权威存储（文件 + SQLite + NOKV） | authority_store / sqlite_authority_store / nokv_authority_store 三种后端。 | 内部 | `loopx/control_plane/coordination/sqlite_authority_store.ts` | SQLite | XL | 核心 | 三后端行为一致（同一契约测试） | 部分 |
| LX-C35 | C | 协作请求与回复（mailbox） | request / acknowledge / link / report / consume_return 的核心实现。 | 内部 | `loopx/control_plane/collaboration/` | 无 | XL | 核心 | 请求可被接收并以结论回复 | 部分 |
| LX-C36 | C | 协作请求修订与控制 | request_amendment：inspect/revise/cancel/recover。 | MCP/内部 | `loopx/control_plane/collaboration/request_amendment.ts` | 无 | L | 可裁 | 修订带 revision/digest 栅栏 | 部分 |
| LX-C37 | C | 原始会话内协作 | original_conversation_request：discover/request/control。 | MCP | `loopx/control_plane/collaboration/peers.ts` | 无 | L | 可裁 | 发现不创建任何权限 | 部分 |
| LX-C38 | C | 代理编排（peer_orchestration） | 编排 peer 的执行顺序与并发。 | 内部 | `loopx/control_plane/quota/peer_orchestration.ts` | 宿主 Agent | L | 可裁 | 编排顺序可复现 | 部分 |
| LX-C39 | C | 共享 Goal 权威提供方与影子 | local_authority_provider / local_authority_shadow / runtime_shadow。 | 内部 | `loopx/control_plane/coordination/local_authority_provider.ts` | 无 | XL | 核心 | 影子默认关闭且可回滚 | 部分 |
| LX-C40 | C | 评审推广计划与回执 | reviewed_promotion_plan / promotion_review / promotion_receipt。 | 内部 | `loopx/control_plane/coordination/promotion_review.ts` | 无 | L | 核心 | 推广需评审证据 | 部分 |
| LX-C41 | C | 任务租约所有权转移 | lease_claim_transfer / lease_acquisition_proof。 | 内部 | `loopx/control_plane/coordination/lease_claim_transfer.ts` | 无 | L | 可裁 | 转移后旧 owner 写入被拒 | 部分 |
| LX-C42 | C | 冷源备份与导入 | cold_source_backup / cold_source_import / cold_source_inspection。 | 内部 | `loopx/control_plane/coordination/cold_source_backup.ts` | 无 | L | 可裁 | 导入后可回读原记录 | 部分 |
| LX-C43 | C | 管理上下文（Manager Context） | manager_context：来源绑定、轮次追踪、报告来源。 | CLI/内部 | `loopx/capabilities/manager_context/roundtrip.py` | 无 | XL | 核心 | 一次 roundtrip 后接收方决策可查 | 部分 |
| LX-C44 | C | 私有会话与私聊投影 | private_conversations / private_ingress / private_web_projection。 | CLI/内部 | `loopx/extensions/lark/private_conversations.py` | Lark | XL | 可裁 | 私聊内容不进入公共投影 | 否 |
| LX-C45 | C | 团队计划与确认 | team_plan_confirmation：团队级计划与确认。 | CLI/内部 | `loopx/extensions/lark/team_plan_confirmation.py` | Lark | L | 可裁 | 计划需确认才执行 | 部分 |
| LX-C46 | C | 路由收件箱与管理者路由 | routed_inbox / manager_routing / manager_returns。 | 内部 | `loopx/extensions/lark/manager_routing.py` | Lark | L | 可裁 | 路由按来源域分派 | 部分 |
| LX-C47 | C | Goal 话题（群组话题）运行时 | goal_topic_runtime / goal_topic_dispatch / goal_topic_routing / goal_topic_connections。 | CLI/内部 | `loopx/extensions/lark/goal_topic_runtime.py` | Lark | XL | 可裁 | 话题内消息与 Goal 绑定 | 否 |
| LX-C48 | C | 事件收集器运行时 | event_collector / event_collector_runtime / event_collector_routes。 | 内部 | `loopx/extensions/lark/event_collector_runtime.py` | Lark | XL | 可裁 | 采集器可安装并运行 | 否 |
| LX-C49 | C | 群历史与游标 | group_history / group_history_cursor。 | 内部 | `loopx/extensions/lark/group_history.py` | Lark | L | 可裁 | 游标分页不重复 | 否 |
| LX-C50 | C | 卡片回调与出站 | card_callback / outbound / miaoda_report。 | 内部 | `loopx/extensions/lark/card_callback.py` | Lark / Miaoda | L | 可裁 | 回调幂等 | 否 |
| LX-C51 | C | 消息投递合同与门禁契约 | goal_channel_delivery_contract / goal_channel_gate_contracts。 | 内部 | `loopx/extensions/lark/goal_channel_delivery_contract.py` | Lark | L | 可裁 | 合同可校验 | 否 |
| LX-C52 | C | 身份形态与会话身份 | conversation_identity / identity_shapes / conversation_interaction。 | 内部 | `loopx/extensions/lark/conversation_identity.py` | Lark | M | 可裁 | 同一会话身份稳定 | 部分 |
| LX-C53 | C | 收件箱回复与反应 | inbox_reply / inbox_reactions / managed_inbox_steering。 | 内部 | `loopx/extensions/lark/inbox_reply.py` | Lark | L | 可裁 | 回复携带原始 request id | 部分 |
| LX-C54 | C | 文档评论提供方 | document_comment_provider：文档评论转反馈。 | 内部 | `loopx/extensions/lark/document_comment_provider.py` | Lark | L | 可裁 | 评论可转成 inbox 事件 | 否 |
| LX-C55 | C | 评审通知发送器 | reviewer_notification：幂等的评审请求通知。 | CLI/内部 | `loopx/extensions/lark/reviewer_notification.py` | Lark | L | 可裁 | 相同请求不重复发送 | 否 |
| LX-C56 | C | 治理化能力执行 | governed_capability_execution：能力调用的权限与封装执行。 | 内部 | `loopx/extensions/governed_capability_execution.py` | 无 | XL | 核心 | 越权调用被拒并留痕 | 部分 |
| LX-C57 | C | 外部连接器（provider/运行时/权限） | external_connector_provider / runtime / permissions：Agent 域外部连接器。 | CLI/内部 | `loopx/extensions/external_connector_runtime.py` | 外部 API | XL | 可裁 | 连接器需显式授权 | 部分 |
| LX-C58 | C | 能力准入（admission） | capability_admission：能力调用的准入校验。 | 内部 | `loopx/extensions/capability_admission.py` | 无 | L | 核心 | 未准入能力不可用 | 部分 |

## D. CLI 能力、评测、研究与内容

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-D01 | D | `loopx capability list` | 列出注册的能力与 provider 就绪度（协议数、smoke 数）。 | CLI | `loopx/cli_commands/capability.py:107`、`loopx/capabilities/catalog.py:57` | 无 | M | 核心 | 返回 25 条内置能力 + provider 列表 | 部分—能力目录是 museloop 定位核心 |
| LX-D02 | D | `loopx capability show` | 展开单个能力的协议、实现 provider 与耐久验证。 | CLI | `loopx/cli_commands/capability.py:107` | 无 | M | 核心 | `capability show issue-fix` 返回 24 协议 / 18 smoke | 部分 |
| LX-D03 | D | `loopx capability inspect` | 检查某 Goal/Agent 域内能力的可用状态与缺口。 | CLI | `loopx/cli_commands/capability.py:107` | 无 | M | 核心 | 缺失能力在结果中显式列出 | 部分 |
| LX-D04 | D | `loopx capability bind` / `invoke` | 绑定能力到 Todo，或直接调用已绑定能力。 | CLI | `loopx/cli_commands/capability.py:107` | 宿主 Agent | L | 可裁 | 绑定后 Todo 的 capability_binding_ref 生效 | 部分 |
| LX-D05 | D | `loopx anti-entropy verify` / `inspect` | 校验声明的遗留符号/路径是否真的被退役。 | CLI | `loopx/cli_commands/anti_entropy.py:23` | Git | L | 可裁 | 对含遗留符号的 diff 返回失败 | 部分 |
| LX-D06 | D | `loopx reliability-diagnostics ingest` / `receipt` / `status` | 从单向 harness 事件被动采集可靠性诊断（完整性回执、停滞/重复/恢复投影）。 | CLI | `loopx/cli_commands/reliability_diagnostics.py:55` | 无 | L | 可裁 | ingest 后 status 显示投影且无运行时权限 | 部分 |
| LX-D07 | D | `loopx change-quality prepare` / `record` / `verify` | 对最终 diff 做有界评审 + 一次授权的安全修复 + 严格回执。 | CLI | `loopx/capabilities/change_quality/cli.py:40` | Git | L | 可裁 | prepare→fix→verify 三段回执齐全 | 部分—museloop 无 diff 质量门禁 |
| LX-D08 | D | `loopx integration-branch configure` / `status` / `sync` | 检测评审过的源码分支漂移并重建本地集成分支。 | CLI | `loopx/capabilities/integration_branch/cli.py:37` | Git | L | 可裁 | 漂移时 status 报出并可 sync 重建 | 部分 |
| LX-D09 | D | `loopx change-window install` / `status` / `verify` / `uninstall` | 以类型化排期门控本地仓库变更，跨重启保留被阻塞的未合并工作。 | CLI | `loopx/capabilities/repository_change_window/cli.py:56` | Git | L | 可裁 | 非允许窗口的提交被拦 | 部分 |
| LX-D10 | D | `loopx change-window record` / `reconcile` / `list` / `resolve` | 变更窗口共享账本的记录、对账、列举与冲突解决。 | CLI | `loopx/capabilities/repository_change_window/cli.py:56` | 无 | L | 可裁 | 账本与仓库状态一致 | 部分 |
| LX-D11 | D | `loopx change-window hook` / `hook-runtime` | 仓库级 Git hook 与 hook 运行时。 | CLI | `loopx/capabilities/repository_change_window/cli.py:56` | Git | M | 可裁 | hook 拦截违规提交 | 部分 |
| LX-D12 | D | `loopx content-ops media` / `image` / `generation` / `reference` / `preview` | 内容产出：媒体、图片、生成、引用与预览。 | CLI | `loopx/capabilities/content_ops/cli.py:138` | 可选本地媒体扩展 | XL | 可裁 | 预览产物带来源与授权标记 | 部分—museloop 无内容生产面 |
| LX-D13 | D | `loopx content-ops exploration-plan` / `issue-fix-intake` / `issue-fix-metadata-preview` | 内容侧的探索计划与 issue 修复素材接入。 | CLI | `loopx/capabilities/content_ops/cli.py:138` | 无 | L | 可裁 | 计划可导出 | 部分 |
| LX-D14 | D | `loopx content-ops observe-public-handle` / `project-private-connector-gate` | 公开句柄观测与私有连接器闸门。 | CLI | `loopx/capabilities/content_ops/cli.py:138` | 外部 API | L | 可裁 | 私有闸门默认关闭 | 部分 |
| LX-D15 | D | `loopx content-ops aggregate-packets` / `project-chatview-report` | 聚合内容包并投影为聊天视图报告。 | CLI | `loopx/capabilities/content_ops/cli.py:138` | 无 | L | 可裁 | 聚合结果可追溯到源包 | 部分 |
| LX-D16 | D | `loopx content-ops walkthrough-artifact` / `item-create` / `item-transition` / `queue-status` | 走查产物、内容条目生命周期与队列状态。 | CLI | `loopx/capabilities/content_ops/cli.py:138` | 无 | L | 可裁 | 条目状态机可推进 | 部分 |
| LX-D17 | D | `loopx content-ops template-list` / `template-show` / `layout-plan` / `layout-check` | 内容模板与版式规划/校验。 | CLI | `loopx/capabilities/content_ops/cli.py:138` | 无 | M | 可裁 | layout-check 报告违规 | 部分 |
| LX-D18 | D | `loopx decision-context capture` / `capture-diagnose` / `capture-recovery` / `capture-status` | 采集决策上下文（诊断/恢复两种来源）。 | CLI | `loopx/capabilities/decision_context/cli.py:79` | 无 | XL | 可裁 | 采集包带来源与时间戳 | 部分 |
| LX-D19 | D | `loopx decision-context prepare-captured` / `prepare-evidence` / `prepare-review` | 准备已采集上下文、证据与评审材料。 | CLI | `loopx/capabilities/decision_context/cli.py:79` | 无 | L | 可裁 | 准备结果可被 settle-review 消费 | 部分 |
| LX-D20 | D | `loopx decision-context settle-review` | 结算一次决策评审（接受/推迟/拒绝）。 | CLI | `loopx/capabilities/decision_context/cli.py:79` | 无 | M | 可裁 | 结算后决策记录可查 | 部分 |
| LX-D21 | D | `loopx decision-context hook` / `architecture` / `inspect-profile` / `source-manifest` | 决策上下文 hook、架构说明、档案检视与来源清单。 | CLI | `loopx/capabilities/decision_context/cli.py:79` | 无 | L | 可裁 | source-manifest 列出来源 | 部分 |
| LX-D22 | D | `loopx decision-context recall-context` | 召回与当前证据分离的建议性上下文。 | CLI | `loopx/capabilities/decision_context/cli.py:79` | 无 | M | 可裁 | 召回不改变状态权威 | 部分 |
| LX-D23 | D | `loopx material-lifecycle architecture` / `plan-wave-rerank` | 备份安全的素材清单与波次重排。 | CLI | `loopx/capabilities/material_lifecycle/cli.py:152` | 无 | L | 可裁 | 重排后原始来源仍保留 | 部分 |
| LX-D24 | D | `loopx material-lifecycle skill-status` / `install-skill` / `uninstall-skill` | 素材相关 skill 的状态与安装/卸载。 | CLI | `loopx/capabilities/material_lifecycle/cli.py:152` | 无 | M | 可裁 | 安装后可被 skill 发现 | 部分 |
| LX-D25 | D | `loopx issue-fix workflow-plan` / `feasibility` | 依据公开 issue/PR 构造修复工作包并评估可行性。 | CLI | `loopx/capabilities/issue_fix/cli.py:314` | GitHub（公开） | L | 可裁 | 计划含验证命令 | 部分—museloop 无 issue 修复闭环 |
| LX-D26 | D | `loopx issue-fix pr-lifecycle` / `pr-gate-reconcile` | PR 生命周期与门禁对账。 | CLI | `loopx/capabilities/issue_fix/cli.py:314` | GitHub（公开） | L | 可裁 | 对账后 PR 状态与本地一致 | 部分 |
| LX-D27 | D | `loopx issue-fix pr-review-reconcile` / `pr-review-reconcile-acked` / `pr-review-ack` | PR 评审信号对账与确认。 | CLI | `loopx/capabilities/issue_fix/cli.py:314` | GitHub（公开） | L | 可裁 | ack 后不再重复提醒 | 部分 |
| LX-D28 | D | `loopx issue-fix reviewer-plan` / `reviewer-request` / `reviewer-notification-drain` / `reviewer-feedback-inbox` | 评审者计划、请求、通知排空与反馈收件箱。 | CLI | `loopx/capabilities/issue_fix/cli.py:314` | GitHub / Lark | L | 可裁 | 通知幂等 | 部分 |
| LX-D29 | D | `loopx issue-fix repository-memory-sync` / `repository-snapshot` / `caller-repo-branch` | 仓库记忆同步、仓库快照与调用方分支绑定。 | CLI | `loopx/capabilities/issue_fix/cli.py:314` | Git | L | 可裁 | 快照可复现 | 部分 |
| LX-D30 | D | `loopx issue-fix outcome` / `metrics` / `metrics-supplement` | 修复结果与效果指标。 | CLI | `loopx/capabilities/issue_fix/cli.py:314` | 无 | M | 可裁 | outcome 关联到 PR | 部分 |
| LX-D31 | D | `loopx issue-fix acceptance-fixture` / `repo-branch-fixture` / `promote-discovered-issue` | 验收夹具、分支夹具与已发现 issue 晋级。 | CLI | `loopx/capabilities/issue_fix/cli.py:314` | Git | L | 可裁 | fixture 可重复通过 | 部分 |
| LX-D32 | D | `loopx reward-memory architecture` / `corpus-registry` / `health-check` | 奖励记忆架构、语料注册表与健康检查。 | CLI | `loopx/capabilities/reward_memory/cli.py:89` | 无 | L | 可裁 | 健康检查返回缺失语料 | 部分 |
| LX-D33 | D | `loopx reward-memory candidate-review` / `ingest-event` | 奖励候选评审与事件写入。 | CLI | `loopx/capabilities/reward_memory/cli.py:89` | 无 | L | 可裁 | 候选需评审后才可应用 | 部分 |
| LX-D34 | D | `loopx reward-memory evaluate` / `experiment-status` / `dogfood-evaluate` | 效用评估、实验状态与自用评估。 | CLI | `loopx/capabilities/reward_memory/cli.py:89` | 无 | L | 可裁 | 实验状态可复现 | 部分 |
| LX-D35 | D | `loopx reward-memory utility-project` / `utility-reduce` | 效用投影与归约。 | CLI | `loopx/capabilities/reward_memory/cli.py:89` | 无 | L | 可裁 | 归约结果与投影一致 | 部分 |
| LX-D36 | D | `loopx reward-memory operator-control` / `route-check` | 操作者控制与路由检查。 | CLI | `loopx/capabilities/reward_memory/cli.py:89` | 无 | M | 可裁 | 关闭开关后不再摄取 | 部分 |
| LX-D37 | D | `loopx agent-turn-recall` | 为一次已准入的自主 Agent Turn 准备 Goal 域记忆指引。 | CLI | `loopx/capabilities/agent_turn_recall/cli.py:74` | 无 | M | 可裁 | 需 `--execute` 才写 | 部分—museloop 无回合召回 |
| LX-D38 | D | `loopx review-batch compose` / `bind-decisions` | 组合 provider 中立的有界评审包并绑定精确决策。 | CLI | `loopx/cli_commands/review_batch.py:34` | 无 | L | 可裁 | 决策绑定后包状态更新 | 部分 |
| LX-D39 | D | `loopx periodic-report compose-run` / `evaluate-trigger` / `evaluate-runtime-trigger` | 周期报告编排与触发判定（配置触发 + 运行时触发）。 | CLI | `loopx/capabilities/periodic_report/cli.py:122` | 无 | XL | 可裁 | 触发判定返回是否应跑 | 部分 |
| LX-D40 | D | `loopx periodic-report request` / `request-review` / `consume-pending` | 报告请求、请求评审与待办消费。 | CLI | `loopx/capabilities/periodic_report/cli.py:122` | 无 | L | 可裁 | 请求进入待办后被消费 | 部分 |
| LX-D41 | D | `loopx periodic-report configure-machine-defaults` / `inspect-machine-defaults` / `rollback-machine-defaults` | 机器默认报告配置与回滚。 | CLI | `loopx/capabilities/periodic_report/cli.py:122` | 无 | L | 可裁 | 回滚后回到出厂 | 部分 |
| LX-D42 | D | `loopx periodic-report plan-goal-delivery` / `deliver-goal-channel` / `publish-miaoda` / `archive-openviking` | 报告投递（Goal 通道 / Miaoda / OpenViking 归档）。 | CLI | `loopx/capabilities/periodic_report/cli.py:122` | Lark / Miaoda / OpenViking | L | 可裁 | 投递有回执 | 部分 |
| LX-D43 | D | `loopx periodic-report inspect-profile` | 检视报告档案（preset 等）。 | CLI | `loopx/capabilities/periodic_report/cli.py:122` | 无 | S | 可裁 | 返回 weekly 等 preset | 部分 |
| LX-D44 | D | `loopx machine-config describe` / `preview` / `apply` / `inspect` / `remove` / `rollback` | 类型化机器策略的描述、预览、应用、检视、移除与回滚。 | CLI | `loopx/capabilities/machine_configuration/cli.py:95` | 无 | XL | 核心 | apply 需 plan revision 精确匹配 | 部分 |
| LX-D45 | D | `loopx machine-config credential status/set/clear` | 机器级凭据槽位管理。 | CLI | `loopx/capabilities/machine_configuration/cli.py:95` | 外部 API | L | 可裁 | 凭据不落日志 | 部分 |
| LX-D46 | D | `loopx semantic-preference agent` / `recall` / `doctor` | 显式 Agent 偏好与可选语义召回。 | CLI | `loopx/capabilities/semantic_preference/cli.py:61` | 可选 OpenViking | L | 可裁 | doctor 检查 provider 可用 | 部分 |
| LX-D47 | D | `loopx semantic-preference openviking-provider` / `receipt` / `maintenance-receipt` | OpenViking 语义偏好 provider 与维护回执。 | CLI | `loopx/capabilities/semantic_preference/cli.py:61` | OpenViking | M | 可裁 | 维护回执可读 | 部分 |
| LX-D48 | D | `loopx value-connectors source-map` / `plan` / `install-check` | 价值连接器兼容层的来源映射、计划与安装检查。 | CLI | `loopx/capabilities/value_connectors/cli.py:58` | 外部 API | L | 可裁 | 兼容层路由可查 | 部分 |
| LX-D49 | D | `loopx value-connectors github-public-probe` / `github-reply-monitor` | GitHub 公开探针与回复监控。 | CLI | `loopx/capabilities/value_connectors/cli.py:58` | GitHub | M | 可裁 | 探针无凭据 | 部分 |
| LX-D50 | D | `loopx connector list` / `rank` / `register` / `use` | 公开连接器注册表：列举、排序、注册、选用。 | CLI | `loopx/capabilities/connector_registry/cli.py:56` | 外部 API | L | 可裁 | 注册后可被 use 选中 | 部分 |
| LX-D51 | D | `loopx external-evidence discover` / `plan` / `execute` | 规划、准入并退役来源可追溯的外部证据。 | CLI | `loopx/capabilities/external_research/cli.py:133` | 外部服务 | L | 可裁 | 证据带 provenance | 部分 |
| LX-D52 | D | `loopx external-evidence readback` / `receipt` / `admit` / `retire` | 外部证据回读、回执、准入与退役。 | CLI | `loopx/capabilities/external_research/cli.py:133` | 外部服务 | M | 可裁 | 退役后不可再被引用 | 部分 |
| LX-D53 | D | `loopx performance-diagnosis plan` / `inspect` | 本地性能诊断：显式采集计划与既有 profile 检视（不上传）。 | CLI | `loopx/capabilities/performance_diagnosis/cli.py:24` | 无 | L | 可裁 | plan 不执行采集；inspect 只读 | 部分 |
| LX-D54 | D | `loopx ml-experiment preview` / `volc-task-packet` / `volc-result-ledger` | ML 实验预览与火山任务包/结果账本。 | CLI | `loopx/cli_commands/ml_experiment.py:29` | 火山引擎 | M | 可选 | 预览不消耗配额 | 部分 |
| LX-D55 | D | `loopx benchmark four-arm-contract` / `classify-artifacts` / `candidate-source-boundary` | 四臂实验契约、产物分类与候选源边界。 | CLI | `loopx/cli_commands/benchmark_boundary.py:246` | 无 | L | 可裁 | 分类结果可复现 | 部分 |
| LX-D56 | D | `loopx benchmark source-revision-fence` / `cost-attribution` | 源修订栅栏与成本归因。 | CLI | `loopx/cli_commands/benchmark_boundary.py:246` | 无 | L | 可裁 | 成本能归因到臂与源修订 | 部分 |
| LX-D57 | D | `loopx benchmark runtime-observation` / `runtime-continuity` | 运行时观测与连续性。 | CLI | `loopx/cli_commands/benchmark_boundary.py:246` | 无 | L | 可裁 | 连续性断点被显式标记 | 部分 |
| LX-D58 | D | `loopx benchmark integrity-qualification` / `treatment-continuation-receipt` / `traex-evidence` / `verify-verifier-reward` / `continuation-decision` | 完整性资质、处置续跑回执、轨迹证据、verifier 奖励校验与续跑决策。 | CLI | `loopx/cli_commands/benchmark_continuation.py:65` | 无 | XL | 可裁 | 缺 verifier 证据时拒绝续跑 | 部分 |
| LX-D59 | D | `loopx benchmark concurrency-status/configure/admit/release/terminal-reconcile/tune` | 并发额度：状态、配置、准入、释放、终态对账与调参。 | CLI | `loopx/cli_commands/benchmark_concurrency.py:80` | 无 | XL | 可裁 | admit/release 数量守恒 | 部分 |
| LX-D60 | D | `loopx benchmark resource-headroom-probe` | 资源余量探针。 | CLI | `loopx/cli_commands/benchmark_concurrency.py:80` | 无 | M | 可裁 | 探针只读 | 部分 |
| LX-D61 | D | `loopx benchmark token-capacity-status/configure/observe/reject/admit/release` | Token 容量闸门（状态、配置、观测、拒绝、准入、释放）。 | CLI | `loopx/cli_commands/benchmark_token_capacity.py:59` | 无 | XL | 可裁 | 超容量被拒且有回执 | 部分 |
| LX-D62 | D | `loopx benchmark rebalance-plan` | 负载再平衡计划。 | CLI | `loopx/cli_commands/benchmark_rebalance.py:20` | 无 | M | 可裁 | 输出计划不写 | 部分 |
| LX-D63 | D | `loopx benchmark experiment-board-show/upsert/reconcile` | 实验看板：展示、写入、对账。 | CLI | `loopx/cli_commands/benchmark_experiment_board.py:68` | 无 | L | 可裁 | 看板与实验账本一致 | 部分 |
| LX-D64 | D | `loopx benchmark study-validate` / `study-dashboard` / `behavior-report` | 研究校验、看板与行为报告。 | CLI | `loopx/cli_commands/benchmark_study.py:69` | 无 | L | 可裁 | 校验失败给出原因 | 部分 |
| LX-D65 | D | `loopx benchmark upload-envelope` / `upload-local` / `upload-readback` | 上传信封、本地上传与回读校验。 | CLI | `loopx/cli_commands/benchmark_study.py:69` | 外部存储 | L | 可裁 | 回读校验摘要一致 | 部分 |
| LX-D66 | D | `loopx benchmark golden-cases-validate/curate/select` | 黄金用例校验、整理与选取。 | CLI | `loopx/cli_commands/benchmark_golden_cases.py:131` | 无 | L | 可裁 | 选取结果可复现 | 部分 |
| LX-D67 | D | `loopx benchmark trajectory-assess` / `trajectory-pack-register` / `trajectory-packs` / `trajectory-assessment-status` / `trajectory-assessment-cancel` | 轨迹评估、轨迹包登记、列举、状态与取消。 | CLI | `loopx/cli_commands/benchmark_trajectory.py:14` | 无 | XL | 可裁 | 评估状态可查询与取消 | 部分 |
| LX-D68 | D | `loopx canary profiles` / `smoke-profiles` / `smoke-health` / `release-qualification` | 目录驱动的冒烟档案、健康度与发布资质。 | CLI | `loopx/cli_commands/canary.py:417` | 无 | L | 可裁 | 冒烟档案列出并可执行 | 部分 |
| LX-D69 | D | `loopx canary plan` / `run` / `smoke-suite` | 冒烟计划、执行与套件。 | CLI | `loopx/cli_commands/canary.py:417` | 宿主 Agent | XL | 可裁 | run 产出冒烟回执 | 部分 |
| LX-D70 | D | `loopx canary coverage-audit` / `quality-audit` / `premerge` | 覆盖率审计、质量审计与合并前门禁。 | CLI | `loopx/cli_commands/canary.py:417` | 无 | L | 可裁 | premerge 失败时阻止合并建议 | 部分 |
| LX-D71 | D | `loopx pr-review` | 自治 PR 评审队列（按仓库/状态/Goal/Agent 过滤）。 | CLI | `loopx/cli_commands/pr_review.py:126` | GitHub（公开） | XL | 可裁 | 队列条目带 exact-head 证据 | 部分—museloop 无 PR 评审队列 |
| LX-D72 | D | `loopx deepresearch`（start/status/add-source/add-subquestion/resolve-question/resolve-contradiction/close/report） | 有界、可引文审计的深度研究账本与报告流程。 | CLI | `loopx/cli_commands/deepresearch.py:85` | 外部检索 | XL | 可裁 | 每条结论可追到来源 | 部分 |
| LX-D73 | D | `loopx dreaming dry-run` / `decide` | 后台思考（自我反思）的预演与裁决。 | CLI | `loopx/cli_commands/dreaming.py:24` | 宿主 Agent | L | 可裁 | dry-run 不写；decide 显式生效 | 部分 |
| LX-D74 | D | `loopx explore`（turn-context/schema/node/edge/finding/summary/observe/observe-external） | 探索拓扑：轮次上下文、schema、节点、边、发现、汇总、观测。 | CLI | `loopx/cli_commands/explore.py:50` | 无 | XL | 核心 | 拓扑可导出并被下游消费 | 部分—museloop 无探索图谱 |
| LX-D75 | D | `loopx explore import-citations` / `source-history-reconcile` / `graph` | 引文导入、来源历史对账与图导出。 | CLI | `loopx/cli_commands/explore.py:50` | 无 | L | 可裁 | 引文可解析到 source | 部分 |
| LX-D76 | D | `loopx explore presentation` / `feishu-setup` / `feishu-visual-configure` / `feishu-sync` / `feishu-card` | 探索结果展示与飞书投影（看板/卡片/同步）。 | CLI | `loopx/cli_commands/explore_feishu_commands.py:28` | Lark | L | 可裁 | 飞书投影含 lineage | 部分 |
| LX-D77 | D | `loopx explore todo-branch-plan` / `worker-branch-plan` / `yardstick-fidelity` | 只读分支规划与评估标尺保真度。 | CLI | `loopx/cli_commands/explore_planning_commands.py:50` | 无 | L | 可裁 | 计划只读且带标尺 | 部分 |
| LX-D78 | D | `loopx explore evolutionary-plan` / `plateau-gate` / `budgeted-plan` / `counterfactual-eval` | 演化计划、平台期闸门、预算计划与反事实评估。 | CLI | `loopx/cli_commands/explore_planning_commands.py:50` | 无 | L | 可裁 | 平台期闸门会阻断扩展 | 部分 |
| LX-D79 | D | `loopx explore methodology-operators` / `checkpoint-ratchet` | 方法学算子与 checkpoint 棘轮。 | CLI | `loopx/cli_commands/explore_planning_commands.py:50` | 无 | M | 可裁 | 棘轮只升不降 | 部分 |

## E. MCP 工具面

> LoopX 共 4 类 MCP 接入：① `loopx-collaboration`（FastMCP，协作 + 委派，19 个工具）；② 共享 goal-mode 控制平面（FastMCP，`loopx` / `loopx-kunluncode` / Kiro 三个 server 名共用同一实现，6 个工具）；③ OAR 控制平面 MCP（TypeScript，6 个工具）；④ Ark Turn 的 MCP **客户端**（不是 server，负责绑定工具集与结果上限）。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-E01 | E | MCP 服务器 `loopx-collaboration` | FastMCP 服务器，按 Goal/Agent/workspace 作用域提供协作与委派工具。 | MCP | `loopx/collaboration_mcp.py:196` | mcp==1.30.0 | XL | 核心 | `mcp` 客户端能列出全部工具 | 部分—museloop 的 MCP 是编排控制面，语义不同 |
| LX-E02 | E | 工具 `read_context` | 读待处理请求、材料版本校验与未消费 peer 结果（分页）。 | MCP | `loopx/collaboration_mcp.py:224` | 无 | L | 核心 | 传入 cursor 能翻页，read_token 可回传 | 部分 |
| LX-E03 | E | 工具 `read_peer_returns` | 只读本 Turn 内的 peer 结果。 | MCP | `loopx/collaboration_mcp.py:244` | 无 | M | 可裁 | 仅在绑定 Turn 内可见 | 部分 |
| LX-E04 | E | 工具 `assess_request` | 记录独立决策（adopt/defer/reject/no_change），不改归属与优先级。 | MCP | `loopx/collaboration_mcp.py:255` | 无 | M | 核心 | 决策可被请求方读回 | 部分 |
| LX-E05 | E | 工具 `link_work` | 把请求关联到已有 Todo / 不透明证据 id（不创建 Todo 或授权）。 | MCP | `loopx/collaboration_mcp.py:271` | 无 | M | 可裁 | link 后 read_context 可见关联 | 部分 |
| LX-E06 | E | 工具 `request_peer` | 向同 Goal peer 发起帮助/评审请求（不启动 worker）。 | MCP | `loopx/collaboration_mcp.py:295` | 无 | L | 核心 | 请求落盘并可被 peer 读到 | 部分 |
| LX-E07 | E | 工具 `return_result` | 向原请求方返回结论/部分结果（可附最多 4 个相对路径文件）。 | MCP | `loopx/collaboration_mcp.py:317` | 无 | L | 核心 | 返回后请求方 inbox 出现结果 | 部分 |
| LX-E08 | E | 工具 `control_peer_request` | 控制自己的 peer 请求（inspect/revise/cancel/recover），默认只预览。 | MCP | `loopx/collaboration_mcp.py:340` | 无 | L | 可裁 | 未加 execute 只返回预览 | 部分 |
| LX-E09 | E | 工具 `original_conversation_collaboration` | 发现/请求/控制一个显式授权的原始项目会话。 | MCP | `loopx/collaboration_mcp.py:358` | Chat 服务 | M | 可裁 | discover 不创建任何权限 | 部分 |
| LX-E10 | E | 工具 `consume_peer_result` | 接受/推迟/拒绝一个已评估的 peer 结果（幂等）。 | MCP | `loopx/collaboration_mcp.py:378` | 无 | M | 核心 | 重复调用不重复生效 | 部分 |
| LX-E11 | E | 工具 `list_execution_bindings` | 读操作员授权的 peer 任务绑定（注册本身不能启动）。 | MCP | `loopx/collaboration_mcp.py:1662` | 无 | S | 可裁 | 返回绑定列表且不启动 | 部分 |
| LX-E12 | E | 工具 `inspect_execution_binding` | 检视选中任务、钉住的验收与真实 Turn 执行者（不启动）。 | MCP | `loopx/collaboration_mcp.py:1667` | 无 | S | 可裁 | 返回执行者与可用性 | 部分 |
| LX-E13 | E | 工具 `list_delegations` | 上下文丢失后找回自己的委派工作（分页）。 | MCP | `loopx/collaboration_mcp.py:1676` | 无 | M | 核心 | next_cursor 可翻页 | 部分—museloop 无 durable operation 列表 |
| LX-E14 | E | 工具 `start_delegation` | 启动一次有界 peer Turn（brief 需 collaboration_brief_v0）。 | MCP | `loopx/collaboration_mcp.py:1697` | 宿主 Agent | XL | 核心 | 同一 operation_id 重试不重复派发 | 部分—museloop 的 worker 派发同域但无幂等 operation |
| LX-E15 | E | 工具 `adopt_delegation_result` | 把请求方采纳记录进后续结果（需 uses 输入 + SHA256）。 | MCP | `loopx/collaboration_mcp.py:1702` | 无 | M | 可裁 | 采纳后消费结果标记为已采纳 | 部分 |
| LX-E16 | E | 工具 `read_delegation` / `wait_delegation` | 读取或最多等待 15 秒一次原始操作（running 为正常返回）。 | MCP | `loopx/collaboration_mcp.py:1712` | 无 | M | 核心 | 超时返回 running 而非报错 | 部分 |
| LX-E17 | E | 工具 `resume_delegation` | 重连被中断的原始执行（绝不替换成新 Turn）。 | MCP | `loopx/collaboration_mcp.py:1722` | 宿主 Agent | M | 可裁 | 恢复后仍为同一 operation | 部分 |
| LX-E18 | E | 工具 `revalidate_delegation` | 修复原任务后重校缓存结果（不重复宿主工作）。 | MCP | `loopx/collaboration_mcp.py:1727` | 宿主 Agent | M | 可裁 | revalidate 不增加宿主调用计数 | 部分 |
| LX-E19 | E | 工具 `stop_delegation` | 停止一次原始操作并返回已被证明的状态（settled/acknowledged/unknown/noop）。 | MCP | `loopx/collaboration_mcp.py:1732` | 宿主 Agent | L | 可裁 | stop 后操作不再可恢复 | 部分 |
| LX-E20 | E | MCP 共享 goal-mode 控制平面 | 一个 FastMCP 实现，被 Claude Code（`loopx`）、KunlunCode（`loopx-kunluncode`）、Kiro CLI 三个 server 名复用。 | MCP | `loopx/goal_mode_mcp.py:354` | mcp==1.30.0 | XL | 核心 | 三种 server 名分别解析自身身份 | 部分 |
| LX-E21 | E | 工具 `should_run` | 读绑定 Goal 的守卫（Claude 侧支持 context_delivery=auto）。 | MCP | `loopx/goal_mode_mcp.py:386` | 无 | M | 核心 | 返回是否应当执行 | 部分 |
| LX-E22 | E | 工具 `list_todos` | 列出绑定 Agent 可见的未完成 Todo。 | MCP | `loopx/goal_mode_mcp.py:397` | 无 | M | 核心 | 与 CLI `todo list` 结果一致 | 部分 |
| LX-E23 | E | 工具 `claim_task` | 认领一个 Todo，返回 claim_operation_id 供后续更新/完成。 | MCP | `loopx/goal_mode_mcp.py:402` | 无 | M | 核心 | claim 返回 operation_id | 部分 |
| LX-E24 | E | 工具 `review_task_vision` | 补齐缺失的 vision 决策（goal_vision_replan_contract_v0），可读回依据。 | MCP | `loopx/goal_mode_mcp.py:407` | 无 | L | 核心 | 缺 vision 时 complete_task 会被拒 | 部分 |
| LX-E25 | E | 工具 `complete_task` | 完成已验证工作并一次性结算（严格参数集，拒绝退役参数）。 | MCP | `loopx/goal_mode_mcp.py:426` | 无 | L | 核心 | 重复提交同一 claim_operation_id 幂等 | 部分 |
| LX-E26 | E | 工具 `host_prompt`（Claude 专属） | 读当前 Claude Goal 执行规则。 | MCP | `loopx/goal_mode_mcp.py:382` | 无 | S | 可裁 | 仅 claude_code server 名暴露 | 部分 |
| LX-E27 | E | OAR 控制平面 MCP 工具 `loopx_turn_grant_status` | 读当前 Turn 授权状态。 | MCP | `loopx/control_plane/oar/control_plane_mcp.ts:295` | Node ≥24.21 | M | 可裁 | 返回授权与栅栏信息 | 部分 |
| LX-E28 | E | OAR MCP `loopx_authority_status` | 读权威状态。 | MCP | `loopx/control_plane/oar/control_plane_mcp.ts:326` | Node ≥24.21 | M | 可裁 | 返回当前权威摘要 | 部分 |
| LX-E29 | E | OAR MCP `loopx_session_usage` | 读会话用量。 | MCP | `loopx/control_plane/oar/control_plane_mcp.ts:390` | Node ≥24.21 | M | 可裁 | 返回用量统计 | 部分 |
| LX-E30 | E | OAR MCP `loopx_authority_claim_todo` | 以权威身份认领 Todo。 | MCP | `loopx/control_plane/oar/control_plane_mcp.ts:413` | Node ≥24.21 | L | 核心 | 与 CLI claim 结果一致 | 部分 |
| LX-E31 | E | OAR MCP `loopx_authority_acquire_task_lease` | 获取任务租约。 | MCP | `loopx/control_plane/oar/control_plane_mcp.ts:480` | Node ≥24.21 | L | 核心 | 并发只有一个成功 | 部分 |
| LX-E32 | E | OAR MCP `loopx_authority_settle_todo_terminal` | 结算 Todo 终态。 | MCP | `loopx/control_plane/oar/control_plane_mcp.ts:550` | Node ≥24.21 | L | 核心 | 终态结算幂等 | 部分 |
| LX-E33 | E | Ark Turn MCP 客户端 | 连接一个显式选定的 MCP server，列出并绑定工具集（32 页分页上限、工具名唯一、结果 ≤128KB）。 | MCP/内部 | `packages/loopx-ark-turn/src/loopx_ark_turn/mcp_tools.py:52` | Node ≥24.21 / arkruntime | L | 可裁 | 选中工具缺失时报 selected_mcp_tool_unavailable | 部分 |
| LX-E34 | E | KunlunCode MCP 入口 | `loopx-kunluncode connect` 安装并绑定 MCP server 条目。 | CLI/MCP | `loopx/kunluncode_goal_mode/cli.py:620` | KunlunCode | L | 可选 | connect 后 MCP 条目可被宿主发现 | 部分 |
| LX-E35 | E | Claude Code MCP 入口 | Claude Code 的 `loopx` MCP server 入口脚本。 | MCP | `loopx/claude_goal_mode/mcp/loopx_mcp.py:1` | Claude Code | S | 可选 | 启动后列出 5–6 个工具 | 部分 |
| LX-E36 | E | Kiro CLI MCP 入口 | Kiro CLI stdio 入口，按 `KIRO_SESSION_ID` 绑定身份。 | MCP | `loopx/hosts/kiro_cli/mcp_server.py:1` | Kiro CLI | M | 可选 | 未绑定会话时工具只回 setup hint | 部分 |

## F. 内置 Capability 合约（25 个）

> 全部来自 `loopx/capabilities/catalog.py:57` `BUILTIN_CAPABILITIES`，协议数 / smoke 数取自 `loopx capability list --format json` 的 `implemented_protocol_count` / `smoke_count`；目录行数为该 capability 包内 `.py/.ts/.json` 实测总行数。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-F01 | F | `benchmark-toolkit`（38 协议 / 1 smoke，20,561 行） | 基准实验工具箱：权限、完整性与运行后分析边界。 | CLI | `loopx/capabilities/benchmark_toolkit/catalog_entry.py` | 无 | XL | 可裁 | `capability show benchmark-toolkit` 报 38/1 | 部分—museloop 无基准实验框架 |
| LX-F02 | F | `integration-branch-reconcile`（3 协议 / 1 smoke，1,479 行） | 本地集成分支对账：检测评审过的源码分支漂移并安全重建。 | CLI | `loopx/capabilities/integration_branch/catalog_entry.py` | Git | M | 可裁 | 漂移检测可复现 | 部分 |
| LX-F03 | F | `repository-change-window`（7 协议 / 1 smoke，3,373 行） | 仓库变更窗口：类型化排期门控本地变更并保留被阻塞工作。 | CLI | `loopx/capabilities/repository_change_window/catalog_entry.py` | Git | L | 可裁 | 非窗口期提交被拦 | 部分 |
| LX-F04 | F | `change-quality-qualification`（5 协议 / 1 smoke，3,017 行） | 精确范围变更质量资质：有界评审 + 一次授权安全修复。 | CLI | `loopx/capabilities/change_quality/catalog_entry.py` | Git | L | 可裁 | 三段回执齐全 | 部分 |
| LX-F05 | F | `pull-request-review`（13 协议 / 2 smoke，9,215 行） | 自治 PR 评审队列：基于 exact-head 证据与类型化完成规则。 | CLI | `loopx/capabilities/pr_review_queue/catalog_entry.py` | GitHub（公开） | XL | 可裁 | 队列条目可追到 exact head | 部分 |
| LX-F06 | F | `issue-fix`（24 协议 / 18 smoke，28,180 行） | 仓库 issue 修复闭环：公开信号 → 修复 → 验证 → 评审 → 结果。 | CLI | `loopx/capabilities/issue_fix/catalog_entry.py` | GitHub（公开） | XL | 可裁 | 18 条 smoke 全绿 | 部分 |
| LX-F07 | F | `decision-context`（15 协议 / 1 smoke，8,319 行） | Goal 域决策证据、评审与结果契约（把「当前证据 / 建议 / 已验证结果」分离）。 | CLI | `loopx/capabilities/decision_context/catalog_entry.py` | 无 | XL | 可裁 | 建议与结果分离可验证 | 部分 |
| LX-F08 | F | `project-skill-delivery`（2 协议 / 1 smoke，1,329 行） | 受管项目 skill 交付到选定的项目宿主 surface。 | CLI | `loopx/capabilities/project_skill_delivery/catalog_entry.py` | 各宿主 HOME | M | 可裁 | install/status/uninstall 往返 | 部分 |
| LX-F09 | F | `material-lifecycle`（11 协议 / 1 smoke，6,776 行） | 备份安全的素材清单、排名重建与重排（保留原始来源权威）。 | CLI | `loopx/capabilities/material_lifecycle/catalog_entry.py` | 无 | XL | 可裁 | 重排不丢原始来源 | 部分 |
| LX-F10 | F | `agent-turn-recall`（3 协议 / 1 smoke，1,358 行） | 自治 Agent 回合召回：为一次已准入 Turn 准备记忆指引。 | CLI | `loopx/capabilities/agent_turn_recall/catalog_entry.py` | 无 | M | 可裁 | 需 `--execute` 才写 | 部分 |
| LX-F11 | F | `semantic-preference`（6 协议 / 2 smoke，1,153 行） | 显式 Agent 偏好与可选语义召回（记忆不作状态权威）。 | CLI | `loopx/capabilities/semantic_preference/catalog_entry.py` | 可选 OpenViking | M | 可裁 | provider 缺失时降级为不召回 | 部分 |
| LX-F12 | F | `reward-memory`（22 协议 / 7 smoke，12,861 行） | 奖励记忆：候选、召回、应用与效用归因基础设施。 | CLI | `loopx/capabilities/reward_memory/catalog_entry.py` | 可选 provider | XL | 可裁 | 候选须评审才可应用 | 部分 |
| LX-F13 | F | `periodic-report`（23 协议 / 6 smoke，12,909 行） | Provider 中立的周期与进度报告运行（来源、归档、投递、结算回执）。 | CLI | `loopx/capabilities/periodic_report/catalog_entry.py` | Lark / Miaoda / OpenViking | XL | 可裁 | 6 条 smoke 全绿 | 部分 |
| LX-F14 | F | `content-ops`（15 协议 / 7 smoke，6,037 行） | 内容生产循环：来源→角度→草稿→反馈→发布闸门。 | CLI | `loopx/capabilities/content_ops/catalog_entry.py` | 可选本地媒体扩展 | XL | 可裁 | 7 条 smoke 全绿 | 部分—museloop 无内容生产面 |
| LX-F15 | F | `value-connectors`（5 协议 / 1 smoke，1,961 行） | 价值连接器兼容门面（迁移期兼容层）。 | CLI | `loopx/capabilities/value_connectors/catalog_entry.py` | 外部 API | M | 可裁 | 兼容路由可查 | 部分 |
| LX-F16 | F | `explore`（2 协议 / 2 smoke，15,126 行） | Explore Harness：长程探索的拓扑、证据与只读分支规划。 | CLI | `loopx/capabilities/explore/catalog_entry.py` | 无 | XL | 可裁 | 拓扑与证据可导出 | 部分 |
| LX-F17 | F | `deep-research`（2 协议 / 1 smoke，1,106 行） | 证据账本式深度研究循环。 | CLI | `loopx/capabilities/deep_research/catalog_entry.py` | 外部检索 | M | 可裁 | 结论可追到来源 | 部分 |
| LX-F18 | F | `public-safe-outbound`（0 协议 / 1 smoke，1,473 行） | 对外提交的公共安全脱敏扫描（repo / diff 两种根）。 | CLI（`python -m loopx.capabilities.public_safe_outbound.scan_cli`） | `loopx/capabilities/public_safe_outbound/catalog_entry.py` | 无 | M | 核心 | 对含私有上下文的 diff 报出泄漏 | 是—公私边界扫描是 museloop 必做项 |
| LX-F19 | F | `connector-registry`（0 协议 / 1 smoke，754 行） | 统一的公开连接器注册表与价值优先级排序。 | CLI | `loopx/capabilities/connector_registry/catalog_entry.py` | 外部 API | M | 可裁 | 排序结果稳定 | 部分 |
| LX-F20 | F | `external-evidence-research`（1 协议 / 2 smoke，815 行） | 可审计的外部证据研究（provenance 绑定）。 | CLI | `loopx/capabilities/external_research/catalog_entry.py` | 外部服务 | M | 可裁 | 证据可溯源 | 部分 |
| LX-F21 | F | `performance-diagnosis`（2 协议 / 2 smoke，95 行 + TS 实现） | 本地性能诊断与范围化 profiling 工具（不上传）。 | CLI | `loopx/capabilities/performance_diagnosis/catalog_entry.py` | 无 | M | 可裁 | plan 不执行；inspect 只读 | 部分 |
| LX-F22 | F | `reliability-diagnostics`（4 协议 / 2 smoke，2,084 行） | 从单向 harness 事件被动观测可靠性（完整性回执 + 停滞/重复/恢复投影，无运行时权限）。 | CLI | `loopx/capabilities/reliability_diagnostics/catalog_entry.py` | 无 | L | 可裁 | 投影可生成且不授予执行权 | 部分 |
| LX-F23 | F | `progress-review-sentinel`（3 协议 / 1 smoke，874 行） | 范围化进度评审哨兵（shadow / assist 两种模式）。 | CLI | `loopx/capabilities/progress_review/catalog_entry.py` | 无 | M | 可裁 | shadow 模式只记录漂移回执 | 部分 |
| LX-F24 | F | `goal-capability-organization`（1 协议 / 1 smoke，59 行 + TS 实现） | Goal 域有界能力改进（规划前/重规划前的建议）。 | CLI | `loopx/capabilities/goal_capability_organization/catalog_entry.py` | 无 | S | 可裁 | 输出建议不写权威 | 部分 |
| LX-F25 | F | `anti-entropy-governance`（2 协议 / 2 smoke，3,728 行） | 反熵与代码退役治理：验证声明的遗留符号真的被移除。 | CLI | `loopx/capabilities/anti_entropy/catalog_entry.py` | Git | L | 可裁 | 对含遗留符号的 diff 判失败 | 部分—museloop 无代码退役治理 |

## G. 宿主适配与 Goal Mode

> `loopx/host_loop_activation.py:85` `SUPPORTED_AGENT_TYPES` 列出 **22 个** agent_type，`loopx/host_loop_activation.py:110` `AGENT_TYPE_CATALOG` 给出每个的 host_loop / entry / accepted_inputs；`loopx/host_loop_activation.py:373` `HOST_SURFACE_TO_AGENT_TYPE` 做宿主 surface → agent_type 映射；`loopx/host_loop_activation.py:334` `AMBIGUOUS_AGENT_TYPE_INPUTS` 对 `codex`/`cli` 这类歧义输入直接拒绝。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-G01 | G | `ark-managed-agent` | 由 Goal 运行时托管的一次性 Goal 激活（提交生成的 task_body）。 | CLI | `loopx/host_loop_activation.py:111` | Ark runtime | M | 可选 | `agent-onboard --agent-type ark-managed-agent` 输出 task_body | 部分—宿主专属 |
| LX-G02 | G | `codex-app` | Codex App 心跳自动化宿主循环。 | CLI | `loopx/host_loop_activation.py:124` | Codex App | M | 可选 | 心跳 RRULE 可写回 | 部分—宿主专属 |
| LX-G03 | G | `codex-app-ssh` | SSH 场景下无可用自动化时的可见 Codex App `/goal`。 | CLI | `loopx/host_loop_activation.py:130` | Codex App | M | 可选 | 激活包给出可见路径而非自动化 | 部分 |
| LX-G04 | G | `codex-ide-plugin` | Codex IDE 插件可见 `/goal`。 | CLI | `loopx/host_loop_activation.py:165` | Codex IDE | M | 可选 | 插件面可安装 skill | 部分 |
| LX-G05 | G | `codex-cli` | Codex CLI TUI 可见 `/goal`。 | CLI | `loopx/host_loop_activation.py:144` | Codex CLI | M | 可选 | TUI 保持可见，不切 headless | 部分 |
| LX-G06 | G | `trae_app` | Trae App 心跳自动化宿主循环。 | CLI | `loopx/host_loop_activation.py:157` | Trae App | M | 可选 | 自动化可注册 | 部分 |
| LX-G07 | G | `claude-code` | 由 LoopX 门控的 Claude Code 原生 `/loop`。 | CLI/MCP | `loopx/host_loop_activation.py:184` | Claude Code | M | 可裁 | 每个 tick 经 `should_run` 门控 | 部分—museloop 的 Claude provider 类似但无 LoopX 门控 |
| LX-G08 | G | `kunluncode` | 由 LoopX 控制的可恢复原生 Goal Pro。 | CLI/MCP | `loopx/host_loop_activation.py:190` | KunlunCode | L | 可选 | `loopx-kunluncode run` 创建/续接 Goal Pro | 部分 |
| LX-G09 | G | `opencode` | 由 LoopX 门控的可见 OpenCode goal 插件。 | CLI | `loopx/host_loop_activation.py:202` | OpenCode | M | 可选 | `--with-goal-bridge` 可安装桥 | 部分 |
| LX-G10 | G | `opencode2` | 由 LoopX goal worker 驱动的 OpenCode 2 会话。 | CLI | `loopx/host_loop_activation.py:208` | OpenCode 2 | M | 可选 | worker 可启动会话并回收结果 | 部分 |
| LX-G11 | G | `traex-cli` | 由 LoopX 门控的可见 TraeX `/goal`。 | CLI | `loopx/host_loop_activation.py:220` | TraeX CLI | M | 可选 | 门控生效 | 部分 |
| LX-G12 | G | `pi` | 由 LoopX 门控的可见 Pi goal 扩展。 | CLI | `loopx/host_loop_activation.py:236` | Pi | M | 可选 | 扩展安装后可激活 | 部分 |
| LX-G13 | G | `gemini-cli` | 由 `quota should-run` 门控的 Gemini CLI 循环。 | CLI | `loopx/host_loop_activation.py:249` | Gemini CLI | M | 可选 | skill 装进 `GEMINI_HOME/skills` | 部分 |
| LX-G14 | G | `cursor-agent` | 由 `quota should-run` 门控的 Cursor Agent CLI 循环。 | CLI/MCP | `loopx/host_loop_activation.py:264` | Cursor CLI | M | 可选 | skill 装进 `CURSOR_HOME/skills` 且注册 MCP | 部分 |
| LX-G15 | G | `zcode` | 由 `quota should-run` 门控的 ZCode 循环。 | CLI | `loopx/host_loop_activation.py:277` | ZCode | M | 可选 | skill 装进 `ZCODE_HOME/skills` | 部分 |
| LX-G16 | G | `agy` | Antigravity CLI 原生 `/goal` 循环（LoopX 配额节奏为建议性）。 | CLI | `loopx/host_loop_activation.py:288` | Antigravity CLI | M | 可选 | 激活包指向 `~/.gemini/antigravity-cli/skills` | 部分 |
| LX-G17 | G | `antigravity-app` | Antigravity App 宿主（目录来自 `ANTIGRAVITY_APP_AGENT_TYPE_CATALOG_ENTRY`）。 | CLI | `loopx/host_loop_activation.py:294` | Antigravity App | M | 可选 | 激活包可生成 | 部分 |
| LX-G18 | G | `kiro-cli` | Kiro CLI 宿主（目录来自 `KIRO_CLI_AGENT_TYPE_CATALOG_ENTRY`）。 | CLI/MCP | `loopx/host_loop_activation.py:295` | Kiro CLI | M | 可选 | `KIRO_SESSION_ID` 绑定可解析 | 部分 |
| LX-G19 | G | `deepseek-harness` | 由 LoopX 配额门控的 DSH headless/自动化循环。 | CLI | `loopx/host_loop_activation.py:296` | DeepSeek Harness | M | 可选 | `turn run-once --host dsh` 返回 typed 结果 | 部分 |
| LX-G20 | G | `deepseek-harness-native` | 由 LoopX 插件驱动的 DSH 同会话循环。 | CLI | `loopx/host_loop_activation.py:307` | DeepSeek Harness | M | 可选 | `/loopx-init` 生效 | 部分 |
| LX-G21 | G | `manual` | 外部调度器或人工配额/状态循环（CLI 包 + 外部驱动）。 | CLI | `loopx/host_loop_activation.py:320` | 无 | S | 核心 | 生成可驱动包 | 部分 |
| LX-G22 | G | `other-agent` | 自定义 Agent 宿主循环驱动（`@loopx` / `$loopx` 等门面）。 | CLI | `loopx/host_loop_activation.py:326` | 无 | S | 核心 | 生成门面提示 | 部分 |
| LX-G23 | G | agent_type 目录与别名解析 | 22 个 canonical agent_type + 别名 + 歧义拒绝 + host_surface 反查。 | CLI | `loopx/host_loop_activation.py:342`、`loopx/host_loop_activation.py:486` | 无 | L | 核心 | `agent-onboard --list-agent-types` 输出 22 条；`codex` 歧义被拒 | 部分 |
| LX-G24 | G | Goal Mode：Claude Code（1,565 行） | `/loopx` skills、hooks、statusline、MCP 与设置模板。 | CLI/MCP | `loopx/claude_goal_mode/` | Claude Code | XL | 可裁 | hooks 失败时 fail-closed | 部分 |
| LX-G25 | G | Goal Mode：KunlunCode（2,433 行） | app server、control_plane、guards、runtime、CLI（connect/install/uninstall/add/run/status）。 | CLI/MCP | `loopx/kunluncode_goal_mode/cli.py:615` | KunlunCode | XL | 可裁 | `run --mode goal-pro` 走独立校验 | 部分 |
| LX-G26 | G | Goal Mode：ZCode（1,897 行） | ZCode 原生 Goal 会话绑定与检视（api/bridge/contract/guard/runtime）。 | CLI | `loopx/zcode_goal_mode/` | ZCode | XL | 可裁 | 绑定后可检视会话 | 部分 |
| LX-G27 | G | Goal Mode：DSH（70 行 + `loopx/hosts/dsh` 1,966 行） | DSH Turn 宿主适配、失败映射与会话画像。 | CLI | `loopx/dsh_goal_mode/turn_host_adapter.py` | DeepSeek Harness | L | 可裁 | 宿主失败映射到 typed 错误 | 部分 |
| LX-G28 | G | Goal Mode：Antigravity（`loopx/agy_goal_mode` 61 行 + `loopx/hosts/agy` 4,142 行） | Antigravity CLI 线程活动观测、hooks 同步与 launchd 看门狗。 | CLI | `loopx/hosts/agy/thread_activity.py` | Antigravity CLI | XL | 可裁 | 线程活动可被观测 | 部分 |
| LX-G29 | G | 宿主适配：OpenCode / OpenCode 2 / Pi | goal bridge 插件、OpenCode 2 worker、Pi goal 扩展与运行时。 | CLI | `loopx/hosts/opencode2/opencode2-goal-worker.mjs`、`loopx/hosts/pi/pi-goal-loop-runtime.mjs` | Node ≥24.21 | L | 可裁 | 扩展可安装并激活 | 部分—museloop 的 provider 适配同域 |
| LX-G30 | G | 宿主能力探测（capabilities） | 各宿主的能力声明与探测（codex / dsh / oar / trae）。 | 内部 | `loopx/hosts/capabilities.py`、`loopx/hosts/codex_capabilities.py` | 无 | L | 核心 | 能力缺失时决策降级 | 部分 |
| LX-G31 | G | 宿主执行器与 OAR 客户端 | OAR client、deadline、distribution；Codex rollout 游标/文件/JSON 读取。 | 内部 | `loopx/hosts/oar_client.py`、`loopx/hosts/codex_rollout_cursor.py` | 无 | XL | 核心 | 游标可续读 rollout | 部分 |
| LX-G32 | G | Skill 门面与 slash command 表面安装 | 把 LoopX skill/命令 facade 安装进宿主 HOME 并可退役。 | CLI | `loopx/hosts/skill_facade.py`、`loopx/hosts/slash_command_surfaces.py:23` | 各宿主 HOME | XL | 核心 | install→retire 幂等；退役不误删用户文件 | 部分 |

## H. 扩展体系

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-H01 | H | `loopx extension init` | 生成一份扩展脚手架（manifest + 最小 provider）。 | CLI | `loopx/cli_commands/extension.py:94` | 无 | M | 可裁 | 生成目录含合法 `extension.toml` | 部分—museloop 有插件脚手架 |
| LX-H02 | H | `loopx extension list` | 列出已安装/已声明扩展与 provider 状态。 | CLI | `loopx/cli_commands/extension.py:94` | 无 | M | 核心 | list 显示 installed/enabled/ready | 部分 |
| LX-H03 | H | `loopx extension install` | 从受信任源安装扩展并校验 manifest 版本。 | CLI | `loopx/cli_commands/extension.py:94` | 外部源 | M | 核心 | 安装后可 `doctor` 通过 | 部分 |
| LX-H04 | H | `loopx extension upgrade` | 升级已安装扩展（版本栅栏）。 | CLI | `loopx/cli_commands/extension.py:94` | 外部源 | M | 可裁 | 升级后版本号更新 | 部分 |
| LX-H05 | H | `loopx extension enable` / `disable` | 显式启用/停用扩展（默认不启用）。 | CLI | `loopx/cli_commands/extension.py:94` | 无 | M | 核心 | enable 后 provider ready=true | 部分 |
| LX-H06 | H | `loopx extension rollback` | 回滚到上一个已验证版本。 | CLI | `loopx/cli_commands/extension.py:94` | 无 | M | 可裁 | rollback 后版本回退 | 部分 |
| LX-H07 | H | `loopx extension doctor` | 对已安装/已启用扩展做健康校验（doctor_verified）。 | CLI | `loopx/cli_commands/extension.py:94` | 无 | M | 核心 | doctor 不通过则不可启用 | 部分 |
| LX-H08 | H | `loopx extension run` | 以 JSON-over-stdio 协议运行扩展入口。 | CLI | `loopx/cli_commands/extension.py:94` | 扩展进程 | L | 核心 | 扩展返回符合协议的 JSON | 部分 |
| LX-H09 | H | `loopx extension publish-projection` | 发布扩展产生的投影。 | CLI | `loopx/cli_commands/extension.py:94` | 无 | M | 可裁 | 投影可被 status 读到 | 部分 |
| LX-H10 | H | 扩展清单（manifest）与版本协商 | `loopx_extension_manifest_v0`、API 版本 1、`requires_loopx_api` 区间校验、id 命名规则。 | 内部 | `loopx/extensions/manifest.py:13`、`loopx/extensions/manifest.py:683` | 无 | L | 核心 | 越界版本请求被拒 | 部分 |
| LX-H11 | H | 扩展运行时与生命周期 | install/enable/disable/rollback/status/doctor + catalog entries。 | 内部 | `loopx/extensions/runtime_lifecycle.py:85`、`loopx/extensions/runtime.py` | 无 | XL | 核心 | 生命周期状态机可枚举 | 部分 |
| LX-H12 | H | 扩展绑定与状态存储 | runtime_bindings / runtime_state / runtime_location：扩展实例落位与状态。 | 内部 | `loopx/extensions/runtime_state.py` | 无 | L | 核心 | 状态可持久化并恢复 | 部分 |
| LX-H13 | H | 扩展准入与 readiness | capability_admission + readiness：扩展提供的能力在未就绪时不可用。 | 内部 | `loopx/extensions/readiness.py`、`loopx/extensions/capability_admission.py` | 无 | L | 核心 | 未 ready 的 provider 不可调用 | 部分 |
| LX-H14 | H | 捆绑扩展 `loopx-lark`（v1.7.0，105 个 Python 文件） | 飞书/Lark 全量 provider：事件收件箱、评审通知、看板投影、Goal 通道、Explore 投影、周期报告播报、Miaoda HTML 发布。 | CLI/MCP | `loopx/extensions/lark/extension.toml:1` | 飞书/Lark、Miaoda | XL | 可选 | `extension doctor` 通过；7 个 provides 均可解析 | 否—museloop 无飞书集成 |
| LX-H15 | H | 捆绑扩展 `openviking-periodic-report`（v1.0.0） | 把周期报告投递到 OpenViking（`periodic_report_sink_v0`）。 | CLI | `loopx/extensions/openviking_periodic_report/extension.toml:1` | OpenViking | M | 可选 | sink 交付有回执 | 否 |
| LX-H16 | H | 捆绑扩展 `openviking-semantic-preference`（v1.0.0） | OpenViking 语义偏好 provider（`semantic_preference_provider_v0`）+ 历史导出 CLI。 | CLI | `loopx/extensions/openviking_semantic_preference/extension.toml:1` | OpenViking | M | 可选 | provider 可被 `semantic-preference doctor` 检出 | 否 |
| LX-H17 | H | 公开来源读取器 | 匿名静态公开源 IO（仅显式启用的原生宿主）。 | MCP/CLI | `loopx/extensions/public_source_reader.py:1` | 外部网页 | L | 可裁 | 只读公开内容，无登录态 | 部分—museloop 无源读取器 |
| LX-H18 | H | Ego 来源读取器 / X 检索 | 渲染源 MCP 适配器与有界 X 检索（需显式配置）。 | MCP | `loopx/extensions/ego_source_reader.py:1`、`loopx/extensions/ego_x_search.py:1` | Ego | L | 可裁 | 未配置时不可用 | 部分 |
| LX-H19 | H | 公开 GitHub 研究方法 | 显式的公开 GitHub 源码检视方法（无凭据、无原始持久化）。 | 内部 | `loopx/extensions/public_github_research.py:1` | GitHub（公开） | M | 可裁 | 不写原始响应 | 部分 |
| LX-H20 | H | Hook 适配器机制 | 扩展可注册 capability hook（phase / ports / required_permissions）。 | 内部 | `loopx/extensions/hook_adapters.py` | 无 | L | 核心 | 钩子按 phase 触发且权限不足被拒 | 部分 |
| LX-H21 | H | 扩展执行封装与进程运行时 | execution_envelope / process_runtime：跨平台进程树终止与 stdio 编码。 | 内部 | `loopx/extensions/process_runtime.py:1` | 无 | XL | 核心 | 终止整个进程组；stdio 强制 UTF-8 | 部分—museloop 的终端后端做类似但实现不同 |
| LX-H22 | H | 后台服务与 Chat 守卫 | background_runtime / background_services / chat_service_guard。 | 内部 | `loopx/extensions/background_services.py` | 无 | L | 可裁 | 后台服务可注册与回收 | 部分 |
| LX-H23 | H | 扩展脚手架与入口表面 | scaffold / entrypoint_surface：生成扩展入口与表面声明。 | CLI/内部 | `loopx/extensions/scaffold.py`、`loopx/extensions/entrypoint_surface.py` | 无 | M | 可裁 | 生成的入口可被 runtime 调用 | 部分 |

## I. UI 与常驻服务表面

### I.1 Workbench（`apps/workbench/`，9 个 package，1051 文件 / 294,031 行）

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-I01 | I | `@loopx/workbench-daemon` | Workbench 主守护进程：会话、终端、调度、扩展宿主、遥测。 | HTTP/UI | `apps/workbench/packages/daemon/src/daemon-main.ts` | Node ≥24.21、node-pty | XL | 可裁 | daemon 启动后健康检查通过 | 部分—museloop 的 server 是同域实现但接口不同 |
| LX-I02 | I | `@loopx/workbench-web` | Workbench 前端（会话、时间线、todos、审批、团队、配额、个人工作区等 100+ 模块）。 | UI | `apps/workbench/packages/web/src/App.tsx` | Node ≥24.21、Vite | XL | 可裁 | 前端构建通过且关键页可渲染 | 部分—museloop 有 React UI |
| LX-I03 | I | `@calli/extension-api` | Workbench 与其扩展之间的公开类型契约（仅类型）。 | 内部 | `apps/workbench/packages/extension-api/` | 无 | S | 可裁 | 契约类型可被各扩展编译引用 | 部分 |
| LX-I04 | I | `@calli/ext-loopx` | 可选的 LoopX 工作源扩展（把 LoopX 工作投影进 Workbench）。 | UI/扩展 | `apps/workbench/packages/ext-loopx/index.mjs` | 无 | M | 可裁 | 投影可显示 LoopX 工作项 | 部分 |
| LX-I05 | I | `@calli/ext-board` | 看板扩展：列、拖拽、pins、标签、目标。 | UI/扩展 | `apps/workbench/packages/ext-board/BoardView.tsx` | 无 | L | 可裁 | 拖拽后状态持久化 | 部分 |
| LX-I06 | I | `@calli/ext-memory` | 记忆视图扩展。 | UI/扩展 | `apps/workbench/packages/ext-memory/MemoryView.tsx` | 无 | M | 可裁 | 记忆条目可读 | 部分 |
| LX-I07 | I | `@calli/ext-voice` | 语音扩展。 | UI/扩展 | `apps/workbench/packages/ext-voice/index.ts` | 无 | S | 可裁 | 语音会话可建立 | 部分 |
| LX-I08 | I | `@calli/ext-autotitle` | 自动标题扩展。 | UI/扩展 | `apps/workbench/packages/ext-autotitle/AutoTitleView.tsx` | 无 | M | 可裁 | 会话自动命名 | 部分 |
| LX-I09 | I | `@calli/e2e` | Playwright 端到端测试套件（MCP、编辑参数、扩展等）。 | 测试 | `apps/workbench/packages/e2e/test/mcp.spec.mjs` | playwright-core | L | 可裁 | e2e 脚本可执行 | 部分 |
| LX-I10 | I | `loopx workbench start/status/stop` | Workbench 生命周期 CLI（数据保留，Core 独立托管）。 | CLI | `loopx/cli_commands/workbench.py:21` | Node ≥24.21 | M | 可裁 | start→status→stop 状态一致 | 部分 |
| LX-I11 | I | Workbench 与 LoopX Core 的桥接 | workbench_service / workbench_autostart / runtime 桥。 | 内部 | `loopx/control_plane/runtime/workbench_service.ts` | 无 | L | 可裁 | Core 能读到 Workbench 运行态 | 部分 |

### I.2 Dashboard / Chat / Status / Desktop

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-I12 | I | Dashboard 应用（`apps/presentation/dashboard`，379 文件 / 73,619 行） | 面向操作者的 React 控制台：状态、Goal、通道、评审、研究、委派。 | UI | `apps/presentation/dashboard/src/views/dashboard-page.tsx` | Node ≥24.21、Vite、React | XL | 可裁 | 构建通过；核心页可加载 | 部分—museloop 有 Web UI |
| LX-I13 | I | Dashboard 数据层（38 个 `src/data/*` 模块） | 状态合并、来源目录、请求栅栏、Goal 工作图等只读数据源。 | UI | `apps/presentation/dashboard/src/data/status-merge.ts` | 无 | XL | 可裁 | 数据源与 CLI `--format json` 输出一致 | 部分 |
| LX-I14 | I | Dashboard 聊天入口（`src/chat/`） | 内嵌聊天壳与路由。 | UI | `apps/presentation/dashboard/src/chat/main.tsx` | 无 | L | 可裁 | 可跳转到 Chat 服务 | 部分 |
| LX-I15 | I | Dashboard 个人工作区（`src/features/personal-workspace`） | 个人工作区视图。 | UI | `apps/presentation/dashboard/src/features/personal-workspace/` | 无 | L | 可裁 | 视图可渲染 | 部分 |
| LX-I16 | I | Dashboard 专项页 | benchmark-study / decision-research / frontstage-developer 三个页面。 | UI | `apps/presentation/dashboard/src/views/benchmark-study-page.tsx` | 无 | L | 可裁 | 三页均可打开 | 部分 |
| LX-I17 | I | 静态站点（`apps/presentation/site`） | 面向公众的静态展示站（MkDocs 与 Vite 双轨）。 | UI | `apps/presentation/site/src/` | Node ≥24.21 | L | 可裁 | 站点可构建 | 否—museloop 无官网 |
| LX-I18 | I | Desktop 桌面壳（Tauri 2，Rust） | 薄桌面外壳，捆绑 `loopx-node` sidecar 与运行时资源。 | UI/桌面 | `apps/desktop/loopx-control-plane/src-tauri/tauri.conf.json:1` | Rust、Tauri 2、Node sidecar | XL | 可裁 | 打包产出 app/dmg，sidecar 版本可校验 | 部分—museloop 无桌面壳 |
| LX-I19 | I | Desktop 服务生命周期与更新 | services / service_lifecycle / macos_update / prepared_update / update_backup。 | 桌面 | `apps/desktop/loopx-control-plane/src-tauri/src/service_lifecycle.rs` | GitHub Releases | XL | 可裁 | 更新可回滚；Windows/macOS 差异用例通过 | 部分 |
| LX-I20 | I | Desktop 工作区交接与运行时选择 | workspace_handoff / workspace_location / runtime_selection / runtime_ancestry。 | 桌面 | `apps/desktop/loopx-control-plane/src-tauri/src/workspace_handoff.rs` | 无 | L | 可裁 | 交接后指向正确工作区 | 部分 |
| LX-I21 | I | Chat 服务（`loopx chat` / `chat-endpoint`） | 启动 Chat HTTP 服务与 Goal Studio（只读 Agent 问答 + 有界 Todo 预览 + 批准写回）。 | CLI/HTTP/UI | `loopx/cli_commands/support_control_chat.py:81` | 无 | XL | 核心 | `chat --goal-id X` 起服务并能批准一条 Todo | 部分—museloop 有会话服务 |
| LX-I22 | I | Chat HTTP API（约 40+ 路由） | 会话、就绪、端点、模型选项、Todo dry-run/apply、Goal 上下文、Lark 连接、动作。 | HTTP | `loopx/chat_server.py:147` | 无 | XL | 核心 | `/api/chat/sessions` `/api/chat/todo/apply` 等返回预期 | 部分—museloop 的 FastAPI 路由同域 |
| LX-I23 | I | Chat 的原生对话能力包（`loopx/capabilities/native_chat`，66 文件 / 33,816 行） | 会话绑定、Codex 适配与认证、附件、队列、文件发现、PR 证据、管理上下文等。 | 内部/HTTP | `loopx/capabilities/native_chat/conversation_bindings.py` | Codex 等宿主 | XL | 可裁 | 绑定与队列状态可回读 | 部分 |
| LX-I24 | I | Status 服务（`loopx serve-status`） | 只读状态 HTTP 服务：CORS、健康、投影、扩展表面。 | CLI/HTTP | `loopx/cli_commands/support_control.py:127`、`loopx/status_server.py:1105` | 无 | XL | 核心 | `/healthz` 200；`/` 返回投影 | 部分 |
| LX-I25 | I | Status 服务：奖励与配置写入路由 | `/reward/dry-run`、`/reward/append`、`/control-plane/configure-goal/{dry-run,apply}`。 | HTTP | `loopx/status_server.py:49` | 无 | M | 核心 | apply 需精确 plan revision | 是—决策/奖励写入是 museloop 核心 |
| LX-I26 | I | Status 服务：评审材料与扩展投影 | `/review-material`、`/extension-presentation-surfaces`、`/extension-projection`、`/periodic-report-workspace*`。 | HTTP | `loopx/status_server.py:53` | 无 | M | 可裁 | 各路由返回投影且只读 | 部分 |
| LX-I27 | I | Dash 单页面板（`loopx dash`） | 只读单页看板（`/`、`/panel`、`/status.json`、`/healthz`），无写控件。 | CLI/HTTP/UI | `loopx/dash_server.py:1` | 无 | M | 可裁 | 页面无写按钮；JSON 投影可读 | 部分 |
| LX-I28 | I | `loopx dashboard` | 一条命令启动本地 dashboard、status 服务与 Agent Chat 服务。 | CLI | `loopx/cli_commands/support_control_chat.py:178` | 无 | M | 可裁 | 三个服务端口均可用 | 部分 |
| LX-I29 | I | 展示产物打包与回滚 | `loopx presentation`（provider 中立静态产物）+ `loopx/extensions/presentation.py`。 | CLI | `loopx/extensions/presentation.py:1` | 无 | L | 可裁 | 打包后可离线打开 | 部分 |
| LX-I30 | I | 预设与 slash-command 表面 | 5 个 preset（daily-triage / changelog-draft / pr-watch / ci-sweeper / dependency-sweeper）+ 多宿主命令 facade。 | CLI | `loopx/presets.py:26`、`loopx/hosts/slash_command_surfaces.py:23` | 各宿主 HOME | L | 可裁 | 装入目标宿主后可被 `/loopx` 调用 | 部分 |

## J. 状态、数据与权威存储

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-J01 | J | 项目本地 `.loopx/` 目录 | 项目域状态根：`registry.json`、`goals/`、`config/`、`state/`、`inbox/`、`locks/`、`machine/`、`domain-state/` 等。 | CLI/内部 | `loopx/paths.py:19` | 无 | XL | 核心 | 项目根下生成 `.loopx/registry.json` 且被 `.gitignore` 覆盖 | 是—状态持久化是 museloop 核心定位 |
| LX-J02 | J | 项目注册表 `.loopx/registry.json` | 项目内 Goal 与适配器声明的权威注册表。 | CLI/内部 | `loopx/paths.py:18`、`loopx/registry.py` | 无 | L | 核心 | `loopx registry` 能读到 Goal 行 | 是 |
| LX-J03 | J | 项目 Goal 状态 `.loopx/goals/<id>/ACTIVE_GOAL_STATE.md` | Goal 的权威状态文件（Markdown + 内嵌 Todo 元数据）。 | CLI/内部 | `loopx/paths.py:20`、`loopx/paths.py:87` | 无 | L | 核心 | `todo add` 后文件含可解析元数据行 | 是 |
| LX-J04 | J | 全局注册表 `~/.loopx/registry.global.json` | 跨项目共享的 Goal 路由与注册表（带备份与写入串行化）。 | CLI | `loopx/paths.py:23`、`loopx/global_registry.py:83` | 无 | XL | 核心 | `sync-global` 后全局表可读；并发写有串行化 | 是 |
| LX-J05 | J | 全局运行时根 `~/.loopx/` | 全局运行时目录：goals / authority / chat / memory / lark / machine / backups / goal-sources / closeout / archived-goals 等。 | 内部 | `loopx/paths.py:17` | 无 | XL | 核心 | 目录结构与文档一致 | 是 |
| LX-J06 | J | 遗留运行时根 `~/.codex/loopx/` | 旧版运行时位置（迁移来源）。 | 内部 | `loopx/paths.py:18` | 无 | S | 可裁 | 迁移后可检测并归一 | 部分 |
| LX-J07 | J | 机器配置 `.loopx/machine/configuration.json` | 类型化机器策略文件。 | CLI | `loopx/paths.py`（`.loopx/machine/configuration.json`） | 无 | M | 核心 | `machine-config inspect` 读到该文件 | 部分 |
| LX-J08 | J | Goal 通道配置 `.loopx/goal-channel.json` | Goal 通道绑定配置。 | CLI | `loopx/paths.py` | Lark | S | 可裁 | 配置可被 `goal-channel doctor` 读 | 部分 |
| LX-J09 | J | 集成分支账本 `.loopx/integration-branch.json` | 评审过的分支与集成分支账本。 | CLI | `loopx/paths.py` | Git | S | 可裁 | 账本与 Git 分支一致 | 部分 |
| LX-J10 | J | PR 评审档案 `.loopx/pr-review-profile.json` | PR 评审队列档案与偏好。 | CLI | `loopx/paths.py` | GitHub | S | 可裁 | 档案可被 `pr-review` 读 | 部分 |
| LX-J11 | J | 语义偏好配置 `.loopx/config/semantic-preference.json` | 显式 Agent 偏好配置。 | CLI | `loopx/paths.py` | 无 | S | 可裁 | 配置可被 `semantic-preference` 读 | 部分 |
| LX-J12 | J | 深度研究账本 `.loopx/deepresearch/` | 研究问题、来源与归档报告（`research.json` / `archive/` / `report.md`）。 | CLI | `loopx/paths.py` | 无 | M | 可裁 | `deepresearch status` 读到账本 | 部分 |
| LX-J13 | J | Lark 配置与收件箱 `.loopx/config/lark/`、`.loopx/inbox/` | 飞书事件收件箱、话题来源与私聊目录。 | CLI | `loopx/paths.py` | Lark | L | 可裁 | 采集器写入后可 drain | 否 |
| LX-J14 | J | 锁目录 `.loopx/locks/` | 跨进程文件锁（lark-manager 等）。 | 内部 | `loopx/file_lock.py` | 无 | M | 核心 | 并发写只有一个成功 | 部分 |
| LX-J15 | J | SQLite 权威存储 | `sqlite_authority_store.ts` / `sqlite_authority_pool.ts` / `sqlite_runtime.ts` + 迁移与备份、文件加固。 | 内部 | `loopx/control_plane/coordination/sqlite_authority_store.ts` | SQLite（Node 内置） | XL | 核心 | 与文件后端跑同一契约测试 | 部分 |
| LX-J16 | J | 文件权威存储与 NOKV 账本 | `authority_store.ts` / `file_authority_store.ts` / `nokv_authority_store.ts`。 | 内部 | `loopx/control_plane/coordination/file_authority_store.ts` | 无 | XL | 核心 | 三后端同一行为契约 | 部分 |
| LX-J17 | J | 运行历史 `goals/<id>/runs/index.jsonl` | 每个 Goal 的运行索引（独占追加、重复检测、重建）。 | CLI | `loopx/history.py:360`、`loopx/control_plane/runtime/run_index_duplicates.ts` | 无 | L | 核心 | 并发追加不产生重复索引行 | 部分 |
| LX-J18 | J | 运行产物与压缩 | run_artifacts / run_compaction / stale_latest_run / trajectory_hygiene。 | 内部 | `loopx/control_plane/runtime/run_artifacts.ts` | 无 | L | 可裁 | 压缩后仍可回放摘要 | 部分 |
| LX-J19 | J | 配额账本与结算记录 | slot_accounting / spend_commit / void_commit / ledger_readback。 | CLI/内部 | `loopx/control_plane/quota/slot_accounting.ts` | 无 | XL | 核心 | 账本收支平衡且可回读 | 部分 |
| LX-J20 | J | 监控轮询账本与心跳回执 | monitor_poll* / heartbeat_receipt / host_poll_receipts。 | CLI/内部 | `loopx/control_plane/quota/monitor_poll_commit.ts` | 无 | XL | 核心 | 轮询回执可回读且不重复 | 部分 |
| LX-J21 | J | 事件账本（effect runtime） | effect_program / effect_runtime / event_ledger：类型化副作用程序与事件账本。 | 内部 | `loopx/control_plane/effect_runtime.py`、`loopx/control_plane/event_ledger.py` | 无 | XL | 核心 | 事件可重放且幂等 | 部分 |
| LX-J22 | J | 状态备份与迁移 | state_backup / local_state_migration / local_state_write_correctness / authority archive。 | CLI | `loopx/state_backup.py`、`loopx/control_plane/runtime/local_state_migration.ts` | 无 | XL | 核心 | 迁移可回滚且有回执 | 部分 |
| LX-J23 | J | 语义词表注册表 | `loopx/semantics/`（10 文件 / 5,205 行）受控词表与语义清单。 | 内部 | `loopx/semantics/` | 无 | L | 核心 | 新增词需注册，否则全树检查失败 | 部分 |
| LX-J24 | J | Domain Pack 与工作流 Skill | `loopx/domain_packs/`（1,469 行）、`loopx/workflow_skills/`（482 行）：可插拔领域包与流程技能。 | CLI/内部 | `loopx/domain_packs/` | 无 | L | 可裁 | 包可被 verify_tree 校验 | 部分 |

## K. 配置、环境变量与功能开关

> 全仓 `LOOPX_*` 环境变量共 **409 个**（`loopx/`、`apps/`、`packages/`、`scripts/` 实测去重），其中约 170 个属 Workbench 内部变量；下列为对行为有决定性的一组。功能开关共 **16 个**（`loopx/configuration_catalog.py:48` `build_configuration_capability_descriptors()`）。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-K01 | K | 全局 CLI 选项 | `--registry`（含 `@host-global`）、`--runtime-root`、`--format`（markdown/json）、`--cli-bin`。 | CLI | `loopx/cli_runtime.py:190` | 无 | M | 核心 | `--format json` 输出严格 UTF-8 JSON | 部分 |
| LX-K02 | K | 注册表解析与回退 | 未显式指定时按 `@host-global` → 默认运行时根回退；不可读目录直接报错而非换注册表。 | CLI | `loopx/cli_runtime.py:221` | 无 | L | 核心 | 注册表不存在时回退到全局表；不可读时退出码非零 | 部分 |
| LX-K03 | K | 分发形态（standalone core vs 全量安装） | 独立 core 分发只暴露核心命令，全量安装暴露全部；`split_cli_compatibility_ready()` 决定兼容路径。 | CLI | `loopx/cli_runtime.py:1302`、`loopx/cli_runtime.py:909` | 无 | M | 核心 | core 分发下 `loopx explore` 提示安装 | 部分 |
| LX-K04 | K | 配置目录 `loopx/capabilities/configuration_catalog.py` | 16 个 Goal 级配置项的 typed 目录（feature_id / display_name / availability / effect / documentation）。 | CLI | `loopx/configuration_catalog.py:48` | 无 | XL | 核心 | `machine-config describe` 列出全部 16 项 | 部分 |
| LX-K05 | K | 开关 `goal_capability_organization` | 有界能力改进（supported_explicit_opt_in）。 | CLI | `loopx/configuration_catalog.py:146` | 无 | S | 可裁 | 开启后 replan 前出现建议 | 部分 |
| LX-K06 | K | 开关 `todo_replan_cadence` | 目标评审节奏（1–6 Turn 或 1–5 完成 Todo）。 | CLI | `loopx/configuration_catalog.py:165` | 无 | S | 可裁 | 设置后 replan 周期改变 | 部分 |
| LX-K07 | K | 开关 `local_authority_shadow`（已退役） | 退役的 post-commit 权威观察（只读残留）。 | CLI | `loopx/configuration_catalog.py:206` | 无 | S | 可裁 | 状态为 retired，不写新观察 | 部分 |
| LX-K08 | K | 开关 `coordination_runtime_shadow` | 事务绑定的协调影子（experimental_opt_in，默认关闭）。 | CLI | `loopx/configuration_catalog.py:232` | 无 | S | 可裁 | 默认关闭；开启后仅保留 inspect/bootstrap | 部分 |
| LX-K09 | K | 开关 `multi_subagent` | 自适应子 Agent 容量上限（supported_opt_in）。 | CLI | `loopx/configuration_catalog.py:281` | 宿主 Agent | S | 可裁 | 上限可配置并与宿主能力取小 | 部分 |
| LX-K10 | K | 开关 `peer_task_coordination` | 注册 peer 任务协调（显式 opt-in + 每轮 capability 准入）。 | CLI | `loopx/configuration_catalog.py:345` | 宿主 Agent | S | 可裁 | 未开启时 peer 泳道不投影 | 部分 |
| LX-K11 | K | 开关 `progress_review` | 进度评审哨兵（shadow / assist）。 | CLI | `loopx/configuration_catalog.py:406` | 无 | S | 可裁 | shadow 只记录漂移回执 | 部分 |
| LX-K12 | K | 开关 `explore_harness` | Explore Harness（supported_opt_in）。 | CLI | `loopx/configuration_catalog.py:481` | 无 | S | 可裁 | 开启后探索证据落盘 | 部分 |
| LX-K13 | K | 开关 `pull_request_review` | PR 评审方向与 CI 等待（supported）。 | CLI | `loopx/configuration_catalog.py:537` | GitHub | S | 可裁 | 清空覆盖项即恢复机器默认 | 部分 |
| LX-K14 | K | 开关 `change_quality_qualification` | 变更质量资质（supported_opt_in）。 | CLI | `loopx/configuration_catalog.py:546` | Git | S | 可裁 | 开启后出现评审包 | 部分 |
| LX-K15 | K | 开关 `reward_memory` | Reward Memory 实验（experimental_opt_in，限命名 Agent 泳道）。 | CLI | `loopx/configuration_catalog.py:629` | 无 | S | 可裁 | 未授权 Agent 不可摄取 | 部分 |
| LX-K16 | K | 开关 `lark_event_inbox` | Lark 事件收件箱（supported_opt_in）。 | CLI | `loopx/configuration_catalog.py:735` | Lark | S | 可裁 | 开启后 quota 投影含收件箱 | 部分 |
| LX-K17 | K | 开关 `lark_kanban_heartbeat_sync` | 通用 Lark 看板心跳同步（supported_opt_in）。 | CLI | `loopx/configuration_catalog.py:806` | Lark | S | 可裁 | 心跳动作非阻塞 | 部分 |
| LX-K18 | K | 开关 `periodic_report` | Goal 级周期报告覆盖（supported_explicit_override）。 | CLI | `loopx/configuration_catalog.py:867` | 无 | S | 可裁 | 覆盖存在时不继承机器默认字段 | 部分 |
| LX-K19 | K | 默认关闭项 `content_ops` / `decision_context` | 两个 local_artifact_preview 能力（内容生产、决策证据召回）默认仅本地预览。 | CLI | `loopx/configuration_catalog.py:868` | 无 | S | 可裁 | 不写入 Core 状态 | 部分 |
| LX-K20 | K | 环境变量 `LOOPX_REGISTRY` / `LOOPX_RUNTIME_ROOT` / `LOOPX_OPERATION_DELIVERY_JOURNAL_DIR` | 注册表路径、运行时根与投递账本目录（后者必须在运行时快照之外）。 | CLI/内部 | `loopx/paths.py:26` | 无 | M | 核心 | 非法投递目录被拒 | 部分 |
| LX-K21 | K | 环境变量 `LOOPX_USAGE_PING` / `LOOPX_BYOC_ZERO_EGRESS` | 用量统计开关（默认开）与零出网模式（BYOC）。 | CLI | `loopx/cli_commands/usage_ping.py:40`、`loopx/entrypoint.py:107` | 无 | M | 可裁 | 关闭后不再上报；零出网时不派发原生调度器 | 否 |
| LX-K22 | K | 环境变量 `LOOPX_CONTEXT_DELIVERY*` / `LOOPX_CAPABILITY_SKILL_SIGNATURES` / `LOOPX_AUTO_CAPABILITY_PROBE` | 上下文交付上限、能力 skill 签名与自动能力探测。 | 内部 | `loopx/control_plane/quota/context_delivery.ts` | 无 | M | 可裁 | 超出上限被截断并记录 | 部分 |

## L. 工程化、验证与发布

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/UI/HTTP) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与museloop重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| LX-L01 | L | CI 工作流总览（19 个） | ark-turn / ci-maintenance / dco / dependency-review / desktop-\* / dsh-plugin / frontstage-pages / full-public-smokes / memt-turn / package-smoke / python-tests / release-artifacts / runtime-snapshots / sonarcloud / split-release-candidate / stale / update-notes。 | 工程 | `.github/workflows/` | GitHub Actions | XL | 可裁 | 每个工作流可触发并产出结果 | 部分—museloop 也有 CI，但门禁内容不同 |
| LX-L02 | L | Python 测试主工作流 | 分片、失败上下文、覆盖率、Windows 通道与选择执行。 | 工程 | `.github/workflows/python-tests.yml:1` | GitHub Actions | XL | 核心 | 本地确定性门禁通过后再看远端 | 部分 |
| LX-L03 | L | 控制平面 TS 测试 | `npm run test:control-plane` + `tsc --project tsconfig.control-plane.json`。 | 工程 | `package.json:18`、`package.json:23` | Node ≥24.21 | XL | 核心 | `run_control_plane_ts_tests.mjs` 全绿 | 部分 |
| LX-L04 | L | 测试布局 | `tests/` 下 **1,747** 个 Python 测试文件 + **410** 个 TS 测试文件；按领域分目录（capabilities / control_plane / control_plane_ts / extensions / hosts / desktop / models / verify_tree …）。 | 工程 | `tests/` | 无 | XL | 核心 | `pytest` 与 `node --test` 分别通过 | 部分 |
| LX-L05 | L | 低频回归套件 `regression/` | 14 个 contract-only 回归脚本（CLI 模块兼容、阻塞优先级回退、作用域用户闸口、无进展自修等），默认公共安全、无外部依赖。 | 工程 | `regression/run-regressions.py`、`regression/README.md:1` | 无 | L | 可裁 | `python3 regression/run-regressions.py` 全绿 | 部分 |
| LX-L06 | L | Lean 4 形式化模型（33 个 `.lean`） | `regression/*.lean` + `tests/models/host_lease/Deadline.lean`：租约截止、精确头评审排序、链接归属、分页、回传恢复等不变量。 | 工程 | `regression/TurnSettlementEvidence.lean:1`、`tests/models/host_lease/README.md:3` | Lean 4 工具链 | XL | 可裁 | `lean -t 0 -DwarningAsError=true Deadline.lean` 通过 | 部分—museloop 无形式化验证 |
| LX-L07 | L | TLA+ 模型 | `tests/models/turn_recovery/TurnRecovery.tla` + `Unsafe.cfg`：单步结算抽象下的有界中断恢复。 | 工程 | `tests/models/turn_recovery/TurnRecovery.cfg` | TLA+ 工具箱 | L | 可裁 | 模型检查完成且 Unsafe 配置能复现反例 | 部分 |
| LX-L08 | L | Verify Tree 体系（TypeScript） | `loopx/control_plane/verify_tree/`：统一 TS 树与 domain pack 架构的验证树、ledger 与漂移守卫。 | 工程 | `loopx/control_plane/verify_tree/pack_loopx.ts` | Node ≥24.21 | XL | 核心 | 漂移守卫测试能检出新增孤儿套件 | 部分 |
| LX-L09 | L | 契约检查 `loopx check` | 契约 + 公私边界扫描（泄漏规则、凭据模式、Todo 契约、注册表一致性、索引重复）。 | CLI | `loopx/contract.py:1639` | Git | XL | 核心 | 泄漏 fixture 必然被检出 | 是 |
| LX-L10 | L | 外部请求/传输 lint | `scripts/ci/lint-external-transports.mjs` + `external-request-lint.toml` / `external-transport-lint.toml`：禁止未声明的外部出口。 | 工程 | `scripts/ci/lint-external-transports.mjs:1` | 无 | L | 核心 | 违规出口使 lint 失败 | 部分 |
| LX-L11 | L | 公私边界文档与扫描器 | `docs/public-private-boundary.md` + `scripts/ci/` 扫描；`.loopx/`、`.local/`、原始日志、基准轨迹不入公共提交。 | 工程 | `docs/public-private-boundary.md:1` | 无 | M | 核心 | 扫描器能识别私有路径 | 是 |
| LX-L12 | L | CI 影响选择与分片 | `scripts/ci/impact_plan.py`、`module_shard.py`、`shard_budget.py`、`ts_test_shard.py`、`pytest_timing.py`：按影响面选执行集。 | 工程 | `scripts/ci/impact_plan.py:1` | 无 | XL | 可裁 | 改动仅测试文件时只跑相关分片 | 部分 |
| LX-L13 | L | 两层 CI（本地优先 + 异步远端） | 本地确定性门禁先过，远端 CI 异步跑；`wait_for_ci=false` 写入开发规约。 | 工程 | `AGENTS.md:17`、`docs/development/ci-impact-selection.md` | GitHub Actions | M | 可裁 | 规约中明确禁止轮询远端 CI | 部分 |
| LX-L14 | L | 可维护性棘轮 | `loopx/canary/maintainability_ratchet.py`：模块体积预算账本，超预算即失败。 | 工程 | `loopx/canary/maintainability_ratchet.py:690` | 无 | L | 可裁 | 超预算模块被棘轮拦下 | 部分 |
| LX-L15 | L | 冒烟画像与资质档案 | `loopx/canary/`：core domain profiles / family profiles / qualification profiles / release profiles。 | 工程 | `loopx/canary/qualification_profiles.py:284` | 无 | XL | 核心 | 每个 profile 有命令与理由 | 部分 |
| LX-L16 | L | Benchmark 目录（12 个子目录） | deepswe / edgebench / frontiercs2 / LHTB / microbench / swe-marathon / widesearch / golden-cases / runtime 等外部基准适配。 | 工程 | `benchmark/README.md:1` | 外部基准 | XL | 可裁 | 每个基准目录含可执行入口 | 部分—museloop 无基准层 |
| LX-L17 | L | Benchmark 工具包能力 | benchmark-toolkit 的四臂契约、并发额度、Token 容量、轨迹评估等（见 LX-F01）。 | CLI | `loopx/capabilities/benchmark_toolkit/catalog_entry.py` | 无 | XL | 可裁 | `capability show benchmark-toolkit` 报 38 协议 | 部分 |
| LX-L18 | L | 文档体系 | `docs/` 下 20 个子目录、约 750 篇 Markdown；含 `docs/book/`、`docs/reference/protocols/`（70+ 协议）、`docs/product/`（111）、`docs/architecture/rfcs/`（299）。 | 工程 | `mkdocs.yaml:1`、`docs/README.md` | MkDocs Material | XL | 可裁 | `mkdocs build` 通过 | 部分 |
| LX-L19 | L | 能力文档生成器 | `docs/capability_docs.py`、`docs/gen_capability_pages.py`、`docs/rewrite_capability_links.py`：从 catalog 自动生成能力页与链接。 | 工程 | `docs/gen_capability_pages.py:1` | 无 | M | 可裁 | 生成页与 catalog 数量一致 | 部分 |
| LX-L20 | L | 双语与 RFC 状态检查 | `scripts/check_rfc_bilingual.md`→`scripts/check_rfc_bilingual.py`、`docs/generate_rfc_status_index.py`。 | 工程 | `scripts/check_rfc_bilingual.py:1` | 无 | M | 可裁 | 中英缺失被检出 | 部分 |
| LX-L21 | L | 发布流程：release artifacts | 归档产物、签名、wheel 干净环境校验。 | 工程 | `.github/workflows/release-artifacts.yml:1` | GitHub Releases | XL | 核心 | 产物可从 release 下载并安装 | 部分 |
| LX-L22 | L | 发布流程：split release candidate | 拆分式发布候选（核心包 / 能力包分离）。 | 工程 | `.github/workflows/split-release-candidate.yml:1` | GitHub | XL | 可裁 | 候选可被 `package-smoke` 安装 | 部分 |
| LX-L23 | L | 发布流程：runtime snapshots | 运行时快照发布与干净安装升级校验。 | 工程 | `.github/workflows/runtime-snapshots.yml:1` | GitHub | L | 可裁 | 快照可还原并升级 | 部分 |
| LX-L24 | L | 发布流程：desktop artifacts / updater | 桌面产物打包与签名更新（app/dmg/msi/nsis/deb/appimage）。 | 工程 | `.github/workflows/desktop-release-artifacts.yml:1`、`apps/desktop/loopx-control-plane/src-tauri/tauri.conf.json:23` | GitHub Releases | XL | 可裁 | 更新源指向 release JSON | 部分 |
| LX-L25 | L | 发布流程：package smoke / full public smokes | 拆分包的安装冒烟与全量公开冒烟。 | 工程 | `.github/workflows/package-smoke.yml:1` | GitHub | XL | 可裁 | 干净环境安装后 CLI 可用 | 部分 |
| LX-L26 | L | 发布流程：update notes | 双周更新说明自动生成。 | 工程 | `.github/workflows/update-notes.yml:1` | GitHub | M | 可裁 | 更新说明随版本产出 | 部分 |
| LX-L27 | L | DCO 与 CODEOWNERS | 提交需 `Signed-off-by`；CODEOWNERS 划分评审边界。 | 工程 | `.github/workflows/dco.yml:1`、`.github/CODEOWNERS` | GitHub | M | 核心 | 无 sign-off 的 PR 被拦 | 部分 |
| LX-L28 | L | 依赖审查与 SonarCloud | dependency-review 工作流 + sonarcloud 质量门禁。 | 工程 | `.github/workflows/dependency-review.yml:1`、`.github/workflows/sonarcloud.yml:1` | GitHub / SonarCloud | M | 可裁 | 依赖审查无新增高危 | 部分 |
| LX-L29 | L | 打包分发（23 个 `packages/`） | 可选分发包：dsh-loopx-plugin、ark-turn、capability-*（5 个）、cli-compat、codex-provider-routing、community-discussion、core、domain-pack-reference、finance-*、jev、media、memt-turn、meta、obelisk、repo-health、text-stats、workspace。 | 工程 | `packages/` | Node/npm | XL | 可裁 | 每个包有独立 README 与发布路径 | 部分—museloop 无打包矩阵 |
| LX-L30 | L | 内置 skills（10 个） | loopx-benchmark / change-quality / doc-registry / material / performance-diagnosis / pr-merge / pr-program / pr-review / project / self-repair。 | 工程 | `skills/`、`pyproject.toml`（data-files 分发） | 无 | L | 可裁 | skill 随安装落到 `share/loopx/skills/` | 部分—museloop 无同构 skill 包 |

---

## 汇总表

### ① 按一级模块的功能数 + 规模档合计

| 字母 | 一级模块 | 功能数 | S | M | L | XL | 规模行数合计（估算实现量） |
|---|---|---|---|---|---|---|---|
| A | CLI 接入、状态与运维诊断 | 54 | 7 | 29 | 16 | 2 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 41,400 |
| B | CLI Goal / Task / Quota 生命周期 | 63 | 1 | 36 | 18 | 8 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 69,900 |
| C | CLI 协作、通道与外部投影 | 58 | 1 | 19 | 26 | 12 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 92,800 |
| D | CLI 能力、评测、研究与内容 | 79 | 1 | 18 | 48 | 12 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 125,500 |
| E | MCP 工具面 | 36 | 4 | 17 | 12 | 3 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 35,500 |
| F | 内置 Capability 合约 | 25 | 1 | 11 | 4 | 9 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 45,400 |
| G | 宿主适配与 Goal Mode | 32 | 2 | 19 | 5 | 6 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 37,400 |
| H | 扩展体系 | 23 | 0 | 12 | 8 | 3 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 27,600 |
| I | UI 与常驻服务表面 | 30 | 2 | 8 | 10 | 10 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 57,600 |
| J | 状态、数据与权威存储 | 24 | 5 | 3 | 7 | 9 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 47,900 |
| K | 配置、环境变量与功能开关 | 22 | 15 | 5 | 1 | 1 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 8,500 |
| L | 工程化、验证与发布 | 30 | 0 | 7 | 6 | 17 | S×~100 + M×~300 + L×~1500 + XL×~4000 = 79,100 |
| **合计** | | **476** | **39** | **184** | **161** | **92** | **约 668,600 行** |

### ② 裁剪建议分布

| 裁剪建议 | 数量 | 占比 | 含义 |
|---|---|---|---|
| 核心 | 131 | 27% | museloop 精简版必须重做的能力（状态持久化 / 决策 / 事件流 / CLI 面 / 公私边界） |
| 可选 | 29 | 6% | 强依赖特定宿主或外部 provider，按需接入（Codex / Lark / KunlunCode / ZCode / OpenViking 等） |
| 可裁 | 316 | 66% | LoopX 特有或与 museloop 无交集，可整体不搬 |

### ③ 与 museloop 重叠的功能清单（仅列重叠项）

> 判定口径：museloop = `musey168/museloop`（多 AI 编码 CLI 编排器：FastAPI 服务 + tmux/herdr 后端 + 13 个 provider + React UI + Rust TUI + MCP）。
> 「是」= 落在 museloop 核心范围（状态持久化 / 决策记录 / 事件流 / CLI 命令面 / 公私边界），精简版必然重做；「部分」= 能力相邻但实现路径不同；「否」= 明确不搬。

| 功能ID | 一级模块 | 功能点 | 重叠判定 |
|---|---|---|---|
| LX-A01 | A | `loopx version` | 部分—museloop 也有版本命令，能力等同 |
| LX-A02 | A | `loopx commands` | 部分—museloop 有 `museloop --help`，形态相近 |
| LX-A03 | A | `loopx doctor` | 部分—museloop 无同等 doctor，museloop 需自建 |
| LX-A04 | A | `loopx check` | 是—两边的「契约/边界门禁」职责重叠，museloop 必须重做 |
| LX-A05 | A | `loopx status` | 是—状态汇总视图是 museloop 核心定位 |
| LX-A06 | A | `loopx diagnose` | 是—同 LX-A05 |
| LX-A07 | A | `loopx review-packet` | 部分—museloop 有 handoff 上下文但非同一契约 |
| LX-A08 | A | `loopx global-summary` | 部分 |
| LX-A09 | A | `loopx global-gates` | 部分 |
| LX-A10 | A | `loopx global-todos` | 部分 |
| LX-A11 | A | `loopx global-risks` | 部分 |
| LX-A12 | A | `loopx global-lifecycle` | 部分 |
| LX-A13 | A | `loopx goal-portfolio` | 部分—museloop 无跨 Goal 证据汇总 |
| LX-A14 | A | `loopx bootstrap` | 部分—museloop 无项目状态初始化概念 |
| LX-A15 | A | `loopx connect` | 部分 |
| LX-A16 | A | `loopx agent-onboard` | 部分—museloop 有 provider 注册但语义不同 |
| LX-A17 | A | `loopx bootstrap-command-pack` | 部分 |
| LX-A18 | A | `loopx start-goal` | 是—museloop 的 workflow 启动路径重叠 |
| LX-A19 | A | `loopx new-project-prompt` | 部分 |
| LX-A20 | A | `loopx codex-cli-bootstrap-message` | 部分—宿主专属 |
| LX-A24 | A | `loopx ready-score` | 部分 |
| LX-A25 | A | `loopx host-mode-plan` | 部分—museloop 无宿主模式选择层 |
| LX-A28 | A | `loopx project-skill`（status/install/uninstall/sync） | 部分—museloop 有插件安装但无 skill 交付语义 |
| LX-A29 | A | `loopx workflow-skills` | 部分 |
| LX-A30 | A | `loopx slash-commands` | 部分—museloop 有 MCP/命令门面但载体不同 |
| LX-A31 | A | `loopx update`（check/plan/apply） | 部分 |
| LX-A32 | A | `loopx upgrade` | 部分 |
| LX-A33 | A | `loopx upgrade-plan` | 部分 |
| LX-A34 | A | `loopx promotion-gate` | 部分 |
| LX-A35 | A | `loopx promotion-readiness record` | 部分 |
| LX-A36 | A | `loopx configuration-backup`（export/compare/verify/restore） | 部分—museloop 无配置备份面 |
| LX-A37 | A | `loopx backup-state` | 部分 |
| LX-A38 | A | `loopx migrate-local-state` | 部分 |
| LX-A39 | A | `loopx migrate-state` | 部分 |
| LX-A40 | A | `loopx archive-runtime` | 部分 |
| LX-A41 | A | `loopx uninstall-project` | 部分 |
| LX-A42 | A | `loopx sync-global` | 部分 |
| LX-A43 | A | `loopx retire-global-goal` | 部分 |
| LX-A44 | A | `loopx registry` | 部分 |
| LX-A45 | A | `loopx registry-boundary` | 部分—公私边界是 museloop 定位核心 |
| LX-A46 | A | `loopx register-agent` | 部分 |
| LX-A47 | A | `loopx bind-agent-thread` | 部分 |
| LX-A48 | A | `loopx unbind-agent-thread` | 部分 |
| LX-A49 | A | `loopx resolve-agent-thread` | 部分 |
| LX-A50 | A | `loopx resolve-peer-route` | 部分 |
| LX-A51 | A | `loopx configure-goal` | 是—决策配置是 museloop 核心 |
| LX-A52 | A | `loopx dsh-launch` | 部分—宿主专属 |
| LX-A53 | A | `loopx presentation`（package/rollback/verify-readback） | 部分 |
| LX-A54 | A | `loopx research-checkpoint` | 部分—museloop 无研究 checkpoint 语义 |
| LX-B01 | B | `loopx todo list` | 是—Todo 生命周期是 museloop 核心 |
| LX-B02 | B | `loopx todo receipt` / `result-read` | 是 |
| LX-B03 | B | `loopx todo plan` | 是 |
| LX-B04 | B | `loopx todo plan-batch` | 部分 |
| LX-B05 | B | `loopx todo project-markdown` | 部分 |
| LX-B06 | B | `loopx todo claim` | 是 |
| LX-B07 | B | `loopx todo add` | 是 |
| LX-B08 | B | `loopx todo complete` | 是 |
| LX-B09 | B | `loopx todo supersede` | 部分 |
| LX-B10 | B | `loopx todo archive-completed` | 部分 |
| LX-B11 | B | `loopx todo update` | 是 |
| LX-B12 | B | `loopx quota status` | 部分—museloop 无配额模型 |
| LX-B13 | B | `loopx quota plan` | 部分 |
| LX-B14 | B | `loopx quota should-run` | 部分—调度决策语义重叠但契约不同 |
| LX-B15 | B | `loopx quota receipt` | 部分 |
| LX-B16 | B | `loopx quota context-read` | 部分 |
| LX-B17 | B | `loopx quota context-project` | 部分 |
| LX-B18 | B | `loopx quota context-hook` / `context-config` | 部分 |
| LX-B19 | B | `loopx quota context-prune` | 部分 |
| LX-B20 | B | `loopx quota replan-view` | 部分 |
| LX-B21 | B | `loopx quota monitor-poll` | 部分 |
| LX-B22 | B | `loopx quota scheduler-ack` / `scheduler-ack-current` / `scheduler-fail-current` | 部分—宿主专属 |
| LX-B23 | B | `loopx quota spend-slot` / `void-slot` | 部分 |
| LX-B24 | B | `loopx turn plan` | 部分 |
| LX-B25 | B | `loopx turn managed-step` | 部分 |
| LX-B26 | B | `loopx turn run-once` | 部分 |
| LX-B27 | B | `loopx turn inspect-journal` | 部分 |
| LX-B28 | B | `loopx turn submit-controller-input` | 部分 |
| LX-B29 | B | `loopx task-lease` | 部分 |
| LX-B30 | B | `loopx handoff` | 部分 |
| LX-B31 | B | `loopx handoff-mode` | 部分 |
| LX-B32 | B | `loopx goal-lifecycle` | 是 |
| LX-B33 | B | `loopx goal-actions` | 是 |
| LX-B34 | B | `loopx goal-acceptance` | 是 |
| LX-B35 | B | `loopx goal-direction` | 是 |
| LX-B36 | B | `loopx goal-amendment-proposal` / `amendment-proposal` | 部分 |
| LX-B37 | B | `loopx shared-goal-alignment` / `goal-alignment` | 部分 |
| LX-B38 | B | `loopx authority-shadow` | 部分—museloop 无此层 |
| LX-B39 | B | `loopx authority-archive`（inspect/upgrade/restore-receipt/plan-migration/migrate/export/verify/restore/audit） | 部分 |
| LX-B40 | B | `loopx coordination-shadow`（inspect/inspect-source/qualify/read-candidate/promote/bootstrap/rollback/recover-promotion/prepare-import/apply-import/recover-import） | 部分 |
| LX-B41 | B | `loopx automation-cadence` | 部分 |
| LX-B42 | B | `loopx project register` | 部分 |
| LX-B43 | B | `loopx project bind-session` / `unbind-session` | 部分 |
| LX-B44 | B | `loopx project recreate-goal` | 部分 |
| LX-B45 | B | `loopx project resolve` | 部分 |
| LX-B46 | B | `loopx checkpoint-context` | 部分 |
| LX-B47 | B | `loopx refresh-state` | 是 |
| LX-B48 | B | `loopx read-only-map` | 部分 |
| LX-B49 | B | `loopx reward` | 部分 |
| LX-B50 | B | `loopx operator-gate` | 是 |
| LX-B51 | B | `loopx history` | 部分—museloop 无 run history 概念 |
| LX-B52 | B | `loopx history trajectory-hygiene` | 部分 |
| LX-B53 | B | `loopx native-child` | 部分—museloop 的 worker 编排类似 |
| LX-B54 | B | `loopx turn` 的 turn-envelope 契约 | 部分 |
| LX-B55 | B | task-lease 生命周期（acquire/proof/state） | 部分 |
| LX-B56 | B | Todo 终态生命周期与后继派生 | 是 |
| LX-B57 | B | 语义 replan 守卫合并 | 部分 |
| LX-B58 | B | 阶段-换页（stage-then-swap）上下文切换 | 部分 |
| LX-B59 | B | 阻塞等待与重试策略 | 部分 |
| LX-B60 | B | 槽位记账与结算 | 部分 |
| LX-B61 | B | 自适应子 Agent 容量 | 部分 |
| LX-B62 | B | 未结算宿主 Turn 恢复 | 部分 |
| LX-B63 | B | 执行准备与损失收口 | 部分 |
| LX-C01 | C | `loopx delegation` | 部分—museloop 的 worker 编排同域但无幂等 operation 语义 |
| LX-C02 | C | `loopx goal-channel setup` | 部分 |
| LX-C03 | C | `loopx goal-channel attach` | 部分 |
| LX-C04 | C | `loopx goal-channel target add` / `target list` | 部分 |
| LX-C05 | C | `loopx goal-channel configure` | 部分 |
| LX-C06 | C | `loopx goal-channel doctor` | 部分 |
| LX-C07 | C | `loopx goal-channel sync` | 部分 |
| LX-C08 | C | `loopx goal-channel notify-gate` | 部分 |
| LX-C09 | C | `loopx goal-channel prepare-operation` | 部分 |
| LX-C10 | C | `loopx goal-channel deliver-operation` | 部分 |
| LX-C11 | C | `loopx goal-channel inspect-operation` / `consume-operation` / `report-operation` | 部分 |
| LX-C12 | C | `loopx goal-channel runtime setup/doctor/trigger/status/disable` | 部分 |
| LX-C13 | C | `loopx goal-channel upgrade` | 部分 |
| LX-C14 | C | `loopx manager-inbox` | 部分 |
| LX-C28 | C | `loopx agent-directory` | 部分 |
| LX-C29 | C | `loopx agent-context` | 部分 |
| LX-C30 | C | `loopx agent-capabilities` | 部分 |
| LX-C31 | C | `loopx remote-authority inspect` | 部分 |
| LX-C32 | C | 远端权威网关与 HTTP 契约 | 部分 |
| LX-C33 | C | 协调投影与文件权威账本 | 部分 |
| LX-C34 | C | 权威存储（文件 + SQLite + NOKV） | 部分 |
| LX-C35 | C | 协作请求与回复（mailbox） | 部分 |
| LX-C36 | C | 协作请求修订与控制 | 部分 |
| LX-C37 | C | 原始会话内协作 | 部分 |
| LX-C38 | C | 代理编排（peer_orchestration） | 部分 |
| LX-C39 | C | 共享 Goal 权威提供方与影子 | 部分 |
| LX-C40 | C | 评审推广计划与回执 | 部分 |
| LX-C41 | C | 任务租约所有权转移 | 部分 |
| LX-C42 | C | 冷源备份与导入 | 部分 |
| LX-C43 | C | 管理上下文（Manager Context） | 部分 |
| LX-C45 | C | 团队计划与确认 | 部分 |
| LX-C46 | C | 路由收件箱与管理者路由 | 部分 |
| LX-C52 | C | 身份形态与会话身份 | 部分 |
| LX-C53 | C | 收件箱回复与反应 | 部分 |
| LX-C56 | C | 治理化能力执行 | 部分 |
| LX-C57 | C | 外部连接器（provider/运行时/权限） | 部分 |
| LX-C58 | C | 能力准入（admission） | 部分 |
| LX-D01 | D | `loopx capability list` | 部分—能力目录是 museloop 定位核心 |
| LX-D02 | D | `loopx capability show` | 部分 |
| LX-D03 | D | `loopx capability inspect` | 部分 |
| LX-D04 | D | `loopx capability bind` / `invoke` | 部分 |
| LX-D05 | D | `loopx anti-entropy verify` / `inspect` | 部分 |
| LX-D06 | D | `loopx reliability-diagnostics ingest` / `receipt` / `status` | 部分 |
| LX-D07 | D | `loopx change-quality prepare` / `record` / `verify` | 部分—museloop 无 diff 质量门禁 |
| LX-D08 | D | `loopx integration-branch configure` / `status` / `sync` | 部分 |
| LX-D09 | D | `loopx change-window install` / `status` / `verify` / `uninstall` | 部分 |
| LX-D10 | D | `loopx change-window record` / `reconcile` / `list` / `resolve` | 部分 |
| LX-D11 | D | `loopx change-window hook` / `hook-runtime` | 部分 |
| LX-D12 | D | `loopx content-ops media` / `image` / `generation` / `reference` / `preview` | 部分—museloop 无内容生产面 |
| LX-D13 | D | `loopx content-ops exploration-plan` / `issue-fix-intake` / `issue-fix-metadata-preview` | 部分 |
| LX-D14 | D | `loopx content-ops observe-public-handle` / `project-private-connector-gate` | 部分 |
| LX-D15 | D | `loopx content-ops aggregate-packets` / `project-chatview-report` | 部分 |
| LX-D16 | D | `loopx content-ops walkthrough-artifact` / `item-create` / `item-transition` / `queue-status` | 部分 |
| LX-D17 | D | `loopx content-ops template-list` / `template-show` / `layout-plan` / `layout-check` | 部分 |
| LX-D18 | D | `loopx decision-context capture` / `capture-diagnose` / `capture-recovery` / `capture-status` | 部分 |
| LX-D19 | D | `loopx decision-context prepare-captured` / `prepare-evidence` / `prepare-review` | 部分 |
| LX-D20 | D | `loopx decision-context settle-review` | 部分 |
| LX-D21 | D | `loopx decision-context hook` / `architecture` / `inspect-profile` / `source-manifest` | 部分 |
| LX-D22 | D | `loopx decision-context recall-context` | 部分 |
| LX-D23 | D | `loopx material-lifecycle architecture` / `plan-wave-rerank` | 部分 |
| LX-D24 | D | `loopx material-lifecycle skill-status` / `install-skill` / `uninstall-skill` | 部分 |
| LX-D25 | D | `loopx issue-fix workflow-plan` / `feasibility` | 部分—museloop 无 issue 修复闭环 |
| LX-D26 | D | `loopx issue-fix pr-lifecycle` / `pr-gate-reconcile` | 部分 |
| LX-D27 | D | `loopx issue-fix pr-review-reconcile` / `pr-review-reconcile-acked` / `pr-review-ack` | 部分 |
| LX-D28 | D | `loopx issue-fix reviewer-plan` / `reviewer-request` / `reviewer-notification-drain` / `reviewer-feedback-inbox` | 部分 |
| LX-D29 | D | `loopx issue-fix repository-memory-sync` / `repository-snapshot` / `caller-repo-branch` | 部分 |
| LX-D30 | D | `loopx issue-fix outcome` / `metrics` / `metrics-supplement` | 部分 |
| LX-D31 | D | `loopx issue-fix acceptance-fixture` / `repo-branch-fixture` / `promote-discovered-issue` | 部分 |
| LX-D32 | D | `loopx reward-memory architecture` / `corpus-registry` / `health-check` | 部分 |
| LX-D33 | D | `loopx reward-memory candidate-review` / `ingest-event` | 部分 |
| LX-D34 | D | `loopx reward-memory evaluate` / `experiment-status` / `dogfood-evaluate` | 部分 |
| LX-D35 | D | `loopx reward-memory utility-project` / `utility-reduce` | 部分 |
| LX-D36 | D | `loopx reward-memory operator-control` / `route-check` | 部分 |
| LX-D37 | D | `loopx agent-turn-recall` | 部分—museloop 无回合召回 |
| LX-D38 | D | `loopx review-batch compose` / `bind-decisions` | 部分 |
| LX-D39 | D | `loopx periodic-report compose-run` / `evaluate-trigger` / `evaluate-runtime-trigger` | 部分 |
| LX-D40 | D | `loopx periodic-report request` / `request-review` / `consume-pending` | 部分 |
| LX-D41 | D | `loopx periodic-report configure-machine-defaults` / `inspect-machine-defaults` / `rollback-machine-defaults` | 部分 |
| LX-D42 | D | `loopx periodic-report plan-goal-delivery` / `deliver-goal-channel` / `publish-miaoda` / `archive-openviking` | 部分 |
| LX-D43 | D | `loopx periodic-report inspect-profile` | 部分 |
| LX-D44 | D | `loopx machine-config describe` / `preview` / `apply` / `inspect` / `remove` / `rollback` | 部分 |
| LX-D45 | D | `loopx machine-config credential status/set/clear` | 部分 |
| LX-D46 | D | `loopx semantic-preference agent` / `recall` / `doctor` | 部分 |
| LX-D47 | D | `loopx semantic-preference openviking-provider` / `receipt` / `maintenance-receipt` | 部分 |
| LX-D48 | D | `loopx value-connectors source-map` / `plan` / `install-check` | 部分 |
| LX-D49 | D | `loopx value-connectors github-public-probe` / `github-reply-monitor` | 部分 |
| LX-D50 | D | `loopx connector list` / `rank` / `register` / `use` | 部分 |
| LX-D51 | D | `loopx external-evidence discover` / `plan` / `execute` | 部分 |
| LX-D52 | D | `loopx external-evidence readback` / `receipt` / `admit` / `retire` | 部分 |
| LX-D53 | D | `loopx performance-diagnosis plan` / `inspect` | 部分 |
| LX-D54 | D | `loopx ml-experiment preview` / `volc-task-packet` / `volc-result-ledger` | 部分 |
| LX-D55 | D | `loopx benchmark four-arm-contract` / `classify-artifacts` / `candidate-source-boundary` | 部分 |
| LX-D56 | D | `loopx benchmark source-revision-fence` / `cost-attribution` | 部分 |
| LX-D57 | D | `loopx benchmark runtime-observation` / `runtime-continuity` | 部分 |
| LX-D58 | D | `loopx benchmark integrity-qualification` / `treatment-continuation-receipt` / `traex-evidence` / `verify-verifier-reward` / `continuation-decision` | 部分 |
| LX-D59 | D | `loopx benchmark concurrency-status/configure/admit/release/terminal-reconcile/tune` | 部分 |
| LX-D60 | D | `loopx benchmark resource-headroom-probe` | 部分 |
| LX-D61 | D | `loopx benchmark token-capacity-status/configure/observe/reject/admit/release` | 部分 |
| LX-D62 | D | `loopx benchmark rebalance-plan` | 部分 |
| LX-D63 | D | `loopx benchmark experiment-board-show/upsert/reconcile` | 部分 |
| LX-D64 | D | `loopx benchmark study-validate` / `study-dashboard` / `behavior-report` | 部分 |
| LX-D65 | D | `loopx benchmark upload-envelope` / `upload-local` / `upload-readback` | 部分 |
| LX-D66 | D | `loopx benchmark golden-cases-validate/curate/select` | 部分 |
| LX-D67 | D | `loopx benchmark trajectory-assess` / `trajectory-pack-register` / `trajectory-packs` / `trajectory-assessment-status` / `trajectory-assessment-cancel` | 部分 |
| LX-D68 | D | `loopx canary profiles` / `smoke-profiles` / `smoke-health` / `release-qualification` | 部分 |
| LX-D69 | D | `loopx canary plan` / `run` / `smoke-suite` | 部分 |
| LX-D70 | D | `loopx canary coverage-audit` / `quality-audit` / `premerge` | 部分 |
| LX-D71 | D | `loopx pr-review` | 部分—museloop 无 PR 评审队列 |
| LX-D72 | D | `loopx deepresearch`（start/status/add-source/add-subquestion/resolve-question/resolve-contradiction/close/report） | 部分 |
| LX-D73 | D | `loopx dreaming dry-run` / `decide` | 部分 |
| LX-D74 | D | `loopx explore`（turn-context/schema/node/edge/finding/summary/observe/observe-external） | 部分—museloop 无探索图谱 |
| LX-D75 | D | `loopx explore import-citations` / `source-history-reconcile` / `graph` | 部分 |
| LX-D76 | D | `loopx explore presentation` / `feishu-setup` / `feishu-visual-configure` / `feishu-sync` / `feishu-card` | 部分 |
| LX-D77 | D | `loopx explore todo-branch-plan` / `worker-branch-plan` / `yardstick-fidelity` | 部分 |
| LX-D78 | D | `loopx explore evolutionary-plan` / `plateau-gate` / `budgeted-plan` / `counterfactual-eval` | 部分 |
| LX-D79 | D | `loopx explore methodology-operators` / `checkpoint-ratchet` | 部分 |
| LX-E01 | E | MCP 服务器 `loopx-collaboration` | 部分—museloop 的 MCP 是编排控制面，语义不同 |
| LX-E02 | E | 工具 `read_context` | 部分 |
| LX-E03 | E | 工具 `read_peer_returns` | 部分 |
| LX-E04 | E | 工具 `assess_request` | 部分 |
| LX-E05 | E | 工具 `link_work` | 部分 |
| LX-E06 | E | 工具 `request_peer` | 部分 |
| LX-E07 | E | 工具 `return_result` | 部分 |
| LX-E08 | E | 工具 `control_peer_request` | 部分 |
| LX-E09 | E | 工具 `original_conversation_collaboration` | 部分 |
| LX-E10 | E | 工具 `consume_peer_result` | 部分 |
| LX-E11 | E | 工具 `list_execution_bindings` | 部分 |
| LX-E12 | E | 工具 `inspect_execution_binding` | 部分 |
| LX-E13 | E | 工具 `list_delegations` | 部分—museloop 无 durable operation 列表 |
| LX-E14 | E | 工具 `start_delegation` | 部分—museloop 的 worker 派发同域但无幂等 operation |
| LX-E15 | E | 工具 `adopt_delegation_result` | 部分 |
| LX-E16 | E | 工具 `read_delegation` / `wait_delegation` | 部分 |
| LX-E17 | E | 工具 `resume_delegation` | 部分 |
| LX-E18 | E | 工具 `revalidate_delegation` | 部分 |
| LX-E19 | E | 工具 `stop_delegation` | 部分 |
| LX-E20 | E | MCP 共享 goal-mode 控制平面 | 部分 |
| LX-E21 | E | 工具 `should_run` | 部分 |
| LX-E22 | E | 工具 `list_todos` | 部分 |
| LX-E23 | E | 工具 `claim_task` | 部分 |
| LX-E24 | E | 工具 `review_task_vision` | 部分 |
| LX-E25 | E | 工具 `complete_task` | 部分 |
| LX-E26 | E | 工具 `host_prompt`（Claude 专属） | 部分 |
| LX-E27 | E | OAR 控制平面 MCP 工具 `loopx_turn_grant_status` | 部分 |
| LX-E28 | E | OAR MCP `loopx_authority_status` | 部分 |
| LX-E29 | E | OAR MCP `loopx_session_usage` | 部分 |
| LX-E30 | E | OAR MCP `loopx_authority_claim_todo` | 部分 |
| LX-E31 | E | OAR MCP `loopx_authority_acquire_task_lease` | 部分 |
| LX-E32 | E | OAR MCP `loopx_authority_settle_todo_terminal` | 部分 |
| LX-E33 | E | Ark Turn MCP 客户端 | 部分 |
| LX-E34 | E | KunlunCode MCP 入口 | 部分 |
| LX-E35 | E | Claude Code MCP 入口 | 部分 |
| LX-E36 | E | Kiro CLI MCP 入口 | 部分 |
| LX-F01 | F | `benchmark-toolkit`（38 协议 / 1 smoke，20,561 行） | 部分—museloop 无基准实验框架 |
| LX-F02 | F | `integration-branch-reconcile`（3 协议 / 1 smoke，1,479 行） | 部分 |
| LX-F03 | F | `repository-change-window`（7 协议 / 1 smoke，3,373 行） | 部分 |
| LX-F04 | F | `change-quality-qualification`（5 协议 / 1 smoke，3,017 行） | 部分 |
| LX-F05 | F | `pull-request-review`（13 协议 / 2 smoke，9,215 行） | 部分 |
| LX-F06 | F | `issue-fix`（24 协议 / 18 smoke，28,180 行） | 部分 |
| LX-F07 | F | `decision-context`（15 协议 / 1 smoke，8,319 行） | 部分 |
| LX-F08 | F | `project-skill-delivery`（2 协议 / 1 smoke，1,329 行） | 部分 |
| LX-F09 | F | `material-lifecycle`（11 协议 / 1 smoke，6,776 行） | 部分 |
| LX-F10 | F | `agent-turn-recall`（3 协议 / 1 smoke，1,358 行） | 部分 |
| LX-F11 | F | `semantic-preference`（6 协议 / 2 smoke，1,153 行） | 部分 |
| LX-F12 | F | `reward-memory`（22 协议 / 7 smoke，12,861 行） | 部分 |
| LX-F13 | F | `periodic-report`（23 协议 / 6 smoke，12,909 行） | 部分 |
| LX-F14 | F | `content-ops`（15 协议 / 7 smoke，6,037 行） | 部分—museloop 无内容生产面 |
| LX-F15 | F | `value-connectors`（5 协议 / 1 smoke，1,961 行） | 部分 |
| LX-F16 | F | `explore`（2 协议 / 2 smoke，15,126 行） | 部分 |
| LX-F17 | F | `deep-research`（2 协议 / 1 smoke，1,106 行） | 部分 |
| LX-F18 | F | `public-safe-outbound`（0 协议 / 1 smoke，1,473 行） | 是—公私边界扫描是 museloop 必做项 |
| LX-F19 | F | `connector-registry`（0 协议 / 1 smoke，754 行） | 部分 |
| LX-F20 | F | `external-evidence-research`（1 协议 / 2 smoke，815 行） | 部分 |
| LX-F21 | F | `performance-diagnosis`（2 协议 / 2 smoke，95 行 + TS 实现） | 部分 |
| LX-F22 | F | `reliability-diagnostics`（4 协议 / 2 smoke，2,084 行） | 部分 |
| LX-F23 | F | `progress-review-sentinel`（3 协议 / 1 smoke，874 行） | 部分 |
| LX-F24 | F | `goal-capability-organization`（1 协议 / 1 smoke，59 行 + TS 实现） | 部分 |
| LX-F25 | F | `anti-entropy-governance`（2 协议 / 2 smoke，3,728 行） | 部分—museloop 无代码退役治理 |
| LX-G01 | G | `ark-managed-agent` | 部分—宿主专属 |
| LX-G02 | G | `codex-app` | 部分—宿主专属 |
| LX-G03 | G | `codex-app-ssh` | 部分 |
| LX-G04 | G | `codex-ide-plugin` | 部分 |
| LX-G05 | G | `codex-cli` | 部分 |
| LX-G06 | G | `trae_app` | 部分 |
| LX-G07 | G | `claude-code` | 部分—museloop 的 Claude provider 类似但无 LoopX 门控 |
| LX-G08 | G | `kunluncode` | 部分 |
| LX-G09 | G | `opencode` | 部分 |
| LX-G10 | G | `opencode2` | 部分 |
| LX-G11 | G | `traex-cli` | 部分 |
| LX-G12 | G | `pi` | 部分 |
| LX-G13 | G | `gemini-cli` | 部分 |
| LX-G14 | G | `cursor-agent` | 部分 |
| LX-G15 | G | `zcode` | 部分 |
| LX-G16 | G | `agy` | 部分 |
| LX-G17 | G | `antigravity-app` | 部分 |
| LX-G18 | G | `kiro-cli` | 部分 |
| LX-G19 | G | `deepseek-harness` | 部分 |
| LX-G20 | G | `deepseek-harness-native` | 部分 |
| LX-G21 | G | `manual` | 部分 |
| LX-G22 | G | `other-agent` | 部分 |
| LX-G23 | G | agent_type 目录与别名解析 | 部分 |
| LX-G24 | G | Goal Mode：Claude Code（1,565 行） | 部分 |
| LX-G25 | G | Goal Mode：KunlunCode（2,433 行） | 部分 |
| LX-G26 | G | Goal Mode：ZCode（1,897 行） | 部分 |
| LX-G27 | G | Goal Mode：DSH（70 行 + `loopx/hosts/dsh` 1,966 行） | 部分 |
| LX-G28 | G | Goal Mode：Antigravity（`loopx/agy_goal_mode` 61 行 + `loopx/hosts/agy` 4,142 行） | 部分 |
| LX-G29 | G | 宿主适配：OpenCode / OpenCode 2 / Pi | 部分—museloop 的 provider 适配同域 |
| LX-G30 | G | 宿主能力探测（capabilities） | 部分 |
| LX-G31 | G | 宿主执行器与 OAR 客户端 | 部分 |
| LX-G32 | G | Skill 门面与 slash command 表面安装 | 部分 |
| LX-H01 | H | `loopx extension init` | 部分—museloop 有插件脚手架 |
| LX-H02 | H | `loopx extension list` | 部分 |
| LX-H03 | H | `loopx extension install` | 部分 |
| LX-H04 | H | `loopx extension upgrade` | 部分 |
| LX-H05 | H | `loopx extension enable` / `disable` | 部分 |
| LX-H06 | H | `loopx extension rollback` | 部分 |
| LX-H07 | H | `loopx extension doctor` | 部分 |
| LX-H08 | H | `loopx extension run` | 部分 |
| LX-H09 | H | `loopx extension publish-projection` | 部分 |
| LX-H10 | H | 扩展清单（manifest）与版本协商 | 部分 |
| LX-H11 | H | 扩展运行时与生命周期 | 部分 |
| LX-H12 | H | 扩展绑定与状态存储 | 部分 |
| LX-H13 | H | 扩展准入与 readiness | 部分 |
| LX-H17 | H | 公开来源读取器 | 部分—museloop 无源读取器 |
| LX-H18 | H | Ego 来源读取器 / X 检索 | 部分 |
| LX-H19 | H | 公开 GitHub 研究方法 | 部分 |
| LX-H20 | H | Hook 适配器机制 | 部分 |
| LX-H21 | H | 扩展执行封装与进程运行时 | 部分—museloop 的终端后端做类似但实现不同 |
| LX-H22 | H | 后台服务与 Chat 守卫 | 部分 |
| LX-H23 | H | 扩展脚手架与入口表面 | 部分 |
| LX-I01 | I | `@loopx/workbench-daemon` | 部分—museloop 的 server 是同域实现但接口不同 |
| LX-I02 | I | `@loopx/workbench-web` | 部分—museloop 有 React UI |
| LX-I03 | I | `@calli/extension-api` | 部分 |
| LX-I04 | I | `@calli/ext-loopx` | 部分 |
| LX-I05 | I | `@calli/ext-board` | 部分 |
| LX-I06 | I | `@calli/ext-memory` | 部分 |
| LX-I07 | I | `@calli/ext-voice` | 部分 |
| LX-I08 | I | `@calli/ext-autotitle` | 部分 |
| LX-I09 | I | `@calli/e2e` | 部分 |
| LX-I10 | I | `loopx workbench start/status/stop` | 部分 |
| LX-I11 | I | Workbench 与 LoopX Core 的桥接 | 部分 |
| LX-I12 | I | Dashboard 应用（`apps/presentation/dashboard`，379 文件 / 73,619 行） | 部分—museloop 有 Web UI |
| LX-I13 | I | Dashboard 数据层（38 个 `src/data/*` 模块） | 部分 |
| LX-I14 | I | Dashboard 聊天入口（`src/chat/`） | 部分 |
| LX-I15 | I | Dashboard 个人工作区（`src/features/personal-workspace`） | 部分 |
| LX-I16 | I | Dashboard 专项页 | 部分 |
| LX-I18 | I | Desktop 桌面壳（Tauri 2，Rust） | 部分—museloop 无桌面壳 |
| LX-I19 | I | Desktop 服务生命周期与更新 | 部分 |
| LX-I20 | I | Desktop 工作区交接与运行时选择 | 部分 |
| LX-I21 | I | Chat 服务（`loopx chat` / `chat-endpoint`） | 部分—museloop 有会话服务 |
| LX-I22 | I | Chat HTTP API（约 40+ 路由） | 部分—museloop 的 FastAPI 路由同域 |
| LX-I23 | I | Chat 的原生对话能力包（`loopx/capabilities/native_chat`，66 文件 / 33,816 行） | 部分 |
| LX-I24 | I | Status 服务（`loopx serve-status`） | 部分 |
| LX-I25 | I | Status 服务：奖励与配置写入路由 | 是—决策/奖励写入是 museloop 核心 |
| LX-I26 | I | Status 服务：评审材料与扩展投影 | 部分 |
| LX-I27 | I | Dash 单页面板（`loopx dash`） | 部分 |
| LX-I28 | I | `loopx dashboard` | 部分 |
| LX-I29 | I | 展示产物打包与回滚 | 部分 |
| LX-I30 | I | 预设与 slash-command 表面 | 部分 |
| LX-J01 | J | 项目本地 `.loopx/` 目录 | 是—状态持久化是 museloop 核心定位 |
| LX-J02 | J | 项目注册表 `.loopx/registry.json` | 是 |
| LX-J03 | J | 项目 Goal 状态 `.loopx/goals/<id>/ACTIVE_GOAL_STATE.md` | 是 |
| LX-J04 | J | 全局注册表 `~/.loopx/registry.global.json` | 是 |
| LX-J05 | J | 全局运行时根 `~/.loopx/` | 是 |
| LX-J06 | J | 遗留运行时根 `~/.codex/loopx/` | 部分 |
| LX-J07 | J | 机器配置 `.loopx/machine/configuration.json` | 部分 |
| LX-J08 | J | Goal 通道配置 `.loopx/goal-channel.json` | 部分 |
| LX-J09 | J | 集成分支账本 `.loopx/integration-branch.json` | 部分 |
| LX-J10 | J | PR 评审档案 `.loopx/pr-review-profile.json` | 部分 |
| LX-J11 | J | 语义偏好配置 `.loopx/config/semantic-preference.json` | 部分 |
| LX-J12 | J | 深度研究账本 `.loopx/deepresearch/` | 部分 |
| LX-J14 | J | 锁目录 `.loopx/locks/` | 部分 |
| LX-J15 | J | SQLite 权威存储 | 部分 |
| LX-J16 | J | 文件权威存储与 NOKV 账本 | 部分 |
| LX-J17 | J | 运行历史 `goals/<id>/runs/index.jsonl` | 部分 |
| LX-J18 | J | 运行产物与压缩 | 部分 |
| LX-J19 | J | 配额账本与结算记录 | 部分 |
| LX-J20 | J | 监控轮询账本与心跳回执 | 部分 |
| LX-J21 | J | 事件账本（effect runtime） | 部分 |
| LX-J22 | J | 状态备份与迁移 | 部分 |
| LX-J23 | J | 语义词表注册表 | 部分 |
| LX-J24 | J | Domain Pack 与工作流 Skill | 部分 |
| LX-K01 | K | 全局 CLI 选项 | 部分 |
| LX-K02 | K | 注册表解析与回退 | 部分 |
| LX-K03 | K | 分发形态（standalone core vs 全量安装） | 部分 |
| LX-K04 | K | 配置目录 `loopx/capabilities/configuration_catalog.py` | 部分 |
| LX-K05 | K | 开关 `goal_capability_organization` | 部分 |
| LX-K06 | K | 开关 `todo_replan_cadence` | 部分 |
| LX-K07 | K | 开关 `local_authority_shadow`（已退役） | 部分 |
| LX-K08 | K | 开关 `coordination_runtime_shadow` | 部分 |
| LX-K09 | K | 开关 `multi_subagent` | 部分 |
| LX-K10 | K | 开关 `peer_task_coordination` | 部分 |
| LX-K11 | K | 开关 `progress_review` | 部分 |
| LX-K12 | K | 开关 `explore_harness` | 部分 |
| LX-K13 | K | 开关 `pull_request_review` | 部分 |
| LX-K14 | K | 开关 `change_quality_qualification` | 部分 |
| LX-K15 | K | 开关 `reward_memory` | 部分 |
| LX-K16 | K | 开关 `lark_event_inbox` | 部分 |
| LX-K17 | K | 开关 `lark_kanban_heartbeat_sync` | 部分 |
| LX-K18 | K | 开关 `periodic_report` | 部分 |
| LX-K19 | K | 默认关闭项 `content_ops` / `decision_context` | 部分 |
| LX-K20 | K | 环境变量 `LOOPX_REGISTRY` / `LOOPX_RUNTIME_ROOT` / `LOOPX_OPERATION_DELIVERY_JOURNAL_DIR` | 部分 |
| LX-K22 | K | 环境变量 `LOOPX_CONTEXT_DELIVERY*` / `LOOPX_CAPABILITY_SKILL_SIGNATURES` / `LOOPX_AUTO_CAPABILITY_PROBE` | 部分 |
| LX-L01 | L | CI 工作流总览（19 个） | 部分—museloop 也有 CI，但门禁内容不同 |
| LX-L02 | L | Python 测试主工作流 | 部分 |
| LX-L03 | L | 控制平面 TS 测试 | 部分 |
| LX-L04 | L | 测试布局 | 部分 |
| LX-L05 | L | 低频回归套件 `regression/` | 部分 |
| LX-L06 | L | Lean 4 形式化模型（33 个 `.lean`） | 部分—museloop 无形式化验证 |
| LX-L07 | L | TLA+ 模型 | 部分 |
| LX-L08 | L | Verify Tree 体系（TypeScript） | 部分 |
| LX-L09 | L | 契约检查 `loopx check` | 是 |
| LX-L10 | L | 外部请求/传输 lint | 部分 |
| LX-L11 | L | 公私边界文档与扫描器 | 是 |
| LX-L12 | L | CI 影响选择与分片 | 部分 |
| LX-L13 | L | 两层 CI（本地优先 + 异步远端） | 部分 |
| LX-L14 | L | 可维护性棘轮 | 部分 |
| LX-L15 | L | 冒烟画像与资质档案 | 部分 |
| LX-L16 | L | Benchmark 目录（12 个子目录） | 部分—museloop 无基准层 |
| LX-L17 | L | Benchmark 工具包能力 | 部分 |
| LX-L18 | L | 文档体系 | 部分 |
| LX-L19 | L | 能力文档生成器 | 部分 |
| LX-L20 | L | 双语与 RFC 状态检查 | 部分 |
| LX-L21 | L | 发布流程：release artifacts | 部分 |
| LX-L22 | L | 发布流程：split release candidate | 部分 |
| LX-L23 | L | 发布流程：runtime snapshots | 部分 |
| LX-L24 | L | 发布流程：desktop artifacts / updater | 部分 |
| LX-L25 | L | 发布流程：package smoke / full public smokes | 部分 |
| LX-L26 | L | 发布流程：update notes | 部分 |
| LX-L27 | L | DCO 与 CODEOWNERS | 部分 |
| LX-L28 | L | 依赖审查与 SonarCloud | 部分 |
| LX-L29 | L | 打包分发（23 个 `packages/`） | 部分—museloop 无打包矩阵 |
| LX-L30 | L | 内置 skills（10 个） | 部分—museloop 无同构 skill 包 |

**重叠统计**：是 28 项；部分 416 项；否 32 项；重叠合计 444 / 476（93%）。
