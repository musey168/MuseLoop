# CAO（CLI Agent Orchestrator）全量功能清单

> 调研对象：GitHub `awslabs/cli-agent-orchestrator`，commit `372500b`（`feat(workflow)!: branch YAML workflows with when: and next:, in a versioned spec format (#1597)`）。
> 调研方式：只读源码（`/tmp/cao-check`）+ 仓库内 `docs/`、`docs/feature-map/` 交叉验证。**本文件只做盘点，不含任何实现代码。**
> 所有「关键源码位置」均为相对仓库根的 `路径:行号`；行数以该 commit 为准。

## 0. 一句话定位、分层模型与运行前提

**定位**：本机「AI 编码 CLI 编排器」——起 cao-server 把 CLI 装进隔离终端，由 supervisor 用 MCP 指挥 worker。**分层**：CLI/Web UI/TUI/MCP → FastAPI（128 路由）→ services/ → backends/（tmux｜herdr｜herdr-app）→ providers/。**前提**：Python ≥3.11、tmux ≥3.3、uv；仅 macOS/Linux。

> 前提的源码依据：Python `>=3.11`（`pyproject.toml:6`，已验证 3.11–3.14）；tmux `>=3.3`（`README.md:47`，仅 tmux 后端需要）；`uv` 为推荐安装方式；OS 限制是 **POSIX only（macOS / Linux），无 Windows 支持**——包在模块级 `import fcntl`/`termios`，Windows 上无 wheel，会回落到 sdist 且首次 `cao` 命令直接报错（`pyproject.toml:21-33`）。四大入口：`cao`、`cao-server`、`cao-mcp-server`、`cao-ops-mcp-server`（`pyproject.toml:132-136`）。

## 0.1 规模档判据（以源码行数佐证）

| 档 | 判据 |
|---|---|
| **S** | ≤ 100 行 |
| **M** | 100–500 行 |
| **L** | 500–3000 行 |
| **XL** | > 3000 行，或跨模块实现（同一功能横跨多个包） |

行数为该功能在本次 commit 下**主实现文件**的实测量级，写在「关键源码位置」列里，可复核。

## 0.2 「与 LoopX 重叠」判定口径

LoopX（`museloop`）当前只有 README 级定位：**local-first control plane for long-running agent work**；把 goals / tasks / decisions / evidence 持久化到会话之间；CLI 优先；有 runtime adapters。据此判定：

- **是** — 落在 LoopX 核心范围（状态持久化、决策记录、事件流、CLI 命令面），精简版必然重做。
- **部分** — 能力相邻但实现路径不同（编排、记忆、工作流引擎、提示词注入）。
- **否** — LoopX 定位明确不做（provider 专属适配、tmux 后端细节、前端 UI、Rust TUI、CI/发布工程化、K8s broker 等）。

> 说明：LoopX 尚无实现，本列是基于其 README 定位的推断，不是对已存在代码的比对。

## 0.3 裁剪建议的取值与筛选方法

任务书给的「裁剪建议」是三值：`核心` / `可选` / `可裁`。本次盘点实际用了**四值**——多出的 `部分` 表示「这个功能点内部一半是 LoopX 核心范围、一半可以整块丢」（例如「session 管理」里既有 LoopX 必需的状态查询，也有 CAO 特有的 worker 视图）。汇总表 ② 按四值统计。

表格是**一行一功能点**的平铺结构，可直接用文本工具筛选：

```bash
# 只看 LoopX 必须重做的（最后一列以「是」开头）
grep '| 是，' docs/功能清单-cao.md

# 只看可以整块丢的
grep '| 否，' docs/功能清单-cao.md

# 按模块切片（A=CLI、B=MCP、C=HTTP API、D=Provider、E=后端、F=工作流、
# G=记忆、H=UI、I=插件、J=决策调度、K=集群远程、L=安全、M=运维、N=数据状态）
grep '^| CA-C' docs/功能清单-cao.md

# 按规模档过滤
grep -E '\| (S|M|L|XL) \|' docs/功能清单-cao.md
```

## 0.4 模块索引

| 字母 | 一级模块 | 条目数 |
|---|---|---|
| A | CLI 命令行 | 116 |
| B | MCP 工具 | 59 |
| C | HTTP API | 128 |
| D | Provider 与模型 | 21 |
| E | 终端后端 | 15 |
| F | 工作流引擎 | 34 |
| G | 记忆系统 | 39 |
| H | UI 前端 | 31 |
| I | 插件与扩展 | 39 |
| J | 决策与调度 | 25 |
| K | 集群与远程 | 16 |
| L | 安全与可观测 | 34 |
| M | 运维与工程化 | 80 |
| N | 数据与状态 | 71 |
| — | **合计** | **708** |

## A. CLI 命令行

`cao` 是一个 Click 应用。根命令用 `_LazyGroup` 实现**懒加载**：`cao --help` 只读 `cli/main.py` 里的静态 `_COMMANDS` 表，不 import 任何应用代码、不碰任何文件；命令模块只在真正解析到该命令时才 import（`cli/main.py:1-8`、`cli/main.py:100-118`）。全部 24 个顶层命令中 `flow`（`schedule` 的别名）与 `plugin`（Agent Plugins 管理）默认隐藏。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-A01 | CLI 命令行 | `cao --help` / `-V` | 懒加载根命令，只读静态命令表输出帮助与版本 | CLI | src/cli_agent_orchestrator/cli/main.py:24-149 | 无 | S | 核心 | `cao --help` 不产生任何 import 副作用（源码注释即契约） | 是，LoopX 也要有 CLI 入口 |
| CA-A02 | CLI 命令行 | `cao --skill` | 打印给 AI 代理用的 SKILL.md 指南后退出 | CLI | src/cli_agent_orchestrator/cli/main.py:127-135 | 无 | S | 可选 | 输出的指南文本与 `cli/agent_guide.py` 一致 | 否，属于 CAO 特有引导 |
| CA-A03 | CLI 命令行 | `cao agent` | 编排组：直接给别的 agent 派活 | CLI | src/cli_agent_orchestrator/cli/commands/agent.py:117-168 | cao-server | M | 核心 | `cao agent --help` 列出 6 个子命令 | 部分，LoopX 也有任务派发 |
| CA-A04 | CLI 命令行 | `cao agent assign` | 非阻塞地给新 worker 终端派一个任务 | CLI | src/cli_agent_orchestrator/cli/commands/agent.py:139-251 | cao-server / provider CLI | M | 核心 | 派发后 worker 终端存在且带 description | 部分，LoopX 也会派发但语义不同 |
| CA-A05 | CLI 命令行 | `cao agent handoff` | 派活并阻塞等 worker 完成（可 `--no-wait`） | CLI | src/cli_agent_orchestrator/cli/commands/agent.py:209-338 | cao-server / provider CLI | L | 核心 | 超时/工作目录/model 覆盖均生效 | 部分，同上 |
| CA-A06 | CLI 命令行 | `cao agent send-message` | 往另一个终端的收件箱投递消息 | CLI | src/cli_agent_orchestrator/cli/commands/agent.py:339-369 | cao-server | S | 核心 | 消息进入对方 inbox | 是，LoopX 需要消息投递通道 |
| CA-A07 | CLI 命令行 | `cao agent status` | 查某个 worker 终端的当前状态 | CLI | src/cli_agent_orchestrator/cli/commands/agent.py:370-390 | cao-server | S | 核心 | 返回 JSON/文本状态 | 是，LoopX 需要状态查询 |
| CA-A08 | CLI 命令行 | `cao agent result` | 查某个 worker 终端的最后一次回复 | CLI | src/cli_agent_orchestrator/cli/commands/agent.py:391-406 | cao-server | S | 核心 | 能取回持久化的 handoff 结果 | 是，LoopX 需要结果留痕 |
| CA-A09 | CLI 命令行 | `cao agent cancel` | 停掉 worker 当前回合（`--delete` 直接释放终端） | CLI | src/cli_agent_orchestrator/cli/commands/agent.py:407-434 | cao-server | S | 核心 | 回合被中断 | 部分，LoopX 需要取消语义 |
| CA-A10 | CLI 命令行 | `cao config` | 统一配置（settings.json）读写组 | CLI | src/cli_agent_orchestrator/cli/commands/config.py:31-34 | 无 | S | 核心 | `cao config --help` | 是，LoopX 也需要配置层 |
| CA-A11 | CLI 命令行 | `cao config get` | 读点号配置键的解析值（如 `terminal.backend`） | CLI | src/cli_agent_orchestrator/cli/commands/config.py:36-46 | 无 | S | 核心 | 打印解析后的值 | 是，配置读取 |
| CA-A12 | CLI 命令行 | `cao config set` | 写点号配置键并持久化到 settings.json | CLI | src/cli_agent_orchestrator/cli/commands/config.py:47-60 | 无 | S | 核心 | 重启后仍生效 | 是，配置写入 |
| CA-A13 | CLI 命令行 | `cao config list` | 列出全部配置项 | CLI | src/cli_agent_orchestrator/cli/commands/config.py:80-85 | 无 | S | 可选 | 输出配置表 | 是，配置面 |
| CA-A14 | CLI 命令行 | `cao config path` | 打印 settings.json 的实际路径 | CLI | src/cli_agent_orchestrator/cli/commands/config.py:87-91 | 无 | S | 可选 | 路径存在 | 是，配置面 |
| CA-A15 | CLI 命令行 | `cao decisions` | 本地启动决策平台管理组（默认全部关闭） | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:22-27 | cao-server | M | 可选 | `cao decisions --help` | 部分，LoopX 也有决策概念但模型不同 |
| CA-A16 | CLI 命令行 | `cao decisions status` | 显示生效中的本地决策设置与各 decider 的 24 小时计数 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:29-39 | 无 | S | 可选 | 打印各 point 的 state | 部分 |
| CA-A17 | CLI 命令行 | `cao decisions set` | 设置某个决策点的状态（off/shadow/on/unsure）与 decider 名 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:40-56 | 无 | S | 可选 | 设置后 `status` 显示一致 | 部分 |
| CA-A18 | CLI 命令行 | `cao decisions tier` | 把 provider 的某个 tier 映射到模型，或解除映射 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:57-68 | 无 | S | 可选 | 映射落盘 | 部分 |
| CA-A19 | CLI 命令行 | `cao decisions table` | 设置固定路由表里某个 point 的 profile/role 答案 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:69-78 | 无 | S | 可选 | 固定表更新 | 部分 |
| CA-A20 | CLI 命令行 | `cao decisions exclude` | 把已安装 profile 钉死在它当前的模型解析结果上 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:79-86 | 无 | S | 可选 | 排除项写入 | 部分 |
| CA-A21 | CLI 命令行 | `cao decisions tune` | 调整决策超时、置信阈值、留存天数 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:87-103 | 无 | S | 可选 | 越界值退出码 2 | 部分 |
| CA-A22 | CLI 命令行 | `cao decisions list` | 列出无内容（content-free）的决策记录，最新在前 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:104-112 | SQLite | S | 可选 | 记录可过滤 | 部分 |
| CA-A23 | CLI 命令行 | `cao decisions purge` | 清除决策记录，可选轮换消息哈希密钥 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:113-142 | SQLite | M | 可选 | `--before`/`--all` 互斥校验生效 | 部分 |
| CA-A24 | CLI 命令行 | `cao decisions enable/disable/show` | 直接跑已安装 decider 的 consent/revoke/status 命令 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:143-172 | 外部 decider 可执行文件 | S | 可裁 | 子进程退出码透传 | 否，decider 是 CAO 特有扩展点 |
| CA-A25 | CLI 命令行 | `cao decisions off` | 关闭所有决策点并等待在途请求结束 | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:124-142 | 无 | S | 可选 | 全部 point 变 off | 部分 |
| CA-A26 | CLI 命令行 | `cao decisions match show/check/explain` | 本地模型目录的展示、校验与匹配解释（不询问任何人） | CLI | src/cli_agent_orchestrator/cli/commands/decisions.py:174-403 | 无 | L | 可裁 | explain 能给出候选与选择理由 | 否，匹配目录是 CAO 内部机制 |
| CA-A27 | CLI 命令行 | `cao env` | 管理 CAO 托管的环境变量组 | CLI | src/cli_agent_orchestrator/cli/commands/env.py:14-20 | 无 | S | 可选 | 设置后 provider 进程继承 | 部分 |
| CA-A28 | CLI 命令行 | `cao env set/get/list/unset` | 读写 ~/.aws/cli-agent-orchestrator/.env 中的托管变量 | CLI | src/cli_agent_orchestrator/cli/commands/env.py:22-60 | 无 | S | 可选 | 四条子命令均可用 | 部分 |
| CA-A29 | CLI 命令行 | `cao fleet` | 检查与拆除一个 CAO fleet 的 worker | CLI | src/cli_agent_orchestrator/cli/commands/fleet.py:25-42 | broker（HTTP） | M | 可裁 | 需要 broker 才可用 | 否，fleet 是 CAO 的 K8s 侧能力 |
| CA-A30 | CLI 命令行 | `cao fleet status` | 汇总 fleet：broker 在不在、手上握着什么 | CLI | src/cli_agent_orchestrator/cli/commands/fleet.py:41-79 | broker（HTTP） | S | 可裁 | JSON 输出可解析 | 否，AO 专有子命令，LoopX 不做 |
| CA-A31 | CLI 命令行 | `cao fleet shutdown` | 释放 fleet 里所有活着的 worker | CLI | src/cli_agent_orchestrator/cli/commands/fleet.py:80-155 | broker（HTTP） | S | 可裁 | 释放后 worker 列表为空 | 否，AO 专有子命令，LoopX 不做 |
| CA-A32 | CLI 命令行 | `cao flow` | 【已废弃】`cao schedule` 的隐藏别名组 | CLI | src/cli_agent_orchestrator/cli/commands/schedule.py:140-152 | 无 | S | 可裁 | 与 schedule 等价 | 否，AO 专有子命令，LoopX 不做 |
| CA-A33 | CLI 命令行 | `cao info` | 显示当前会话信息 | CLI | src/cli_agent_orchestrator/cli/commands/info.py:33-81 | cao-server | S | 可选 | 打印会话/终端概要 | 是，LoopX 也需要会话自省命令 |
| CA-A34 | CLI 命令行 | `cao init` | 初始化 CAO 的 SQLite 数据库与目录骨架 | CLI | src/cli_agent_orchestrator/cli/commands/init.py:213-227 | 无 | M | 核心 | 数据库文件与表出现 | 是，LoopX 也要初始化状态层 |
| CA-A35 | CLI 命令行 | `cao install` | 按名称/路径/URL 安装一个 agent profile | CLI | src/cli_agent_orchestrator/cli/commands/install.py:63-162 | provider CLI | M | 核心 | profile 出现在本地 store | 部分，profile 是 CAO 概念 |
| CA-A36 | CLI 命令行 | `cao launch` | 启动一个 CAO 会话（supervisor + provider CLI） | CLI | src/cli_agent_orchestrator/cli/commands/launch.py:156-672 | provider CLI / tmux | L | 核心 | 会话与 conductor 终端创建成功 | 部分，启动器语义与 LoopX 相近但更重 |
| CA-A37 | CLI 命令行 | `cao mcp-server` | 启动会话内 CAO MCP 服务器（stdio） | CLI | src/cli_agent_orchestrator/cli/commands/mcp_server.py:8-15 | FastMCP | S | 可选 | provider 能连上 MCP | 部分 |
| CA-A38 | CLI 命令行 | `cao memory` | 记忆管理组（16 个子命令 + 2 个子组） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:57-218 | SQLite | L | 部分 | `cao memory --help` | 部分，记忆是相邻能力 |
| CA-A39 | CLI 命令行 | `cao memory doctor` | 检查记忆卫生；可识别合成测试残留（默认只读） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:200-276 | 文件系统 | M | 可选 | `--apply` 需 `--backup` | 部分 |
| CA-A40 | CLI 命令行 | `cao memory repair` | 把 topic 重新协调进 SQLite 与 index.md | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:277-400 | SQLite / 文件系统 | L | 可选 | 默认纯读 dry-run | 部分 |
| CA-A41 | CLI 命令行 | `cao memory vault status` | 显示 vault 投影状态与配置告警 | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:401-476 | 文件系统 | M | 可选 | 表格或 JSON 输出 | 部分 |
| CA-A42 | CLI 命令行 | `cao memory vault scan` | 只读扫描 vault 笔记里的凭据形状片段（可出指纹） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:477-533 | 文件系统 | M | 可选 | 扫描不落盘 | 部分 |
| CA-A43 | CLI 命令行 | `cao memory vault reconcile` | 把扫描到的 vault 笔记协调成派生状态 | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:534-556 | 文件系统 | S | 可选 | 默认 dry-run | 部分 |
| CA-A44 | CLI 命令行 | `cao memory vault rebuild` | 删除并重新派生 vault 状态（重置访问计数） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:557-579 | 文件系统 | S | 可选 | 必须显式 `--apply` | 部分 |
| CA-A45 | CLI 命令行 | `cao memory vault migrate` | 把 native memory 迁进 vault（可删源，需二次确认） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:580-640 | 文件系统 | M | 可选 | 双确认门生效 | 部分 |
| CA-A46 | CLI 命令行 | `cao memory list` | 列出已存记忆（scope/type/全部项目过滤，`--explain` 做召回对比） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:641-785 | SQLite | L | 部分 | `--explain` 输出两种召回结果对比 | 部分 |
| CA-A47 | CLI 命令行 | `cao memory show` | 显示某条记忆的完整内容 | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:786-826 | SQLite / 文件系统 | S | 部分 | 跨 scope 搜索命中 | 部分 |
| CA-A48 | CLI 命令行 | `cao memory delete` | 按 key + scope 删除一条记忆 | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:827-859 | SQLite | S | 部分 | 删除后 `show` 找不到 | 部分 |
| CA-A49 | CLI 命令行 | `cao memory clear` | 清空指定 scope 的全部记忆（scope 必填） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:860-905 | SQLite | S | 可选 | 缺 `--scope` 报错 | 部分 |
| CA-A50 | CLI 命令行 | `cao memory lint` | 跑 wiki lint 检测器并打印发现 | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:906-1010 | 文件系统 | L | 部分 | JSON 输出带 ISO-8601 `detected_at` | 部分 |
| CA-A51 | CLI 命令行 | `cao memory compact` | 用 LLM 编译器压缩/重写 wiki topic | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1011-1059 | LLM provider | M | 可选 | 压缩后 token 估计下降 | 部分 |
| CA-A52 | CLI 命令行 | `cao memory heal` | 把 lint 发现转成修复（默认 dry-run，`--apply` 才落改） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1060-1219 | 文件系统 / LLM | L | 可选 | 4 类 issue_type 可单独修 | 部分 |
| CA-A53 | CLI 命令行 | `cao memory export` | 把某个 scope 导出成归档包（OKF） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1220-1310 | 文件系统 | M | 可选 | 私有 scope 需 `--include-private` | 部分 |
| CA-A54 | CLI 命令行 | `cao memory import` | 把归档包导入某个 scope（skip/replace/merge） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1311-1448 | 文件系统 | L | 可选 | `--dry-run` 走完整解析但不写 | 部分 |
| CA-A55 | CLI 命令行 | `cao memory promote` | 把被反复召回的 lesson 提升进 agent profile 的 Learned Patterns 块 | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1449-1549 | 文件系统 | M | 可选 | 默认 dry-run；`--min-recalls` 门槛生效 | 部分 |
| CA-A56 | CLI 命令行 | `cao memory relationships list/inspect/promote/reject` | 管理记忆之间的关系边（proposal→active） | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1550-1636 | SQLite | M | 可选 | promote/reject 改边状态 | 部分 |
| CA-A57 | CLI 命令行 | `cao plugin` | 【隐藏】Agent Plugins 1.0.0 管理组 | CLI | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:141-159 | git | M | 可裁 | `cao plugin --help` | 否，AO 专有子命令，LoopX 不做 |
| CA-A58 | CLI 命令行 | `cao plugin add` | 从本地路径或 git URL 安装 agent plugin | CLI | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:160-208 | git | M | 可裁 | `--dry-run` 只解析校验 | 否，AO 专有子命令，LoopX 不做 |
| CA-A59 | CLI 命令行 | `cao plugin list` | 列出已安装的 agent plugin | CLI | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:209-249 | 无 | S | 可裁 | JSON 报告可解析 | 否，AO 专有子命令，LoopX 不做 |
| CA-A60 | CLI 命令行 | `cao plugin validate` | 校验一个候选 plugin 目录（不安装） | CLI | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:250-271 | 无 | S | 可裁 | 校验失败返回非零 | 否，AO 专有子命令，LoopX 不做 |
| CA-A61 | CLI 命令行 | `cao plugin remove` | 卸载 agent plugin（可连带删数据） | CLI | src/cli_agent_orchestrator/cli/commands/agent_plugin.py:272-307 | 无 | S | 可裁 | `--purge-data` 生效 | 否，AO 专有子命令，LoopX 不做 |
| CA-A62 | CLI 命令行 | `cao profile` | agent profile 管理组 | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:98-108 | 无 | M | 核心 | `cao profile --help` | 部分 |
| CA-A63 | CLI 命令行 | `cao profile list` | 列出全部可用 agent profile | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:109-128 | 无 | S | 核心 | 表格输出 | 部分 |
| CA-A64 | CLI 命令行 | `cao profile show` | 显示某个 profile 的详情（名字或路径） | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:129-176 | 无 | M | 核心 | 解析后内容可见 | 部分 |
| CA-A65 | CLI 命令行 | `cao profile validate` | 按 CAO schema 校验一个 profile | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:177-219 | 无 | M | 核心 | 非法 profile 报错并指出字段 | 部分 |
| CA-A66 | CLI 命令行 | `cao profile remove` | 从本地 store 移除一个 profile | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:220-249 | 无 | S | 核心 | 删除后 list 不再有 | 部分 |
| CA-A67 | CLI 命令行 | `cao profile templates` | 列出可用的 profile 生成模板 | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:250-268 | 无 | S | 可选 | 模板清单可打印 | 部分 |
| CA-A68 | CLI 命令行 | `cao profile create` | 用模板 + config.json 生成一个 profile | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:269-337 | 无 | M | 核心 | 生成文件落到 `--output-dir` | 部分 |
| CA-A69 | CLI 命令行 | `cao profile find` | 按关键词搜 profile 并排序 | CLI | src/cli_agent_orchestrator/cli/commands/profile.py:338-382 | 无 | S | 核心 | `--limit`/`--json` 生效 | 部分 |
| CA-A70 | CLI 命令行 | `cao remote` | 实验性 Remote CAO 机器注册组 | CLI | src/cli_agent_orchestrator/cli/commands/remote.py:20-24 | AWS EC2 / SSH | M | 可裁 | `cao remote --help` | 否，AO 专有子命令，LoopX 不做 |
| CA-A71 | CLI 命令行 | `cao remote add` | 本地注册一台 Remote CAO 机器（instance/region/profile/mode） | CLI | src/cli_agent_orchestrator/cli/commands/remote.py:25-41 | AWS CLI | S | 可裁 | 注册项写入本地 registry | 否，AO 专有子命令，LoopX 不做 |
| CA-A72 | CLI 命令行 | `cao remote list` | 列出已注册的 Remote CAO 机器 | CLI | src/cli_agent_orchestrator/cli/commands/remote.py:42-54 | 无 | S | 可裁 | 列表输出 | 否，AO 专有子命令，LoopX 不做 |
| CA-A73 | CLI 命令行 | `cao remote remove` | 移除本地注册 | CLI | src/cli_agent_orchestrator/cli/commands/remote.py:55-65 | 无 | S | 可裁 | 注册项消失 | 否，AO 专有子命令，LoopX 不做 |
| CA-A74 | CLI 命令行 | `cao remote check` | 只读的前置条件检查，不改笔记本也不改远端 | CLI | src/cli_agent_orchestrator/cli/commands/remote.py:66-81 | SSH / AWS CLI | S | 可裁 | JSON 检查结果 | 否，AO 专有子命令，LoopX 不做 |
| CA-A75 | CLI 命令行 | `cao schedule` | 定时 flow 管理组（add/remove/enable/disable/run） | CLI | src/cli_agent_orchestrator/cli/commands/schedule.py:11-15 | cao-server | M | 可选 | flow 文件被登记 | 部分 |
| CA-A76 | CLI 命令行 | `cao schedule add/remove` | 从文件登记 / 移除一个定时 flow | CLI | src/cli_agent_orchestrator/cli/commands/schedule.py:16-57 | cao-server | S | 可选 | 登记后可被 run | 部分 |
| CA-A77 | CLI 命令行 | `cao schedule enable/disable` | 启用 / 停用一个定时 flow | CLI | src/cli_agent_orchestrator/cli/commands/schedule.py:58-84 | cao-server | S | 可选 | 状态切换生效 | 部分 |
| CA-A78 | CLI 命令行 | `cao schedule run` | 手动立刻跑一个 flow | CLI | src/cli_agent_orchestrator/cli/commands/schedule.py:122-139 | cao-server | S | 可选 | 触发一次执行 | 部分 |
| CA-A79 | CLI 命令行 | `cao session` | 会话管理组 | CLI | src/cli_agent_orchestrator/cli/commands/session.py:75-88 | cao-server | M | 核心 | `cao session --help` | 是，会话是 LoopX 的核心对象 |
| CA-A80 | CLI 命令行 | `cao session list` | 列出所有活跃 CAO 会话 | CLI | src/cli_agent_orchestrator/cli/commands/session.py:89-148 | cao-server | M | 核心 | 列表与 `cao info` 一致 | 是，LoopX 也要列出活跃会话 |
| CA-A81 | CLI 命令行 | `cao session status` | 查会话 conductor（或指定终端 / 全部 worker）的状态 | CLI | src/cli_agent_orchestrator/cli/commands/session.py:149-256 | cao-server | L | 核心 | `--terminal`/`--workers` 分支正确 | 是，LoopX 需要状态查询 |
| CA-A82 | CLI 命令行 | `cao session send` | 往会话 conductor 或指定终端发消息（可 `--async`） | CLI | src/cli_agent_orchestrator/cli/commands/session.py:257-339 | cao-server | M | 核心 | 消息进入收件箱 | 是，LoopX 需要会话内投递 |
| CA-A83 | CLI 命令行 | `cao shutdown` | 关掉 tmux 会话并清理终端记录（`--all` / `--session`） | CLI | src/cli_agent_orchestrator/cli/commands/shutdown.py:44-78 | tmux | S | 核心 | 会话消失、终端记录清理 | 是，LoopX 需要会话收尾 |
| CA-A84 | CLI 命令行 | `cao skills` | 已安装 skills 管理组 | CLI | src/cli_agent_orchestrator/cli/commands/skills.py:152-156 | 无 | S | 可选 | `cao skills --help` | 部分 |
| CA-A85 | CLI 命令行 | `cao skills add` | 从本地目录安装一个 skill | CLI | src/cli_agent_orchestrator/cli/commands/skills.py:157-169 | 无 | S | 可选 | skill 出现在 ~/.aws/.../skills | 部分 |
| CA-A86 | CLI 命令行 | `cao skills remove` | 移除一个已安装 skill | CLI | src/cli_agent_orchestrator/cli/commands/skills.py:170-185 | 无 | S | 可选 | 删除生效 | 部分 |
| CA-A87 | CLI 命令行 | `cao skills list` | 列出已安装 skills | CLI | src/cli_agent_orchestrator/cli/commands/skills.py:219-234 | 无 | S | 可选 | 列表输出 | 部分 |
| CA-A88 | CLI 命令行 | `cao terminal restore` | 从快照恢复一个已删除的终端 | CLI | src/cli_agent_orchestrator/cli/commands/terminal.py:14-27 | 无 | S | 可选 | 终端重新出现在会话里 | 部分 |
| CA-A89 | CLI 命令行 | `cao tui` | 启动打包的 Rust 终端 UI（透传额外参数） | CLI | src/cli_agent_orchestrator/cli/commands/tui.py:90-141 | Rust 二进制 / cao-server | M | 可裁 | TUI 能连上本地 server | 否，AO 专有子命令，LoopX 不做 |
| CA-A90 | CLI 命令行 | `cao update` | 把 CAO 更新到最新版（源感知：tool / pip / 源码树） | CLI | src/cli_agent_orchestrator/cli/commands/update.py:369-434 | uv / pip / git | M | 可裁 | 升级后版本号变化 | 否，发布工程化 |
| CA-A91 | CLI 命令行 | `cao worker` | 集群 worker 查看与对话组 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:43-55 | broker（HTTP） | M | 可裁 | `cao worker --help` | 否，AO 专有子命令，LoopX 不做 |
| CA-A92 | CLI 命令行 | `cao worker list` | 列出集群里的 worker（可含已结算租约） | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:56-76 | broker（HTTP） | S | 可裁 | JSON 输出 | 否，AO 专有子命令，LoopX 不做 |
| CA-A93 | CLI 命令行 | `cao worker status` | 看某个 worker 的租约与其 agent 在做什么 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:77-149 | broker（HTTP） | M | 可裁 | 状态可读 | 否，AO 专有子命令，LoopX 不做 |
| CA-A94 | CLI 命令行 | `cao worker send` | 给某个 worker 的 agent 发消息并打印回复 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:150-193 | broker（HTTP） | M | 可裁 | 回复可打印 | 否，AO 专有子命令，LoopX 不做 |
| CA-A95 | CLI 命令行 | `cao worker sessions` | 列出某个 worker 内部的会话与终端 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:194-226 | broker（HTTP） | S | 可裁 | 列表输出 | 否，AO 专有子命令，LoopX 不做 |
| CA-A96 | CLI 命令行 | `cao worker attach` | 逐回合与某个 worker 的 agent 对话直到退出 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:227-274 | broker（HTTP） | M | 可裁 | 交互可收发 | 否，AO 专有子命令，LoopX 不做 |
| CA-A97 | CLI 命令行 | `cao worker logs` | 打印 worker 容器日志（`-n` / `-f`） | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:275-296 | broker（HTTP） | S | 可裁 | 日志能流式跟随 | 否，AO 专有子命令，LoopX 不做 |
| CA-A98 | CLI 命令行 | `cao worker release` | 释放一个 worker，删掉它与它跑的会话 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:297-309 | broker（HTTP） | S | 可裁 | worker 从列表消失 | 否，AO 专有子命令，LoopX 不做 |
| CA-A99 | CLI 命令行 | `cao workflow` | 工作流 spec 编排组（17 个子命令） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:373-377 | cao-server | XL | 部分 | `cao workflow --help` | 部分 |
| CA-A100 | CLI 命令行 | `cao workflow create` | 从 Python 源文件新建一个工作流 spec（先校验后落盘） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:378-431 | cao-server | M | 部分 | 打印 content_hash | 部分 |
| CA-A101 | CLI 命令行 | `cao workflow update` | 替换已有 spec 源，带 content_hash 乐观并发校验 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:432-491 | cao-server | M | 部分 | stale hash 被拒 | 部分 |
| CA-A102 | CLI 命令行 | `cao workflow validate` | 只校验不执行一个 spec 文件 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:492-577 | cao-server | M | 部分 | 输出 ValidationResult | 部分 |
| CA-A103 | CLI 命令行 | `cao workflow list` | 列出索引里的工作流（从磁盘 spec 重建） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:578-607 | cao-server | S | 部分 | 列表输出 | 部分 |
| CA-A104 | CLI 命令行 | `cao workflow get` | 显示某个已索引工作流的解析后 spec | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:608-659 | cao-server | M | 部分 | JSON 含 content_hash | 部分 |
| CA-A105 | CLI 命令行 | `cao workflow approve` | 批准一个 plan_id，允许它的 run 启动 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:660-724 | cao-server | M | 部分 | 审批记录可查 | 是，人工审批点 |
| CA-A106 | CLI 命令行 | `cao workflow delete` | 删除某个工作流的 spec 文件与索引行 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:725-852 | cao-server | L | 部分 | 需 `-y` 确认 | 部分 |
| CA-A107 | CLI 命令行 | `cao workflow upgrade` | 把 YAML 工作流升级到当前 spec 格式（`--all` 批量） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:853-1180 | cao-server | L | 可选 | 升级后格式版本正确 | 部分 |
| CA-A108 | CLI 命令行 | `cao workflow run` | 运行一个工作流（`--detach` / `--wait` / `--input k=v`） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1181-1365 | cao-server / provider CLI | L | 部分 | 未审批时 403 带 plan_id | 部分 |
| CA-A109 | CLI 命令行 | `cao workflow status` | 查一次 run 的时点状态快照 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1366-1404 | cao-server | S | 部分 | 快照 JSON | 部分 |
| CA-A110 | CLI 命令行 | `cao workflow runs` | 按状态过滤列出 run，最新在前 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1405-1455 | cao-server | S | 部分 | `--state` 过滤生效 | 部分 |
| CA-A111 | CLI 命令行 | `cao workflow wait` | 等一个已存在的 run 跑完 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1456-1484 | cao-server | S | 部分 | 终态返回 | 部分 |
| CA-A112 | CLI 命令行 | `cao workflow result` | 查看一个 run 保留的结果 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1485-1517 | cao-server | S | 部分 | 结果可取回 | 部分 |
| CA-A113 | CLI 命令行 | `cao workflow resume` | 恢复崩溃/失败的 run（`--decide STEP=rerun` 或 `STEP=skip`） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1518-1625 | cao-server | M | 部分 | 决策逐 step 生效 | 部分 |
| CA-A114 | CLI 命令行 | `cao workflow step` | 重放一次已记录 run 的单个 step（可换 prompt） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1626-1718 | cao-server | M | 部分 | 重放结果与原结果可对比 | 部分 |
| CA-A115 | CLI 命令行 | `cao workflow cancel` | 协作式取消一个运行中的工作流 | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1719-1965 | cao-server | L | 部分 | run 进入 cancelled | 部分 |
| CA-A116 | CLI 命令行 | `cao workflow events` | 跟随一个 run 的实时事件流（`--after-seq` 精确续读） | CLI | src/cli_agent_orchestrator/cli/commands/workflow.py:1966-2090 | cao-server | L | 部分 | SSE 帧可解析、去重 | 部分 |

## B. MCP 工具

三个 MCP 面向：`cao-mcp-server`（会话内，supervisor/worker 用的**内嵌**工具）、`cao-ops-mcp-server`（会话外，运维用的**外置**控制面工具）、以及 `cao-mcp-server` 内按开关挂载的 **MCP App** 工具。

**数量核实**：任务书说内嵌 33 个，源码实测 `mcp_server/server.py` 有 37 处 `@mcp.tool` 装饰，其中 `handoff` / `assign` 各有 2 个重载版本（按 `ENABLE_WORKING_DIRECTORY` 分支），**去重后 35 个工具**（`mcp_server/server.py:289,415,614,669` 是重载对）。外置 `ops_mcp_server/server.py` 实测 **11 个**，加 `ops_mcp_server/decision_tools.py` 的 **7 个决策工具** = 18。MCP App 工具在 `mcp_server/app_tools.py:573-683`，共 **6 个**，仅在 `CAO_MCP_APPS_ENABLED` 打开时注册。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-B01 | MCP 工具 | `handoff` | 把任务交给目标 agent 并同步等它完成 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:289-430 | provider CLI | L | 核心 | 目标终端完成后返回结果 | 部分，同 CA-A05 |
| CA-B02 | MCP 工具 | `assign` | 把任务派给新 worker，不阻塞等待 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:614-700 | provider CLI | L | 核心 | worker 终端被创建 | 部分 |
| CA-B03 | MCP 工具 | `assign_elastic` | 按需开一个弹性 worker 并派一个任务 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:763-911 | provider CLI / broker | L | 可裁 | 弹性 worker 按需创建 | 否，elastic 是 CAO 特有扩容 |
| CA-B04 | MCP 工具 | `send_message` | 往另一个终端的收件箱发消息 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:915-981 | cao-server | M | 核心 | 消息入 inbox | 是，LoopX 需要消息通道 |
| CA-B05 | MCP 工具 | `complete_assignment` | 交付弹性 worker 的最终结果并释放 worker | MCP | src/cli_agent_orchestrator/mcp_server/server.py:985-1035 | broker | M | 可裁 | worker 被释放 | 否，AO 专有工具面 |
| CA-B06 | MCP 工具 | `emit_ui` | 把生成式 UI 组件渲染到运维侧的 AG-UI 面板 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1039-1084 | cao-server | M | 可选 | 面板收到组件 | 否，AO 专有工具面 |
| CA-B07 | MCP 工具 | `answer_user_prompt` | 回答另一个终端里正在等待的审批/澄清提示 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1088-1102 | cao-server | S | 可选 | 目标终端离开等待态 | 部分 |
| CA-B08 | MCP 工具 | `load_skill` | 从 cao-server 取回某个 skill 的内容 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1105-1110 | cao-server | S | 可选 | 返回 SKILL.md 文本 | 部分 |
| CA-B09 | MCP 工具 | `delete_terminal` | 删除不再需要的终端，释放系统资源 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1114-1175 | cao-server | M | 核心 | 终端记录消失 | 部分 |
| CA-B10 | MCP 工具 | `get_handoff_result` | 按 job_id 取回持久化的 handoff 结果 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1179-1269 | SQLite | M | 核心 | server 重启后仍可取 | 是，LoopX 需要结果持久化 |
| CA-B11 | MCP 工具 | `list_siblings` | 发现与自己同前缀的兄弟终端 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1397-1451 | cao-server | M | 核心 | 能列出同组终端 | 部分 |
| CA-B12 | MCP 工具 | `update_metadata` | 更新自己终端的元数据，兄弟可见 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1455-1481 | cao-server | S | 可选 | 兄弟端能看到更新 | 部分 |
| CA-B13 | MCP 工具 | `find_profiles` | 按关键词找已安装的 agent profile，按相关度排序 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1490-1524 | 无 | S | 核心 | 排序稳定 | 部分 |
| CA-B14 | MCP 工具 | `memory_store` | 存一条持久记忆（写 wiki 文件 + SQLite 索引） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1923-2018 | SQLite / 文件系统 | M | 部分 | recall 能读回 | 部分 |
| CA-B15 | MCP 工具 | `memory_recall` | 按查询 + scope/type 检索记忆（keyword/recency/hybrid，多种排序） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2022-2114 | SQLite / 文件系统 | M | 部分 | 排序可复现 | 部分 |
| CA-B16 | MCP 工具 | `memory_related` | 返回记忆之间的关系边与邻居钩子（无正文） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2118-2171 | SQLite | M | 部分 | 边可分方向/类型过滤 | 部分 |
| CA-B17 | MCP 工具 | `memory_forget` | 按 key + scope 删除一条记忆 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2238-2288 | SQLite / 文件系统 | M | 部分 | 删除后不可召回 | 部分 |
| CA-B18 | MCP 工具 | `report_outcome` | 记录一个 agent 工作单元的结果（自学习信号，默认关闭） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2371-2459 | SQLite | M | 可选 | 记录写入 `workflow_outcomes` | 部分 |
| CA-B19 | MCP 工具 | `list_outcomes` | 列出已记录的工作流结果（retrospector 的读路径） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2463-2517 | SQLite | M | 可选 | 可按会话/agent/工作流过滤 | 部分 |
| CA-B20 | MCP 工具 | `store_lesson` | 把复盘 lesson 写进目标 agent 的 scope（retrospector 的写路径） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2521-2612 | SQLite / 文件系统 | M | 可选 | lesson 落在 agent scope | 部分 |
| CA-B21 | MCP 工具 | `workflow_return` | 为当前工作流 step 返回结构化输出 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2616-2679 | cao-server | M | 部分 | 输出通过 output_schema 校验 | 部分 |
| CA-B22 | MCP 工具 | `workflow_run` | 同步跑完一个工作流并返回聚合结果 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2698-2792 | cao-server | M | 部分 | 返回最终结果 | 部分 |
| CA-B23 | MCP 工具 | `workflow_resume` | 从持久 journal 恢复崩溃/失败的 run | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2796-2890 | cao-server | M | 部分 | 恢复后能继续 | 部分 |
| CA-B24 | MCP 工具 | `workflow_cancel` | 协作式取消一个运行中的工作流 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2894-2921 | cao-server | S | 部分 | run 转 cancelled | 部分 |
| CA-B25 | MCP 工具 | `workflow_start` | 异步提交一个工作流 run，立即返回 handle | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2934-3015 | cao-server | M | 部分 | 立即返回 run_id | 部分 |
| CA-B26 | MCP 工具 | `workflow_plan_approval` | 报告某个 run 的 plan 标识与是否已批准 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3019-3078 | SQLite | M | 部分 | 未批准时明确告知 | 是，审批点 |
| CA-B27 | MCP 工具 | `workflow_status` | 返回一个 run 的时点状态快照 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3082-3113 | SQLite | S | 部分 | 快照字段完整 | 部分 |
| CA-B28 | MCP 工具 | `workflow_result` | 返回一个 run 保留的完整结果 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3117-3158 | SQLite | S | 部分 | 结果可取 | 部分 |
| CA-B29 | MCP 工具 | `workflow_list` | 按状态列出已入 journal 的 run，最新在前 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3162-3192 | SQLite | S | 部分 | 过滤生效 | 部分 |
| CA-B30 | MCP 工具 | `workflow_wait` | 跟随一个已提交的 run 到终态并返回结果 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3196-3271 | cao-server | M | 部分 | 终态返回 | 部分 |
| CA-B31 | MCP 工具 | `workflow_events` | 有界地跟随一个 run 的实时事件流，返回信封 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3308-3489 | cao-server | L | 部分 | 有界、可按 seq 续读 | 部分 |
| CA-B32 | MCP 工具 | `workflow_create` | 新建一个 Python 工作流 spec | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3597-3636 | cao-server | S | 部分 | 返回 content_hash | 部分 |
| CA-B33 | MCP 工具 | `workflow_update` | 替换已有 spec 源（stale hash 被拒） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3640-3690 | cao-server | M | 部分 | 冲突被拒 | 部分 |
| CA-B34 | MCP 工具 | `workflow_get` | 读回某个 spec 的源与 content_hash | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3694-3729 | cao-server | S | 部分 | 内容一致 | 部分 |
| CA-B35 | MCP 工具 | `workflow_validate` | 只 lint 源文件、不创建任何东西 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:3733-3767 | 无 | S | 部分 | 违规可列出 | 部分 |
| CA-B36 | MCP 工具 | `render_dashboard` | 返回由 Backplane 构造的 fleet Dashboard 快照 | MCP | src/cli_agent_orchestrator/mcp_server/app_tools.py:634-637 | cao-server | M | 可裁 | 快照字段齐 | 否，AO 专有工具面 |
| CA-B37 | MCP 工具 | `render_agent_view` | 返回某个终端的 per-agent 详情快照 | MCP | src/cli_agent_orchestrator/mcp_server/app_tools.py:639-642 | cao-server | M | 可裁 | 详情可渲染 | 否，AO 专有工具面 |
| CA-B38 | MCP 工具 | `cao_fetch_history` | 回放近期 fleet 事件（六原语词表，最新在后） | MCP | src/cli_agent_orchestrator/mcp_server/app_tools.py:644-648 | cao-server | M | 可裁 | 事件顺序稳定 | 部分 |
| CA-B39 | MCP 工具 | `subscribe_events` | 返回实时事件的 SSE 端点描述符 | MCP | src/cli_agent_orchestrator/mcp_server/app_tools.py:650-653 | cao-server | S | 可裁 | 描述符可被客户端使用 | 部分 |
| CA-B40 | MCP 工具 | `render_graph_view` | 通过 `GET /graph/{provider}` 返回 GraphView 线格式 | MCP | src/cli_agent_orchestrator/mcp_server/app_tools.py:655-659 | cao-server | M | 可裁 | 节点/边可渲染 | 部分 |
| CA-B41 | MCP 工具 | `submit_command` | MCP App 唯一的变更入口：分类 → scope 检查 → 路由 | MCP | src/cli_agent_orchestrator/mcp_server/app_tools.py:661-664 | cao-server | M | 可裁 | 需要 write/admin scope | 部分 |
| CA-B42 | MCP 工具 | `list_profiles` | 列出可用 agent profile | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:400-417 | 无 | S | 可选 | 列表可返回 | 部分 |
| CA-B43 | MCP 工具 | `get_profile_details` | 取某个 profile 的完整解析内容 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:421-444 | 无 | S | 可选 | 内容完整 | 部分 |
| CA-B44 | MCP 工具 | `install_profile` | 为目标 provider 安装一个 agent profile | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:448-509 | provider CLI | M | 可选 | 安装后 profile 可用 | 部分 |
| CA-B45 | MCP 工具 | `launch_session` | 用指定 provider 与 profile 新建一个 CAO 会话 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:513-598 | provider CLI / cao-server | L | 可选 | 会话创建成功 | 部分 |
| CA-B46 | MCP 工具 | `send_session_message` | 通过收件箱服务给运行中的终端排队一条消息 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:602-631 | cao-server | M | 可选 | 消息入队 | 部分 |
| CA-B47 | MCP 工具 | `read_session_output` | 读终端捕获的 scrollback，默认全缓冲区 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:718-771 | tmux / 文件系统 | M | 可选 | 模式 `full`/`last` 可选 | 部分 |
| CA-B48 | MCP 工具 | `get_terminal_status` | 取单个终端的实时状态与元数据 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:775-801 | cao-server | S | 可选 | 状态字段齐 | 部分 |
| CA-B49 | MCP 工具 | `get_terminal_output` | 读 worker 终端输出，默认偏向完成消息 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:805-852 | tmux / 文件系统 | M | 可选 | 默认模式正确 | 部分 |
| CA-B50 | MCP 工具 | `list_sessions` | 列活跃会话及终端数与状态 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:856-870 | cao-server | S | 可选 | 计数正确 | 部分 |
| CA-B51 | MCP 工具 | `get_session_info` | 取会话详情，含每个终端的状态 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:874-897 | cao-server | S | 可选 | 详情完整 | 部分 |
| CA-B52 | MCP 工具 | `shutdown_session` | 干净地关掉一个 CAO 会话 | MCP | src/cli_agent_orchestrator/ops_mcp_server/server.py:901-945 | cao-server / tmux | M | 可选 | 会话消失 | 部分 |
| CA-B53 | MCP 工具 | `decisions_status` | 读决策平台当前生效状态 | MCP | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:23-28 | 无 | S | 可裁 | 与 CLI 同源 | 否，AO 专有工具面 |
| CA-B54 | MCP 工具 | `decisions_off` | 关闭所有决策点 | MCP | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:29-37 | 无 | S | 可裁 | 生效 | 否，AO 专有工具面 |
| CA-B55 | MCP 工具 | `decisions_set_point` | 设置某个决策点的状态与 decider 名 | MCP | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:38-50 | 无 | S | 可裁 | 生效 | 否，AO 专有工具面 |
| CA-B56 | MCP 工具 | `decisions_set_tier` | 设置 provider tier → 模型映射 | MCP | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:51-55 | 无 | S | 可裁 | 生效 | 否，AO 专有工具面 |
| CA-B57 | MCP 工具 | `decisions_set_exclusions` | 增删 profile 排除项 | MCP | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:56-62 | 无 | S | 可裁 | 生效 | 否，AO 专有工具面 |
| CA-B58 | MCP 工具 | `decisions_list` | 列出决策记录 | MCP | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:63-69 | SQLite | S | 可裁 | 过滤生效 | 否，AO 专有工具面 |
| CA-B59 | MCP 工具 | `decisions_purge` | 清除决策记录 | MCP | src/cli_agent_orchestrator/ops_mcp_server/decision_tools.py:70-76 | SQLite | S | 可裁 | 生效 | 否，AO 专有工具面 |

## C. HTTP API

CAO 的 HTTP 面是 FastAPI 单体应用，全部 128 个路由集中声明在 `src/cli_agent_orchestrator/api/main.py`（13222 行），没有 `include_router` 分包，路由全部挂在同一个 `app` 实例上。进程入口是 `cao-server`（`main()` 在 `api/main.py:13116`），默认监听 `127.0.0.1:9889`，用 uvicorn 启动并开启 `proxy_headers`（支持反代后的 WebSocket 升级）。鉴权是逐路由 `Depends(require_any_scope(...))` 声明式的，作用域分 `cao:read` / `cao:write` / `cao:admin` 三档；另有 CORS 中间件和一个 HTTP 中间件做统一前置校验。多数路由是薄封装：校验传输层入参后立刻委派给 `services/` 下的服务。

路由族分布：会话与终端 28 条、工作流 27 条、记忆与关系 21 条、AG-UI 6 条、Profile 15 条、Flows 8 条、Fleet 3 条，其余为设置、插件、Skills、事件流等零散接口。下表按族分组编号，ID 连续。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-C01 | HTTP API | GET /.well-known/oauth-protected-resource | 返回 RFC 9728 保护的资源元数据，供外部 OAuth 客户端发现授权服务器 | HTTP | src/cli_agent_orchestrator/api/main.py:2344-2376 | 无 | S | 可裁 | curl 该路径返回 200 与 issuer/metadata JSON | 否，LoopX 不做 OAuth 发现 |
| CA-C02 | HTTP API | GET /health | 服务健康检查，返回版本、后端与运行时状态 | HTTP | src/cli_agent_orchestrator/api/main.py:2379-2434 | 无 | S | 核心 | curl /health 返回 200 与 version 字段 | 是，LoopX 需要健康检查 |
| CA-C03 | HTTP API | GET /events | SSE 持续推送全 fleet 归一化事件流 | HTTP | src/cli_agent_orchestrator/api/main.py:2498-2524 | EventBus | S | 部分 | curl -N /events 能持续收到 event 行 | 部分，LoopX 事件流形态不同 |
| CA-C04 | HTTP API | GET /events/history | 从环形缓冲回放近期事件历史（JSON，最新在后） | HTTP | src/cli_agent_orchestrator/api/main.py:2527-2564 | EventBus | S | 部分 | curl /events/history 返回历史事件数组 | 部分，事件回放语义相近 |
| CA-C05 | HTTP API | GET /agui/v1/stream | 把整个 fleet 作为一次 AG-UI 1.0 run 以 SSE 输出 | HTTP | src/cli_agent_orchestrator/api/main.py:2793-3103 | ag-ui-protocol（可选依赖） | L | 可裁 | 未装 agui 时返回 501 提示；装后 curl -N 收到 RunStarted | 否，前端协议不属于 LoopX |
| CA-C06 | HTTP API | POST /agui/v1/stream | AG-UI HTTP+SSE 绑定，POST RunAgentInput 触发环境级 run | HTTP | src/cli_agent_orchestrator/api/main.py:3121-3251 | ag-ui-protocol（可选依赖） | M | 可裁 | POST RunAgentInput 后 SSE 流返回 RunFinished | 否，前端协议不属于 LoopX |
| CA-C07 | HTTP API | POST /agui/v1/emit_ui | Agent 自行产出生成式 UI 意图的入口，闭合 AG-UI 回路 | HTTP | src/cli_agent_orchestrator/api/main.py:3324-3374 | ag-ui-protocol（可选依赖） | S | 可裁 | POST 一个 emit_ui 消息后事件流收到对应事件 | 否，前端协议不属于 LoopX |
| CA-C08 | HTTP API | POST /agui/v1/interrupts/{interrupt_id}/resume | 用用户决策恢复挂起的审批中断 | HTTP | src/cli_agent_orchestrator/api/main.py:3395-3469 | ApprovalGate | M | 可裁 | 挂起审批后 resume 返回 run 继续事件 | 部分，审批决策与 LoopX 决策流相邻 |
| CA-C09 | HTTP API | POST /agui/v1/run | AG-UI 标准事件流运行入口（stock dialect） | HTTP | src/cli_agent_orchestrator/api/main.py:3477-3590 | ag-ui-protocol（可选依赖） | M | 可裁 | POST 后按序收到 AG-UI 标准事件 | 否，前端协议不属于 LoopX |
| CA-C10 | HTTP API | GET /agui/v1/capabilities | 声明 run plane 的 AG-UI 1.0 能力集合 | HTTP | src/cli_agent_orchestrator/api/main.py:3598-3617 | ag-ui-protocol（可选依赖） | S | 可裁 | curl 返回 capabilities JSON | 否，前端协议不属于 LoopX |
| CA-C11 | HTTP API | POST /ephemeral-agents | 一次性 agent 规格与文件的创建入口，失败不回显提交的敏感值 | HTTP | src/cli_agent_orchestrator/api/main.py:3642-3669 | 无 | S | 可裁 | POST 返回 201 与 agent 规格摘要 | 否，LoopX 不做临时 agent |
| CA-C12 | HTTP API | POST /ephemeral-agents/{name}/claim | 领取一次性 agent，用单一 settings 快照与脱敏体校验 | HTTP | src/cli_agent_orchestrator/api/main.py:3672-3696 | 无 | S | 可裁 | claim 后该 agent 进入运行态 | 否，LoopX 不做临时 agent |
| CA-C13 | HTTP API | GET /agents/profiles | 列出所有已配置目录中的 agent profile | HTTP | src/cli_agent_orchestrator/api/main.py:3699-3712 | 无 | S | 部分 | curl 返回 profile 列表 | 部分，profile 概念相邻 |
| CA-C14 | HTTP API | GET /agents/profiles/search | 按 q 对已安装 profile 做相关度排序 | HTTP | src/cli_agent_orchestrator/api/main.py:3741-3763 | 无 | S | 可裁 | 带 q 查询返回排序结果 | 部分，检索能力相邻 |
| CA-C15 | HTTP API | GET /agents/profiles/templates | 列出脚手架模板的公开元数据 | HTTP | src/cli_agent_orchestrator/api/main.py:3766-3783 | 无 | S | 可裁 | curl 返回模板列表 | 否，LoopX 不做脚手架模板 |
| CA-C16 | HTTP API | GET /agents/profiles/templates/{category}/{name}/schema | 返回单个脚手架模板的 JSON-Schema | HTTP | src/cli_agent_orchestrator/api/main.py:3786-3815 | 无 | S | 可裁 | curl 返回 JSON Schema | 否，LoopX 不做脚手架模板 |
| CA-C17 | HTTP API | POST /agents/profiles/templates/validate | 用模板 JSON-Schema 校验一份 config，不写盘 | HTTP | src/cli_agent_orchestrator/api/main.py:3818-3837 | 无 | S | 可裁 | 非法 config 返回校验错误列表 | 否，LoopX 不做脚手架模板 |
| CA-C18 | HTTP API | POST /agents/profiles/templates/preview | 把模板渲染成 markdown 返回，不写盘 | HTTP | src/cli_agent_orchestrator/api/main.py:3840-3860 | 无 | S | 可裁 | 返回渲染后的 markdown 文本 | 否，LoopX 不做脚手架模板 |
| CA-C19 | HTTP API | POST /agents/profiles/validate | 按 profile schema 校验 frontmatter，不写盘 | HTTP | src/cli_agent_orchestrator/api/main.py:3863-3903 | 无 | S | 部分 | 非法 profile 返回 LintFinding 列表 | 部分，校验能力相邻 |
| CA-C20 | HTTP API | GET /agents/profiles/schema | 返回 agent profile 的 JSON-Schema | HTTP | src/cli_agent_orchestrator/api/main.py:3906-3917 | 无 | S | 部分 | curl 返回 schema JSON | 部分，schema 驱动相邻 |
| CA-C21 | HTTP API | GET /agents/profiles/{name} | 返回指定 profile 的完整解析内容 | HTTP | src/cli_agent_orchestrator/api/main.py:4019-4038 | 无 | S | 部分 | curl 返回解析后的 profile 对象 | 部分，profile 概念相邻 |
| CA-C22 | HTTP API | POST /agents/profiles/install | 为目标 provider 安装一个 agent profile | HTTP | src/cli_agent_orchestrator/api/main.py:4041-4074 | provider CLI | S | 可裁 | 安装后目标目录出现 profile 文件 | 否，provider 专属安装不属 LoopX |
| CA-C23 | HTTP API | POST /agents/profiles | 从给定文档在本地 store 创建 profile | HTTP | src/cli_agent_orchestrator/api/main.py:4077-4108 | 无 | S | 部分 | POST 返回 201 与新 profile | 部分，profile 概念相邻 |
| CA-C24 | HTTP API | PUT /agents/profiles/{name} | 替换本地 store 中已存在的 profile，不新建 | HTTP | src/cli_agent_orchestrator/api/main.py:4111-4141 | 无 | S | 部分 | PUT 后 GET 返回新内容 | 部分，profile 概念相邻 |
| CA-C25 | HTTP API | DELETE /agents/profiles/{name} | 从本地 store 删除 profile | HTTP | src/cli_agent_orchestrator/api/main.py:4144-4179 | 无 | S | 部分 | DELETE 返回 204，后续 GET 404 | 部分，profile 概念相邻 |
| CA-C26 | HTTP API | GET /agents/profiles/{name}/source | 原样返回 profile 源文档，未做变量解析 | HTTP | src/cli_agent_orchestrator/api/main.py:4182-4218 | 无 | S | 部分 | 返回与磁盘一致的原始文本 | 部分，profile 概念相邻 |
| CA-C27 | HTTP API | GET /agents/providers | 列出可用 provider 及其安装状态 | HTTP | src/cli_agent_orchestrator/api/main.py:4221-4247 | provider CLI | S | 可裁 | curl 返回 provider 列表与 installed 标记 | 否，provider 适配不属 LoopX |
| CA-C28 | HTTP API | GET /settings/agent-dirs | 读取按 provider 配置的 agent 目录 | HTTP | src/cli_agent_orchestrator/api/main.py:4250-4269 | 无 | S | 可裁 | curl 返回目录映射 | 否，provider 专属配置 |
| CA-C29 | HTTP API | GET /fs/dirs | 列出服务端某个目录的子目录，供目录选择器使用 | HTTP | src/cli_agent_orchestrator/api/main.py:4272-4331 | 无 | M | 可裁 | 请求带 path 参数返回子目录列表 | 否，LoopX 无本地文件浏览需求 |
| CA-C30 | HTTP API | GET /settings/memory | 返回记忆子系统是否启用，供 UI 做特性发现 | HTTP | src/cli_agent_orchestrator/api/main.py:4378-4397 | 无 | S | 部分 | curl 返回 enabled 布尔 | 部分，记忆开关相邻 |
| CA-C31 | HTTP API | POST /settings/agent-dirs | 更新按 provider 的 agent 目录（路径、附加项、禁用集合） | HTTP | src/cli_agent_orchestrator/api/main.py:4400-4430 | 无 | S | 可裁 | POST 后 GET 返回新值 | 否，provider 专属配置 |
| CA-C32 | HTTP API | GET /settings/skill-dirs | 读取全局 skill store 路径与用户附加目录 | HTTP | src/cli_agent_orchestrator/api/main.py:4433-4441 | 无 | S | 可裁 | curl 返回路径列表 | 否，skill 机制与 LoopX 不同 |
| CA-C33 | HTTP API | POST /settings/skill-dirs | 更新用户附加的 skill 目录 | HTTP | src/cli_agent_orchestrator/api/main.py:4448-4467 | 无 | S | 可裁 | POST 后 GET 返回新目录 | 否，skill 机制与 LoopX 不同 |
| CA-C34 | HTTP API | GET /skills/{name} | 返回已安装 skill 的完整 markdown 正文 | HTTP | src/cli_agent_orchestrator/api/main.py:4470-4499 | 无 | S | 可裁 | curl 返回 SKILL.md 正文 | 否，skill 机制与 LoopX 不同 |
| CA-C35 | HTTP API | GET /plugins | 列出已安装的 agent plugin 及其 findings 与投影出的 skill 名 | HTTP | src/cli_agent_orchestrator/api/main.py:4584-4627 | Agent Plugins 1.0.0 | S | 可裁 | curl 返回插件列表 | 否，plugin 生态不属 LoopX |
| CA-C36 | HTTP API | POST /plugins | 从本地路径或 git URL 安装一个 agent plugin | HTTP | src/cli_agent_orchestrator/api/main.py:4630-4675 | git | S | 可裁 | 安装后 GET /plugins 出现该插件 | 否，plugin 生态不属 LoopX |
| CA-C37 | HTTP API | POST /plugins/validate | 校验插件来源但不安装 | HTTP | src/cli_agent_orchestrator/api/main.py:4678-4706 | 无 | S | 可裁 | 返回 findings 列表 | 否，plugin 生态不属 LoopX |
| CA-C38 | HTTP API | DELETE /plugins/{name} | 卸载一个 agent plugin | HTTP | src/cli_agent_orchestrator/api/main.py:4709-4748 | 无 | S | 可裁 | DELETE 后插件从列表消失 | 否，plugin 生态不属 LoopX |
| CA-C39 | HTTP API | POST /sessions | 新建会话，且只带一个终端 | HTTP | src/cli_agent_orchestrator/api/main.py:4883-5195 | provider CLI、tmux | L | 部分 | POST 返回 201，session 内恰好一个终端 | 部分，会话生命周期相邻 |
| CA-C40 | HTTP API | GET /sessions | 列出当前存活的会话 | HTTP | src/cli_agent_orchestrator/api/main.py:5198-5208 | SQLite | S | 部分 | curl 返回会话列表 | 部分，会话生命周期相邻 |
| CA-C41 | HTTP API | POST /sessions/{session_name}/label | 设置会话友好显示名，空串表示清除 | HTTP | src/cli_agent_orchestrator/api/main.py:5225-5276 | SQLite | S | 部分 | POST 后 GET /sessions 带 label | 部分，状态持久化相邻 |
| CA-C42 | HTTP API | GET /sessions/{session_name} | 返回单个会话详情与其终端 | HTTP | src/cli_agent_orchestrator/api/main.py:5293-5323 | SQLite | S | 部分 | curl 返回 session 对象 | 部分，会话生命周期相邻 |
| CA-C43 | HTTP API | DELETE /sessions/{session_name} | 删除会话及其终端 | HTTP | src/cli_agent_orchestrator/api/main.py:5326-5372 | tmux、SQLite | S | 部分 | DELETE 后 GET 404 | 部分，状态持久化相邻 |
| CA-C44 | HTTP API | POST /sessions/{session_name}/terminals | 在已有会话里再创建一个终端 | HTTP | src/cli_agent_orchestrator/api/main.py:5375-5653 | provider CLI、tmux | L | 部分 | POST 返回 201 与新终端 | 部分，runtime 概念相邻 |
| CA-C45 | HTTP API | POST /sessions/{session_name}/terminals:operator | 以 operator 身份向已有会话追加一个终端 | HTTP | src/cli_agent_orchestrator/api/main.py:5656-5793 | provider CLI、tmux | M | 部分 | POST 返回 201 且 terminal 带 operator 标记 | 部分，runtime 概念相邻 |
| CA-C46 | HTTP API | GET /sessions/{session_name}/terminals | 按创建顺序列出会话内的终端 | HTTP | src/cli_agent_orchestrator/api/main.py:5796-5832 | SQLite | S | 部分 | curl 返回终端数组 | 部分，runtime 概念相邻 |
| CA-C47 | HTTP API | GET /terminals/{terminal_id} | 返回单个终端的完整元数据 | HTTP | src/cli_agent_orchestrator/api/main.py:5835-5856 | SQLite | S | 部分 | curl 返回 terminal 对象 | 部分，runtime 概念相邻 |
| CA-C48 | HTTP API | PATCH /terminals/{terminal_id}/group | 替换终端的 group 数组（层级前缀分组） | HTTP | src/cli_agent_orchestrator/api/main.py:5859-5888 | SQLite | S | 可裁 | PATCH 后 GET 反映新 group | 否，LoopX 无终端分组概念|
| CA-C49 | HTTP API | PATCH /terminals/{terminal_id}/description | 更新终端描述 | HTTP | src/cli_agent_orchestrator/api/main.py:5891-5905 | SQLite | S | 可裁 | PATCH 后 GET 描述已变 | 否，LoopX 无终端描述概念|
| CA-C50 | HTTP API | PATCH /terminals/{terminal_id}/metadata | 替换终端的自由格式 metadata 字典 | HTTP | src/cli_agent_orchestrator/api/main.py:5908-5938 | SQLite | S | 可裁 | PATCH 后 GET 反映新 metadata | 部分，LoopX 也会存自由元数据 |
| CA-C51 | HTTP API | GET /terminals/{terminal_id}/siblings | 列出共享 group 前缀的兄弟终端 | HTTP | src/cli_agent_orchestrator/api/main.py:5941-6007 | SQLite | M | 可裁 | 构造同前缀终端后返回兄弟列表 | 否，LoopX 无终端分组概念|
| CA-C52 | HTTP API | GET /terminals/{terminal_id}/memory-context | 以纯文本返回该终端的 CAO 记忆上下文块 | HTTP | src/cli_agent_orchestrator/api/main.py:6010-6034 | memory 服务 | S | 部分 | curl 返回记忆上下文文本 | 部分，记忆注入相邻 |
| CA-C53 | HTTP API | GET /terminals/{terminal_id}/working-directory | 获取终端 pane 当前的 cwd | HTTP | src/cli_agent_orchestrator/api/main.py:6037-6052 | tmux | S | 可裁 | curl 返回当前目录路径 | 否，LoopX 不依赖终端 cwd|
| CA-C54 | HTTP API | GET /terminals/{terminal_id}/answer-options | 列出该终端当前待回答问题的可选项 | HTTP | src/cli_agent_orchestrator/api/main.py:6099-6122 | provider CLI | S | 可裁 | curl 返回选项数组 | 否，LoopX 无终端问答交互|
| CA-C55 | HTTP API | POST /terminals/{terminal_id}/answer | 回答终端的待决问题（选项或自由文本） | HTTP | src/cli_agent_orchestrator/api/main.py:6125-6236 | provider CLI、tmux | M | 可裁 | POST 后终端收到答案输入 | 否，LoopX 无终端问答交互|
| CA-C56 | HTTP API | POST /terminals/{terminal_id}/input | 向终端粘贴一段消息，并命名它开启的回合 | HTTP | src/cli_agent_orchestrator/api/main.py:6239-6311 | tmux | M | 部分 | POST 后终端输出出现该消息 | 部分，LoopX 也要投递指令 |
| CA-C57 | HTTP API | POST /terminals/{terminal_id}/key | 向终端发送一个 tmux 特殊按键 | HTTP | src/cli_agent_orchestrator/api/main.py:6314-6345 | tmux | S | 可裁 | POST 后终端收到按键 | 否，LoopX 不做按键注入|
| CA-C58 | HTTP API | GET /terminals/{terminal_id}/output | 读取终端输出（full 或 tail 模式） | HTTP | src/cli_agent_orchestrator/api/main.py:6348-6373 | 终端日志文件 | S | 部分 | curl 返回输出文本 | 部分，LoopX 也要留存输出证据 |
| CA-C59 | HTTP API | GET /terminals/{terminal_id}/output/range | 按精确字节区间读取终端磁盘日志 | HTTP | src/cli_agent_orchestrator/api/main.py:6376-6418 | 终端日志文件 | S | 部分 | 带 offset/length 返回对应片段 | 部分，LoopX 也要留存输出证据 |
| CA-C60 | HTTP API | POST /terminals/{terminal_id}/exit | 向终端发送 provider 专属的退出命令 | HTTP | src/cli_agent_orchestrator/api/main.py:6421-6443 | provider CLI | S | 可裁 | POST 后终端状态变 exited | 否，LoopX 不直接操控 provider 退出|
| CA-C61 | HTTP API | POST /terminals/run-step | 执行一个 agent step 的共享底座（供 supervisor 与 workflow 共用） | HTTP | src/cli_agent_orchestrator/api/main.py:6508-7151 | provider CLI、tmux、workflow journal | L | 部分 | POST 返回 RunStepResponse | 部分，LoopX 也要有单步执行原语 |
| CA-C62 | HTTP API | POST /workflows/validate | 校验工作流规格但不运行，返回 ValidationResult | HTTP | src/cli_agent_orchestrator/api/main.py:7188-7339 | YAML 解析、workflow 服务 | M | 部分 | 非法规格返回 LintFinding 列表 | 部分，工作流相邻 |
| CA-C63 | HTTP API | GET /workflows | 列出工作流索引（从磁盘规格文件重建） | HTTP | src/cli_agent_orchestrator/api/main.py:7342-7354 | SQLite | S | 部分 | curl 返回工作流列表 | 部分，工作流相邻 |
| CA-C64 | HTTP API | GET /workflows/runs | 按最新在前列出已落盘的运行摘要 | HTTP | src/cli_agent_orchestrator/api/main.py:7370-7414 | SQLite | S | 部分 | curl 返回运行摘要数组 | 部分，状态持久化相邻 |
| CA-C65 | HTTP API | GET /workflows/{name} | 返回某工作流的解析并校验过的规格 | HTTP | src/cli_agent_orchestrator/api/main.py:7417-7451 | 磁盘规格文件 | S | 部分 | curl 返回 WorkflowSpec | 部分，工作流相邻 |
| CA-C66 | HTTP API | POST /workflows | 新建工作流规格（Python 或 YAML），拒绝覆盖已有 | HTTP | src/cli_agent_orchestrator/api/main.py:7454-7515 | 磁盘规格文件 | M | 部分 | POST 成功，再次 POST 同名被拒 | 部分，工作流相邻 |
| CA-C67 | HTTP API | PUT /workflows/{name} | 更新已存在的工作流规格，拒绝新建 | HTTP | src/cli_agent_orchestrator/api/main.py:7518-7589 | 磁盘规格文件 | M | 部分 | PUT 成功，PUT 不存在名字被拒 | 部分，工作流相邻 |
| CA-C68 | HTTP API | DELETE /workflows/{name} | 删除工作流规格文件与索引行 | HTTP | src/cli_agent_orchestrator/api/main.py:7592-7620 | SQLite、磁盘规格文件 | S | 部分 | DELETE 后 GET 404 | 部分，工作流相邻 |
| CA-C69 | HTTP API | POST /workflows/runs/{run_id}/steps/{step_id}/output | 记录 worker 为某 step 提交的结构化输出 | HTTP | src/cli_agent_orchestrator/api/main.py:7623-7655 | SQLite | S | 部分 | POST 后 step 状态变为 done | 部分，任务产出留痕相邻 |
| CA-C70 | HTTP API | POST /workflows/plans/approve | 批准一个 plan identifier，允许其运行开始 | HTTP | src/cli_agent_orchestrator/api/main.py:7887-7960 | SQLite | M | 部分 | 批准后 GET run plan 显示 approved | 是，LoopX 决策审批核心同类 |
| CA-C71 | HTTP API | GET /workflows/runs/{run_id}/plan | 报告某次运行的 plan identifier 及其是否已批准 | HTTP | src/cli_agent_orchestrator/api/main.py:7963-8003 | SQLite | S | 部分 | curl 返回 plan_id 与 approved 布尔 | 是，LoopX 决策审批核心同类 |
| CA-C72 | HTTP API | POST /workflows/runs | 解析规格并内联跑完整个工作流，返回 WorkflowRunResult | HTTP | src/cli_agent_orchestrator/api/main.py:8100-8223 | provider CLI、SQLite | M | 部分 | 同步跑完后返回完整结果 | 部分，工作流相邻 |
| CA-C73 | HTTP API | POST /workflows/runs:submit | 异步提交工作流运行：持久化后返回 202，后台驱动执行 | HTTP | src/cli_agent_orchestrator/api/main.py:8226-8573 | provider CLI、SQLite | L | 部分 | 返回 202 与 run_id，随后轮询可见进度 | 部分，长任务异步化相邻 |
| CA-C74 | HTTP API | GET /workflows/runs/{run_id} | 查看一次运行的元数据、当前状态与各 step 投影 | HTTP | src/cli_agent_orchestrator/api/main.py:8576-8750 | SQLite | M | 部分 | curl 返回 run 状态与 step 列表 | 是，LoopX 状态持久化核心同类 |
| CA-C75 | HTTP API | GET /workflows/runs/{run_id}/steps/{step_id}/screen | 读取运行中 step 的实时屏幕纯文本（已脱敏） | HTTP | src/cli_agent_orchestrator/api/main.py:8791-8838 | 终端日志文件 | S | 可裁 | 运行中请求返回脱敏屏幕文本 | 否，LoopX 不做终端屏幕视图|
| CA-C76 | HTTP API | GET /workflows/runs/{run_id}/steps/{step_id}/transcript | 读取已完成 step 的存档 transcript（已脱敏） | HTTP | src/cli_agent_orchestrator/api/main.py:8841-8887 | 终端日志文件 | S | 部分 | 完成后请求返回 transcript 文本 | 部分，LoopX 要留存证据 |
| CA-C77 | HTTP API | GET /workflows/runs/{run_id}/events | 读取一次运行的有序事件时间线，支持批量分页或 SSE 跟随 | HTTP | src/cli_agent_orchestrator/api/main.py:9137-9255 | SQLite | M | 部分 | curl 返回按 seq 排序的事件 | 部分，事件流语义相近 |
| CA-C78 | HTTP API | GET /workflows/runs/{run_id}/compare | 按对齐的 step 比较两次运行的差异 | HTTP | src/cli_agent_orchestrator/api/main.py:9346-9441 | SQLite | M | 可裁 | 带对照 run_id 返回差异表 | 否，LoopX 暂不做运行对比|
| CA-C79 | HTTP API | GET /workflows/runs/{run_id}/diagnostics | 导出一份运行的排障包 | HTTP | src/cli_agent_orchestrator/api/main.py:9444-9567 | SQLite、磁盘 | M | 可裁 | curl 返回诊断包内容 | 否，LoopX 暂不做排障包|
| CA-C80 | HTTP API | DELETE /workflows/runs/{run_id} | 显式删除一次运行及其全部保留的诊断数据 | HTTP | src/cli_agent_orchestrator/api/main.py:9570-9631 | SQLite、磁盘 | M | 部分 | DELETE 后运行与数据均不可查 | 是，LoopX 也需要数据删除权 |
| CA-C81 | HTTP API | GET /workflows/runs/{run_id}/result | 返回完整保留的 WorkflowRunResult | HTTP | src/cli_agent_orchestrator/api/main.py:9883-9972 | SQLite | M | 部分 | curl 返回完整结果对象 | 部分，状态持久化相邻 |
| CA-C82 | HTTP API | GET /workflows/runs/{run_id}/artifacts | 列出命名了可读报告文件的运行输入 | HTTP | src/cli_agent_orchestrator/api/main.py:10037-10068 | SQLite | S | 可裁 | curl 返回可读产物列表 | 部分，产物留痕相邻 |
| CA-C83 | HTTP API | GET /workflows/runs/{run_id}/artifacts/{input_name} | 返回某次运行输入所命名报告文件的文本 | HTTP | src/cli_agent_orchestrator/api/main.py:10071-10141 | 磁盘 | M | 部分 | 请求已知 input_name 返回文件正文 | 部分，产物留痕相邻 |
| CA-C84 | HTTP API | POST /workflows/runs/{run_id}/cancel | 协作式取消一次运行中的工作流 | HTTP | src/cli_agent_orchestrator/api/main.py:10144-10213 | SQLite、provider CLI | M | 部分 | 取消后 run 状态为 cancelled | 部分，长任务取消相邻 |
| CA-C85 | HTTP API | POST /workflows/runs/{run_id}/resume | 从持久 journal 恢复崩溃或失败的运行 | HTTP | src/cli_agent_orchestrator/api/main.py:10216-10354 | SQLite、provider CLI | M | 部分 | 崩溃后 resume 续跑成功 | 是，LoopX 续跑核心同类 |
| CA-C86 | HTTP API | POST /workflows/runs/{run_id}/steps/{step_id}:replay | 重新执行已记录运行中的某一个 step 并返回实时结果 | HTTP | src/cli_agent_orchestrator/api/main.py:10357-10411 | provider CLI、SQLite | M | 可裁 | replay 返回该 step 新结果 | 否，LoopX 暂不做单步重放|
| CA-C87 | HTTP API | GET /workflows/{name}/upgrade | 预览某 YAML 工作流升级到当前格式的结果，不写盘 | HTTP | src/cli_agent_orchestrator/api/main.py:10459-10484 | YAML 解析 | S | 可裁 | curl 返回升级后规格预览 | 否，LoopX 不做格式升级|
| CA-C88 | HTTP API | POST /workflows/{name}/upgrade | 把 YAML 工作流升级到当前格式并写盘 | HTTP | src/cli_agent_orchestrator/api/main.py:10487-10531 | YAML 解析、磁盘 | S | 可裁 | 升级后 GET /workflows/{name} 返回新格式 | 否，LoopX 不做格式升级|
| CA-C89 | HTTP API | GET /graph/{provider} | 投影某 provider 的 GraphView 并返回其线上结构 | HTTP | src/cli_agent_orchestrator/api/main.py:10534-10587 | provider CLI | M | 可裁 | curl 返回节点与边 | 部分，知识图谱概念相邻 |
| CA-C90 | HTTP API | POST /graph/{provider}/export | 投影 provider 视图并通过命名 sink 导出 | HTTP | src/cli_agent_orchestrator/api/main.py:10590-10652 | provider CLI、graph sink | M | 可裁 | 导出后 sink 目录下出现文件 | 部分，LoopX 图谱导出待定 |
| CA-C91 | HTTP API | GET /handoff-results/{job_id} | 读取一次持久化的交接 step 结果 | HTTP | src/cli_agent_orchestrator/api/main.py:10655-10710 | SQLite | M | 部分 | 已知 job_id 返回交接结果 | 部分，跨 agent 交接相邻 |
| CA-C92 | HTTP API | DELETE /terminals/{terminal_id} | 删除一个终端 | HTTP | src/cli_agent_orchestrator/api/main.py:10713-10781 | tmux、SQLite | M | 部分 | DELETE 后 GET /terminals/{id} 404 | 部分，runtime 清理相邻 |
| CA-C93 | HTTP API | POST /terminals/{receiver_id}/inbox/messages | 存一条 inbox 消息，尝试投递并报告投递结果 | HTTP | src/cli_agent_orchestrator/api/main.py:10784-10928 | tmux、SQLite | M | 部分 | POST 返回 delivered 或 queued 状态 | 是，LoopX 消息投递核心同类 |
| CA-C94 | HTTP API | GET /terminals/{terminal_id}/inbox/messages | 读取某个终端的 inbox 消息 | HTTP | src/cli_agent_orchestrator/api/main.py:10942-11023 | SQLite | M | 部分 | curl 返回消息列表 | 是，LoopX 消息投递核心同类 |
| CA-C95 | HTTP API | WS /terminals/{terminal_id}/ws | 通过 tmux attach 实现的终端实时流 WebSocket | HTTP | src/cli_agent_orchestrator/api/main.py:11179-11595 | tmux、auth | L | 可裁 | 浏览器连上后持续收到终端输出帧 | 否，前端协议不属于 LoopX|
| CA-C96 | HTTP API | GET /flows | 列出全部 flow（定时流程） | HTTP | src/cli_agent_orchestrator/api/main.py:11601-11612 | SQLite | S | 部分 | curl 返回 flow 列表 | 部分，定时调度相邻 |
| CA-C97 | HTTP API | GET /flows/{name} | 按名字取一个 flow | HTTP | src/cli_agent_orchestrator/api/main.py:11615-11629 | SQLite | S | 部分 | curl 返回单个 flow | 部分，定时调度相邻 |
| CA-C98 | HTTP API | POST /flows/validate | 校验 flow 定义但不写盘 | HTTP | src/cli_agent_orchestrator/api/main.py:11632-11644 | 无 | S | 部分 | 非法定义返回校验错误 | 部分，定时调度相邻 |
| CA-C99 | HTTP API | POST /flows | 新建一个 flow | HTTP | src/cli_agent_orchestrator/api/main.py:11647-11701 | SQLite | M | 部分 | POST 返回 201 与 flow | 部分，定时调度相邻 |
| CA-C100 | HTTP API | PUT /flows/{name} | 原地更新 flow 的 schedule/profile/provider/prompt，其余 frontmatter 键保持 | HTTP | src/cli_agent_orchestrator/api/main.py:11704-11726 | SQLite | S | 部分 | PUT 后 GET 反映新字段 | 部分，定时调度相邻 |
| CA-C101 | HTTP API | DELETE /flows/{name} | 删除一个 flow | HTTP | src/cli_agent_orchestrator/api/main.py:11729-11744 | SQLite | S | 部分 | DELETE 后 GET 404 | 部分，定时调度相邻 |
| CA-C102 | HTTP API | POST /flows/{name}/enable | 启用一个 flow | HTTP | src/cli_agent_orchestrator/api/main.py:11747-11762 | SQLite | S | 部分 | 启用后 flow 出现在调度队列 | 部分，定时调度相邻 |
| CA-C103 | HTTP API | POST /flows/{name}/disable | 停用一个 flow | HTTP | src/cli_agent_orchestrator/api/main.py:11765-11780 | SQLite | S | 部分 | 停用后不再触发 | 部分，定时调度相邻 |
| CA-C104 | HTTP API | POST /flows/{name}/run | 手动触发一次 flow 执行 | HTTP | src/cli_agent_orchestrator/api/main.py:11783-11798 | provider CLI | S | 部分 | POST 后产出一条运行记录 | 部分，定时调度相邻 |
| CA-C105 | HTTP API | POST /internal/memory/store | 为远端 CAO worker 在本节点存记忆 | HTTP | src/cli_agent_orchestrator/api/main.py:11906-11936 | memory 服务 | S | 可裁 | 远端 worker 调用后本地有记忆 | 否，LoopX 单机不做跨节点 |
| CA-C106 | HTTP API | POST /internal/memory/recall | 用远端 worker 解析出的上下文在本节点回忆记忆 | HTTP | src/cli_agent_orchestrator/api/main.py:11939-11961 | memory 服务 | S | 可裁 | 返回召回的记忆条目 | 否，LoopX 单机不做跨节点 |
| CA-C107 | HTTP API | POST /internal/memory/related | 用远端 worker 解析出的上下文返回关系邻居 | HTTP | src/cli_agent_orchestrator/api/main.py:11964-12013 | memory 关系服务 | S | 可裁 | 返回关系邻居列表 | 否，LoopX 单机不做跨节点 |
| CA-C108 | HTTP API | POST /internal/memory/restore | 为远端 CAO worker 撤销一次自动 supersede | HTTP | src/cli_agent_orchestrator/api/main.py:12016-12042 | memory 服务 | S | 可裁 | 调用后被 supersede 的记忆恢复 | 否，LoopX 单机不做跨节点 |
| CA-C109 | HTTP API | POST /internal/memory/forget | 用远端 worker 解析出的上下文删除记忆 | HTTP | src/cli_agent_orchestrator/api/main.py:12045-12059 | memory 服务 | S | 可裁 | 调用后记忆消失 | 否，LoopX 单机不做跨节点 |
| CA-C110 | HTTP API | POST /internal/memory/context | 为别的节点拥有的终端构建启动记忆块 | HTTP | src/cli_agent_orchestrator/api/main.py:12062-12073 | memory 注入 | S | 可裁 | 返回可注入的上下文文本 | 否，LoopX 单机不做跨节点 |
| CA-C111 | HTTP API | GET /memory/vault/status | 返回只读且不含正文的 vault 状态投影 | HTTP | src/cli_agent_orchestrator/api/main.py:12134-12168 | vault 服务 | S | 可裁 | curl 返回状态而不含笔记内容 | 部分，记忆仓库相邻 |
| CA-C112 | HTTP API | GET /memory | 跨全部项目列出已存记忆（对应 cao memory list --all） | HTTP | src/cli_agent_orchestrator/api/main.py:12171-12205 | SQLite、memory 服务 | S | 部分 | curl 返回记忆列表 | 部分，记忆相邻 |
| CA-C113 | HTTP API | GET /memory/export | 以归档 tarball 形式流式导出某个 scope | HTTP | src/cli_agent_orchestrator/api/main.py:12208-12284 | memory archive | M | 可裁 | curl 下载 tar 归档 | 部分，记忆导出相邻 |
| CA-C114 | HTTP API | GET /memory/relationships | 列出记忆关系，默认只返回 active，可用 status 过滤 | HTTP | src/cli_agent_orchestrator/api/main.py:12327-12355 | SQLite | S | 部分 | curl 返回关系边 | 部分，关系图谱相邻 |
| CA-C115 | HTTP API | POST /memory/relationships | 创建或 upsert 一条记忆关系，服务层 fail-closed | HTTP | src/cli_agent_orchestrator/api/main.py:12358-12383 | SQLite | S | 部分 | POST 返回新关系 | 部分，关系图谱相邻 |
| CA-C116 | HTTP API | PATCH /memory/relationships/{relationship_id} | 更新一条记忆关系的字段 | HTTP | src/cli_agent_orchestrator/api/main.py:12386-12408 | SQLite | S | 部分 | PATCH 后 GET 反映新字段 | 部分，关系图谱相邻 |
| CA-C117 | HTTP API | POST /memory/relationships/{relationship_id}/promote | 把一条 proposal 关系提升为 active | HTTP | src/cli_agent_orchestrator/api/main.py:12411-12424 | SQLite | S | 部分 | promote 后关系 status 变 active | 部分，关系图谱相邻 |
| CA-C118 | HTTP API | POST /memory/relationships/{relationship_id}/reject | 拒绝一条关系，状态转 rejected | HTTP | src/cli_agent_orchestrator/api/main.py:12427-12438 | SQLite | S | 部分 | reject 后关系 status 变 rejected | 部分，关系图谱相邻 |
| CA-C119 | HTTP API | DELETE /memory/relationships/{relationship_id} | 软删除一条关系（status 转 deleted，行保留可审计） | HTTP | src/cli_agent_orchestrator/api/main.py:12441-12463 | SQLite | S | 部分 | DELETE 后行仍在但 status 为 deleted | 部分，关系图谱相邻 |
| CA-C120 | HTTP API | GET /memory/{key} | 按 key 取一条记忆，首次匹配获胜 | HTTP | src/cli_agent_orchestrator/api/main.py:12466-12500 | 记忆 wiki 文件 | S | 部分 | curl 返回该 key 的记忆 | 部分，记忆相邻 |
| CA-C121 | HTTP API | DELETE /memory/{key} | 按 key 删除一条记忆 | HTTP | src/cli_agent_orchestrator/api/main.py:12503-12545 | 记忆 wiki 文件、SQLite | S | 部分 | DELETE 后 GET 404 | 部分，记忆相邻 |
| CA-C122 | HTTP API | DELETE /memory | 清空某个 scope 下的全部记忆 | HTTP | src/cli_agent_orchestrator/api/main.py:12548-12598 | 记忆 wiki 文件、SQLite | M | 部分 | 清空后 GET /memory 返回空 | 部分，记忆相邻 |
| CA-C123 | HTTP API | POST /outcomes | 记录一次工作流 outcome（自学习信号） | HTTP | src/cli_agent_orchestrator/api/main.py:12652-12704 | SQLite | M | 部分 | POST 后 GET /outcomes 出现该条 | 是，LoopX 自学习闭环同类 |
| CA-C124 | HTTP API | POST /lessons | 把一条回顾性 lesson 写入指定 agent profile 的 scope | HTTP | src/cli_agent_orchestrator/api/main.py:12781-12899 | 记忆 wiki 文件、SQLite | M | 部分 | POST 后该 profile scope 出现 lesson | 是，LoopX 自学习闭环同类 |
| CA-C125 | HTTP API | GET /outcomes | 按最新在前列出已记录的 outcome | HTTP | src/cli_agent_orchestrator/api/main.py:12902-12920 | SQLite | S | 部分 | curl 返回 outcome 列表 | 是，LoopX 自学习闭环同类 |
| CA-C126 | HTTP API | GET /fleet/status | 只读 fleet 概览，供 Web UI 展示 | HTTP | src/cli_agent_orchestrator/api/main.py:12923-12967 | 无 | S | 可裁 | curl 返回 fleet 汇总 | 否，LoopX 无 fleet 概念 |
| CA-C127 | HTTP API | GET /fleet/workers | 只读 worker 清单，对应 cao worker list | HTTP | src/cli_agent_orchestrator/api/main.py:13000-13030 | SQLite | S | 可裁 | curl 返回 worker 列表 | 否，LoopX 无 fleet 概念 |
| CA-C128 | HTTP API | GET /fleet/workers/{worker_id} | 单个 worker 的租约与当前动作，对应 cao worker status | HTTP | src/cli_agent_orchestrator/api/main.py:13033-13101 | SQLite | M | 可裁 | curl 返回 worker 详情 | 否，LoopX 无 fleet 概念 |

## D. Provider 与模型

Provider 是「驱动一个编码 CLI 的适配器」：把 CLI 屏幕变成 CAO 状态，并负责该 CLI 的启动命令、初始化、状态判定、输入处理与退出行为（`providers/base.py` 契约）。状态枚举：`IDLE` / `PROCESSING` / `COMPLETED` / `WAITING_USER_ANSWER` / `ERROR`，外加「无信号」的 `UNKNOWN`（`services/status_monitor.py:515-519`）。`ProviderType` 里是 **13 个真实 provider + `mock_cli`（无凭据测试设施）**（`models/provider.py:4-21`）。

「验证程度」口径：**深** = `docs/feature-map/providers.md` 有专门章节 + 真实 CLI 的 e2e（`CAO_RUN_LIVE_PROVIDER_TESTS=1` / `pytest -m e2e`）；**中** = 有专门文档 + 单元/回放测试；**浅** = 只有基础事实，feature-map 明说「待补」。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-D01 | Provider 与模型 | `kiro_cli`（Kiro CLI，默认） | CAO 的默认 provider，支持 v2/v3 两套引擎与 per-launch home | CLI/Http | src/cli_agent_orchestrator/providers/kiro_cli.py:528-2218 | kiro-cli 二进制 / ~/.kiro | XL | 核心 | v3 只在白名单版本上跑；身份校验未过则拒收输入 | 部分，LoopX 也要有 runtime adapter |
| CA-D02 | Provider 与模型 | `claude_code`（Claude Code） | 支持 model/effort、resume 会话、ephemeral helper 与强制移除 14 个内建协作工具 | CLI/Http | src/cli_agent_orchestrator/providers/claude_code.py:533-2111 | claude 二进制 | XL | 核心 | 屏幕检测 + 输出抽取双通道；对话框会挡住粘贴 | 部分 |
| CA-D03 | Provider 与模型 | `codex`（Codex CLI） | 唯一 `honors_model`/`honors_effort` 恒为真的 provider，effort 用 `-c` 覆盖 | CLI/Http | src/cli_agent_orchestrator/providers/codex.py:1670-3485 | codex 二进制 | XL | 核心 | Codex 0.174+ 的边框式 composer 需被正确识别 | 部分 |
| CA-D04 | Provider 与模型 | `kimi_cli`（Kimi CLI） | 两种 CLI 方言（legacy/code）共用一个 provider id，靠 `provider_variant` 区分 | CLI/Http | src/cli_agent_orchestrator/providers/kimi_cli.py:778-3742 | kimi 二进制 | XL | 可选 | 变体未持久化时重启后 fail-closed 要求重建终端 | 部分 |
| CA-D05 | Provider 与模型 | `qwen_cli`（Qwen Code） | 每次启动可覆盖模型；审批弹窗期间拒绝编排式粘贴 | CLI/Http | src/cli_agent_orchestrator/providers/qwen_cli.py:197-770 | qwen 二进制 | L | 可选 | 屏幕检测可用 | 部分 |
| CA-D06 | Provider 与模型 | `copilot_cli`（GitHub Copilot CLI） | 仅在指定了 agent_profile 时才接受 model 覆盖 | CLI/Http | src/cli_agent_orchestrator/providers/copilot_cli.py:105-927 | copilot 二进制 | L | 可选 | 单元测试覆盖 | 部分 |
| CA-D07 | Provider 与模型 | `opencode_cli`（OpenCode CLI） | 收件箱靠轮询投递（trigger: opencode-poll） | CLI/Http | src/cli_agent_orchestrator/providers/opencode_cli.py:81-696 | opencode 二进制 | L | 可选 | 屏幕 + 直探双通道 | 部分 |
| CA-D08 | Provider 与模型 | `hermes`（Hermes） | CAO 不为它写 MCP 配置，需用户自己在 Hermes profile 里配 | CLI/Http | src/cli_agent_orchestrator/providers/hermes.py:110-347 | hermes 二进制 | M | 可裁 | 无 MCP 自动注入 | 部分 |
| CA-D09 | Provider 与模型 | `cursor_cli`（Cursor CLI） | 二进制名是 `agent`；MCP 用 `--plugin-dir` + `--approve-mcps` | CLI/Http | src/cli_agent_orchestrator/providers/cursor_cli.py:196-1159 | agent 二进制 | L | 可裁 | `installed:true` 只代表 PATH 上有同名二进制 | 部分 |
| CA-D10 | Provider 与模型 | `antigravity_cli`（Antigravity CLI） | 用 `agy --dangerously-skip-permissions`；MCP 配置写 `~/.gemini/config/mcp_config.json` | CLI/Http | src/cli_agent_orchestrator/providers/antigravity_cli.py:243-1138 | agy 二进制 | L | 可裁 | 屏幕检测可用 | 部分 |
| CA-D11 | Provider 与模型 | `omp`（Oh My Pi CLI） | 明确不支持直探（`supports_direct_status_probe=False`） | CLI/Http | src/cli_agent_orchestrator/providers/omp.py:125-542 | omp 二进制 | M | 可裁 | 屏幕检测可用 | 部分 |
| CA-D12 | Provider 与模型 | `grok_cli`（Grok Build CLI） | 私有 home 含生成的 MCP 配置，清理失败会保留条目待重试 | CLI/Http | src/cli_agent_orchestrator/providers/grok_cli.py:267-1541 | grok 二进制 | L | 可裁 | 私有 home 必须能被确定性删除 | 部分 |
| CA-D13 | Provider 与模型 | `mcode`（MiniMax Code） | 默认模型 `minimax/MiniMax-M3`；复制凭据进托管 home，清理要按路径删 | CLI/Http | src/cli_agent_orchestrator/providers/minimax_code.py:115-675 | mcode 二进制 | L | 可裁 | 屏幕 + 直探双通道 | 部分 |
| CA-D14 | Provider 与模型 | `mock_cli`（测试设施，非公开 provider） | 无凭据的假 CLI，用于 CI 与本地演练 | CLI/Http | src/cli_agent_orchestrator/providers/mock_cli.py:55-156 | 仓库内 fixture 二进制 | S | 可裁 | 仓库 checkout 外不在 PATH 上 | 否，rovider 专属适配，LoopX 不逐个接 |
| CA-D15 | Provider 与模型 | Provider 注册表与生命周期 | `ProviderManager` 按 provider id 建实例、按 terminal_id 映射、重启后按 DB 元数据重建 | Http | src/cli_agent_orchestrator/providers/manager.py:35-160 | SQLite | L | 核心 | `GET /agents/providers` 返回 name+binary+installed | 部分 |
| CA-D16 | Provider 与模型 | Provider 基类契约 | 抽象出状态检测、输出抽取、粘贴/提交节奏、错误信息、清理 | Http | src/cli_agent_orchestrator/providers/base.py:88-470 | 无 | L | 核心 | 各 provider 行为差异都能在基类挂载点覆盖 | 部分 |
| CA-D17 | Provider 与模型 | 模型档位（model tiers） | 三档 `small`/`medium`/`large`，按 provider 映射到具体模型 | CLI/Http | src/cli_agent_orchestrator/services/model_tiers.py:12-46 | 无 | S | 可选 | 非法模型名被拒 | 部分 |
| CA-D18 | Provider 与模型 | Kiro 能力与版本准入 | v3 只在已测版本上运行；未验证版本需 `kiro.v3_allow_unverified_versions` | CLI/Http | src/cli_agent_orchestrator/providers/kiro_v3_schema.py:259-461 | kiro-cli | L | 可裁 | 非默认 `KIRO_HOME` / `CAO_AGENTS_DIR` 直接拒绝 v3 | 否，rovider 专属适配，LoopX 不逐个接 |
| CA-D19 | Provider 与模型 | Kiro 身份与启动 home | 每次启动构建独立 home；agent 身份校验通过才允许输入 | Http | src/cli_agent_orchestrator/providers/kiro_launch_home.py:117-1121 | 文件系统 | XL | 可裁 | `identity_verified` 字段可查 | 否，rovider 专属适配，LoopX 不逐个接 |
| CA-D20 | Provider 与模型 | 工具权限映射 | 把 CAO 的 `role`/`allowedTools` 语义翻译成各 provider 的真实开关 | Http | src/cli_agent_orchestrator/utils/tool_mapping.py:1-260 | 各 provider CLI | L | 核心 | 不同 provider 的落地方式可查 | 部分 |
| CA-D21 | Provider 与模型 | MCP 配置投递 | 每个 provider 用自己的方式把 cao-mcp-server 注入 CLI 配置 | Http | src/cli_agent_orchestrator/utils/mcp_resolution.py:1-300 | 各 provider CLI | L | 核心 | provider 能看到 `cao-mcp-server` | 部分 |

## E. 终端后端

终端后端抽象了「agent 终端到底跑在哪、怎么交互」。契约在 `backends/base.py`（`TerminalBackend` 抽象类，596 行），由 `backends/factory.py` 在启动时按配置选一个，`backends/registry.py` 提供全局单例 `get_backend()` / `set_backend()` / `peek_backend()`。

**优先级**（`backends/factory.py:3-4`、`services/config_service.py:230-233`）：`cao-server --terminal <name>` > `CAO_TERMINAL_BACKEND` 环境变量 > `settings.json` 的 `terminal.backend` > 默认 `tmux`。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-E01 | 终端后端 | `TerminalBackend` 抽象契约 | 统一会话/窗口/按键/历史/工作目录/attach 等 20+ 操作 | Http | src/cli_agent_orchestrator/backends/base.py:88-596 | 无 | L | 核心 | 三种后端都能通过同一组契约测试 | 否，后端是终端细节 |
| CA-E02 | 终端后端 | `BackendFactory` 选择逻辑 | 读配置选后端；未知值抛 `ConfigurationError` | Http | src/cli_agent_orchestrator/backends/factory.py:23-108 | 无 | M | 核心 | 非法 backend 名报错并列出合法值 | 否，端后端细节，不在 LoopX 范围 |
| CA-E03 | 终端后端 | 后端注册表（全局单例） | `get_backend()` 懒初始化；`peek_backend()` 不触发创建 | Http | src/cli_agent_orchestrator/backends/registry.py:14-38 | 无 | S | 核心 | `peek_backend` 不会建后端 | 否，端后端细节，不在 LoopX 范围 |
| CA-E04 | 终端后端 | tmux 后端（默认、稳定） | 用 tmux 承载所有终端；状态靠读 pane 输出做模式匹配，收件箱靠 watchdog 轮询 | Http | src/cli_agent_orchestrator/backends/tmux_backend.py:1-291 | tmux ≥3.3 | M | 核心 | 唯一默认可用后端 | 否，端后端细节，不在 LoopX 范围 |
| CA-E05 | 终端后端 | tmux spawn 模式 | `window`（每个终端一个 window，默认）或 `pane`（塞进同一 window 的 pane） | Http | src/cli_agent_orchestrator/backends/tmux_backend.py:33-67 | tmux | S | 可选 | `terminal.spawn_mode` 两种都能跑 | 否，端后端细节，不在 LoopX 范围 |
| CA-E06 | 终端后端 | tmux pane 布局 | `tiled`（默认，容纳最多）/ `even-vertical` / `even-horizontal` / `none` | Http | src/cli_agent_orchestrator/clients/tmux.py:65-78 | tmux | S | 可选 | 四种布局都能落地 | 否，端后端细节，不在 LoopX 范围 |
| CA-E07 | 终端后端 | tmux 客户端 | libtmux ≥0.53.1 解析会话/窗口/面板；处理 tmux ≥3.7 的 `vis(3)` 粘贴净化 | Http | src/cli_agent_orchestrator/clients/tmux.py:1-2100 | tmux / libtmux | XL | 核心 | 粘贴内容不被 tmux 转义破坏 | 否，端后端细节，不在 LoopX 范围 |
| CA-E08 | 终端后端 | herdr 后端（实验性） | CAO 会话 = herdr workspace、终端 = tab；状态经 Unix socket 上报，收件箱事件驱动 | Http | src/cli_agent_orchestrator/backends/herdr_backend.py:187-1402 | herdr / herdr-core | XL | 可裁 | 日志里能看到 `trigger: herdr-event` | 否，端后端细节，不在 LoopX 范围 |
| CA-E09 | 终端后端 | herdr 收件箱服务 | 事件驱动投递（herdr-event / herdr-settle / settled-sweep / reconcile-sweep） | Http | src/cli_agent_orchestrator/services/herdr_inbox_service.py:1-900 | herdr | L | 可裁 | 四种 trigger 都可观测 | 否，端后端细节，不在 LoopX 范围 |
| CA-E10 | 终端后端 | herdr inbox 注册表 | 记录哪个 herdr session/tab 对应哪个 CAO 终端 | Http | src/cli_agent_orchestrator/services/herdr_inbox_registry.py:1-400 | herdr | M | 可裁 | 注册与注销成对 | 否，端后端细节，不在 LoopX 范围 |
| CA-E11 | 终端后端 | herdr-app 后端（实验性） | 终端跑在 herdr-core（`hc`）session 里，Herdr 桌面 App 可直接显示 | Http | src/cli_agent_orchestrator/backends/herdr_app_backend.py:133-821 | herdr-core 0.1.22+ | L | 可裁 | `hc ls` 能看到 CAO session | 否，端后端细节，不在 LoopX 范围 |
| CA-E12 | 终端后端 | herdr-app 布局同步 | CAO 写 app 布局、重命名 tab、维护创建顺序 | Http | src/cli_agent_orchestrator/backends/herdr_app_backend.py:354-474 | herdr-core | M | 可裁 | 布局名与 CAO session 一致 | 否，端后端细节，不在 LoopX 范围 |
| CA-E13 | 终端后端 | herdr-app session 保护 | `terminal.herdr_app_session` 不允许是 `default`，否则启动即拒绝 | Http | src/cli_agent_orchestrator/backends/factory.py:88-101 | 无 | S | 可裁 | 配成 default 时给出明确报错 | 否，端后端细节，不在 LoopX 范围 |
| CA-E14 | 终端后端 | herdr Web 视图 | 通过 Unix socket 读屏幕、聚焦 tab、注入输入的 Web 视图辅助层 | Http | src/cli_agent_orchestrator/backends/herdr_web_view.py:101-688 | herdr | L | 可裁 | 屏幕能正确渲染 | 否，端后端细节，不在 LoopX 范围 |
| CA-E15 | 终端后端 | 后端配置键 | `terminal.backend` / `terminal.spawn_mode` / `terminal.pane_window` / `terminal.pane_layout` / `terminal.herdr_session` / `terminal.herdr_app_session` / `terminal.herdr_auto_start` | CLI/Http | src/cli_agent_orchestrator/backends/factory.py:47-101 | 无 | M | 核心 | `cao config set` 生效 | 部分 |

## F. 工作流引擎

工作流有**两个作者层**：**Python 脚本层**（主力，完整能力，跑在脚本子进程里，通过 `cao_workflow` 这个 shim 驱动）和 **YAML 声明层**（简单，但控制流受限）。CLI 与 MCP 的编写工具**只写 Python spec**，不发 `tier`；只有 Web UI 与 HTTP 的 `tier: "yaml"` 才会产生 YAML（`docs/workflows.md:8-28`）。

**YAML 的关键事实**：`parallel` / `pipeline` / `loop` 三种 mode **仅校验不执行**——它们校验时是 `pass_reserved`，运行时被 `NotBuiltYetError` 拒绝（`models/workflow.py:90-112` 的 `TIER_REGISTRY`、`services/workflow_service.py:2096-2145` 的 reserved seams）。只有 `sequential` 可执行。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-F01 | 工作流引擎 | `cao_workflow.step()` | 跑一个 agent step，并**强制声明** recovery 策略（idempotent/reconcile/manual） | MCP/CLI | src/cao_workflow/__init__.py:148-205 | cao-server | M | 核心 | 漏传 recovery 直接 TypeError；非法值本地就拒 | 部分 |
| CA-F02 | 工作流引擎 | `cao_workflow.run_step()` | 同上但**不能**声明 recovery；服务端读为 UNDECLARED | MCP/CLI | src/cao_workflow/__init__.py:208-274 | cao-server | M | 核心 | 请求体里没有 `recovery` 键 | 部分 |
| CA-F03 | 工作流引擎 | `StepHandle.replayed` | 诚实报告服务端是「执行了」还是「重放了存量结果」 | MCP/CLI | src/cao_workflow/__init__.py:100-140 | cao-server | S | 核心 | 重放时 terminal_id 指向已不存在的终端 | 部分 |
| CA-F04 | 工作流引擎 | `cao_workflow.emit_output()` | 打印 run 级 `CAO_WORKFLOW_OUTPUT:` 哨兵行 | CLI | src/cao_workflow/__init__.py:277-284 | 无 | S | 核心 | 输出行可被解析 | 部分 |
| CA-F05 | 工作流引擎 | `cao_workflow.get_inputs()` | 在脚本里读取声明过的 run 输入 | CLI | src/cao_workflow/_inputs.py:1-37 | 环境变量 | S | 核心 | 输入类型被强校验 | 部分 |
| CA-F06 | 工作流引擎 | Shim 异常体系 | `ShimError` / `ShimIdentityError` / `ShimTransportError` / `ShimHTTPError` | CLI | src/cao_workflow/exceptions.py:1-67 | 无 | S | 核心 | 四类错误可区分 | 部分 |
| CA-F07 | 工作流引擎 | Shim 身份栅栏 | 从环境读 run id / generation，缺失即拒；拒绝 `reuse_terminal_id` | CLI | src/cao_workflow/_identity.py:1-51 | 无 | S | 核心 | 缺身份变量抛 ShimIdentityError | 部分 |
| CA-F08 | 工作流引擎 | YAML spec 模型与语法校验 | 一次聚合所有结构/命名/上限/schema 违规后统一抛错 | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:336-470 | 无 | L | 可选 | 错误集合稳定排序、纯函数 | 部分 |
| CA-F09 | 工作流引擎 | YAML `mode: sequential` | **可执行**的固定序列模式 | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:349 | cao-server | S | 可选 | 顺序执行结果正确 | 部分 |
| CA-F10 | 工作流引擎 | YAML `mode: parallel` | **仅校验不执行**（reserved，运行即 `NotBuiltYetError`） | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:100-102 | 无 | S | 可裁 | 校验通过但运行被拒 | 否，AML reserved 构造，LoopX 不做 |
| CA-F11 | 工作流引擎 | YAML `mode: pipeline` | **仅校验不执行**（reserved） | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:101 | 无 | S | 可裁 | 同上 | 否，AML reserved 构造，LoopX 不做 |
| CA-F12 | 工作流引擎 | YAML `mode: loop` | **仅校验不执行**（reserved） | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:102 | 无 | S | 可裁 | 同上 | 否，AML reserved 构造，LoopX 不做 |
| CA-F13 | 工作流引擎 | YAML step 字段 `when` | 与前一步输出做一次比较决定该步是否跑（可执行） | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:286-292 | 无 | S | 可选 | 条件假→跳过该步 | 部分 |
| CA-F14 | 工作流引擎 | YAML step 字段 `next` | 分支：跳到下一个 step id、或按 `when`/`else` 案例列表分支、或结束 run | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:259-267 | 无 | S | 可选 | 分支目标必须是靠后的 step | 部分 |
| CA-F15 | 工作流引擎 | YAML step 字段 `until`/`max_iterations`/`on_stall`/`on_no_progress` | 四个 loop 字段：结构上校验通过，但运行被拒 | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:293-296 | 无 | S | 可裁 | 四个字段必须同时给全（BR-4） | 否，AML reserved 构造，LoopX 不做 |
| CA-F16 | 工作流引擎 | YAML step `call: handoff` | 唯一被引擎真正执行的调用类型 | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:314-316 | provider CLI | S | 可选 | handoff 真的执行 | 部分 |
| CA-F17 | 工作流引擎 | YAML step `call: assign`/`send_message` | reserved：能校验，运行前被拒 | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:314-316 | 无 | S | 可裁 | run 尚未落库就被拒 | 否，AML reserved 构造，LoopX 不做 |
| CA-F18 | 工作流引擎 | YAML step `on_failure`/`retries` | 失败策略（halt/continue）+ 额外重试预算（0..上限） | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:297-313 | 无 | S | 可选 | 重试次数可配 | 部分 |
| CA-F19 | 工作流引擎 | YAML step `params` | 追加到 step prompt 末尾的字面参数（按声明顺序） | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:317-320 | 无 | S | 可选 | 参数数量/长度有上限 | 部分 |
| CA-F20 | 工作流引擎 | YAML step `output_schema` | step 输出的 JSON Schema 校验 | HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:285 | 无 | S | 可选 | 深度上限生效 | 部分 |
| CA-F21 | 工作流引擎 | YAML spec 版本与升级 | 格式版本 v2；旧版本用 `cao workflow upgrade` 迁移 | CLI/HTTP/UI | src/cli_agent_orchestrator/models/workflow.py:198-214 | 无 | M | 可选 | 旧版 run 快照在内存里升级后可续跑 | 部分 |
| CA-F22 | 工作流引擎 | spec 存储与受控写入 | 写路径做路径包含校验、同 stem 跨层冲突拒绝、原子写 | CLI/HTTP | src/cli_agent_orchestrator/services/workflow_spec_service.py:177-580 | 文件系统 | L | 可选 | 越界路径被拒 | 部分 |
| CA-F23 | 工作流引擎 | spec 索引 | 从磁盘重建索引；每文件一行 | CLI/HTTP | src/cli_agent_orchestrator/services/workflow_spec_service.py:760-935 | SQLite | L | 可选 | 索引可重建 | 部分 |
| CA-F24 | 工作流引擎 | 运行时引擎 | 顺序执行、step prompt 构造、输入替换（两种引用形状） | Http | src/cli_agent_orchestrator/services/workflow_service.py:1700-2100 | cao-server | XL | 部分 | 端到端跑通一个 spec | 部分 |
| CA-F25 | 工作流引擎 | 持久 journal | run 是执行真相源：run / step / event / seq 四张表 | Http | src/cli_agent_orchestrator/services/workflow_journal.py:1-1900 | SQLite | XL | 部分 | 重启后能读回 run 状态 | 是，LoopX 也要持久事件流 |
| CA-F26 | 工作流引擎 | 审批门（plan approval） | run 先算 plan id，未批准则 403 带 plan_id；人工批准后才可跑 | CLI/HTTP/MCP | src/cli_agent_orchestrator/services/approval_gate.py:1-600 | SQLite | L | 核心 | 未批准被拒、批准后放行 | 是，人工审批点 |
| CA-F27 | 工作流引擎 | 续跑（resume） | 从 journal 恢复崩溃/失败的 run，按 step 决定 rerun/skip | CLI/MCP | src/cli_agent_orchestrator/services/workflow_service.py:1-800 | SQLite | XL | 核心 | 恢复后从中断点继续 | 部分 |
| CA-F28 | 工作流引擎 | 重放（replay） | 按 step 指纹命中存量结果时不重新执行；指纹缺失即停 | CLI/HTTP | src/cli_agent_orchestrator/services/workflow_service.py:344-435 | SQLite | L | 核心 | 命中时 `replayed=True` | 部分 |
| CA-F29 | 工作流引擎 | 事件流（journal events） | 每 run 的 seq 递增事件，支持按 `after_seq` 精确续读去重 | CLI/MCP/HTTP | src/cli_agent_orchestrator/services/workflow_journal.py:189-260 | SQLite | L | 核心 | 续读无重复无缺口 | 部分 |
| CA-F30 | 工作流引擎 | 保留期清理 | 定期清理旧的 run / journal 记录 | Http | src/cli_agent_orchestrator/services/workflow_retention.py:1-309 | SQLite | M | 可选 | 过期记录被删 | 部分 |
| CA-F31 | 工作流引擎 | run 步骤视图 | 把 journal 行投影成可读的单步视图 | Http | src/cli_agent_orchestrator/services/workflow_step_view.py:1-269 | SQLite | M | 可选 | 视图字段稳定 | 部分 |
| CA-F32 | 工作流引擎 | 执行清单冻结 | 运行时冻结 spec 与输入的快照，保证可复现 | Http | src/cli_agent_orchestrator/services/manifest_freeze.py:1-400 | SQLite | M | 可选 | 冻结后文件改动不影响本次 run | 部分 |
| CA-F33 | 工作流引擎 | 执行清单 | 记录一次 run 实际执行了什么（供审计/对比） | Http | src/cli_agent_orchestrator/services/execution_manifest.py:1-400 | SQLite | M | 可选 | 清单可导出 | 部分 |
| CA-F34 | 工作流引擎 | 脚本层订阅与回调 | 脚本 spawn 的 worker 完成后回调 supervisor | Http | src/cli_agent_orchestrator/services/delegation_callback_service.py:1-400 | provider CLI | M | 可选 | 回调能到达 | 部分 |

## G. 记忆系统

记忆系统是 CAO 里体量最大的子系统（`services/memory_*.py` + `services/memory_archive/` + `services/vault/` + `graph/` 合计约 1.9 万行）。它有两个耦合的存储：**Markdown wiki 文件**（正文，content store）与 **SQLite `memory_metadata` 表**（元数据/索引，source of truth）。`memory_store` 同时写两边，`memory_recall` 同时读两边（`docs/memory.md:33-75`）。

**5 个 scope**（`models/memory.py:93-101`）：`global`（跨项目，无 scope_id）、`project`（默认，scope_id = cwd 哈希/覆盖）、`session`（存放在 global 容器下、按 session_name 分层）、`agent`（存放在 global 容器下、按 agent_profile 分层）、`federated`（机器级共享层，无 scope_id）。**4 个 type**（只是分类标签，不影响落盘位置）：`project`/`user`/`feedback`/`reference`。

**标签体系**：`tags` 是逗号分隔的自由文本串（`models/memory.py:134`），随文件与 SQLite 行一起存；没有强制的标签分类枚举——类别语义靠 type 与 scope 承载。

**检索排序**：三因子复合分 `score = 0.50×BM25 + 0.30×recency + 0.20×usage`，各因子截断到 `[0,1]`；recency 半衰期 30 天，usage 用 `log1p` 在 `access_count=100` 处饱和；召回后再按 scope 优先级做稳定排序（session > project > global > agent > federated）（`services/memory_scoring.py:1-191`）。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-G01 | 记忆系统 | 5 个 scope | global / project / session / agent / federated，决定存储位置与可见性 | CLI/MCP/HTTP | src/cli_agent_orchestrator/models/memory.py:93-101 | 文件系统 | S | 核心 | 每个 scope 的目录布局符合约定 | 部分，LoopX 也要分作用域 |
| CA-G02 | 记忆系统 | 4 个 memory type | project / user / feedback / reference，仅分类不影响落盘 | CLI/MCP/HTTP | src/cli_agent_orchestrator/models/memory.py:103-110 | 无 | S | 核心 | type 与 scope 正交 | 部分 |
| CA-G03 | 记忆系统 | 标签体系 | 逗号分隔的自由文本标签，随正文与索引一起存 | CLI/MCP | src/cli_agent_orchestrator/models/memory.py:134 | SQLite | S | 可选 | 标签可检索/可展示 | 部分 |
| CA-G04 | 记忆系统 | `MemoryService` 核心服务 | 6.4k 行主服务：存取、scope 解析、索引、注入、导入导出 | Http | src/cli_agent_orchestrator/services/memory_service.py:1-6401 | SQLite / 文件系统 | XL | 部分 | 单元测试全绿 | 部分 |
| CA-G05 | 记忆系统 | scope 与 scope_id 解析 | project id 优先级：`CAO_PROJECT_ID`/settings → git remote → `sha256(realpath(cwd))[:12]` | Http | src/cli_agent_orchestrator/services/memory_service.py:688-816 | git | M | 核心 | 目录改名后仍可召回 | 部分 |
| CA-G06 | 记忆系统 | 跨 scope 写入授权表 | `SCOPE_RANK`：session 只能写自己；project/agent 同级互不可写；federated 几乎人人可写 | Http | src/cli_agent_orchestrator/services/memory_scoring.py:57-77 | 无 | S | 核心 | 越权写入被拒 | 部分 |
| CA-G07 | 记忆系统 | 三因子复合评分 | `0.50×BM25 + 0.30×recency + 0.20×usage`，全因子截断 `[0,1]` | Http | src/cli_agent_orchestrator/services/memory_scoring.py:74-110 | 无 | M | 核心 | 权重冻结、结果有界 | 部分 |
| CA-G08 | 记忆系统 | BM25 归一化 | 批内最大值归一，退化语料全部塌成 0 | Http | src/cli_agent_orchestrator/services/memory_scoring.py:112-140 | 无 | S | 核心 | 归一化不泄漏原始分（不落实例字段） | 部分 |
| CA-G09 | 记忆系统 | 召回排序模式 | `score` / `recency` / `usage` / `relevance` 四种，非法值直接报错不静默回退 | CLI/MCP | src/cli_agent_orchestrator/services/memory_scoring.py:35-42 | 无 | S | 核心 | 非法排序值抛错 | 部分 |
| CA-G10 | 记忆系统 | scope 优先级稳定排序 | 分完再按 scope 优先级做稳定排序，保证同分结果确定 | Http | src/cli_agent_orchestrator/services/memory_scoring.py:49-56 | 无 | S | 核心 | 排序可复现 | 部分 |
| CA-G11 | 记忆系统 | `memory_store` MCP 工具 | 写一条记忆（wiki 文件 + SQLite upsert 双写） | MCP | src/cli_agent_orchestrator/mcp_server/server.py:1923-2018 | SQLite / 文件系统 | M | 部分 | 双写都成功 | 部分 |
| CA-G12 | 记忆系统 | `memory_recall` MCP 工具 | 查询 + scope/type 过滤 + 多排序 + 可带相关记忆 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2022-2114 | SQLite / 文件系统 | M | 部分 | 结果排序正确 | 部分 |
| CA-G13 | 记忆系统 | `memory_related` MCP 工具 | 返回无正文的关系边与邻居提示 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2118-2171 | SQLite | M | 部分 | 方向/类型过滤生效 | 部分 |
| CA-G14 | 记忆系统 | `memory_forget` MCP 工具 | 按 key + scope 删除记忆 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:2238-2288 | SQLite / 文件系统 | M | 部分 | 删除后不可召回 | 部分 |
| CA-G15 | 记忆系统 | 自动注入 | 终端首条消息前插入 `<cao-memory>` 上下文块 | Http | src/cli_agent_orchestrator/services/memory_service.py:5743-5764 | 无 | M | 部分 | 注入块出现在首条消息前 | 部分 |
| CA-G16 | 记忆系统 | 精选记忆上下文 | 「curated memory」注入路径（`--memory` 启动的 memory_manager 终端用） | Http | src/cli_agent_orchestrator/services/memory_service.py:6226-6327 | 无 | M | 可选 | 与普通注入可区分 | 部分 |
| CA-G17 | 记忆系统 | 注入资格判定 | 哪些记忆有资格被注入（来源/新鲜度/标记） | Http | src/cli_agent_orchestrator/services/memory_eligibility.py:1-261 | 无 | M | 可选 | 资格规则可测 | 部分 |
| CA-G18 | 记忆系统 | `cao memory lint` 检测器 | 四类检测：`orphan_page` / `contradiction` / `stale_claim` / `poison_frequency` | CLI | src/cli_agent_orchestrator/services/memory_service.py:1-6401 | 文件系统 | L | 可选 | 每类都能被触发 | 部分 |
| CA-G19 | 记忆系统 | `cao memory heal` 修复器 | 把 lint 发现转成修复；默认 dry-run，`--apply` 才改 | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1060-1219 | 文件系统 / LLM | L | 可选 | `--aggressive` 才开破坏性修复 | 部分 |
| CA-G20 | 记忆系统 | `cao memory compact` 压缩 | 用 LLM 编译器重写 topic；默认 scope=global | CLI | src/cli_agent_orchestrator/cli/commands/memory.py:1011-1059 | LLM provider | M | 可选 | 压缩后 token 估计下降 | 部分 |
| CA-G21 | 记忆系统 | 记忆协调（reconcile） | 把 topic 文件重新协调进 SQLite 与 index.md | CLI/HTTP | src/cli_agent_orchestrator/services/memory_reconciliation.py:1-1939 | SQLite / 文件系统 | XL | 可选 | 协调后索引与文件一致 | 部分 |
| CA-G22 | 记忆系统 | 归档导出（OKF） | `memory export` 把 scope 打成归档包，可脱敏/含历史 | CLI | src/cli_agent_orchestrator/services/memory_archive/okf.py:1-889 | 文件系统 | L | 可选 | 私有 scope 需显式开关 | 部分 |
| CA-G23 | 记忆系统 | 归档导入 | `memory import` 支持 skip/replace/merge 冲突策略与 dry-run | CLI | src/cli_agent_orchestrator/services/memory_archive/okf.py:1-889 | 文件系统 | L | 可选 | 冲突策略生效 | 部分 |
| CA-G24 | 记忆系统 | vault 绑定与围栏 | vault 的 scope 绑定、只读/可写边界与围栏规则 | Http | src/cli_agent_orchestrator/services/vault/binding.py:1-348 | 文件系统 | M | 可选 | 越界读写被拒 | 部分 |
| CA-G25 | 记忆系统 | vault 解析与读 | 解析 Obsidian 风格笔记（frontmatter、链接、supported markdown 边界） | Http | src/cli_agent_orchestrator/services/vault/parser.py:1-309 | 文件系统 | M | 可选 | 边界行为符合 ADR | 部分 |
| CA-G26 | 记忆系统 | vault 凭据扫描 | 只读扫描凭据形状片段，出指纹；不落盘 | CLI | src/cli_agent_orchestrator/services/vault/scan.py:1-708 | 文件系统 | L | 可选 | 指纹是 SHA-256 | 部分 |
| CA-G27 | 记忆系统 | vault 派生状态协调 | 把扫描结果协调成派生状态（可重建） | CLI | src/cli_agent_orchestrator/services/vault/reconcile.py:1-1980 | 文件系统 / SQLite | XL | 可选 | 重建后派生状态一致 | 部分 |
| CA-G28 | 记忆系统 | vault 写入与锁 | 托管笔记写入与 vault 级写锁 | Http | src/cli_agent_orchestrator/services/vault/writer.py:1-535 | 文件系统 | M | 可选 | 并发写被串行化 | 部分 |
| CA-G29 | 记忆系统 | vault 迁移 | 把 native memory 迁成 vault 托管笔记，带回执与排除表 | CLI | src/cli_agent_orchestrator/services/vault/migrate.py:1-497 | 文件系统 / SQLite | M | 可选 | 回执可回滚 | 部分 |
| CA-G30 | 记忆系统 | vault 状态与配置 | 状态展示、配置告警、fence 与 identity 校验 | CLI | src/cli_agent_orchestrator/services/vault/status.py:1-272 | 文件系统 | M | 可选 | 告警可见 | 部分 |
| CA-G31 | 记忆系统 | 记忆关系图谱（边） | 关系边表：`relates_to` / `contradiction` / `supersedes`，状态含 active/proposal | Http | src/cli_agent_orchestrator/services/memory_relationship_service.py:1-1466 | SQLite | XL | 可选 | proposal→active 流程闭环 | 部分 |
| CA-G32 | 记忆系统 | 内容链接解析 | 同 scope 内解析 `[[wiki-link]]` 形成内容链接（需显式开启） | Http | src/cli_agent_orchestrator/services/memory_content_links.py:1-115 | 无 | S | 可选 | 默认关闭 | 部分 |
| CA-G33 | 记忆系统 | 知识图谱投影 | 把记忆投影成 Node/Edge 图：孤儿页成节点，ACTIVE 关系成边，矛盾边单独类型 | Http | src/cli_agent_orchestrator/graph/providers/memory.py:84-360 | SQLite | L | 部分 | 节点/边数量与来源一致 | 部分 |
| CA-G34 | 记忆系统 | 图谱契约模型 | `Node` / `Edge` / `GraphView` / `NodeStatus` / `EdgeType`，端点一致性校验 | Http | src/cli_agent_orchestrator/graph/models.py:18-102 | 无 | S | 部分 | 非法边被拒 | 部分 |
| CA-G35 | 记忆系统 | 图谱 provider/sink 注册表 | 可插拔的 GraphProvider 与 GraphSink（默认带 memory provider 与 stub） | Http | src/cli_agent_orchestrator/graph/providers/base.py:14-56 | 无 | S | 部分 | 可注册新 provider | 部分 |
| CA-G36 | 记忆系统 | 图谱缓存 | 带锁的 `GraphView` 缓存，支持失效与清扫 | Http | src/cli_agent_orchestrator/graph/cache.py:61-212 | 无 | M | 可选 | 失效后重建 | 部分 |
| CA-G37 | 记忆系统 | 图谱导出 sink | 导出到 Obsidian 等外部目标 | Http | src/cli_agent_orchestrator/graph/sinks/obsidian.py:1-200 | 文件系统 | M | 可选 | 导出文件结构正确 | 部分 |
| CA-G38 | 记忆系统 | Web 图谱视图 | 前端图谱页 + MCP App 的 `render_graph_view` | UI/MCP | web/src/components/MemoryGraphView.tsx:1-400 | npm / React | L | 可裁 | 图能渲染与交互 | 部分 |
| CA-G39 | 记忆系统 | 记忆审计日志 | lint/heal/compact 的动作写进每日审计日志 | Http | src/cli_agent_orchestrator/services/audit_log.py:60-70 | 文件系统 | S | 可选 | 事件类型齐全 | 部分 |

## H. UI 前端

CAO 有四套前端：打包进 `cao-server` 的 **React Web UI**、独立的 **Rust TUI**、**AG-UI** 事件流（两个平面）、以及在 MCP 宿主里渲染的 **MCP Apps**。Web UI 的构建产物随 Python 包分发，普通安装不需要前端工具链。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-H01 | UI 前端 | React Web UI 骨架 | Vite + React + Tailwind；hash 路由（`#/flows`、`#/agent/<id>`） | UI | web/src/App.tsx:1-200 | npm / React | L | 可裁 | 刷新/后退回到同一屏 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H02 | UI 前端 | Web UI 页签 | 9 个页签：home / profiles / agents / flows / settings / memory / workflows / plugins / workspace | UI | web/src/router.ts:10-40 | React | M | 可裁 | 9 个页签均可切换 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H03 | UI 前端 | Home 仪表盘 | 启动器 + 健康卡 + fleet 状态卡 | UI | web/src/components/DashboardHome.tsx:1-300 | React | M | 可裁 | 卡片数据来自后端 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H04 | UI 前端 | Agents 面板 | 终端列表、状态徽章、输出查看器 | UI | web/src/components/AgentPanel.tsx:1-400 | React / xterm | L | 可裁 | 终端状态实时更新 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H05 | UI 前端 | 终端 xterm 视图 | xterm.js 挂载 + 文本工具 | UI | web/src/components/terminal/xtermSession.ts:1-400 | npm xterm | M | 可裁 | 能输入与回显 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H06 | UI 前端 | Profiles 面板 + 编辑器 | profile 列表、创建/编辑弹窗、参数编辑器 | UI | web/src/components/ProfilesPanel.tsx:1-400 | React | M | 可裁 | 能改 profile 并保存 | 部分 |
| CA-H07 | UI 前端 | Memory 面板 + 图谱 | 记忆浏览、导出、图谱视图 | UI | web/src/components/MemoryPanel.tsx:1-400 | React | L | 可裁 | 图谱可交互 | 部分 |
| CA-H08 | UI 前端 | Workflows 面板 | 工作流库、构建器、run 详情、时间线、步骤控制台 | UI | web/src/components/workflow/*.tsx（40+ 文件） | React | XL | 可裁 | 能建 spec、看 run 流 | 部分 |
| CA-H09 | UI 前端 | Flows 面板 | 定时 flow 管理 | UI | web/src/components/FlowsPanel.tsx:1-300 | React | M | 可裁 | flow 能启停 | 部分 |
| CA-H10 | UI 前端 | Settings 面板 | 统一设置读写 | UI | web/src/components/SettingsPanel.tsx:1-400 | React | M | 可裁 | 设置落盘 | 部分 |
| CA-H11 | UI 前端 | Plugins 面板 | Agent Plugin 面板（构建开关控制，默认隐藏） | UI | web/src/components/PluginsPanel.tsx:1-300 | React | M | 可裁 | 开关关闭时不显示页签 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H12 | UI 前端 | Workspace 面板 | 工作区视图 | UI | web/src/components/WorkspacePanel.tsx:1-300 | React | M | 可裁 | 渲染正常 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H13 | UI 前端 | 移动端界面 | 手机版 agent 详情、最新输出、消息栏（含快捷回复） | UI | web/src/components/mobile/AgentDetail.tsx:1-300 | React | M | 可裁 | 快捷回复按 `status_generation` 绑定 | 部分 |
| CA-H14 | UI 前端 | Inbox 面板 | 收件箱消息查看 | UI | web/src/components/InboxPanel.tsx:1-300 | React | M | 可裁 | 消息可见 | 部分 |
| CA-H15 | UI 前端 | Fleet 状态面板 | fleet/worker 概览 | UI | web/src/components/FleetStatusCard.tsx:1-200 | React | S | 可裁 | 数据来自 broker | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H16 | UI 前端 | Web UI 前端测试 | Vitest 组件/集成测试 + Playwright e2e | UI | web/src/test/（15+ 文件）、web/e2e/ | npm | M | 可裁 | `npm test` 全绿 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H17 | UI 前端 | Rust TUI `cao-tui` | 27.5k 行 Rust 终端 UI：引导式启动流程 + 结果面板 + handoff | UI/CLI | tui/src/（12 文件）、tui/src/main.rs:1-438 | Rust / cargo | XL | 可裁 | `cao tui` 能连上本地 server | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H18 | UI 前端 | TUI 引导流程 | 三步引导（`--agents` → `--provider` → `--session*`），带字段校验与运行阻断原因 | UI | tui/src/guided_flow.rs:125-960 | Rust | XL | 可裁 | 缺必填字段时 `blocked_reason` 可见 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H19 | UI 前端 | TUI 主题与渲染 | 8.4k 行渲染器 + 主题（颜色字面量只允许在 theme.rs） | UI | tui/src/renderer.rs:1-8397、tui/src/theme.rs:1-608 | Rust | XL | 可裁 | `no_colour_literal_outside_theme` 测试通过 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H20 | UI 前端 | TUI 后端契约守卫 | 测试禁止 TUI 直接调后端 attach API，只走 HTTP | UI | tui/tests/no_backend_attach_call.rs:1-716 | Rust | M | 可裁 | 契约测试通过 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H21 | UI 前端 | AG-UI ambient 平面 | `GET/POST /agui/v1/stream`：一条 AG-UI 1.0 run 讲述整个 fleet | Http | src/cli_agent_orchestrator/api/main.py:2793,3121 | SSE | L | 可裁 | `RUN_STARTED`→`STATE_SNAPSHOT`→`RUN_FINISHED` | 部分 |
| CA-H22 | UI 前端 | AG-UI run 平面 | `POST /agui/v1/run`：stock AG-UI 线格式 + interrupt/resume 生命周期 | Http | src/cli_agent_orchestrator/api/main.py:3477 | ag-ui-protocol（可选依赖） | L | 可裁 | 未装 `[agui]` extra 返回 501 | 部分 |
| CA-H23 | UI 前端 | AG-UI capabilities | `GET /agui/v1/capabilities` 返回 1.0 形状的 `AgentCapabilities` | Http | src/cli_agent_orchestrator/api/main.py:3598 | 无 | S | 可裁 | 字段与文档一致 | 部分 |
| CA-H24 | UI 前端 | AG-UI 生成式 UI | `POST /agui/v1/emit_ui` + `CUSTOM cao.generative_ui` 事件 | Http | src/cli_agent_orchestrator/api/main.py:3324 | 无 | M | 可裁 | 组件能渲染到面板 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H25 | UI 前端 | AG-UI 中断与恢复 | `POST /agui/v1/interrupts/{id}/resume` 解决审批中断 | Http | src/cli_agent_orchestrator/api/main.py:3395 | 无 | M | 可裁 | 恢复后 agent 继续 | 是，LoopX 也需人工介入点 |
| CA-H26 | UI 前端 | AG-UI L2 构造库 | `services/agui/` 12 个模块：supervisor dashboard / session timeline / 跨 provider 同步 / handoff 审批 | Http | src/cli_agent_orchestrator/services/agui/（12 文件，4724 行） | 无 | XL | 可裁 | 投影可从帧折叠得出 | 部分 |
| CA-H27 | UI 前端 | MCP Apps 视图（4 个） | agent / dashboard / event-stream / graph 四个 React 视图，宿主内渲染 | UI/MCP | cao_mcp_apps/src/agent/、dashboard/、event-stream/、graph/ | npm / React / MCP 宿主 | XL | 可裁 | 四个视图均能渲染 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H28 | UI 前端 | MCP Apps 工具与资源 | 6 个 app 工具 + `ui://cao/*` 资源挂载 | MCP | src/cli_agent_orchestrator/mcp_server/app_tools.py:573-683 | MCP 宿主 | L | 可裁 | `CAO_MCP_APPS_ENABLED` 打开才注册 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H29 | UI 前端 | MCP Apps 内建插件 | 通过内建 event plugin 把 MCP App 资源接进 CAO | Http | src/cli_agent_orchestrator/plugins/builtin/mcp_apps.py:1-77 | 无 | S | 可裁 | 资源可被列出 | 否，端界面与协议视图不在 LoopX 范围 |
| CA-H30 | UI 前端 | Ops MCP fleet 面板 | `cao-ops-mcp-server` 暴露的会话/终端/输出读面，供外部运维工具做 fleet 面板 | MCP/UI | src/cli_agent_orchestrator/ops_mcp_server/server.py:400-945 | cao-server | L | 可裁 | 11 个工具可列举会话与终端 | 部分 |
| CA-H31 | UI 前端 | 设计令牌 | `design-tokens/` 定义并生成 TS/CSS 令牌，前后端与 MCP App 共享 | UI | design-tokens/tokens.json:1-400 | npm | M | 可裁 | parity 测试通过 | 否，端界面与协议视图不在 LoopX 范围 |

## I. 插件与扩展

CAO 有两套完全不同的扩展机制：**Event Plugin**（Python 包，响应 cao-server 生命周期事件）和 **Agent Plugin 1.0.0**（跨客户端的声明式包，能带 skills 与 MCP servers）。两者不可混用：Event Plugin 绑定 CAO 运行时；Agent Plugin 面向「任何兼容客户端」。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-I01 | 插件与扩展 | Event Plugin 基类 | `CaoPlugin` + hook 装饰器，插件通过 `cao.plugins` entry point 组被发现 | Http | src/cli_agent_orchestrator/plugins/base.py:1-61 | Python entry point | S | 可裁 | 第三方插件能被加载 | 部分 |
| CA-I02 | 插件与扩展 | 5 类插件事件 | `post_send_message` / `post_create_session` / `post_kill_session` / `post_create_terminal` / `post_kill_terminal` | Http | src/cli_agent_orchestrator/plugins/events.py:14-81 | 无 | S | 可裁 | 五个事件都有 dataclass | 部分 |
| CA-I03 | 插件与扩展 | 插件注册表与分发 | 从 entry point 发现、实例化、索引 hook 方法、按事件分发（异常吞掉不影响主流程） | Http | src/cli_agent_orchestrator/plugins/registry.py:1-117 | Python entry point | M | 可裁 | 插件异常不打断业务 | 部分 |
| CA-I04 | 插件与扩展 | 内建插件 `claude_code_memory` | Claude Code 的记忆注入插件 | Http | src/cli_agent_orchestrator/plugins/builtin/claude_code_memory.py:1-358 | claude CLI | M | 可选 | 记忆能被注入 Claude 会话 | 部分 |
| CA-I05 | 插件与扩展 | 内建插件 `codex_memory` | Codex CLI 的记忆注入插件 | Http | src/cli_agent_orchestrator/plugins/builtin/codex_memory.py:1-366 | codex CLI | M | 可选 | 同上 | 部分 |
| CA-I06 | 插件与扩展 | 内建插件 `kiro_cli_memory` | Kiro CLI 的记忆注入插件 | Http | src/cli_agent_orchestrator/plugins/builtin/kiro_cli_memory.py:1-296 | kiro CLI | M | 可选 | 同上 | 部分 |
| CA-I07 | 插件与扩展 | 内建插件 `event_log_publisher` | 只观察者：把生命周期 hook 镜像进事件环形缓冲 | Http | src/cli_agent_orchestrator/plugins/builtin/event_log_publisher.py:1-162 | 无 | S | 可选 | 事件缓冲里有对应记录 | 部分 |
| CA-I08 | 插件与扩展 | 内建插件 `mcp_apps` | MCP Apps（SEP-1865 / SEP-2133）的伞形插件 | Http | src/cli_agent_orchestrator/plugins/builtin/mcp_apps.py:1-77 | MCP 宿主 | S | 可裁 | `ui://cao/*` 资源可列出 | 否，件机制专属 |
| CA-I09 | 插件与扩展 | Agent Plugin 1.0.0 清单模型 | `plugin.json` 清单解析与校验（名称/版本/描述/作者） | CLI | src/cli_agent_orchestrator/agent_plugins/models.py:1-393 | 无 | M | 可裁 | 非法清单被拒并报字段 | 否，件机制专属 |
| CA-I10 | 插件与扩展 | Agent Plugin 校验器 | 对照 CAO 内置 schema 校验清单与 `mcp.json` | CLI | src/cli_agent_orchestrator/agent_plugins/validation.py:1-979 | 无 | L | 可裁 | 校验报告可读 | 否，件机制专属 |
| CA-I11 | 插件与扩展 | Agent Plugin 源解析 | 本地目录或 git URL（含 `--ref`/`--subdir`），git 源支持多种拼写 | CLI | src/cli_agent_orchestrator/agent_plugins/resolver.py:1-374 | git | L | 可裁 | 多种 git 拼写都能解析 | 否，件机制专属 |
| CA-I12 | 插件与扩展 | Agent Plugin git 源 | 克隆指定 ref/subdir 并校验 | CLI | src/cli_agent_orchestrator/agent_plugins/git_source.py:1-279 | git | L | 可裁 | 克隆后能校验 | 否，件机制专属 |
| CA-I13 | 插件与扩展 | Agent Plugin 安装器 | 解析→校验→安装到 `~/.aws/cli-agent-orchestrator/agent-plugins` | CLI | src/cli_agent_orchestrator/agent_plugins/installer.py:1-509 | git / 文件系统 | L | 可裁 | 安装后 `cao plugin list` 可见 | 否，件机制专属 |
| CA-I14 | 插件与扩展 | Agent Plugin 存储 | 已安装插件的记录、来源、数据目录管理 | CLI | src/cli_agent_orchestrator/agent_plugins/store.py:1-691 | 文件系统 | L | 可裁 | 卸载时数据可保留或清除 | 否，件机制专属 |
| CA-I15 | 插件与扩展 | Agent Plugin 路径围栏 | 插件只能读自己目录内的文件（containment） | Http | src/cli_agent_orchestrator/agent_plugins/containment.py:1-108 | 文件系统 | S | 可裁 | 越界路径被拒 | 否，件机制专属 |
| CA-I16 | 插件与扩展 | Agent Plugin skill 投影 | 把插件里的 skills 投影进 `~/.aws/.../skills`，并报告冲突 | CLI | src/cli_agent_orchestrator/agent_plugins/projection.py:1-1299 | 文件系统 | XL | 可裁 | 冲突可读、可重装 | 部分 |
| CA-I17 | 插件与扩展 | Agent Plugin MCP 映射 | 把插件 `mcp.json` 的服务器名映射到各 provider 的写法 | Http | src/cli_agent_orchestrator/agent_plugins/mcp_mapping.py:1-1036 | 各 provider CLI | XL | 可裁 | 映射与 provider 一致 | 部分 |
| CA-I18 | 插件与扩展 | Agent Plugin MCP 投递 | 把插件 MCP 配置注入到目标 provider 启动过程 | Http | src/cli_agent_orchestrator/agent_plugins/mcp_delivery.py:1-573 | 各 provider CLI | L | 可裁 | provider 能连上插件 MCP | 部分 |
| CA-I19 | 插件与扩展 | Agent Plugin 门控 | 决定哪些 provider 收到插件 MCP、哪些被跳过 | Http | src/cli_agent_orchestrator/agent_plugins/gate.py:1-44 | 无 | S | 可裁 | 门控结果确定 | 部分 |
| CA-I20 | 插件与扩展 | CAO 自家 Agent Plugin 包（4 个） | `cao`（运维）/ `cao-contributor`（贡献）/ `cao-agent-plugin-lifecycle`（创作与审计）/ `cao-ag-ui-builder` | CLI | agent-plugin/cao/plugin.json:1-40 等 4 处 | uvx / PyPI | M | 可裁 | `make check-agent-plugin` 通过 | 否，件机制专属 |
| CA-I21 | 插件与扩展 | Claude Code 兼容 overlay | 每个包带 `.claude-plugin/plugin.json`；`cao` 包另带与 `mcp.json` 逐字节相同的 `.mcp.json` | CLI | agent-plugin/cao/.claude-plugin/plugin.json:1-20 | Claude Code | S | 可裁 | Claude Code 2.1.226 能发现 skills | 否，件机制专属 |
| CA-I22 | 插件与扩展 | Agent Plugin 生成与漂移守卫 | `scripts/build_agent_plugin.py` 从 `skills/` 生成包；`make check-agent-plugin` 检出漂移 | CLI | scripts/build_agent_plugin.py:1-400 | PyPI 网络 | M | 可裁 | CI 中漂移即失败 | 否，件机制专属 |
| CA-I23 | 插件与扩展 | Skills 加载器 | 从 `~/.aws/.../skills` 扫描 SKILL.md，解析 name/description/正文长度上限 | Http | src/cli_agent_orchestrator/utils/skills.py:85-260 | 文件系统 | M | 部分 | 列表与解析一致 | 部分 |
| CA-I24 | 插件与扩展 | 内建 Skill `cao-session-management` | 找 agent profile、与终端对话的通用操作手册 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-session-management/SKILL.md:1-200 | 无 | S | 可裁 | 内容与 CAO 实际行为一致 | 部分 |
| CA-I25 | 插件与扩展 | 内建 Skill `cao-agent-routing` | 为一个任务挑选最合适的已安装 profile | CLI/MCP | src/cli_agent_orchestrator/skills/cao-agent-routing/SKILL.md:1-200 | 无 | S | 可裁 | 同上 | 部分 |
| CA-I26 | 插件与扩展 | 内建 Skill `cao-supervisor-protocols` | supervisor 侧的派单模式（assign vs handoff、并行 fan-out、inbox 投递） | CLI/MCP | src/cli_agent_orchestrator/skills/cao-supervisor-protocols/SKILL.md:1-200 | 无 | S | 可裁 | 同上 | 部分 |
| CA-I27 | 插件与扩展 | 内建 Skill `cao-worker-protocols` | worker 侧的回调与完成规则（send_message vs 直接返回） | CLI/MCP | src/cli_agent_orchestrator/skills/cao-worker-protocols/SKILL.md:1-200 | 无 | S | 可裁 | 同上 | 部分 |
| CA-I28 | 插件与扩展 | 内建 Skill `cao-memory` | store / recall / forget 的用法手册 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-memory/SKILL.md:1-200 | 无 | S | 可裁 | 同上 | 部分 |
| CA-I29 | 插件与扩展 | 内建 Skill `cao-workflow` | 教怎么写与跑 Python 工作流脚本 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-workflow/SKILL.md:1-200 | 无 | S | 可裁 | 同上 | 部分 |
| CA-I30 | 插件与扩展 | 内建 Skill `cao-learning` | 什么时候该 `report_outcome`、lesson 怎么用 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-learning/SKILL.md:1-200 | 无 | S | 可裁 | 同上 | 部分 |
| CA-I31 | 插件与扩展 | 内建 Skill `cao-session-liveness` | 判断一个 CAO 会话是否真的活着、它在干嘛 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-session-liveness/SKILL.md:1-200 | 无 | S | 可裁 | 同上 | 部分 |
| CA-I32 | 插件与扩展 | 内建 Skill `cao-provider` | 教怎么新增一个 provider 适配器 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-provider/SKILL.md:1-300 | 无 | S | 可裁 | 同上 | 否，件机制专属 |
| CA-I33 | 插件与扩展 | 内建 Skill `cao-event-plugin` | 教怎么写一个 Event Plugin | CLI/MCP | src/cli_agent_orchestrator/skills/cao-event-plugin/SKILL.md:1-300 | 无 | S | 可裁 | 同上 | 否，件机制专属 |
| CA-I34 | 插件与扩展 | 内建 Skill `cao-contributing` | 给 CAO 贡献代码的开发流程手册 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-contributing/SKILL.md:1-300 | 无 | S | 可裁 | 同上 | 否，件机制专属 |
| CA-I35 | 插件与扩展 | 内建 Skill `cao-mcp-apps` | MCP Apps 面的启用、运维与扩展 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-mcp-apps/SKILL.md:1-300 | MCP 宿主 | S | 可裁 | 同上 | 否，件机制专属 |
| CA-I36 | 插件与扩展 | 内建 Skill `mcp-apps-builder` | 加载官方 MCP Apps builder skills（SEP-1865） | CLI/MCP | src/cli_agent_orchestrator/skills/mcp-apps-builder/SKILL.md:1-300 | github.com/modelcontextprotocol/ext-apps | S | 可裁 | 同上 | 否，件机制专属 |
| CA-I37 | 插件与扩展 | 内建 Skill `agui-author` | 用 `emit_ui` 写活面板 UI 的组件词表 | CLI/MCP | src/cli_agent_orchestrator/skills/agui-author/SKILL.md:1-300 | 无 | S | 可裁 | 同上 | 否，件机制专属 |
| CA-I38 | 插件与扩展 | 内建 Skill `cao-agent-plugin-creator` | 从零写一个 Agent Plugins 1.0.0 包 | CLI/MCP | src/cli_agent_orchestrator/skills/cao-agent-plugin-creator/SKILL.md:1-300 | 无 | S | 可裁 | 同上 | 否，件机制专属 |
| CA-I39 | 插件与扩展 | 内建 Skill `cao-agent-plugin-audit` | 审计已有 Agent Plugin 包（清单 + skills 限制） | CLI/MCP | src/cli_agent_orchestrator/skills/cao-agent-plugin-audit/SKILL.md:1-300 | 无 | S | 可裁 | 同上 | 否，件机制专属 |

## J. 决策与调度

两个相关但独立的面：**启动决策平台**（`decisions/`，决定一次委派用哪个模型/哪个 CLI/多大努力）和 **调度**（`schedule`/`flows`，定时跑 flow）。再往上是**自学习闭环**（outcome → lesson → promote）。

决策平台的所有决策点**默认全关**（`off`），所以不改任何配置时行为与没有这个平台一样。每个点有三个状态：`off`（不问不记）、`shadow`（只记不采纳）、`on`（问，带超时与确定性回退）。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-J01 | 决策与调度 | 决策引擎 | 编排「问谁、怎么问、答案怎么用、怎么记」的完整生命周期 | Http | src/cli_agent_orchestrator/decisions/engine.py:1-1440 | 外部 decider 进程 | XL | 可选 | on/shadow/off 三态行为可测 | 部分，LoopX 有决策概念但更简单 |
| CA-J02 | 决策与调度 | 决策点 `model.route` | 选模型档位（`small`/`medium`/`large`），可被显式值跳过 | CLI/Http | src/cli_agent_orchestrator/decisions/types.py:1-166 | 无 | S | 可选 | 三态可切换 | 部分 |
| CA-J03 | 决策与调度 | 决策点 `effort.route` | 给 ephemeral `effort: "auto"` 的 spec 选推理努力（`low`/`medium`/`high`） | CLI/Http | src/cli_agent_orchestrator/decisions/types.py:1-166 | 无 | S | 可选 | 同上 | 部分 |
| CA-J04 | 决策与调度 | 决策点 `provider.route` | 选用哪个 CLI；选项按每次启动动态算出，含回退项 | CLI/Http | src/cli_agent_orchestrator/decisions/types.py:1-166 | 无 | S | 可选 | 越界答案回退为 `invalid_answer` | 部分 |
| CA-J05 | 决策与调度 | 任务特征点 | `task.long_context` / `task.deep_reasoning` / `task.read_only` / `task.needs_network` 四个 yes/no 描述 | CLI/Http | src/cli_agent_orchestrator/decisions/types.py:1-166 | 无 | S | 可选 | `task.features` 可一次全关 | 部分 |
| CA-J06 | 决策与调度 | 决策状态机 | 每点 `off`/`shadow`/`on`/`unsure`；显式值跳过 decider | CLI/Http | src/cli_agent_orchestrator/decisions/settings.py:1-412 | 无 | M | 可选 | 优先级：env → settings.json → off | 部分 |
| CA-J07 | 决策与调度 | 策略上限/下限 | 策略带 tier/effort 上限与下限；显式越界被拒，decider 越界被截顶/抬底 | Http | src/cli_agent_orchestrator/decisions/policy.py:1-221 | 无 | M | 可选 | `capped` 记录可查 | 部分 |
| CA-J08 | 决策与调度 | 固定路由表 decider | `fixed_table`：先查 profile 再查 role，命中返回概率 1.0 | CLI | src/cli_agent_orchestrator/decisions/fixed_table.py:1-35 | 无 | S | 可选 | 未命中不回答 | 部分 |
| CA-J09 | 决策与调度 | 模型目录（catalog） | `decisions.match` 本地模型目录，带校验、告警与哈希；从不发给 decider | CLI | src/cli_agent_orchestrator/decisions/catalog.py:1-385 | 无 | L | 可裁 | 目录哈希稳定 | 否，ecider/模型目录机制专属 |
| CA-J10 | 决策与调度 | 模型匹配器 | 按「需要什么能力 × 档位 × 可用 CLI」选模型（`match`） | CLI/Http | src/cli_agent_orchestrator/decisions/match.py:1-285 | 无 | M | 可裁 | explain 能给出候选与选择理由 | 否，ecider/模型目录机制专属 |
| CA-J11 | 决策与调度 | 目录哈希与密钥 | 用本地密钥对目录做 keyed hash；记录只带哈希不带内容 | Http | src/cli_agent_orchestrator/decisions/hashing.py:1-117 | 无 | S | 可裁 | 轮换密钥后哈希变化 | 部分 |
| CA-J12 | 决策与调度 | 决策记录存储 | content-free 记录（点、结果、原因），可按点/时间过滤 | CLI/Http | src/cli_agent_orchestrator/decisions/store.py:1-401 | SQLite | L | 可选 | 记录不含自由文本 | 部分 |
| CA-J13 | 决策与调度 | 决策遥测 | 每次决策的耗时、置信度、结果计数 | Http | src/cli_agent_orchestrator/decisions/telemetry.py:1-59 | 无 | S | 可选 | 计数可查 | 部分 |
| CA-J14 | 决策与调度 | Shadow runner | 只记录不采纳；默认 4 并发 / 64 待处理 / 10000 ms 超时 | Http | src/cli_agent_orchestrator/decisions/shadow.py:1-131 | 无 | M | 可选 | 溢出走 `shadow_dropped` | 部分 |
| CA-J15 | 决策与调度 | 外部 decider 接入 | decider 以独立进程/包形式安装，提供 consent/revoke/status 三条命令 | CLI | src/cli_agent_orchestrator/decisions/packages.py:1-76 | 外部 decider | M | 可裁 | 交互式 consent 能跑 | 否，ecider/模型目录机制专属 |
| CA-J16 | 决策与调度 | 决策出口（egress） | 把决策结果写进 HTTP 响应头 `X-CAO-Decision`，不含正文 | Http | src/cli_agent_orchestrator/decisions/egress.py:1-120 | 无 | S | 可选 | 头部百分号编码一次 | 部分 |
| CA-J17 | 决策与调度 | 决策注册表与目标 | decider 注册、目标（target）解析、归属（owner） | Http | src/cli_agent_orchestrator/decisions/registry.py:1-68 | 无 | S | 可裁 | 注册可查 | 部分 |
| CA-J18 | 决策与调度 | 模型档位映射 | `model_tiers.<provider>.<tier>` → 模型 ID；缺失映射拒绝启动 | CLI | src/cli_agent_orchestrator/services/model_tiers.py:12-46 | 无 | S | 可选 | 非法映射被忽略并告警 | 部分 |
| CA-J19 | 决策与调度 | 定时 flow 服务 | 注册/启停/手动触发 flow，按 cron 调度 | CLI/Http | src/cli_agent_orchestrator/services/flow_service.py:1-600 | cao-server | L | 可选 | flow 能按点触发 | 部分 |
| CA-J20 | 决策与调度 | Flow 定义模型 | flow 的结构定义（调度表达式、命令、状态） | Http | src/cli_agent_orchestrator/models/flow.py:1-200 | 无 | S | 可选 | 模型可解析 | 部分 |
| CA-J21 | 决策与调度 | 调度 CLI | `cao schedule add/remove/enable/disable/run` | CLI | src/cli_agent_orchestrator/cli/commands/schedule.py:11-152 | cao-server | M | 可选 | 五条子命令可用 | 部分 |
| CA-J22 | 决策与调度 | 自学习 Phase 1：outcome 捕获 | agent 用 `report_outcome` 上报工作结果（content-free 记录），默认关闭 | MCP | src/cli_agent_orchestrator/services/outcome_service.py:50-200 | SQLite | M | 可选 | 记录写入 `workflow_outcomes` | 部分 |
| CA-J23 | 决策与调度 | 自学习 Phase 1：lesson 存储 | retrospector 把 outcome 蒸馏成 agent-scope 记忆里的 lesson | MCP | src/cli_agent_orchestrator/services/outcome_service.py:1-50 | SQLite | S | 可选 | lesson 落在 agent scope | 部分 |
| CA-J24 | 决策与调度 | 自学习 Phase 2：指令提升 | 把被反复召回（≥3 次）的 lesson 提升进 profile 的 `<!-- cao-learned -->` 块 | CLI | src/cli_agent_orchestrator/services/learned_patterns.py:55-330 | 文件系统 | L | 可选 | 提升只复制不移动；默认 dry-run | 部分 |
| CA-J25 | 决策与调度 | 学习特性开关 | `memory.enabled` ⊃ `learning_enabled` ⊃ `instruction_promotion_enabled`，全部默认关闭 | CLI/Http | src/cli_agent_orchestrator/services/outcome_service.py:50-68 | 无 | S | 可选 | 关掉后 MCP 工具被拒 | 部分 |

## K. 集群与远程

CAO 的「集群」面建立在一条**极窄的 broker 契约**上：核心包里没有任何 Kubernetes 依赖，`cao fleet` / `cao worker` 通过 HTTP 打一个 broker，broker 代理到 worker 内部那个跑着的 `cao-server`。这样同一套命令既能对 EKS broker 用，也能对测试桩用。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-K01 | 集群与远程 | Fleet 客户端 | 对一个 broker 讲四条路由 + 一个 token；连接 5s / 读 60s | CLI | src/cli_agent_orchestrator/utils/fleet.py:1-260 | broker（HTTP） | M | 可裁 | 契约四路由可背靠背测 | 否，群与远程能力专属 |
| CA-K02 | 集群与远程 | Broker 请求错误 | `BrokerRequestError` 保留 HTTP 状态码，便于调用方区分 404 与 503 | CLI | src/cli_agent_orchestrator/utils/fleet.py:58-72 | 无 | S | 可裁 | 状态码透传 | 否，群与远程能力专属 |
| CA-K03 | 集群与远程 | `cao fleet status` | 汇总 broker 是否在、手上握着多少 worker | CLI | src/cli_agent_orchestrator/cli/commands/fleet.py:41-79 | broker | S | 可裁 | JSON 可解析 | 否，群与远程能力专属 |
| CA-K04 | 集群与远程 | `cao fleet shutdown` | 释放 fleet 里所有活着的 worker（需 `--yes`） | CLI | src/cli_agent_orchestrator/cli/commands/fleet.py:80-155 | broker | S | 可裁 | worker 列表清空 | 否，群与远程能力专属 |
| CA-K05 | 集群与远程 | `cao worker list/status` | 列出集群 worker、看某个 worker 的租约与 agent 动作 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:56-149 | broker | M | 可裁 | 结算原因可见 | 否，群与远程能力专属 |
| CA-K06 | 集群与远程 | `cao worker send/attach` | 给 worker 的 agent 发消息、逐回合交互 | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:150-274 | broker | M | 可裁 | 回复可打印 | 否，群与远程能力专属 |
| CA-K07 | 集群与远程 | `cao worker sessions/logs/release` | 查 worker 内部会话、跟日志、释放 worker | CLI | src/cli_agent_orchestrator/cli/commands/worker.py:194-309 | broker | M | 可裁 | 三个子命令可用 | 否，群与远程能力专属 |
| CA-K08 | 集群与远程 | 弹性 worker 网关 | 向 broker 转发弹性 worker 调用的鉴权头 | Http | src/cli_agent_orchestrator/services/elastic_worker_gateway.py:1-22 | broker | S | 可裁 | 头部正确 | 否，群与远程能力专属 |
| CA-K09 | 集群与远程 | 弹性 worker 分配（`assign_elastic`） | 按需开一个弹性 worker 并派活，完成后释放 | MCP | src/cli_agent_orchestrator/mcp_server/server.py:763-911 | broker / provider CLI | L | 可裁 | worker 用完即释放 | 否，群与远程能力专属 |
| CA-K10 | 集群与远程 | K8s broker 实现（示例） | EKS 示例：broker 服务 + Dockerfile + kustomize + NetworkPolicy + RBAC | CLI/Http | examples/cao-clusters/kubernetes/eks/broker.py:1-600 | Kubernetes / EKS | XL | 可裁 | `deploy.sh` 能起集群 | 否，群与远程能力专属 |
| CA-K11 | 集群与远程 | K8s 部署清单 | namespace / rbac / networkpolicy / storage / configmap / supervisor / panel 等 yaml | CLI | examples/cao-clusters/kubernetes/eks/（10 个 yaml） | Kubernetes | L | 可裁 | 清单齐全 | 否，群与远程能力专属 |
| CA-K12 | 集群与远程 | Remote CAO 注册表 | 本地记录远端机器（instance/region/profile/mode/user） | CLI | src/cli_agent_orchestrator/services/remote/registry.py:1-146 | AWS CLI | M | 可裁 | 注册项可增删 | 否，群与远程能力专属 |
| CA-K13 | 集群与远程 | Remote CAO 前置检查 | 只读检查本地与远端的前置条件，不改任何一侧 | CLI | src/cli_agent_orchestrator/services/remote/checks.py:1-306 | SSH / AWS CLI | M | 可裁 | 检查结果可读 | 否，群与远程能力专属 |
| CA-K14 | 集群与远程 | Remote CAO 运行器 | 在远端盒子上跑命令并回传输出 | CLI | src/cli_agent_orchestrator/services/remote/runner.py:1-53 | SSH | S | 可裁 | 输出可回传 | 否，群与远程能力专属 |
| CA-K15 | 集群与远程 | `cao remote add/list/remove/check` | Remote CAO 机器的本地注册与检查 | CLI | src/cli_agent_orchestrator/cli/commands/remote.py:20-81 | AWS CLI | M | 可裁 | 四条子命令可用 | 否，群与远程能力专属 |
| CA-K16 | 集群与远程 | 远程 CLI 文档与示例 | 远程模式的行为契约与 EC2 示例 | CLI | docs/remote-cli.md:1-400、examples/remote/ec2/ | AWS | M | 可裁 | 文档与实现一致 | 否，群与远程能力专属 |

## L. 安全与可观测

CAO 的安全姿态是**默认关闭、显式开启**：默认无鉴权、无 TLS、只监听 `127.0.0.1`；开了鉴权才有 scope 门。可观测性分三块：**审计日志**（每日 JSONL）、**OpenTelemetry**（可选依赖，没装也能跑）、**事件流**（EventBus 进程内 / SseBus 推送 / EventLog 环形缓冲）。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-L01 | 安全与可观测 | IdP 鉴权模式 | `CAO_AUTH_JWKS_URI` 或 `AUTH0_DOMAIN` 存在时走 IdP 模式，校验 bearer token | HTTP | src/cli_agent_orchestrator/security/auth.py:85-260 | 外部 IdP | M | 可选 | 无 token 请求被拒 | 部分 |
| CA-L02 | 安全与可观测 | 本地令牌模式 | 无 IdP 但设了 `CAO_AUTH_LOCAL_TOKEN` 时，每个请求都要带共享密钥 | HTTP | src/cli_agent_orchestrator/security/auth.py:93-121 | 无 | M | 可选 | 缺 token 被拒 | 部分 |
| CA-L03 | 安全与可观测 | 默认姿态 | 三个变量都不设 → API 不做鉴权（依赖只监听 localhost） | HTTP | docs/configuration.md:514-533 | 无 | S | 可选 | 未配置时请求放行 | 部分 |
| CA-L04 | 安全与可观测 | Scope 门 | 三档 scope：`cao:read` / `cao:write` / `cao:admin`，逐路由 `Depends(require_any_scope(...))` | HTTP | src/cli_agent_orchestrator/security/auth.py:464-519 | 外部 IdP | M | 核心 | 越权请求被拒 | 是，LoopX 也需权限分级 |
| CA-L05 | 安全与可观测 | 本地令牌 scope 映射 | 本地令牌模式下 bearer 直接映射成固定 scope 集合 | HTTP | src/cli_agent_orchestrator/security/auth.py:356-430 | 无 | M | 可选 | 映射正确 | 部分 |
| CA-L06 | 安全与可观测 | JWKS 缓存 | 带 TTL 的 JWKS 客户端缓存，避免每次请求打 IdP | HTTP | src/cli_agent_orchestrator/security/auth.py:190-265 | 外部 IdP | S | 可选 | 缓存命中不重复拉取 | 部分 |
| CA-L07 | 安全与可观测 | 鉴权装饰器 | `require_any_scope` 等依赖注入装饰器 | HTTP | src/cli_agent_orchestrator/security/decorators.py:1-62 | 无 | S | 核心 | 依赖可复用 | 部分 |
| CA-L08 | 安全与可观测 | MCP 工具白名单 | `@cao-mcp-server` / `@cao-ops-mcp-server` / `discovery` 三档粒度的工具授权 | MCP | src/cli_agent_orchestrator/security/mcp_tool_gate.py:153-255 | 无 | M | 核心 | 白名单外的工具调用被拒 | 部分 |
| CA-L09 | 安全与可观测 | 调用方绑定 | 绑定调用方（终端/会话）身份，工具按绑定作用域执行 | MCP | src/cli_agent_orchestrator/security/mcp_tool_gate.py:59-152 | 无 | M | 核心 | 跨作用域调用被拒 | 部分 |
| CA-L10 | 安全与可观测 | 工具权限映射 | `role`（内置 + 自定义）与 `allowedTools` 精确授权，翻译成各 provider 的真实开关 | CLI/Http | src/cli_agent_orchestrator/utils/tool_mapping.py:1-260 | 各 provider CLI | L | 核心 | 授权能被 provider 执行 | 部分 |
| CA-L11 | 安全与可观测 | Claude Code 强制移除工具 | 未给 `*` 权限的 agent 会被移除 `SendMessage` 等 14 个内建协作工具 | Http | src/cli_agent_orchestrator/utils/tool_mapping.py:165-218 | claude CLI | S | 核心 | 工具列表正确 | 部分 |
| CA-L12 | 安全与可观测 | 审计日志 | 每日 JSONL 审计（事件类型 + 脱敏字段 + 每日字节上限 + flock） | Http | src/cli_agent_orchestrator/services/audit_log.py:138-470 | 文件系统 | M | 可选 | 事件可读、按日切分 | 是，LoopX 也要审计 |
| CA-L13 | 安全与可观测 | 审计读取与清理 | 按日期读审计日志、按留存天数清扫旧日志 | CLI/Http | src/cli_agent_orchestrator/services/audit_log.py:427-502 | 文件系统 | S | 可选 | 旧日志被删 | 部分 |
| CA-L14 | 安全与可观测 | OpenTelemetry spans | 可选的 span 发射（W3C traceparent 贯穿插件事件） | Http | src/cli_agent_orchestrator/telemetry/spans.py:1-79 | OpenTelemetry | S | 可选 | 装上 exporter 后有 span | 部分 |
| CA-L15 | 安全与可观测 | OpenTelemetry 初始化与 exporter | `otel.py` 负责 provider/exporter 配置；无 extras 时整个包可缺省 | Http | src/cli_agent_orchestrator/telemetry/otel.py:1-210 | OpenTelemetry | M | 可选 | 不装 extras 也能跑 | 部分 |
| CA-L16 | 安全与可观测 | OpenTelemetry metrics | 指标发射与上下文管理 | Http | src/cli_agent_orchestrator/telemetry/metrics.py:1-42 | OpenTelemetry | S | 可选 | 指标可见 | 部分 |
| CA-L17 | 安全与可观测 | 语义约定与上下文 | 统一 span 名、属性键与 trace 上下文传播 | Http | src/cli_agent_orchestrator/telemetry/semconv.py:1-34、telemetry/context.py:1-58 | 无 | S | 可选 | 属性名稳定 | 部分 |
| CA-L18 | 安全与可观测 | DNS rebinding 防护 | `TrustedHostMiddleware` 校验 Host，只允许 localhost | HTTP | src/cli_agent_orchestrator/api/main.py:2253-2260 | 无 | S | 核心 | 伪造 Host 被拒 | 部分 |
| CA-L19 | 安全与可观测 | WebSocket Origin 检查 | 终端 WebSocket 升级做同源检查，阻断跨站连接 | HTTP | docs/configuration.md:501-514 | 无 | S | 核心 | 跨站 Origin 被拒 | 部分 |
| CA-L20 | 安全与可观测 | secret 扫描（gitleaks） | 固定版本 + 校验和的 gitleaks，PR/合并组范围扫描 + 每周全历史扫描 | CLI | .github/workflows/secret-scan.yml:1-130、.gitleaks.toml:1-120 | gitleaks | M | 可裁 | 扫描 job 能跑 | 否，库级安全扫描，属工程化 |
| CA-L21 | 安全与可观测 | secret 扫描脚本 | `scripts/security-scan.sh` 本地扫描入口 | CLI | scripts/security-scan.sh:1-200 | gitleaks | S | 可裁 | 本地可跑 | 否，库级安全扫描，属工程化 |
| CA-L22 | 安全与可观测 | 依赖安全扫描 | dependency-security workflow + shipped baseline + trivy ignore | CLI | .github/workflows/dependency-security.yml:1-200 | Trivy / GitHub | M | 可裁 | 扫描 job 能跑 | 否，库级安全扫描，属工程化 |
| CA-L23 | 安全与可观测 | 事件总线（进程内） | 主题通配订阅 + 丢弃计数，用于状态与生命周期事件 | Http | src/cli_agent_orchestrator/services/event_bus.py:41-200 | 无 | M | 核心 | 订阅者能收到事件 | 是，LoopX 也需要进程内事件总线 |
| CA-L24 | 安全与可观测 | SSE 总线 | 带溢出策略的 SSE 订阅端点，支持无损与有损发布 | Http | src/cli_agent_orchestrator/services/sse_bus.py:50-300 | 无 | M | 部分 | 溢出时按策略关闭连接 | 部分 |
| CA-L25 | 安全与可观测 | 事件日志（环形缓冲） | 500 条 / 24h TTL 的事件历史，支持按 id 回放与计数 | Http | src/cli_agent_orchestrator/services/event_log_service.py:29-234 | 无 | M | 核心 | `after_id` 能续读 | 是，LoopX 需要可回放事件历史 |
| CA-L26 | 安全与可观测 | 事件原语归一化 | 把各服务的事件类型归一成一组原语，供下游统一消费 | Http | src/cli_agent_orchestrator/services/event_primitives.py:22-120 | 无 | S | 核心 | 归一化稳定 | 部分 |
| CA-L27 | 安全与可观测 | inbox 投递路径 1：立即投递 | API 落库后立刻尝试投递 | Http | src/cli_agent_orchestrator/services/inbox_service.py:1-1200 | 无 | M | 核心 | 消息很快送达 | 部分 |
| CA-L28 | 安全与可观测 | inbox 投递路径 2：状态事件 | tmux 下由 StatusMonitor 发布的 `terminal.*.status` 事件驱动投递 | Http | src/cli_agent_orchestrator/services/inbox_service.py:1-1200 | 无 | M | 核心 | 终端空闲即投递 | 部分 |
| CA-L29 | 安全与可观测 | inbox 投递路径 3：OpenCode 轮询 | 每 5s（`INBOX_POLLING_INTERVAL`）对 OpenCode 终端尝试投递 | Http | src/cli_agent_orchestrator/services/inbox_service.py:1016-1027 | 无 | S | 可选 | 日志出现 `trigger: opencode-poll` | 部分 |
| CA-L30 | 安全与可观测 | inbox 投递路径 4：协调扫描 | 每 30s（`INBOX_RECONCILE_INTERVAL`）扫其他路径漏掉的消息 | Http | src/cli_agent_orchestrator/services/inbox_service.py:1030-1200 | 无 | M | 核心 | 漏投消息最终补上 | 部分 |
| CA-L31 | 安全与可观测 | 收件箱并发控制 | 进程内 per-terminal 锁 + 跨进程 `server.lock` flock，防重复投递 | Http | docs/inbox-delivery.md:19-30 | 文件系统 | S | 核心 | 同一条消息不投两次 | 部分 |
| CA-L32 | 安全与可观测 | 提交确认与重投 | 粘贴后等「确实开始处理」的证据，超时则读 composer 重投（最多 2 次） | Http | docs/inbox-delivery.md:32-80 | 无 | M | 核心 | 消息不会被 TUI 吞掉 | 部分 |
| CA-L33 | 安全与可观测 | 启停受保护提示 | 等待用户回答时拒绝编排式粘贴，避免把消息当成答案 | Http | docs/inbox-delivery.md:26-31 | 无 | S | 核心 | 拒绝时消息回到 PENDING | 部分 |
| CA-L34 | 安全与可观测 | 审计脱敏 | 字段值与摘要脱敏后再落审计 | Http | src/cli_agent_orchestrator/services/audit_log.py:173-198 | 无 | S | 可选 | 敏感值不入库 | 部分 |

## M. 运维与工程化

这一模块回答"CAO 怎么被装起来、怎么被更新、怎么被验证、怎么被发布"。核心是 `cao update`（`cli/commands/update.py`，434 行）：它读 uv 的安装收据 `uv-receipt.toml`，把安装方式分成 6 类（git / registry / registry-constrained / directory / path / editable），然后挑对应的 uv 子命令执行；本地安装没有远端可推进，就明确报错并给出具体步骤，不假装成功。

工程化侧由 12 个 GitHub Actions workflow 组成：主力是 `ci.yml`（包含单元测试、Web UI、MCP Apps、覆盖率棘轮、lint、13 个 provider 的 test+lint 矩阵、Rust TUI 双平台矩阵、安全扫描、AG-UI 录制等作业）、`publish-to-pypi.yml`（verify → build wheels/sdist → TestPyPI → 冒烟测试 → PyPI → 重生成 agent-plugin 锁步）、`release.yml`（Conventional Commits 推导版本号、原子提交打 tag、建 GitHub Release）以及 4 个定时安全扫描。发布链路与 `agent-plugin/` 里 4 个自研插件包要求版本锁步，由 `test_agent_plugin_release_lockstep.py` 与 `make check-agent-plugin` 双重把关。

测试规模：约 945 个 Python 测试文件（26 个子目录 873 个 + 根目录 72 个），最大的是 `test/services/`（269）、`test/api/`（113）、`test/providers/`（75）。文档侧有 `docs/feature-map/` 供 agent 查证事实，但 17 个领域里只写完了 4 个，其余 13 个在表里标着 "to come"——这是明确的已知缺口。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-M01 | 运维与工程化 | cao update 命令 | 依据安装方式自动执行对应 uv 命令，把 CAO 升到最新版本 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:368-434 | uv | M | 可裁 | 装成 uv tool 后跑 cao update 能升到新版本 | 否，LoopX 无自更新需求|
| CA-M02 | 运维与工程化 | uv 安装收据探测 | 通过 `uv tool dir` 定位安装收据 uv-receipt.toml | CLI | src/cli_agent_orchestrator/cli/commands/update.py:48-65 | uv | S | 可裁 | uv tool 安装后能读到收据文件 | 否，LoopX 无自更新需求|
| CA-M03 | 运维与工程化 | 安装来源分类 | 把安装分成 git / registry / registry_constrained / directory / path / editable 六类 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:118-164 | uv | M | 可裁 | 六种安装各能识别出正确类别 | 否，LoopX 无自更新需求|
| CA-M04 | 运维与工程化 | git 源升级路径 | git 安装走 `uv tool upgrade --reinstall`，保留记录的 ref 与附加依赖 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:322-347 | uv、git | S | 可裁 | 从 main 分支装后 update 能拉到新提交 | 否，LoopX 无自更新需求|
| CA-M05 | 运维与工程化 | registry 无约束升级 | 无版本约束的 PyPI 安装走 `uv tool upgrade` 重解析到最新版 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:341-347 | uv、PyPI | S | 可裁 | 从 PyPI 装后 update 升到最新发布版 | 否，LoopX 无自更新需求|
| CA-M06 | 运维与工程化 | registry 有约束解钉 | 任何版本约束（== / < / ~=）都会让 upgrade 空转，改走 `@latest` 解钉重装 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:166-244,332-347 | uv、PyPI | M | 可裁 | 装成 ==2.0.0 后 update 仍能到最新 | 否，LoopX 无自更新需求|
| CA-M07 | 运维与工程化 | 本地安装的处理 | directory/path/editable 安装没有远端可推进，明确报错并给出重装步骤 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:348-366,395-404 | 无 | S | 可裁 | 本地安装下 update 报出可执行的修复步骤 | 否，LoopX 无自更新需求|
| CA-M08 | 运维与工程化 | uv 缺失时的报错 | PATH 上没有 uv 时给出安装提示而不是崩溃 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:381-386 | uv | S | 可裁 | 去掉 uv 后运行报可读错误 | 否，LoopX 无自更新需求|
| CA-M09 | 运维与工程化 | 命令回显与退出码处理 | 执行前用 shlex.join 回显命令，非零退出时给出修复提示 | CLI | src/cli_agent_orchestrator/cli/commands/update.py:406-432 | uv | S | 可裁 | uv 失败时错误码被转成 ClickException | 否，LoopX 无自更新需求|
| CA-M10 | 运维与工程化 | 四个 console script | cao / cao-server / cao-mcp-server / cao-ops-mcp-server 四个入口 | CLI | pyproject.toml:132-136 | 无 | S | 核心 | pip 装后四个命令都在 PATH 上 | 是，LoopX 也要有 CLI 入口 |
| CA-M11 | 运维与工程化 | 构建后端与包清单 | 用 hatchling 构建，wheel 收 src/cli_agent_orchestrator 与 src/cao_workflow 两个包 | CLI | pyproject.toml:154-160 | hatchling | S | 核心 | python -m build 能产出 wheel 与 sdist | 部分，LoopX 打包方式待定 |
| CA-M12 | 运维与工程化 | 可选依赖 agui | 装 ag-ui-protocol 才有 /agui/v1/run，否则返回 501 | CLI | pyproject.toml:115-121 | ag-ui-protocol | S | 可裁 | 不装该 extra 时相关路由返回 501 | 否，LoopX 不需要 AG-UI 协议|
| CA-M13 | 运维与工程化 | 可选依赖 otel | opentelemetry 四件套，缺失时 telemetry 层静默 no-op | CLI | pyproject.toml:122-130 | OpenTelemetry | S | 可裁 | 不装该 extra 时基础安装仍可用 | 部分，LoopX 也可能要做 OTel |
| CA-M14 | 运维与工程化 | cao.plugins 入口点 | 5 个内建 event plugin 通过 entry point 注册 | CLI | pyproject.toml:138-143 | 无 | S | 可裁 | pip 装后插件注册表能发现这 5 个 | 否，LoopX 插件机制待定|
| CA-M15 | 运维与工程化 | cao.deciders 入口点 | 内建决策器 fixed_table 通过 entry point 注册 | CLI | pyproject.toml:145-146 | 无 | S | 可裁 | 决策目录能列出 fixed_table 决策器 | 部分，LoopX 决策插件化相邻 |
| CA-M16 | 运维与工程化 | cao-server 启动参数 | --host/--port/--agents-dir/--terminal/--decision 五组参数 | CLI | src/cli_agent_orchestrator/api/main.py:13116-13145 | 无 | M | 部分 | `cao-server --help` 列出全部参数 | 部分，服务启动面相邻 |
| CA-M17 | 运维与工程化 | Devcontainer feature | 提供 cao devcontainer feature，声明版本、Web UI、端口、自启四个选项 | CLI | .devcontainer/features/cao/devcontainer-feature.json:1-36 | 无 | S | 可裁 | devcontainer 能用该 feature 装起 CAO | 否，LoopX 无容器化要求|
| CA-M18 | 运维与工程化 | Devcontainer 安装脚本 | 装系统依赖、克隆仓库、editable 安装、可选构建 Web UI、生成 entrypoint | CLI | .devcontainer/features/cao/install.sh:1-222 | apt、node、uv | M | 可裁 | 容器起来后 cao-server 可用 | 否，LoopX 无容器化要求|
| CA-M19 | 运维与工程化 | CI 主 workflow | ci.yml（1751 行）在 push/PR/merge_group 上跑全部质量门 | CI | .github/workflows/ci.yml:1-1751 | GitHub Actions | XL | 可裁 | PR 上 ci.yml 全绿 | 否，LoopX 质量门自建|
| CA-M20 | 运维与工程化 | CI 单元测试作业 | 多 Python 版本矩阵跑 pytest 并上传覆盖率到 Codecov | CI | .github/workflows/ci.yml:55-167 | GitHub Actions、Codecov | L | 可裁 | 单测失败时 CI 红 | 否，LoopX 质量门自建|
| CA-M21 | 运维与工程化 | CI Web UI 作业 | Node 环境做类型检查、跑前端测试并构建 Web UI | CI | .github/workflows/ci.yml:168-266 | npm | M | 可裁 | 前端改坏时该作业变红 | 否，LoopX 无前端|
| CA-M22 | 运维与工程化 | CI MCP Apps 作业 | 构建并测试 cao_mcp_apps 的 React 视图 | CI | .github/workflows/ci.yml:287-365 | npm、Playwright | M | 可裁 | MCP App 视图改坏时变红 | 否，LoopX 无前端|
| CA-M23 | 运维与工程化 | CI 覆盖率棘轮作业 | 覆盖率不得低于基线，超出预算的 PR 被打回 | CI | .github/workflows/ci.yml:366-435 | Codecov | M | 可裁 | 删测试导致覆盖率下降时被拦 | 否，LoopX 质量门自建|
| CA-M24 | 运维与工程化 | CI lint 作业 | black/isort/mypy/ruff 等静态检查 | CI | .github/workflows/ci.yml:436-493 | mypy、ruff | M | 可裁 | 格式错时变红 | 否，LoopX 质量门自建|
| CA-M25 | 运维与工程化 | CI Rust TUI 矩阵作业 | macOS arm64 与 Linux x86_64 双平台跑 cargo 测试与 pty 测试，20 分钟超时 | CI | .github/workflows/ci.yml:896-1122 | Rust toolchain | L | 可裁 | TUI 改坏时两个平台都红 | 否，LoopX 无 Rust TUI|
| CA-M26 | 运维与工程化 | CI provider 专用作业 | 为 antigravity / claude / codex / kiro 四个 provider 各建一个测试作业与一个 lint 作业 | CI | .github/workflows/ci.yml:1245-1565 | 各 provider CLI | M | 可裁 | provider 适配坏时对应作业红 | 否，provider 专属适配 |
| CA-M27 | 运维与工程化 | CI 安全与依赖作业 | 安全扫描、依赖安全、依赖评审、CodeQL 四个作业挂在 ci.yml 上 | CI | .github/workflows/ci.yml:1123-1244 | GitHub Actions | M | 可裁 | 依赖漏洞出现时作业红 | 否，LoopX 安全门自建|
| CA-M28 | 运维与工程化 | CI AG-UI 演示与录制作业 | 4 个 AG-UI 演示/录制/实况作业，验证真实 client 行为 | CI | .github/workflows/ci.yml:494-895 | ffmpeg、Chromium、npm | L | 可裁 | AG-UI 行为回退时变红 | 否，LoopX 无 AG-UI|
| CA-M29 | 运维与工程化 | CI 变更路径门控 | 依据改动路径决定哪些作业需要跑，减少无效 CI | CI | .github/workflows/ci.yml:33-54,1633-1693 | GitHub Actions | M | 可裁 | 只改文档时前端作业被跳过 | 否，LoopX 质量门自建|
| CA-M30 | 运维与工程化 | CI 聚合门 | ci-gate 汇总所有过滤后的作业结果，作为 PR 合并条件 | CI | .github/workflows/ci.yml:1694-1750 | GitHub Actions | M | 可裁 | 任一必要作业红则聚合门红 | 否，LoopX 质量门自建|
| CA-M31 | 运维与工程化 | cargo-deny workflow | Rust 依赖供应链硬门：advisory/license/ban/source，另加每周全量扫描 | CI | .github/workflows/cargo-deny.yml:1-107 | cargo-deny | M | 可裁 | RustSec advisory 出现时红 | 否，LoopX 无 Rust|
| CA-M32 | 运维与工程化 | CodeQL workflow | 每周一与手动触发，对 actions/JS/Python/Rust 做 CodeQL 分析 | CI | .github/workflows/codeql.yml:1-33 | CodeQL | M | 可裁 | 每周产出 SARIF 报告 | 部分，LoopX 也可能接 SAST |
| CA-M33 | 运维与工程化 | Dependency Security workflow | 每周跑 Trivy 依赖漏洞门与依赖评审 | CI | .github/workflows/dependency-security.yml:1-86 | Trivy | M | 可裁 | 高危依赖出现时红 | 否，LoopX 质量门自建|
| CA-M34 | 运维与工程化 | Secret Scan workflow | PR 只扫增量提交区间，周扫全量历史，两者分开触发 | CI | .github/workflows/secret-scan.yml:1-130 | gitleaks | M | 可裁 | 提交密钥时红 | 部分，LoopX 也要防密钥泄漏 |
| CA-M35 | 运维与工程化 | Actions Security workflow | 用 zizmor 审计 workflow 自身的模板注入、危险触发器与未 pin 引用 | CI | .github/workflows/zizmor.yml:1-48 | zizmor | M | 可裁 | Medium 以上发现即红 | 否，LoopX 质量门自建|
| CA-M36 | 运维与工程化 | Docs site workflow | main 上构建并部署 Docusaurus 文档站，fork 需显式开关才部署 | CI | .github/workflows/gh-pages.yml:1-98 | Docusaurus、GitHub Pages | M | 可裁 | 文档改动后站点更新 | 否，LoopX 无文档站需求|
| CA-M37 | 运维与工程化 | Nightly Python 3.14 workflow | 每晚在 3.14 上跑测试，提前发现新版本兼容问题 | CI | .github/workflows/nightly-python-3-14.yml:1-67 | 无 | S | 可裁 | 每晚产出 3.14 测试结果 | 否，LoopX 质量门自建|
| CA-M38 | 运维与工程化 | Nightly shuffled-order workflow | 每晚随机打乱测试顺序跑 3.12，暴露测试间隐式依赖 | CI | .github/workflows/nightly-shuffled-order.yml:1-57 | 无 | S | 可裁 | 乱序后出现失败即被记录 | 否，LoopX 质量门自建|
| CA-M39 | 运维与工程化 | PR Review workflow | 人工触发的 AI 辅助 PR 评审：单评审/评审团/自动三种模式，结果写回 PR 评论 | CI | .github/workflows/pr-review.yml:1-759 | provider CLI | L | 可裁 | 手动触发后 PR 上出现评审评论 | 否，LoopX 无 PR 评审机器人 |
| CA-M40 | 运维与工程化 | Release workflow | 手动或每周触发，按 Conventional Commits 推导版本号，原子提交打 tag 并建 GitHub Release | CI | .github/workflows/release.yml:1-173 | 无 | M | 可裁 | 发布后 GitHub 上出现 Release 与 tag | 否，LoopX 质量门自建|
| CA-M41 | 运维与工程化 | Publish to PyPI workflow | release 事件触发：校验版本 → 构建 wheel/sdist → 发 TestPyPI → 冒烟测试 → 发 PyPI → 重生成插件锁步 | CI | .github/workflows/publish-to-pypi.yml:1-672 | PyPI、TestPyPI、hatchling | XL | 可裁 | 发版后 PyPI 上出现新版本 | 否，LoopX 质量门自建|
| CA-M42 | 运维与工程化 | PyPI 冒烟测试作业 | 从 TestPyPI 安装产物，校验 console script 与 MCP App 视图确实落盘 | CI | .github/workflows/publish-to-pypi.yml:428-526 | TestPyPI | M | 可裁 | 冒烟测试失败则不发正式版 | 否，LoopX 质量门自建|
| CA-M43 | 运维与工程化 | agent-plugin 锁步重生成作业 | 发布后重生成 agent-plugin 包并要求 pin 与当前版本一致 | CI | .github/workflows/publish-to-pypi.yml:591-640 | 无 | S | 可裁 | 发版后 4 个插件包版本号跟着变 | 否，LoopX 无插件生态 |
| CA-M44 | 运维与工程化 | 复合 GitHub Action | codeql / dependency-security / install-trivy 三个自建复合 action | CI | .github/actions/codeql/action.yml, .github/actions/dependency-security/action.yml, .github/actions/install-trivy/action.yml | 无 | M | 可裁 | 三个 action 在 workflow 中被引用 | 否，LoopX 质量门自建|
| CA-M45 | 运维与工程化 | Dependabot 配置 | 监控 Actions SHA pin 与 uv/npm/cargo/bun 各生态的锁文件，每周一提 PR | CI | .github/dependabot.yml:1-91 | Dependabot | M | 可裁 | 依赖更新自动开 PR | 否，LoopX 质量门自建|
| CA-M46 | 运维与工程化 | gitleaks 配置与 pre-commit | 本地提交前的密钥扫描与格式钩子 | CI | .gitleaks.toml:1-76, .pre-commit-config.yaml:1-38 | gitleaks、pre-commit | M | 可裁 | 提交含密钥的文件被拒 | 部分，LoopX 也要防密钥泄漏 |
| CA-M47 | 运维与工程化 | 发布前置校验脚本 | release_preflight / bump_version / assert_release_version / assert_wheel_matrix / smoke_test_wheel 一组发布脚本 | CLI | scripts/release_preflight.py, scripts/bump_version.py, scripts/assert_release_version.py, scripts/assert_wheel_matrix.py, scripts/smoke_test_wheel.py | 无 | M | 可裁 | 发布前校验失败则中止发版 | 否，LoopX 质量门自建|
| CA-M48 | 运维与工程化 | 维护脚本集 | 28 个 scripts/ 文件，覆盖 vendor 同步、mypy 棘轮、CI 变更路径、Markdown 链接校验等 | CLI | scripts/:1-28 | 无 | L | 可裁 | `make check-*` 目标可运行 | 否，LoopX 质量门自建|
| CA-M49 | 运维与工程化 | Makefile 维护目标 | .PHONY 声明 11 个维护目标，含 vendor 同步、agent-plugin 生成/校验与 AG-UI 轨迹门 | CLI | Makefile:7-100 | uv、python | M | 可裁 | `make -n` 列出全部目标 | 否，LoopX 质量门自建|
| CA-M50 | 运维与工程化 | agent-plugin 包生成器 | 从 skills/ 树按白名单生成 4 个 CAO 自研 Agent Plugin 包并校验 | CLI | scripts/build_agent_plugin.py:1-1389 | 无 | L | 可裁 | `make check-agent-plugin` 通过 | 否，LoopX 无插件生态 |
| CA-M51 | 运维与工程化 | agent-plugin 四个包 | cao / cao-contributor / cao-agent-plugin-lifecycle / cao-ag-ui-builder 四个已提交包 | CLI | agent-plugin/cao/plugin.json, agent-plugin/cao-contributor/plugin.json, agent-plugin/cao-agent-plugin-lifecycle/plugin.json, agent-plugin/cao-ag-ui-builder/plugin.json | 无 | S | 可裁 | 四个 plugin.json 版本号一致 | 否，LoopX 无插件生态 |
| CA-M52 | 运维与工程化 | 插件锁步测试 | 测试断言四个包之间、以及包内各版本面之间互不打架 | CI | test/test_agent_plugin_release_lockstep.py:1-60 | 无 | S | 可裁 | 故意改坏一个版本号时测试失败 | 否，LoopX 无插件生态 |
| CA-M53 | 运维与工程化 | 插件 pin 有界性测试 | 断言 committed 版本与 pyproject 版本之间的滞后在允许范围内 | CI | test/test_agent_plugin_pin_boundedness.py:1-60 | 无 | S | 可裁 | pin 落后超过阈值时测试失败 | 否，LoopX 无插件生态 |
| CA-M54 | 运维与工程化 | 测试目录 test/services | 服务层测试，269 个 py 文件，全仓最大 | CI | test/services/:1-269 | pytest | XL | 可裁 | 覆盖率主要落在此目录 | 否，LoopX 质量门自建|
| CA-M55 | 运维与工程化 | 测试目录 test/api | HTTP API 测试，113 个 py 文件 | CI | test/api/:1-113 | pytest、httpx | L | 可裁 | API 行为回退时红 | 否，LoopX 质量门自建|
| CA-M56 | 运维与工程化 | 测试目录 test/providers | provider 适配测试，75 个 py 文件 | CI | test/providers/:1-75 | pytest | L | 可裁 | provider 适配回退时红 | 否，provider 专属适配 |
| CA-M57 | 运维与工程化 | 测试目录 test/agent_plugins | Agent Plugin 相关测试，57 个 py 文件 | CI | test/agent_plugins/:1-57 | pytest | M | 可裁 | 插件行为回退时红 | 否，LoopX 无插件生态 |
| CA-M58 | 运维与工程化 | 测试目录 test/cli | CLI 命令测试，53 个 py 文件 | CI | test/cli/:1-53 | pytest、Click | M | 可裁 | 命令面回退时红 | 部分，LoopX 也要测 CLI |
| CA-M59 | 运维与工程化 | 测试目录 test/mcp_server | MCP server 工具测试，46 个 py 文件 | CI | test/mcp_server/:1-46 | pytest | M | 可裁 | 工具语义回退时红 | 部分，LoopX 若做 MCP 则需要 |
| CA-M60 | 运维与工程化 | 测试目录 test/utils | 工具函数测试，44 个 py 文件 | CI | test/utils/:1-44 | pytest | M | 可裁 | 工具函数回退时红 | 否，LoopX 质量门自建|
| CA-M61 | 运维与工程化 | 测试目录 test/decisions | 决策平台测试，31 个 py 文件 | CI | test/decisions/:1-31 | pytest | M | 可裁 | 决策行为回退时红 | 部分，LoopX 决策核心同类 |
| CA-M62 | 运维与工程化 | 测试目录 test/clients | 客户端层测试，26 个 py 文件 | CI | test/clients/:1-26 | pytest | S | 可裁 | 客户端回退时红 | 否，LoopX 质量门自建|
| CA-M63 | 运维与工程化 | 测试目录 test/examples | 示例与 AG-UI 轨迹测试，20 个 py 文件 | CI | test/examples/:1-20 | pytest | S | 可裁 | 轨迹漂移时红 | 否，LoopX 质量门自建|
| CA-M64 | 运维与工程化 | 测试目录 test/e2e | 端到端测试，19 个 py 文件 | CI | test/e2e/:1-19 | pytest、tmux | M | 可裁 | 端到端链路断时红 | 部分，LoopX 也要端到端测试 |
| CA-M65 | 运维与工程化 | 测试目录 test/backends | 终端后端测试，15 个 py 文件 | CI | test/backends/:1-15 | pytest、tmux | S | 可裁 | 后端回退时红 | 否，LoopX 后端实现不同|
| CA-M66 | 运维与工程化 | 测试目录 test/security | 安全相关测试，14 个 py 文件 | CI | test/security/:1-14 | pytest | S | 可裁 | 安全约束被绕过时红 | 部分，LoopX 也要安全测试 |
| CA-M67 | 运维与工程化 | 测试目录 test/models | 数据模型测试，14 个 py 文件 | CI | test/models/:1-14 | pytest | S | 可裁 | 模型不变量破坏时红 | 部分，LoopX 也要模型测试 |
| CA-M68 | 运维与工程化 | 测试目录 test/graph | 图谱投影测试，14 个 py 文件 | CI | test/graph/:1-14 | pytest | S | 可裁 | 图谱投影回退时红 | 否，LoopX 图谱待定|
| CA-M69 | 运维与工程化 | 测试目录 test/fixtures | 测试夹具，14 个 py 文件 | CI | test/fixtures/:1-14 | pytest | S | 可裁 | 夹具被引用到时通过 | 否，LoopX 质量门自建|
| CA-M70 | 运维与工程化 | 测试目录 test/plugins | 事件插件测试，13 个 py 文件 | CI | test/plugins/:1-13 | pytest | S | 可裁 | 插件钩子回退时红 | 否，LoopX 插件机制待定|
| CA-M71 | 运维与工程化 | 测试目录 test/scripts | 维护脚本测试，10 个 py 文件 | CI | test/scripts/:1-10 | pytest | S | 可裁 | 脚本行为回退时红 | 否，LoopX 质量门自建|
| CA-M72 | 运维与工程化 | 其余测试子目录 | _support(9)、cao_workflow(8)、telemetry(7)、ops_mcp_server(7)、ext_apps(4)、memory_eval(3)、support(2) 共 7 个目录 40 个文件 | CI | test/_support/:1, test/cao_workflow/:1, test/telemetry/:1, test/ops_mcp_server/:1, test/ext_apps/:1, test/memory_eval/:1, test/support/:1 | pytest | M | 可裁 | 这些目录的测试随主流程一起跑 | 否，LoopX 质量门自建|
| CA-M73 | 运维与工程化 | 根级测试文件 | test/ 根目录下 72 个 test_*.py，多为仓库卫生与门禁接线测试 | CI | test/test_*.py（72 个） | pytest | L | 可裁 | 例如 test_ci_gate_wiring.py 断言 CI 门已接线 | 否，LoopX 质量门自建|
| CA-M74 | 运维与工程化 | feature-map 文档现状 | docs/feature-map/ 共 5 个文件 691 行，17 个领域只写完 4 个，其余标 "to come" | UI | docs/feature-map/README.md:1-89 | 无 | M | 可裁 | 表格中仍有 13 行写着 "to come" | 否，LoopX 无此文档结构|
| CA-M75 | 运维与工程化 | feature-map 各领域文件 | backends.md(176)、providers.md(229)、server-and-health.md(134)、web-ui-tui-and-ag-ui.md(63) 四个已写领域 | UI | docs/feature-map/backends.md:1-176, docs/feature-map/providers.md:1-229, docs/feature-map/server-and-health.md:1-134, docs/feature-map/web-ui-tui-and-ag-ui.md:1-63 | 无 | M | 可裁 | 每个文件都能给出可跑的验证命令 | 否，LoopX 无此文档结构|
| CA-M76 | 运维与工程化 | feature-map 更新规约 | 改动某领域行为必须在同一个 PR 里更新该领域条目，否则地图会过期 | UI | docs/feature-map/README.md:50-58 | 无 | S | 可裁 | 有对应测试守住该规约 | 否，LoopX 无此文档结构|
| CA-M77 | 运维与工程化 | Docusaurus 文档站 | docusaurus/ 目录下是面向用户的完整文档站源码 | UI | docusaurus/:1-50 | Docusaurus | M | 可裁 | 文档站能本地构建 | 否，LoopX 无文档站需求|
| CA-M78 | 运维与工程化 | vendor 与 skills/vendor | 上游 MCP Apps builder skills 的离线 vendor 副本，带 SHA 钉住 | UI | skills/vendor/ext-apps/README.md:1-40, scripts/vendor_ext_apps_skills.py:1-100 | 无 | M | 可裁 | `make check-ext-apps-skills` 校验无漂移 | 否，LoopX 无 vendor 机制|
| CA-M79 | 运维与工程化 | 设计令牌 | design-tokens/ 存放设计令牌源与生成脚本，Web UI 与 MCP Apps 共用 | UI | design-tokens/tokens.json:1-48, design-tokens/gen.mjs:1-277 | npm | M | 可裁 | 令牌改动后前端样式同步 | 否，LoopX 无前端|
| CA-M80 | 运维与工程化 | AG-UI 轨迹发布门 | 发布路径要求已发布的 AG-UI 轨迹存在且未过期 | CI | examples/ag-ui/cao-dojo/trace/cao-dojo-trace.ndjson:1-23 | 无 | S | 可裁 | `make check-agui-trace-release` 通过 | 否，LoopX 无 AG-UI|

## N. 数据与状态

CAO 的全部本地状态收敛到一个可整体搬迁的根目录 `~/.aws/cli-agent-orchestrator/`（可用环境变量 `CAO_HOME_DIR` 覆盖，见 `constants.py:143-165`）。该目录在导入时被创建并强制 `chmod 0700`，因为数据库、记忆、agent-store 与终端日志都落在里面，而 `~/.aws` 之外的路径没有父级权限伞保护。目录内混合了三类存储：SQLite（结构化元数据与 journal）、文件系统（记忆 wiki、工作流规格、终端日志、agent store、插件包）和 tmux/hisdr 后端自身的运行时（tmux 会话、FIFO）。

结构化状态由 `clients/database.py`（5039 行）独占：22 张 SQLAlchemy 映射表 + 6 张手写 DDL 的工作流表，全部建在同一个 `db/cli-agent-orchestrator.db` 文件里。数据库层只存**元数据**，正文一律留在文件系统（记忆 wiki、终端日志），这是它能保持 content-free 审计属性的原因。

会话与终端的生命周期是三层：tmux 会话是后端资源，`terminals` 表是 CAO 的注册表，`session_incarnations` 表记录可复用会话名当前的"化身"，防止重试认领历史终端行。清理由 `cleanup_service.cleanup_old_data()` 驱动（默认保留 14 天），但明确遵守"年龄不是死亡"——运行中或属于延迟初始化墓碑的行会被保留。

| 功能ID | 一级模块 | 功能点 | 一句话说明 | 用户可见入口(CLI/MCP/HTTP/UI) | 关键源码位置(文件:行) | 外部依赖(provider/host/npm/外部服务) | 规模档S/M/L/XL | 裁剪建议(核心/可选/可裁) | 验收方式(怎么测算完成) | 与LoopX重叠(是/否/部分+说明) |
|---|---|---|---|---|---|---|---|---|---|---|
| CA-N01 | 数据与状态 | CAO_HOME_DIR 根目录 | 全部本地状态的根，默认 `~/.aws/cli-agent-orchestrator`，导入时建目录并 chmod 0700 | CLI/HTTP | src/cli_agent_orchestrator/constants.py:143-165 | 无 | M | 核心 | 启动后目录存在且权限为 700；设 CAO_HOME_DIR 后全部落点跟着变 | 是，LoopX 也需要单一可搬迁状态根 |
| CA-N02 | 数据与状态 | CAO_HOME_DIR 环境变量覆盖 | 一个环境变量整体搬迁状态树，用于沙箱或受限 `~/.aws` 场景 | CLI | src/cli_agent_orchestrator/constants.py:153-158 | 无 | S | 核心 | 设变量后 db/logs 出现在新路径 | 是，LoopX 需要状态根可配置 |
| CA-N03 | 数据与状态 | .env 管理文件 | CAO 托管的环境变量文件 | CLI | src/cli_agent_orchestrator/constants.py:170 | 无 | S | 可裁 | 文件存在 | 否，LoopX 可用进程环境|
| CA-N04 | 数据与状态 | settings.json 统一配置 | 统一配置文件，承载 agent_dirs、terminal_backend、memory 开关等 | CLI/HTTP | src/cli_agent_orchestrator/services/settings_service.py:15 | 无 | M | 部分 | cao config set 后文件出现对应键 | 部分，LoopX 也需配置面 |
| CA-N05 | 数据与状态 | config.json 遗留文件 | 旧版配置文件，首次运行时被迁移进 settings.json 后保留在原地 | CLI | src/cli_agent_orchestrator/services/config_service.py:188-420 | 无 | M | 可裁 | 放入旧 config.json 后启动，日志提示已迁移 | 否，LoopX 无历史包袱|
| CA-N06 | 数据与状态 | db/ 目录与 SQLite 主库 | 存放唯一的 SQLite 数据库文件 cli-agent-orchestrator.db | HTTP | src/cli_agent_orchestrator/constants.py:173,512 | SQLite | M | 核心 | 建库后文件存在且可 sqlite3 打开 | 是，LoopX 核心状态层同类 |
| CA-N07 | 数据与状态 | logs/ 与 logs/terminal/ | 服务日志目录与每个终端的 pipe-pane 输出日志目录 | HTTP | src/cli_agent_orchestrator/constants.py:176-179 | 无 | M | 部分 | 终端跑起来后日志文件增长 | 部分，LoopX 也要留输出证据 |
| CA-N08 | 数据与状态 | fifos/ 命名管道目录 | tmux pipe-pane 流式输出用的命名管道 | HTTP | src/cli_agent_orchestrator/constants.py:181-183 | tmux | S | 可裁 | 终端创建后目录出现管道文件 | 否，LoopX 不必用 FIFO|
| CA-N09 | 数据与状态 | locks/ 旁路锁目录 | 原子重写用户工作树文件时的侧车锁，按目标路径哈希命名 | HTTP | src/cli_agent_orchestrator/constants.py:192-196 | 无 | S | 可裁 | 加锁后目录出现 .lock 文件 | 否，LoopX 不改用户工作树|
| CA-N10 | 数据与状态 | server.lock 服务独占锁 | cao-server 进程用 flock 拿的独占锁，同一 home 只允许一个 server | CLI | src/cli_agent_orchestrator/utils/server_lock.py:57,176 | 无 | M | 部分 | 第二个 server 启动被拒 | 部分，LoopX 单实例约束同类 |
| CA-N11 | 数据与状态 | agent-context/ | 会话间共享的 agent 上下文文件目录 | CLI | src/cli_agent_orchestrator/constants.py:451 | 无 | S | 可裁 | 使用后目录出现文件 | 否，LoopX 上下文模型不同|
| CA-N12 | 数据与状态 | agent-store/ | 本地自定义 agent profile 存储 | CLI/HTTP | src/cli_agent_orchestrator/constants.py:454 | 无 | S | 可裁 | cao profile create 后出现 profile 文件 | 部分，profile 概念相邻 |
| CA-N13 | 数据与状态 | skills/ | 本地已安装 skill 的存储目录 | CLI | src/cli_agent_orchestrator/constants.py:457 | 无 | S | 可裁 | 安装 skill 后目录出现 | 否，skill 机制与 LoopX 不同 |
| CA-N14 | 数据与状态 | agent-plugins/ | 已安装 Agent Plugin 的包根目录，CAO 从不改动其字节 | CLI/HTTP | src/cli_agent_orchestrator/constants.py:467 | Agent Plugins 1.0.0 | S | 可裁 | 安装插件后目录出现插件根 | 否，plugin 生态不属 LoopX |
| CA-N15 | 数据与状态 | agent-plugin-data/ | 插件持久数据目录，刻意放在插件包目录之外以免更新时被覆盖 | CLI/HTTP | src/cli_agent_orchestrator/constants.py:473 | 无 | S | 可裁 | 插件写数据后文件保留在更新之后 | 否，plugin 生态不属 LoopX |
| CA-N16 | 数据与状态 | graph-exports/ | 图谱导出沙箱根目录，所有 sink 只允许写在此之下 | CLI/HTTP | src/cli_agent_orchestrator/constants.py:483-502 | 无 | M | 可裁 | 导出后文件出现在该目录内 | 否，LoopX 图谱导出待定|
| CA-N17 | 数据与状态 | memory/ 记忆库目录 | 按项目分目录的 markdown 记忆库，index.md 是索引入口 | CLI/HTTP | src/cli_agent_orchestrator/constants.py:890 | 无 | M | 部分 | 存记忆后出现 {project}/wiki/ 目录 | 部分，LoopX 记忆相邻 |
| CA-N18 | 数据与状态 | workflows/ 规格目录 | 工作流 YAML/Python 规格文件存放处，也是索引重建的扫描源 | CLI/HTTP | src/cli_agent_orchestrator/constants.py:1117 | 无 | M | 部分 | 创建工作流后目录出现规格文件 | 部分，工作流相邻 |
| CA-N19 | 数据与状态 | flows/ 定时流程目录 | flow 定义文件目录 | CLI/HTTP | src/cli_agent_orchestrator/api/main.py:11665 | 无 | S | 部分 | 创建 flow 后目录出现定义文件 | 部分，定时调度相邻 |
| CA-N20 | 数据与状态 | decisions.halt 熔断文件 | 决策平台全局 halt 开关的存在性文件 | CLI | src/cli_agent_orchestrator/decisions/egress.py:16 | 无 | S | 可裁 | 创建文件后决策被 halt | 部分，LoopX 也需要熔断 |
| CA-N21 | 数据与状态 | decisions-egress.lock | 决策出网（egress）串行化锁 | CLI | src/cli_agent_orchestrator/decisions/egress.py:17 | 无 | S | 可裁 | 并发 egress 时被串行化 | 部分，LoopX 决策落盘同类 |
| CA-N22 | 数据与状态 | remote/ 远端节点注册表 | 远端 CAO worker 的注册与连接信息目录 | CLI/HTTP | src/cli_agent_orchestrator/services/remote/registry.py:54 | 无 | S | 可裁 | 注册远端后出现节点记录 | 否，LoopX 单机不做跨节点 |
| CA-N23 | 数据与状态 | providers/ provider 私有 HOME | Kimi/MiniMax 等 provider 的隔离 HOME 根，按终端 id 分子目录 | CLI | src/cli_agent_orchestrator/providers/kimi_cli.py:1194 | 无 | M | 可裁 | 启动该 provider 后目录生成 | 否，provider 适配不属 LoopX |
| CA-N24 | 数据与状态 | ephemeral/ 临时 agent 目录 | 一次性 agent 的规格与临时 HOME 存储 | CLI/HTTP | src/cli_agent_orchestrator/services/ephemeral_service.py:66 | 无 | M | 可裁 | 创建临时 agent 后目录出现 | 否，LoopX 不做临时 agent |
| CA-N25 | 数据与状态 | tmp/ 临时文件目录 | Codex/Claude/OMP/Qwen 等 provider 的临时指令文件与事件流落地处 | CLI | src/cli_agent_orchestrator/providers/codex.py:1786 | 无 | S | 可裁 | 运行对应 provider 后出现临时文件 | 否，provider 内部实现|
| CA-N26 | 数据与状态 | grok/ Grok 专属状态目录 | Grok CLI 的终端私有数据目录 | CLI | src/cli_agent_orchestrator/providers/grok_cli.py:401 | 无 | S | 可裁 | 运行 Grok provider 后出现 | 否，provider 专属|
| CA-N27 | 数据与状态 | workflow-script-scratch/ | Python 脚本层工作流的执行沙箱目录（0700） | CLI/HTTP | src/cli_agent_orchestrator/constants.py:1325 | 无 | S | 可裁 | 跑脚本层工作流后出现 | 部分，LoopX 执行沙箱待定 |
| CA-N28 | 数据与状态 | 表 session_incarnations | 记录可复用会话名当前的 incarnation id，拆除后仍保留指针阻止重试认领历史终端 | HTTP | src/cli_agent_orchestrator/clients/database.py:109-121 | SQLite | S | 部分 | 新建同名会话后 incarnation_id 变化 | 部分，会话身份管理同类 |
| CA-N29 | 数据与状态 | 表 ephemeral_agents | 临时 agent 注册表：归属、状态、claim 幂等键、过期时间、spec 哈希 | HTTP | src/cli_agent_orchestrator/clients/database.py:123-145 | SQLite | M | 可裁 | 创建临时 agent 后出现一行 | 否，LoopX 不做临时 agent |
| CA-N30 | 数据与状态 | 表 terminals | 终端注册表主表：tmux 会话/窗口、provider、profile、模型、cwd、工具白名单、委派上限、group、metadata | HTTP | src/cli_agent_orchestrator/clients/database.py:197-325 | SQLite、tmux | L | 部分 | 建终端后一行；重启 server 仍能恢复 | 部分，runtime 注册表同类 |
| CA-N31 | 数据与状态 | 表 kept_terminals | 被保留的已结束子终端登记表：id、会话、保留期与原因 | HTTP | src/cli_agent_orchestrator/clients/database.py:326-354 | SQLite | S | 可裁 | keep 生效后出现一行 | 否，LoopX 无终端保留语义|
| CA-N32 | 数据与状态 | 表 inbox | inbox 消息表：收发方、正文、状态、投递次数与错误、是否系统通知 | HTTP | src/cli_agent_orchestrator/clients/database.py:385-401 | SQLite | M | 核心 | 发送消息后出现一行且 status 变化 | 是，LoopX 消息投递核心同类 |
| CA-N33 | 数据与状态 | 表 delegation_edges | 委派边表：caller→worker、来源、状态、原因、开启/闭合时间与回执消息 id | HTTP | src/cli_agent_orchestrator/clients/database.py:403-419 | SQLite | M | 部分 | 委派后出现一条边记录 | 部分，委派关系同类 |
| CA-N34 | 数据与状态 | 表 decision_records | 内容无关的决策记录：决策点、状态、决策者、provider、目标类型、答案与回退来源 | HTTP | src/cli_agent_orchestrator/clients/database.py:421-521 | SQLite | M | 核心 | 触发一次决策后出现记录 | 是，LoopX 决策持久化核心同类 |
| CA-N35 | 数据与状态 | 表 launch_records | 每次启动一条的内容无关记录：目标、模型、是否被采纳、结局与结束原因 | HTTP | src/cli_agent_orchestrator/clients/database.py:522-565 | SQLite | M | 部分 | 启动终端后出现一行，终结时补 ended_at | 部分，启动留痕同类 |
| CA-N36 | 数据与状态 | 表 launch_status_events | 启动过程中的状态迁移流水，用于计算忙碌时长 | HTTP | src/cli_agent_orchestrator/clients/database.py:566-590 | SQLite | S | 可裁 | 状态变化后追加一行 | 否，LoopX 不做工时统计|
| CA-N37 | 数据与状态 | 表 memory_metadata | 记忆元数据表：key、类型、scope、scope_id、来源、标签、token 估算、访问计数、编译时间 | HTTP | src/cli_agent_orchestrator/clients/database.py:920-988 | SQLite | L | 部分 | 存记忆后出现一行 | 部分，记忆相邻 |
| CA-N38 | 数据与状态 | 表 vault_note | Obsidian vault 笔记的投影元数据：vault_id、cao_key、相对路径、哈希、状态 | HTTP | src/cli_agent_orchestrator/clients/database.py:989-1020 | SQLite | M | 可裁 | 索引 vault 后出现行 | 部分，外部知识源相邻 |
| CA-N39 | 数据与状态 | 表 vault_exclusion | 用户"忘掉"意图的权威记录，阻止笔记被重新索引 | HTTP | src/cli_agent_orchestrator/clients/database.py:1021-1041 | SQLite | S | 可裁 | 排除后出现行 | 部分，记忆删除语义同类 |
| CA-N40 | 数据与状态 | 表 vault_migration_receipt | 把一份 native 快照绑定到一次 vault 迁移的持久凭据 | HTTP | src/cli_agent_orchestrator/clients/database.py:1042-1066 | SQLite | M | 可裁 | 迁移后出现凭据行 | 否，LoopX 不做 vault 迁移|
| CA-N41 | 数据与状态 | 表 vault_finding | 对账 vault 时产出的内容无关 finding（代码、严重级、详情） | HTTP | src/cli_agent_orchestrator/clients/database.py:1067-1081 | SQLite | S | 可裁 | 对账异常时出现行 | 否，LoopX 无 vault 对账|
| CA-N42 | 数据与状态 | 表 vault_note_alias | 保留笔记改名前的旧路径，使重命名可观测 | HTTP | src/cli_agent_orchestrator/clients/database.py:1082-1095 | SQLite | S | 可裁 | 笔记改名后旧路径仍在表里 | 否，LoopX 不做 vault 别名|
| CA-N43 | 数据与状态 | 表 vault_recall_counter | vault 召回结果的持久化计数器（无正文） | HTTP | src/cli_agent_orchestrator/clients/database.py:1096-1108 | SQLite | S | 可裁 | 召回后计数值增加 | 否，LoopX 不做 vault 召回|
| CA-N44 | 数据与状态 | 表 memory_relationships | 记忆关系表：源/目标 key、类型、来源、状态、置信度与属性 | HTTP | src/cli_agent_orchestrator/clients/database.py:1121-1195 | SQLite | M | 部分 | 建关系后出现一行 | 部分，关系图谱相邻 |
| CA-N45 | 数据与状态 | 表 project_aliases | 项目身份别名表，把历史 cwd 哈希/手工标签映射到规范 project_id | HTTP | src/cli_agent_orchestrator/clients/database.py:1196-1215 | SQLite | M | 部分 | 改名目录后记忆仍能召回 | 部分，项目身份相邻 |
| CA-N46 | 数据与状态 | 表 workflow_outcomes | 自学习信号表：任务标签、profile、是否成功、评分与简短摩擦备注 | HTTP | src/cli_agent_orchestrator/clients/database.py:1216-1238 | SQLite | M | 核心 | 记录一次 outcome 后出现一行 | 是，LoopX 自学习闭环同类 |
| CA-N47 | 数据与状态 | 表 flows | flow 元数据表：名称、文件路径、调度、profile、provider、上次/下次运行、启用位 | HTTP | src/cli_agent_orchestrator/clients/database.py:1239-1254 | SQLite | S | 部分 | 创建 flow 后出现一行 | 部分，定时调度相邻 |
| CA-N48 | 数据与状态 | 表 handoff_results | 交接步骤的持久结果：job_id、状态（running/completed/error）、终端 id 与消息 | HTTP | src/cli_agent_orchestrator/clients/database.py:1255-1291 | SQLite | M | 部分 | 跑完一次 handoff 后能按 job_id 查到结果 | 部分，跨 agent 交接相邻 |
| CA-N49 | 数据与状态 | 表 idempotency_keys | 调用方幂等键到已建终端的映射，带请求指纹防止键被复用劫持 | HTTP | src/cli_agent_orchestrator/clients/database.py:1292-1330 | SQLite | M | 部分 | 同键重试返回同一终端 | 部分，幂等语义同类 |
| CA-N50 | 数据与状态 | 表 workflow_index | 工作流索引：名称、源路径、模式、步数、描述、格式版本 | HTTP | src/cli_agent_orchestrator/clients/database.py:2335-2356 | SQLite | S | 部分 | 建工作流后索引可查 | 部分，工作流相邻 |
| CA-N51 | 数据与状态 | 表 workflow_run | 运行聚合根：run_id、规格快照、输入、状态、当前步、起止时间、tier | HTTP | src/cli_agent_orchestrator/clients/database.py:2406-2517 | SQLite | M | 核心 | 运行后出现一行，是执行的真相源 | 是，LoopX 运行状态持久化同类 |
| CA-N52 | 数据与状态 | 表 workflow_run_step | 每步状态、尝试次数、输出 JSON、错误、调用指纹与终端 id | HTTP | src/cli_agent_orchestrator/clients/database.py:2518-2574 | SQLite | M | 核心 | 运行中可查到每步状态 | 是，LoopX 任务状态同类 |
| CA-N53 | 数据与状态 | 表 workflow_run_event | 运行事件流水：seq、事件类型、schema 版本、时间戳、步、provider、耗时等 | HTTP | src/cli_agent_orchestrator/clients/database.py:2612-2650 | SQLite | M | 核心 | 查询运行时间线返回有序事件 | 是，LoopX 事件流核心同类 |
| CA-N54 | 数据与状态 | 表 workflow_run_seq | 每个 run 的事件序号高水位，保证事件 seq 单调 | HTTP | src/cli_agent_orchestrator/clients/database.py:2661-2680 | SQLite | S | 部分 | 并发写入后 seq 不重复 | 部分，事件序号同类 |
| CA-N55 | 数据与状态 | 表 workflow_plan_approval | 计划审批表：plan_id、批准时间与批准者 | HTTP | src/cli_agent_orchestrator/clients/database.py:1945-1960 | SQLite | S | 核心 | 批准后 plan 可启动 | 是，LoopX 审批门同类 |
| CA-N56 | 数据与状态 | 数据库迁移器集合 | 30+ 个 _migrate_* 幂等迁移函数，逐次补列补索引，不做破坏性变更 | CLI | src/cli_agent_orchestrator/clients/database.py:1438-2700 | SQLite | L | 核心 | 老库启动后新列自动出现 | 是，LoopX 需要 schema 演进机制 |
| CA-N57 | 数据与状态 | 会话创建流程 | 建会话时同事务写入 session_incarnations 指针并创建首个终端 | HTTP | src/cli_agent_orchestrator/services/session_service.py:76-195 | provider CLI、tmux、SQLite | M | 部分 | 新建会话后 incarnation 指向新 id | 部分，会话生命周期同类 |
| CA-N58 | 数据与状态 | 会话列举与前缀过滤 | 只列出以 `cao-` 前缀命名的会话，非 CAO 创建的会话不认 | HTTP | src/cli_agent_orchestrator/services/session_service.py:305-343 | tmux | M | 部分 | 手工建的 tmux 会话不出现 | 部分，会话生命周期同类 |
| CA-N59 | 数据与状态 | 会话删除的前缀保护 | 删除会话时拒绝删除非 `cao-` 前缀的会话 | HTTP | src/cli_agent_orchestrator/services/session_service.py:677-690 | tmux、SQLite | S | 部分 | 删非 CAO 会话被拒并报错 | 部分，状态持久化相邻 |
| CA-N60 | 数据与状态 | 终端创建与幂等 | 建终端前先查幂等键表，命中则返回既有终端，避免重复拉起 provider | HTTP | src/cli_agent_orchestrator/services/terminal_service.py:2031-2400 | provider CLI、tmux、SQLite | L | 部分 | 同键并发重试只产生一个终端 | 部分，幂等语义同类 |
| CA-N61 | 数据与状态 | 终端行删除的原子化 | 删除终端行时同步清理生命周期附属记录，避免孤儿 | HTTP | src/cli_agent_orchestrator/services/terminal_service.py:7545-7724 | SQLite | M | 部分 | 删除后相关附属行一并消失 | 部分，状态一致性同类 |
| CA-N62 | 数据与状态 | 终端状态枚举 | 状态取值：unknown/idle/processing/completed/waiting_user_answer/error | HTTP | src/cli_agent_orchestrator/models/terminal.py:14-23 | 无 | S | 部分 | 状态切换后 GET 反映新值 | 部分，任务状态同类 |
| CA-N63 | 数据与状态 | 状态监控器与滚动缓冲 | StatusMonitor 维护每终端原始输出滚动缓冲，用于状态检测与输出读取 | HTTP | src/cli_agent_orchestrator/services/status_monitor.py:46-2001 | tmux、provider CLI | XL | 可裁 | 输出接口能读到缓冲内容 | 否，LoopX 状态判定实现不同|
| CA-N64 | 数据与状态 | 数据保留与清理 | cleanup_old_data 删除超过 14 天的终端、inbox 消息与日志文件 | HTTP | src/cli_agent_orchestrator/services/cleanup_service.py:83-233 | SQLite、文件系统 | M | 部分 | 造一条超期数据后清理后消失 | 是，LoopX 也需要保留策略 |
| CA-N65 | 数据与状态 | 年龄不是死亡 | 超期但运行时仍活的终端行不被清理，保留以维持可寻址性 | HTTP | src/cli_agent_orchestrator/services/cleanup_service.py:31-82,120-135 | tmux | S | 部分 | 活着的超期终端仍在列表里 | 是，LoopX 也要保住活跃任务 |
| CA-N66 | 数据与状态 | 延迟初始化墓碑保留 | 属于外部所有者的延迟初始化失败行，在外部确认前永不因年龄被删 | HTTP | src/cli_agent_orchestrator/services/cleanup_service.py:100-118 | SQLite | S | 可裁 | 墓碑行在清理后仍存在 | 否，LoopX 无延迟初始化语义|
| CA-N67 | 数据与状态 | 保留已完成子终端机制 | keep_finished 把已结束的子终端转为保留态，保留 scrollback 与 snapshot | HTTP | src/cli_agent_orchestrator/services/keep_service.py:177-292 | tmux、SQLite | M | 可裁 | 开启设置后子终端不被立刻拆除 | 否，LoopX 无终端保留语义|
| CA-N68 | 数据与状态 | 保留窗口回收器 | 每 60 秒跑一次，把空闲超窗或超配额的保留终端回收掉 | HTTP | src/cli_agent_orchestrator/services/keep_service.py:49-51,375-425 | tmux、SQLite | M | 可裁 | 等待一个回收周期后终端被回收 | 否，LoopX 无终端保留语义|
| CA-N69 | 数据与状态 | 记忆过期清理 | 按记忆条目的过期字段扫描 index.md 并删除过期记忆 | HTTP | src/cli_agent_orchestrator/services/cleanup_service.py:234-350 | 文件系统、SQLite | M | 部分 | 造一条过期记忆后被清理 | 部分，记忆生命周期同类 |
| CA-N70 | 数据与状态 | 项目身份解析 | scope_id 从终端上下文解析出项目 id，目录改名后仍能召回同一记忆 | HTTP | src/cli_agent_orchestrator/services/memory_service.py:715-755 | SQLite、文件系统 | M | 部分 | 改名目录后 recall 仍命中 | 部分，项目身份相邻 |
| CA-N71 | 数据与状态 | 五种记忆 scope | scope 取值 global/project/session/agent/federated，scope_id 由上下文解析 | HTTP | src/cli_agent_orchestrator/models/memory.py:94,131 | 无 | S | 部分 | 各 scope 存取互不串味 | 部分，记忆作用域同类 |

---

## 1. 汇总表

### ① 按一级模块的功能数 + 规模档合计

| 一级模块 | 功能数 | S | M | L | XL | 核心 | 部分 | 可选 | 可裁 |
|---|---|---|---|---|---|---|---|---|---|
| CLI 命令行 | 116 | 61 | 39 | 15 | 1 | 26 | 22 | 42 | 26 |
| MCP 工具 | 59 | 24 | 30 | 5 | 0 | 7 | 19 | 18 | 15 |
| HTTP API | 128 | 87 | 35 | 6 | 0 | 1 | 71 | 0 | 56 |
| Provider 与模型 | 21 | 2 | 2 | 12 | 5 | 7 | 0 | 5 | 9 |
| 终端后端 | 15 | 4 | 5 | 4 | 2 | 6 | 0 | 2 | 7 |
| 工作流引擎 | 34 | 17 | 8 | 6 | 3 | 11 | 2 | 16 | 5 |
| 记忆系统 | 39 | 11 | 17 | 7 | 4 | 8 | 9 | 21 | 1 |
| UI 前端 | 31 | 3 | 15 | 7 | 6 | 0 | 0 | 0 | 31 |
| 插件与扩展 | 39 | 23 | 8 | 6 | 2 | 0 | 1 | 4 | 34 |
| 决策与调度 | 25 | 13 | 7 | 4 | 1 | 0 | 0 | 20 | 5 |
| 集群与远程 | 16 | 5 | 8 | 2 | 1 | 0 | 0 | 0 | 16 |
| 安全与可观测 | 34 | 16 | 17 | 1 | 0 | 17 | 1 | 13 | 3 |
| 运维与工程化 | 80 | 30 | 38 | 9 | 3 | 2 | 1 | 0 | 77 |
| 数据与状态 | 71 | 32 | 34 | 4 | 1 | 11 | 29 | 0 | 31 |
| **合计** | **708** | **328** | **263** | **88** | **29** | **96** | **155** | **141** | **316** |

> 规模档判据：S=≤100 行 / M=100–500 行 / L=500–3000 行 / XL=>3000 行或跨模块实现。合计 S=328、M=263、L=88、XL=29。

### ② 裁剪建议分布

> 任务书给出的三值是「核心 / 可选 / 可裁」。本次盘点补了第四值 **部分**：指该功能点内部一半属于 LoopX 核心范围、一半可整块丢弃（例如「session 管理」这类命令里既有 LoopX 必需的状态查询，也有 CAO 特有的 worker 视图）。

| 一级模块 | 核心 | 部分 | 可选 | 可裁 | 合计 | 占比 |
|---|---|---|---|---|---|---|
| CLI 命令行 | 26 | 22 | 42 | 26 | 116 | 16% |
| MCP 工具 | 7 | 19 | 18 | 15 | 59 | 8% |
| HTTP API | 1 | 71 | 0 | 56 | 128 | 18% |
| Provider 与模型 | 7 | 0 | 5 | 9 | 21 | 2% |
| 终端后端 | 6 | 0 | 2 | 7 | 15 | 2% |
| 工作流引擎 | 11 | 2 | 16 | 5 | 34 | 4% |
| 记忆系统 | 8 | 9 | 21 | 1 | 39 | 5% |
| UI 前端 | 0 | 0 | 0 | 31 | 31 | 4% |
| 插件与扩展 | 0 | 1 | 4 | 34 | 39 | 5% |
| 决策与调度 | 0 | 0 | 20 | 5 | 25 | 3% |
| 集群与远程 | 0 | 0 | 0 | 16 | 16 | 2% |
| 安全与可观测 | 17 | 1 | 13 | 3 | 34 | 4% |
| 运维与工程化 | 2 | 1 | 0 | 77 | 80 | 11% |
| 数据与状态 | 11 | 29 | 0 | 31 | 71 | 10% |
| **合计** | **96** | **155** | **141** | **316** | **708** | 100% |

### ③ 与 LoopX 重叠的功能清单

### ③-1 判定为「是」——LoopX 核心范围内，必须重做（52 项）

| 功能ID | 一级模块 | 功能点 | 重叠说明 |
|---|---|---|---|
| `CA-A01` | CLI 命令行 | `cao --help` / `-V` | ，LoopX 也要有 CLI 入口 |
| `CA-A06` | CLI 命令行 | `cao agent send-message` | ，LoopX 需要消息投递通道 |
| `CA-A07` | CLI 命令行 | `cao agent status` | ，LoopX 需要状态查询 |
| `CA-A08` | CLI 命令行 | `cao agent result` | ，LoopX 需要结果留痕 |
| `CA-A10` | CLI 命令行 | `cao config` | ，LoopX 也需要配置层 |
| `CA-A105` | CLI 命令行 | `cao workflow approve` | ，人工审批点 |
| `CA-A11` | CLI 命令行 | `cao config get` | ，配置读取 |
| `CA-A12` | CLI 命令行 | `cao config set` | ，配置写入 |
| `CA-A13` | CLI 命令行 | `cao config list` | ，配置面 |
| `CA-A14` | CLI 命令行 | `cao config path` | ，配置面 |
| `CA-A33` | CLI 命令行 | `cao info` | ，LoopX 也需要会话自省命令 |
| `CA-A34` | CLI 命令行 | `cao init` | ，LoopX 也要初始化状态层 |
| `CA-A79` | CLI 命令行 | `cao session` | ，会话是 LoopX 的核心对象 |
| `CA-A80` | CLI 命令行 | `cao session list` | ，LoopX 也要列出活跃会话 |
| `CA-A81` | CLI 命令行 | `cao session status` | ，LoopX 需要状态查询 |
| `CA-A82` | CLI 命令行 | `cao session send` | ，LoopX 需要会话内投递 |
| `CA-A83` | CLI 命令行 | `cao shutdown` | ，LoopX 需要会话收尾 |
| `CA-B04` | MCP 工具 | `send_message` | ，LoopX 需要消息通道 |
| `CA-B10` | MCP 工具 | `get_handoff_result` | ，LoopX 需要结果持久化 |
| `CA-B26` | MCP 工具 | `workflow_plan_approval` | ，审批点 |
| `CA-C02` | HTTP API | GET /health | ，LoopX 需要健康检查 |
| `CA-C123` | HTTP API | POST /outcomes | ，LoopX 自学习闭环同类 |
| `CA-C124` | HTTP API | POST /lessons | ，LoopX 自学习闭环同类 |
| `CA-C125` | HTTP API | GET /outcomes | ，LoopX 自学习闭环同类 |
| `CA-C70` | HTTP API | POST /workflows/plans/approve | ，LoopX 决策审批核心同类 |
| `CA-C71` | HTTP API | GET /workflows/runs/{run_id}/plan | ，LoopX 决策审批核心同类 |
| `CA-C74` | HTTP API | GET /workflows/runs/{run_id} | ，LoopX 状态持久化核心同类 |
| `CA-C80` | HTTP API | DELETE /workflows/runs/{run_id} | ，LoopX 也需要数据删除权 |
| `CA-C85` | HTTP API | POST /workflows/runs/{run_id}/resume | ，LoopX 续跑核心同类 |
| `CA-C93` | HTTP API | POST /terminals/{receiver_id}/inbox/messages | ，LoopX 消息投递核心同类 |
| `CA-C94` | HTTP API | GET /terminals/{terminal_id}/inbox/messages | ，LoopX 消息投递核心同类 |
| `CA-F25` | 工作流引擎 | 持久 journal | ，LoopX 也要持久事件流 |
| `CA-F26` | 工作流引擎 | 审批门（plan approval） | ，人工审批点 |
| `CA-H25` | UI 前端 | AG-UI 中断与恢复 | ，LoopX 也需人工介入点 |
| `CA-L04` | 安全与可观测 | Scope 门 | ，LoopX 也需权限分级 |
| `CA-L12` | 安全与可观测 | 审计日志 | ，LoopX 也要审计 |
| `CA-L23` | 安全与可观测 | 事件总线（进程内） | ，LoopX 也需要进程内事件总线 |
| `CA-L25` | 安全与可观测 | 事件日志（环形缓冲） | ，LoopX 需要可回放事件历史 |
| `CA-M10` | 运维与工程化 | 四个 console script | ，LoopX 也要有 CLI 入口 |
| `CA-N01` | 数据与状态 | CAO_HOME_DIR 根目录 | ，LoopX 也需要单一可搬迁状态根 |
| `CA-N02` | 数据与状态 | CAO_HOME_DIR 环境变量覆盖 | ，LoopX 需要状态根可配置 |
| `CA-N06` | 数据与状态 | db/ 目录与 SQLite 主库 | ，LoopX 核心状态层同类 |
| `CA-N32` | 数据与状态 | 表 inbox | ，LoopX 消息投递核心同类 |
| `CA-N34` | 数据与状态 | 表 decision_records | ，LoopX 决策持久化核心同类 |
| `CA-N46` | 数据与状态 | 表 workflow_outcomes | ，LoopX 自学习闭环同类 |
| `CA-N51` | 数据与状态 | 表 workflow_run | ，LoopX 运行状态持久化同类 |
| `CA-N52` | 数据与状态 | 表 workflow_run_step | ，LoopX 任务状态同类 |
| `CA-N53` | 数据与状态 | 表 workflow_run_event | ，LoopX 事件流核心同类 |
| `CA-N55` | 数据与状态 | 表 workflow_plan_approval | ，LoopX 审批门同类 |
| `CA-N56` | 数据与状态 | 数据库迁移器集合 | ，LoopX 需要 schema 演进机制 |
| `CA-N64` | 数据与状态 | 数据保留与清理 | ，LoopX 也需要保留策略 |
| `CA-N65` | 数据与状态 | 年龄不是死亡 | ，LoopX 也要保住活跃任务 |

### ③-2 判定为「部分」——能力相邻，实现路径不同（397 项）

| 一级模块 | 条目数 | 功能点清单 |
|---|---|---|
| CLI 命令行 | 72 | CA-A03 `cao agent`；CA-A04 `cao agent assign`；CA-A05 `cao agent handoff`；CA-A09 `cao agent cancel`；CA-A15 `cao decisions`；CA-A16 `cao decisions status`；CA-A17 `cao decisions set`；CA-A18 `cao decisions tier`；CA-A19 `cao decisions table`；CA-A20 `cao decisions exclude`；CA-A21 `cao decisions tune`；CA-A22 `cao decisions list`；CA-A23 `cao decisions purge`；CA-A25 `cao decisions off`；CA-A27 `cao env`；CA-A28 `cao env set/get/list/unset`；CA-A35 `cao install`；CA-A36 `cao launch`；CA-A37 `cao mcp-server`；CA-A38 `cao memory`；CA-A39 `cao memory doctor`；CA-A40 `cao memory repair`；CA-A41 `cao memory vault status`；CA-A42 `cao memory vault scan`；CA-A43 `cao memory vault reconcile`；CA-A44 `cao memory vault rebuild`；CA-A45 `cao memory vault migrate`；CA-A46 `cao memory list`；CA-A47 `cao memory show`；CA-A48 `cao memory delete`；CA-A49 `cao memory clear`；CA-A50 `cao memory lint`；CA-A51 `cao memory compact`；CA-A52 `cao memory heal`；CA-A53 `cao memory export`；CA-A54 `cao memory import`；CA-A55 `cao memory promote`；CA-A56 `cao memory relationships list/inspect/promote/reject`；CA-A62 `cao profile`；CA-A63 `cao profile list`；CA-A64 `cao profile show`；CA-A65 `cao profile validate`；CA-A66 `cao profile remove`；CA-A67 `cao profile templates`；CA-A68 `cao profile create`；CA-A69 `cao profile find`；CA-A75 `cao schedule`；CA-A76 `cao schedule add/remove`；CA-A77 `cao schedule enable/disable`；CA-A78 `cao schedule run`；CA-A84 `cao skills`；CA-A85 `cao skills add`；CA-A86 `cao skills remove`；CA-A87 `cao skills list`；CA-A88 `cao terminal restore`；CA-A99 `cao workflow`；CA-A100 `cao workflow create`；CA-A101 `cao workflow update`；CA-A102 `cao workflow validate`；CA-A103 `cao workflow list`；CA-A104 `cao workflow get`；CA-A106 `cao workflow delete`；CA-A107 `cao workflow upgrade`；CA-A108 `cao workflow run`；CA-A109 `cao workflow status`；CA-A110 `cao workflow runs`；CA-A111 `cao workflow wait`；CA-A112 `cao workflow result`；CA-A113 `cao workflow resume`；CA-A114 `cao workflow step`；CA-A115 `cao workflow cancel`；CA-A116 `cao workflow events` |
| MCP 工具 | 44 | CA-B01 `handoff`；CA-B02 `assign`；CA-B07 `answer_user_prompt`；CA-B08 `load_skill`；CA-B09 `delete_terminal`；CA-B11 `list_siblings`；CA-B12 `update_metadata`；CA-B13 `find_profiles`；CA-B14 `memory_store`；CA-B15 `memory_recall`；CA-B16 `memory_related`；CA-B17 `memory_forget`；CA-B18 `report_outcome`；CA-B19 `list_outcomes`；CA-B20 `store_lesson`；CA-B21 `workflow_return`；CA-B22 `workflow_run`；CA-B23 `workflow_resume`；CA-B24 `workflow_cancel`；CA-B25 `workflow_start`；CA-B27 `workflow_status`；CA-B28 `workflow_result`；CA-B29 `workflow_list`；CA-B30 `workflow_wait`；CA-B31 `workflow_events`；CA-B32 `workflow_create`；CA-B33 `workflow_update`；CA-B34 `workflow_get`；CA-B35 `workflow_validate`；CA-B38 `cao_fetch_history`；CA-B39 `subscribe_events`；CA-B40 `render_graph_view`；CA-B41 `submit_command`；CA-B42 `list_profiles`；CA-B43 `get_profile_details`；CA-B44 `install_profile`；CA-B45 `launch_session`；CA-B46 `send_session_message`；CA-B47 `read_session_output`；CA-B48 `get_terminal_status`；CA-B49 `get_terminal_output`；CA-B50 `list_sessions`；CA-B51 `get_session_info`；CA-B52 `shutdown_session` |
| HTTP API | 69 | CA-C03 GET /events；CA-C04 GET /events/history；CA-C08 POST /agui/v1/interrupts/{interrupt_id}/resume；CA-C13 GET /agents/profiles；CA-C14 GET /agents/profiles/search；CA-C19 POST /agents/profiles/validate；CA-C20 GET /agents/profiles/schema；CA-C21 GET /agents/profiles/{name}；CA-C23 POST /agents/profiles；CA-C24 PUT /agents/profiles/{name}；CA-C25 DELETE /agents/profiles/{name}；CA-C26 GET /agents/profiles/{name}/source；CA-C30 GET /settings/memory；CA-C39 POST /sessions；CA-C40 GET /sessions；CA-C41 POST /sessions/{session_name}/label；CA-C42 GET /sessions/{session_name}；CA-C43 DELETE /sessions/{session_name}；CA-C44 POST /sessions/{session_name}/terminals；CA-C45 POST /sessions/{session_name}/terminals:operator；CA-C46 GET /sessions/{session_name}/terminals；CA-C47 GET /terminals/{terminal_id}；CA-C50 PATCH /terminals/{terminal_id}/metadata；CA-C52 GET /terminals/{terminal_id}/memory-context；CA-C56 POST /terminals/{terminal_id}/input；CA-C58 GET /terminals/{terminal_id}/output；CA-C59 GET /terminals/{terminal_id}/output/range；CA-C61 POST /terminals/run-step；CA-C62 POST /workflows/validate；CA-C63 GET /workflows；CA-C64 GET /workflows/runs；CA-C65 GET /workflows/{name}；CA-C66 POST /workflows；CA-C67 PUT /workflows/{name}；CA-C68 DELETE /workflows/{name}；CA-C69 POST /workflows/runs/{run_id}/steps/{step_id}/output；CA-C72 POST /workflows/runs；CA-C73 POST /workflows/runs:submit；CA-C76 GET /workflows/runs/{run_id}/steps/{step_id}/transcript；CA-C77 GET /workflows/runs/{run_id}/events；CA-C81 GET /workflows/runs/{run_id}/result；CA-C82 GET /workflows/runs/{run_id}/artifacts；CA-C83 GET /workflows/runs/{run_id}/artifacts/{input_name}；CA-C84 POST /workflows/runs/{run_id}/cancel；CA-C89 GET /graph/{provider}；CA-C90 POST /graph/{provider}/export；CA-C91 GET /handoff-results/{job_id}；CA-C92 DELETE /terminals/{terminal_id}；CA-C96 GET /flows；CA-C97 GET /flows/{name}；CA-C98 POST /flows/validate；CA-C99 POST /flows；CA-C100 PUT /flows/{name}；CA-C101 DELETE /flows/{name}；CA-C102 POST /flows/{name}/enable；CA-C103 POST /flows/{name}/disable；CA-C104 POST /flows/{name}/run；CA-C111 GET /memory/vault/status；CA-C112 GET /memory；CA-C113 GET /memory/export；CA-C114 GET /memory/relationships；CA-C115 POST /memory/relationships；CA-C116 PATCH /memory/relationships/{relationship_id}；CA-C117 POST /memory/relationships/{relationship_id}/promote；CA-C118 POST /memory/relationships/{relationship_id}/reject；CA-C119 DELETE /memory/relationships/{relationship_id}；CA-C120 GET /memory/{key}；CA-C121 DELETE /memory/{key}；CA-C122 DELETE /memory |
| Provider 与模型 | 18 | CA-D01 `kiro_cli`（Kiro CLI，默认）；CA-D02 `claude_code`（Claude Code）；CA-D03 `codex`（Codex CLI）；CA-D04 `kimi_cli`（Kimi CLI）；CA-D05 `qwen_cli`（Qwen Code）；CA-D06 `copilot_cli`（GitHub Copilot CLI）；CA-D07 `opencode_cli`（OpenCode CLI）；CA-D08 `hermes`（Hermes）；CA-D09 `cursor_cli`（Cursor CLI）；CA-D10 `antigravity_cli`（Antigravity CLI）；CA-D11 `omp`（Oh My Pi CLI）；CA-D12 `grok_cli`（Grok Build CLI）；CA-D13 `mcode`（MiniMax Code）；CA-D15 Provider 注册表与生命周期；CA-D16 Provider 基类契约；CA-D17 模型档位（model tiers）；CA-D20 工具权限映射；CA-D21 MCP 配置投递 |
| 终端后端 | 1 | CA-E15 后端配置键 |
| 工作流引擎 | 27 | CA-F01 `cao_workflow.step()`；CA-F02 `cao_workflow.run_step()`；CA-F03 `StepHandle.replayed`；CA-F04 `cao_workflow.emit_output()`；CA-F05 `cao_workflow.get_inputs()`；CA-F06 Shim 异常体系；CA-F07 Shim 身份栅栏；CA-F08 YAML spec 模型与语法校验；CA-F09 YAML `mode: sequential`；CA-F13 YAML step 字段 `when`；CA-F14 YAML step 字段 `next`；CA-F16 YAML step `call: handoff`；CA-F18 YAML step `on_failure`/`retries`；CA-F19 YAML step `params`；CA-F20 YAML step `output_schema`；CA-F21 YAML spec 版本与升级；CA-F22 spec 存储与受控写入；CA-F23 spec 索引；CA-F24 运行时引擎；CA-F27 续跑（resume）；CA-F28 重放（replay）；CA-F29 事件流（journal events）；CA-F30 保留期清理；CA-F31 run 步骤视图；CA-F32 执行清单冻结；CA-F33 执行清单；CA-F34 脚本层订阅与回调 |
| 记忆系统 | 39 | CA-G01 5 个 scope；CA-G02 4 个 memory type；CA-G03 标签体系；CA-G04 `MemoryService` 核心服务；CA-G05 scope 与 scope_id 解析；CA-G06 跨 scope 写入授权表；CA-G07 三因子复合评分；CA-G08 BM25 归一化；CA-G09 召回排序模式；CA-G10 scope 优先级稳定排序；CA-G11 `memory_store` MCP 工具；CA-G12 `memory_recall` MCP 工具；CA-G13 `memory_related` MCP 工具；CA-G14 `memory_forget` MCP 工具；CA-G15 自动注入；CA-G16 精选记忆上下文；CA-G17 注入资格判定；CA-G18 `cao memory lint` 检测器；CA-G19 `cao memory heal` 修复器；CA-G20 `cao memory compact` 压缩；CA-G21 记忆协调（reconcile）；CA-G22 归档导出（OKF）；CA-G23 归档导入；CA-G24 vault 绑定与围栏；CA-G25 vault 解析与读；CA-G26 vault 凭据扫描；CA-G27 vault 派生状态协调；CA-G28 vault 写入与锁；CA-G29 vault 迁移；CA-G30 vault 状态与配置；CA-G31 记忆关系图谱（边）；CA-G32 内容链接解析；CA-G33 知识图谱投影；CA-G34 图谱契约模型；CA-G35 图谱 provider/sink 注册表；CA-G36 图谱缓存；CA-G37 图谱导出 sink；CA-G38 Web 图谱视图；CA-G39 记忆审计日志 |
| UI 前端 | 12 | CA-H06 Profiles 面板 + 编辑器；CA-H07 Memory 面板 + 图谱；CA-H08 Workflows 面板；CA-H09 Flows 面板；CA-H10 Settings 面板；CA-H13 移动端界面；CA-H14 Inbox 面板；CA-H21 AG-UI ambient 平面；CA-H22 AG-UI run 平面；CA-H23 AG-UI capabilities；CA-H26 AG-UI L2 构造库；CA-H30 Ops MCP fleet 面板 |
| 插件与扩展 | 20 | CA-I01 Event Plugin 基类；CA-I02 5 类插件事件；CA-I03 插件注册表与分发；CA-I04 内建插件 `claude_code_memory`；CA-I05 内建插件 `codex_memory`；CA-I06 内建插件 `kiro_cli_memory`；CA-I07 内建插件 `event_log_publisher`；CA-I16 Agent Plugin skill 投影；CA-I17 Agent Plugin MCP 映射；CA-I18 Agent Plugin MCP 投递；CA-I19 Agent Plugin 门控；CA-I23 Skills 加载器；CA-I24 内建 Skill `cao-session-management`；CA-I25 内建 Skill `cao-agent-routing`；CA-I26 内建 Skill `cao-supervisor-protocols`；CA-I27 内建 Skill `cao-worker-protocols`；CA-I28 内建 Skill `cao-memory`；CA-I29 内建 Skill `cao-workflow`；CA-I30 内建 Skill `cao-learning`；CA-I31 内建 Skill `cao-session-liveness` |
| 决策与调度 | 22 | CA-J01 决策引擎；CA-J02 决策点 `model.route`；CA-J03 决策点 `effort.route`；CA-J04 决策点 `provider.route`；CA-J05 任务特征点；CA-J06 决策状态机；CA-J07 策略上限/下限；CA-J08 固定路由表 decider；CA-J11 目录哈希与密钥；CA-J12 决策记录存储；CA-J13 决策遥测；CA-J14 Shadow runner；CA-J16 决策出口（egress）；CA-J17 决策注册表与目标；CA-J18 模型档位映射；CA-J19 定时 flow 服务；CA-J20 Flow 定义模型；CA-J21 调度 CLI；CA-J22 自学习 Phase 1：outcome 捕获；CA-J23 自学习 Phase 1：lesson 存储；CA-J24 自学习 Phase 2：指令提升；CA-J25 学习特性开关 |
| 安全与可观测 | 27 | CA-L01 IdP 鉴权模式；CA-L02 本地令牌模式；CA-L03 默认姿态；CA-L05 本地令牌 scope 映射；CA-L06 JWKS 缓存；CA-L07 鉴权装饰器；CA-L08 MCP 工具白名单；CA-L09 调用方绑定；CA-L10 工具权限映射；CA-L11 Claude Code 强制移除工具；CA-L13 审计读取与清理；CA-L14 OpenTelemetry spans；CA-L15 OpenTelemetry 初始化与 exporter；CA-L16 OpenTelemetry metrics；CA-L17 语义约定与上下文；CA-L18 DNS rebinding 防护；CA-L19 WebSocket Origin 检查；CA-L24 SSE 总线；CA-L26 事件原语归一化；CA-L27 inbox 投递路径 1：立即投递；CA-L28 inbox 投递路径 2：状态事件；CA-L29 inbox 投递路径 3：OpenCode 轮询；CA-L30 inbox 投递路径 4：协调扫描；CA-L31 收件箱并发控制；CA-L32 提交确认与重投；CA-L33 启停受保护提示；CA-L34 审计脱敏 |
| 运维与工程化 | 13 | CA-M11 构建后端与包清单；CA-M13 可选依赖 otel；CA-M15 cao.deciders 入口点；CA-M16 cao-server 启动参数；CA-M32 CodeQL workflow；CA-M34 Secret Scan workflow；CA-M46 gitleaks 配置与 pre-commit；CA-M58 测试目录 test/cli；CA-M59 测试目录 test/mcp_server；CA-M61 测试目录 test/decisions；CA-M64 测试目录 test/e2e；CA-M66 测试目录 test/security；CA-M67 测试目录 test/models |
| 数据与状态 | 33 | CA-N04 settings.json 统一配置；CA-N07 logs/ 与 logs/terminal/；CA-N10 server.lock 服务独占锁；CA-N12 agent-store/；CA-N17 memory/ 记忆库目录；CA-N18 workflows/ 规格目录；CA-N19 flows/ 定时流程目录；CA-N20 decisions.halt 熔断文件；CA-N21 decisions-egress.lock；CA-N27 workflow-script-scratch/；CA-N28 表 session_incarnations；CA-N30 表 terminals；CA-N33 表 delegation_edges；CA-N35 表 launch_records；CA-N37 表 memory_metadata；CA-N38 表 vault_note；CA-N39 表 vault_exclusion；CA-N44 表 memory_relationships；CA-N45 表 project_aliases；CA-N47 表 flows；CA-N48 表 handoff_results；CA-N49 表 idempotency_keys；CA-N50 表 workflow_index；CA-N54 表 workflow_run_seq；CA-N57 会话创建流程；CA-N58 会话列举与前缀过滤；CA-N59 会话删除的前缀保护；CA-N60 终端创建与幂等；CA-N61 终端行删除的原子化；CA-N62 终端状态枚举；CA-N69 记忆过期清理；CA-N70 项目身份解析；CA-N71 五种记忆 scope |

### ③-3 判定为「否」——LoopX 定位明确不做，整块可丢（259 项）

| 一级模块 | 条目数 | 典型内容 |
|---|---|---|
| CLI 命令行 | 27 | fleet / worker / remote / plugin / tui / update 等 CAO 专有子命令 |
| MCP 工具 | 12 | 决策工具与 MCP App 专有工具 |
| HTTP API | 48 | provider、插件、集群、AG-UI、运维专用端点为主 |
| Provider 与模型 | 3 | 13 个 provider 适配器本体与 Kiro 专属机制 |
| 终端后端 | 14 | tmux / herdr / herdr-app 后端细节 |
| 工作流引擎 | 5 | YAML parallel / pipeline / loop 与 reserved step 构造 |
| UI 前端 | 18 | 全部前端界面与协议视图 |
| 插件与扩展 | 19 | Event Plugin 与 Agent Plugin 机制 |
| 决策与调度 | 3 | decider 包、模型目录与匹配器 |
| 集群与远程 | 16 | fleet / worker / broker / K8s / Remote CAO 全套 |
| 安全与可观测 | 3 | gitleaks / trivy 等仓库级扫描 |
| 运维与工程化 | 66 | CI、发布、devcontainer、测试目录等工程化资产 |
| 数据与状态 | 25 | — |

---

## 2. 盘点结论与已知缺口

**总量**：708 个功能点，覆盖 14 个一级模块。

**精简版可裁的部分**：按「可裁」统计共 316 项（占 44.6%），集中在 UI 前端（31/31）、集群与远程（16/16）、插件与扩展（34/39）、运维与工程化（77/80）四个模块——这四块基本可以整块丢弃。核心必留的是：CLI 命令面、数据与状态（71 项里 11 项核心 + 29 项部分）、安全与可观测（17 项核心）、HTTP API 的写操作面（128 条里 71 条判为「部分」）。

**几个可直接借用的设计**：
- **journal 即真相源**（`services/workflow_journal.py`，1900 行）：run/step/event/seq 四张表，续跑、重放、审计全部从它派生。这是 LoopX「decisions 与 evidence 跨会话持久」最值得抄的一块。
- **审批门 + plan_id**（`services/approval_gate.py`）：先算 plan 标识，未批准直接 403 带着 plan_id 返回，把「人工批准」做成协议的一部分而不是 UI 约定。
- **收件箱的并发模型**：进程内 per-terminal 锁 + 跨进程 `server.lock` flock，两个层次解决同一问题（`docs/inbox-delivery.md:19-30`）。
- **决策平台的三态设计**（off/shadow/on）让新能力可以先「只记录不生效」地上线——这个模式 LoopX 引入新决策点时同样适用。

**明确不要抄的**：tmux/herdr 后端抽象、13 个 provider 适配器（`providers/` 合计 28089 行）、Rust TUI（`tui/` 合计 27547 行）、MCP Apps 与 AG-UI 协议面、K8s broker/Remote CAO 集群面。

**已知缺口（本次盘点未覆盖）**：
1. `docs/feature-map/` 只写完 4/17 个领域，其余 13 个标着 "to come"——这是 CAO 自己承认的文档债（见 M 模块）。
2. HTTP API 128 条路由的**实际响应体字段**未逐条实跑验证，语义来自 handler docstring 与源码。
3. `api/main.py` 前 2344 行的内嵌辅助函数未逐函数拆解，只按路由边界归入 C 模块。
4. LoopX 尚无实现，「与 LoopX 重叠」一列是基于其 README 定位（local-first control plane、持久化 goals/tasks/decisions/evidence）的推断，不是代码级比对。
5. 任务书提到的数量与源码实测有出入，本文件一律以源码为准：内嵌 MCP 工具 **35 个**（非 33，`handoff`/`assign` 各有两个重载版本），内建 Skill **16 个**（非 17），YAML `parallel`/`pipeline`/`loop` **仅校验不执行**。

---

*盘点方式：只读源码（commit `372500b`）+ 仓库内文档交叉验证；未运行 CAO 本身，未修改任何上游文件。*
