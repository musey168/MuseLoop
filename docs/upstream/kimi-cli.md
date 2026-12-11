# Kimi CLI Provider

本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

## 概览

Kimi CLI provider 驱动 Moonshot AI 的编码助手 CLI。目前同一个 `kimi` 命令名下存在**两种互不兼容的 TUI**，museloop 用同一个 provider 同时支持两者：

| | **Legacy** — `kimi-cli` (MoonshotAI) | **Kimi Code** — `agent-core-v2` |
|---|---|---|
| 提示符 | `✨` / `💫` emoji，行内 | 带框输入区（`╭─ │ > │ ╰─`） |
| 回复项目符号 | `•` (U+2022) | `●` (U+25CF，颜色 253) |
| 推理样式 | 灰色 244 + 斜体 | 灰色 244 + 斜体 |
| 工作指示器 | 单独的月相（`🌕`） | 盲文（`⠙ working…`） |
| 空闲提示 | — | 轮播的 `🌕 · Tip: …` 行 |
| Agent profile | YAML，`extend: default` | Markdown，`${base_prompt}` |
| MCP 配置 | `--mcp-config '<json>'` | **无该参数** — 只能用用户级 `mcp.json` |
| 无人值守参数 | `--yolo`（自动批准所有确认） | `--auto`（Never Ask） |
| 工作目录 | 每个 worker 的临时目录（`cd`） | 终端真实 cwd |
| 并发 | 每个目录一个实例（加锁） | 无按目录锁 |
| 超时配置 | 改写 `~/.kimi/config.toml` | 启动作用域的 `KIMI_MCP_*_TIMEOUT_MS` |

方言选择基于能力（capability）判定：museloop 绝不从版本号推断方言。CODE 路径已针对 Kimi Code **0.43.1** 做过端到端验证。兼容处理还覆盖了 Kimi Code **2.3** 的 `❯` 提交标记和改名后的工作区信任选项。最初的本地兼容检查针对 **2.3.3**，覆盖工作区信任以及带文本与工具输出的多轮请求；合成的回归用例覆盖了完成判定与内容提取的边界情况。这些检查并未构成完整的 2.3 provider E2E 覆盖。对 Kimi Code 2.0.0 只检查了 `--help` 中相同的能力参数，并非完整的 2.0.0 TUI/E2E 支持。

## 前置条件

- **Kimi CLI**：legacy —— `brew install kimi-cli` 或 `uv tool install kimi-cli`。
  Kimi Code —— 自行安装到 `~/.kimi-code/bin/kimi`。
- **认证**：legacy —— `kimi login`。Kimi Code —— `kimi login`（设备码流程）。
- **tmux 3.3+**

验证安装：

```bash
kimi --version
```

## 快速开始

```bash
# Authenticate
kimi login

# Launch with museloop
museloop launch --agents code_supervisor --provider kimi_cli
```

方言自动检测，无需任何配置来选择。

## 原生 Swarm 模式

Kimi Code profile 可设置 `kimiSwarm: true`，在第一个任务前进入原生 swarm 模式；也可设置 `kimiSwarm: false` 跳过自动激活。省略该字段则继承操作者的 `MUSELOOP_KIMI_SWARM_DEFAULT` 设置，该项默认关闭，除非显式启用。这只是一个模式开关：它不会把 `AgentSwarm` 或其他工具加入原生 `tools` 白名单。只读 profile 保留其原有的运行时工具限制。

`kimiSwarmMaxConcurrency` 接受 1 到 10 的整数。操作者侧的受限运行时策略默认每批 `AgentSwarm` 最多 10 个并发子代理，而不是整个会话累计 10 个子代理，也不是 museloop 各 worker 共享同一预算。从启动 shell 捕获到的更小上限会被保留。设置 `kimiSwarm: false` 并不能绕过该资源策略；只要工具可用，由工具触发的 swarm 依然受该上限约束。

原生的 Kimi 2.1.1 重试调度器在 provider 触发限流后并未强制执行其环境并发上限。因此启用该策略要求可执行文件的重试路径已经修复并经过测试。在 museloop server 上把 `MUSELOOP_KIMI_SWARM_CAP_SHA256` 设为该可执行文件的 SHA256，并设置 `MUSELOOP_KIMI_SWARM_DEFAULT=1` 以默认启用启动时的 swarm。museloop 会在每次受管的原生启动前校验由启动 shell 实际解析到的可执行文件，拒绝不匹配的替换品。显式设置 profile 上限时同样需要校验。未配置、默认关闭的启动保持原有行为，也不宣称已强制执行上限。

museloop 将 `/swarm on` 作为启动控制命令运行，并要求 Kimi 原生的激活确认后才投递工作。它不把该命令或其状态条目计为已执行任务。Legacy Kimi CLI 行为保持不变。

为完成归属判定，museloop 保留当前这一代对话的原始记录，存在一个匿名 spool 中，最多占用 64 KiB，超出后溢写到临时磁盘。它会在下一次派发、缓冲区代际重置或终端清理时关闭该 spool。这样在滚动缓冲区被裁剪之后，引用内容与私有输出的归属仍然保留。最终答案校验可能临时读取完整的一代输出，因此非常大的轮次需要与该轮输出量成比例的磁盘与瞬时内存。如果记录失败，museloop 会丢弃已缓存的完成证据，并要求重新生成一代后才信任最终答案证明。活跃的实时面板优先于较早记录的完成状态。

## 方言检测

provider 对解析到的 `kimi` 二进制文件的 `--help` 进行**每个二进制身份一次**的探测，并按其能力参数分类：

| 方言 | 能力参数（任一即可） |
|---|---|
| Legacy | `--mcp-config`、`--mcp-config-file` |
| Kimi Code | `--auto`、`--agent-file`、`--output-format` |

关键规则：

- **绝不使用版本号字符串。** 版本号字符串只是一种声称，选项表才是事实。Kimi Code 和 `kimi-cli` 共用 `kimi` 命令名，且曾在重叠的版本号下发布过。
- **整词匹配。** `--agent` 不能匹配 `--agent-file`。
- **失败即关闭。** 无法识别的选项表得到 `UNKNOWN`，provider 拒绝启动而不是猜测。
- **只缓存成功的探测结果**，键为 `(absolute path, st_mtime_ns, st_size)`。`UNKNOWN` 结论不得变成粘滞状态——否则启动时一次临时的 PATH 问题就会在进程整个生命周期内禁用该 provider。
- 探测**在启动 shell 的环境中运行**，其绝对二进制路径会被原样复用于 `exec`。探测的是一个 PATH，而 tmux 启动的是另一个，这正是 PR #664 的缺陷类别。
- **任何动态内容都不会为 pane shell 做引号处理。** 探测程序和启动行都是 POSIX 文本，而 POSIX 引号不等于 fish 引号：
  `shlex.quote` 会把内嵌的撇号渲染成 `'\''`，`fish` 遇到反斜杠在前时会提前结束（`Unexpected end of string`，退出码 127），而 `\\` 在 `fish` 中表示一个反斜杠，在 POSIX `sh` 中表示两个。因此 museloop 把 POSIX 文本写入一个临时目录中的脚本，该目录路径取自 shell 安全字符集，并且只键入一条固定、无引号的调用（`/bin/sh <script> [<probe file>]`）。pane 的 shell —— 无论它是什么 —— 没有任何内容需要展开、拆分或去引号，而带有恶意字符的操作者临时根目录会被回退到安全目录，而不是被搬运过去。
- 探测程序由显式选定的 `/bin/sh` 执行，且作为 pane shell 的子进程启动，因为 pane shell 是操作者的选择：
  `fish` 无法解析 `${VAR:-default}`，会在报告任何信息之前就失败。
  该子进程继承 pane 的 `PATH`、`HOME` 和 `KIMI_CODE_HOME`，因此
  `command -v kimi` 观察到的仍与被启动的 `kimi` 所见完全一致，
  探测与 exec 指向同一个文件。

## Kimi Code 路径

### 完成判定与消息提取

对于实测的 2.3 提交布局（`❯`），museloop 在确认一个看起来就绪的轮次之前会检查当前可见的 pane。pane 必须显示就绪状态/页脚和带框输入区，且没有实时 spinner，也没有活跃的信任或权限对话框。工具调用结束或显示了答案文本都不能覆盖可见的 spinner、活跃对话框或非就绪的 pane。这些检查依据的是可观察的终端输出，而不是模型内部状态的独立信号。

当这些就绪检查通过，且本轮（若有最后一次工具调用，则在其之后）存在可发布的最终答案时，该轮次可以在**没有额外延迟的情况下**变为 **COMPLETED**。轮次也可能只以工具输出或推理结束，没有最终文本。此时 museloop 会等待就绪输入区上方的可见记录在 **2 秒**内保持不变，然后才报告 **COMPLETED**。仅光标重绘以及输入区下方自定义状态行的变化不会重启该等待。记录变化或新一代输出会重启等待，而实时 spinner、活跃对话框或非就绪的 pane 不会因时间流逝而变成完成。该间隔是就绪检查，不是任务超时。检测期间如果输出了内容，每个状态结论仍会被丢弃。因此，比状态轮询更快的连续重绘可能延迟完成，直到某次轮询恰好落在两次写入之间，尽管稳定期观察结果仍被保留。

完成与答案可用性是两回事：`get_output` 带 `mode=last` 时，在没有可发布最终答案或没有可靠答案边界的情况下仍会报告提取错误。它不会用推理、纯工具输出、更早的答案或回显的提示符来替代。同步的 `museloop session send` 会报告取答案失败并以 **1** 退出；等待期间 Ctrl-C 仍以 **130** 退出。

这项额外的稳定期检查由记录到的 `❯` 提交语法选择，而不是版本号比较。更早使用 `✨` 的 CODE 提交保留原有的完成行为，包括答案已滚出可见 pane 的情形；它们不会获得这 2 秒等待。[Legacy TUI 状态规则](#状态检测)保持不变。

### 工作目录

终端自身的工作目录*就是* Kimi 的 cwd。provider 有意**不发出 `cd`**：git 根解析、仓库 `AGENTS.md` 发现、项目 MCP 发现以及会话命名空间都依赖它。Legacy 的临时 cwd 变通做法存在，只是为了绕开一个 Kimi Code 并未拥有的按目录锁。

### 每个 worker 的 `KIMI_CODE_HOME`

`KIMI_CODE_HOME`（默认 `~/.kimi-code`）是 Kimi Code 为 MCP 成员关系暴露的**唯一**重定向手段——既没有启动作用域的 MCP 参数，也没有 MCP 配置的环境变量覆盖。因此按 worker 的 MCP 隔离就意味着按 worker 的 home：

```
worker A -> <provider_temp>/kimi-home A -> mcp.json A
worker B -> <provider_temp>/kimi-home B -> mcp.json B
```

单一共享 home **不是**有效替代方案：两个 museloop profile 可能声明不同的 `mcpServers` 表面（worker A：`museloop` + `github`；worker B：`museloop` + `postgres`），而一个 `mcp.json` 无法同时表达两者。

运行时 home 基于*有效的源 home* 构建——由解析出 `kimi` 二进制的同一个启动 shell 解析，绝不来自 `museloop-server` 自身的环境（后者可能不同）。

**复制**（采用白名单而非黑名单，这样未来某个 Kimi 版本新造出的运行时状态目录就不会泄漏到每个 worker）：

| 类别 | 条目 |
|---|---|
| 文件 | `config.toml`、`tui.toml`、`AGENTS.md`、`mcp.json` |
| 目录 | `skills/`、`plugins/`、`credentials/` |
| 快照 | `workspace-trust/`（见下文——安全输入，而非普通状态） |

`config.toml` 和 `mcp.json` 以 `0600` 写入；`credentials/` 按文件 `0600` 复制；home 本身为 `0700`。

**不复制。** 会话、日志、更新、缓存和遥测状态都留在原地，这样 N 个 worker 不会互相破坏会话，也不会共享会话索引。`iter_forbidden_runtime_state()` 的存在正是为了让测试可以证明这一点。

**`workspace-trust/` 会被快照**（A4）。它既不是普通运行时状态，也不是普通用户语义：它记录的是操作者已经在正常 Kimi 中做过的决定，而 Kimi 会查阅它来决定是否要弹出信任对话框。把它留在原地会导致在每个终端上重复询问一个操作者已经回答过的问题，从而让服务器级显式启用成为唯一的无人值守路径。

该存储按**不透明字节**复制——museloop 从不解析、以它为键或重新生成记录模式，因为只有 Kimi 决定「受信任」意味着什么。运行时副本是真实目录里的真实文件，所以 worker 生命周期内 Kimi 写入的记录只会落在一次性 home 中。复制策略：

| 源形态 | 行为 |
|---|---|
| 真实目录 | 递归快照；目录 `0700`，记录 `0600` |
| 顶层符号链接 | **拒绝** — 不继承任何内容，记录警告 |
| 不是目录 | 拒绝，记录警告 |
| 存储内部的符号链接 | 跳过该条目（不落地、不跟随） |

这些拒绝是有意为之：跟随一个符号链接的信任存储会把它指向的任意存储纳入进来，而那可能并不属于用户；快照内保留的链接则是一条通回外部的路径。被拒绝的存储只意味着 worker 回落到下面的常规信任策略。

**`bin/` 是引用而非复制**——它装着 Kimi 自管理的约 175 MB 二进制文件，而每个由 museloop 管理的 worker 都以禁用自动更新的方式运行它。已知并接受的风险：它是唯一仍可能回连到真实 home 的条目，且如果源 `bin/` 本身就是符号链接，运行时 home 会得到一个「链接指向链接」。

**符号链接形式的保留条目。** 如果 `skills/`、`plugins/` 或 `credentials/` 是顶层符号链接，则复制目标的*内容*，绝不复制链接本身，因此无法通过它写回。目标不是目录、或指向源 home 及其任一祖先的链接会被拒绝、记录日志，并登记在 `skipped_dirs` 中——home 仍能构建，因此病态链接只会降级一个条目而不是阻塞启动。保留树*内部*的链接按链接复制，绝不穿透。`workspace-trust/` 有意**不**遵循该规则——见上文。

`cleanup()` 精确移除 `<provider_temp>/kimi-home`，并在 home 是符号链接时解除链接而不跟随它。

### 工作区信任——继承一个，或全部显式启用

Kimi Code 拒绝在未受信任的文件夹中运行。museloop 识别实测到的两套信任对话框标签：

| 选项 | 0.43.1 标签 | 2.3 标签 |
|---|---|---|
| 授予工作区信任 | **Trust this folder** | **Trust and continue** |
| 拒绝工作区信任 | **Don't trust** | **Exit** |

在 0.43.1 上，实测选择 **Don't trust** 会立即以退出码 0 退出进程：没有 TUI，也没有轮次。选择信任选项则允许 Kimi 运行，并为该文件夹记录信任。改名的 2.3 标签不改变下面 museloop 的显式启用策略。

由于该对话框对**任何**未受信任的 cwd 都会触发——即使仓库没有项目 MCP 文件——又由于 museloop 为每个终端构建全新的 `KIMI_CODE_HOME`，信任对可用的 worker 而言不是可选项。

但*授予*信任是一个安全决策，因为信任一个文件夹会：

- **启动该仓库的项目 MCP server**——直接从检出内容中读取的任意命令（`.mcp.json` 和 `.kimi-code/mcp.json` 都会被发现），以及
- **加载该仓库的项目 `AGENTS.md`**，也就是指令。

若在操作者不控制的文件夹中启动 worker，它就会在没有人在环的情况下执行该文件夹的命令。**museloop 默认不授予信任。** 它拒绝回答对话框，并以一个指明文件夹的可操作错误让终端失败。

有两种受支持的解决方式，它们并不等价。

#### 方式 A —— 预信任一个工作区（推荐）

在那个仓库中用你平常的 `KIMI_CODE_HOME` 正常运行一次 `kimi`，并选择
**Trust this folder**（0.43.1）或 **Trust and continue**（2.3）：

```bash
cd /path/to/repo && kimi      # then choose the workspace-trust option
```

Kimi 会把该决定记录在 `$KIMI_CODE_HOME/workspace-trust/`。此后该文件夹中每一个 museloop 终端都**通过运行时 home 快照继承该记录**，因此 Kimi 认为该文件夹已受信任，不再弹对话框——museloop 无需做任何决定。这是范围最窄的选择：它只信任恰好是你审阅过的那些仓库。

#### 方式 B —— 服务器级自动信任（范围更广）

在 **museloop-server** 环境中设置：

```bash
MUSELOOP_KIMI_CODE_TRUST_WORKSPACE=1
```

这允许 museloop 自己回答对话框，向**终端启动所在的任何文件夹**授予信任——包括你从未审阅过的文件夹。这严格比方式 A 更宽，因此不推荐作为默认；除非你经常在未预信任的文件夹中启动终端，否则请优先用方式 A。

可接受的真值取值为 `1`、`true`、`yes`、`on`（不区分大小写，去除首尾空白）。其他一切取值——包括未设置、`0`、`false` 和拼写错误——都意味着「不授予」，因此出错时是失败即关闭。

该变量是 museloop 自己的策略开关，**不会**导出给 Kimi：0.43.1 没有暴露 `--trust` 参数，其信任记录
（`$KIMI_CODE_HOME/workspace-trust/wd_<name>_<sha256[:12]>`，内容为
`{"root": …, "trustedAt": …}`）是未公开的磁盘格式，museloop 将其视为不透明数据。

#### 各种情况下的结果

| 源 home 的状态 | 显式启用 | 结果 |
|---|---|---|
| 文件夹已受信任 | 未设置 | 无对话框；Kimi 运行；museloop 不做任何决定 |
| 文件夹未受信任 | 未设置 | 弹对话框；museloop 不发送任何按键；终端以如下错误失败 |
| 文件夹未受信任 | `=1` | 弹对话框；museloop 精确识别后接受 |
| 信任存储是符号链接 | 任意 | 不继承任何内容；回落到上面各行 |

即便显式启用，处理逻辑仍然**只做精确识别**：必须恰好出现该对话框（标题 + 导航提示 + 可识别的选项集），对话框指明的工作区必须等于 pane 的实际工作目录，并且选项必须可读。museloop 把 *Trust and continue* 归一化为 *Trust this folder*，把 *Exit* 归一化为 *Don't trust*。若信任选项已被选中则直接接受；否则 museloop 以确定的方式导航、重新读取 pane、验证标记已移动，然后才发送 Enter。任何其他结果——未知布局、无法读取选项、工作区不匹配——都失败即关闭，不发送按键。绝不会盲发 Enter。

无论哪种情况，Kimi 在运行期间写入的信任记录**只会**落在一次性的运行时 home 中。真实的 `$KIMI_CODE_HOME/workspace-trust/` 绝不会被 museloop worker 写入，因此方式 B 保持为每次启动的行为，而不是对你持久信任存储的静默改动。

### MCP Server 配置

Kimi Code 中没有启动作用域的 MCP 参数。Profile 的 MCP server 会被合并进运行时 home 的 `mcp.json`：

```json
{
  "mcpServers": {
    "museloop-mcp-server": { "command": "…", "args": ["…"] }
  }
}
```

合并语义已冻结且确定：

- **profile 中的 server 覆盖同名的用户级 server。** profile 是显式选择的、针对本次启动的配置；用户文件只是环境性的。
- 每个 profile 条目都会经过 `resolve_mcp_server_config`，因此打包的
  `museloop-mcp-server` 会像在 legacy 路径上一样变成与 PATH 无关的调用。
- `MUSELOOP_TERMINAL_ID` **不会**逐 server 注入。Kimi Code 的 stdio MCP
  子进程继承父环境，因此启动行只需为所有 server（包括用户级的）导出一次。
  profile server 上显式的 `env` 块会被保留，只有一个例外：声明的 `MUSELOOP_TERMINAL_ID`
  会被替换为启动该终端自身的 id 并记录日志（#1062），因为 museloop MCP 的门控基于它鉴权。

### MCP 超时——毫秒

Kimi Code 从 `config.toml` **或**这些启动作用域的环境变量绑定 `[mcp] startup_timeout_ms` / `[mcp] tool_timeout_ms`。
每 server 的 `startupTimeoutMs` / `toolTimeoutMs` 会覆盖它们。

museloop 在启动行上设置：

| 绑定 | 取值 | 含义 |
|---|---|---|
| `KIMI_MCP_STARTUP_TIMEOUT_MS` | `60000` | 60 秒 —— Kimi 自身 30 秒默认值的 2 倍，足以完成冷启动的 `museloop-mcp-server` 导入 |
| `KIMI_MCP_TOOL_TIMEOUT_MS` | `600000` | 600 秒 —— 保留 museloop 的 legacy 交接预算 |

两者都是**毫秒**，这一点是对着 Kimi Code 0.43.1 捆绑的源码核实过的，而非假定：
这些环境绑定通过一个解析器读取，其函数体是 `Number(raw)`，仅在
`Number.isInteger(parsed) && parsed >= 1 && parsed <= 2147483647` 时被接受，
其 schema 为 `McpTimeoutMsSchema = number().int().min(1).max(2147483647)`。

profile 的单个 `timeout` 字段会映射到两个 per-server 字段，并被夹紧到
`1 … 2147483647`；`timeout` 键本身会被丢弃，因为它不属于 Kimi 的 server schema。
超出范围的环境取值会被 Kimi 静默忽略并回落到配置默认值——这正是 museloop 总是
显式设置两者的原因。

### Agent Profile

Kimi Code 通过 `--agent-file` 接受 **Markdown** 形式的 agent 文件，而不是 YAML。museloop
在运行时 home 旁边写一个启动作用域的文件：

```markdown
---
name: museloop-kimi-<terminal-id>
description: "museloop launch-scoped agent for terminal <terminal-id>"
---

${base_prompt}

<museloop's system prompt>
```

`${base_prompt}` 会在 museloop 自己的文本**之前**输出，且 museloop 从不对它插值。
它是 Kimi Code 针对内置基础提示词的替换点，因此先输出它*追加*的是 museloop 的指令到
Kimi 的基础提示词之后，而不是替换整个提示词。若在 museloop 里替换掉它，会悄悄丢掉
Kimi 自己的指令——正是 PR #664 的失败类别。

frontmatter 的 `name` 必须是非空的 kebab-case，而终端 id 不是；provider 会将其 slug 化为 `museloop-kimi-<slug>`。

## Legacy 路径

本节内容仅在检测结果解析为 legacy `kimi-cli` TUI 时适用。

### 状态检测

| 状态 | 模式 | 说明 |
|--------|---------|-------------|
| **IDLE** | 底部出现 `💫` 或 `✨`（可带 `username@dirname` 前缀） | 提示符可见，可以输入 |
| **PROCESSING** | 底部没有提示符 | 正在流式输出回复 |
| **COMPLETED** | 底部有提示符 + 已锁存标志（检测到用户输入） | 任务已完成 |
| **ERROR** | `Error:`、`APIError:`、`ConnectionError:` 模式 | 检测到错误 |

#### 提示符符号

- **💫**（眩晕）：思维模式开启（默认行为）
- **✨**（闪光）：思维模式关闭（`--no-thinking` 参数）

provider 用模式 `(?:\w+@[\w.-]+)?[✨💫]` 匹配这两种符号。`username@dirname` 前缀是可选的，
以同时支持 v1.20.0+（纯 emoji）和更早的版本。

### 消息提取

从终端输出中提取回复（支持两种格式）：

**v1.20.0+（行内提示符格式）：**
1. 找到最后一行带输入的提示符（`💫 message text`）
2. 收集该行与下一个纯提示符（`💫`）之间的全部内容
3. 过滤掉思维条目（灰色 ANSI 样式 `•` 行）

**v1.20.0 之前（输入框格式）：**
1. 找到最后一个用户输入框（边框为 `╭─` / `╰─`）
2. 收集该框结束处与下一个提示符之间的全部内容
3. 过滤掉思维条目

**回退**（长回复导致标记滚出捕获范围）：提取直到最后一个空闲提示符的全部内容，并过滤掉 TUI 装饰元素。

### 思维条目与回复条目

思维行和回复行都使用 `•`（项目符号）前缀。provider
借助原始终端输出中的 ANSI 颜色码区分两者：

- **思维**：`\x1b[38;5;244m•`（灰色 244 + 斜体）
- **回复**：不带 ANSI 颜色前缀的普通 `•`

Kimi Code 用颜色 253 的 `●` 表示答案。24 位（`38;2;R;G;B`）项目符号只有在其通道接近灰色
（跨度 ≤ 16）时才算推理；实测的答案颜色 253 则明确指向另一个方向。这种不对称是
有意为之：Kimi 自身的两种样式都是灰阶的，因此真彩色行宁可判为*推理*，误判答案会
抛出提取错误（响亮失败），而误判的推理行静默泄漏进消息则不会。

### Agent Profile

Legacy profile 是**可选的**。如果提供，provider 会：

1. 创建一个扩展 Kimi 内置 `default`
   agent 的临时 YAML agent 文件
2. 把系统提示词写入一个单独的 markdown 文件
3. 通过 `--agent-file` 传入该 agent 文件

```yaml
version: 1
agent:
  extend: default
  system_prompt_path: ./system.md
```

provider 的 `cleanup()` 方法被调用时，临时文件会自动清理。

### MCP Server 配置

agent profile 中的 MCP server 通过 `--mcp-config` 以 JSON 字符串传入：

```bash
kimi --yolo --mcp-config '{"server-name": {"command": "npx", "args": ["-y", "museloop-mcp-server"]}}'
```

#### 传输方式选择

Kimi CLI 把每份 `--mcp-config` 文档交给 FastMCP。FastMCP 的远程 server
模型没有 `type` 字段，当 `transport` 缺失时，它会根据 URL 的*路径*推断：
路径以 `/sse` 结尾则是 `sse`，否则是 Streamable HTTP。因此一个声明为 SSE、
却发布在 `/events` 的 server 会以 Streamable HTTP 启动，而一个 Streamable HTTP、
却发布在 `/sse` 的 server 会以 SSE 启动。

museloop 会从 [agent plugin](agent-plugins.md) server 的可移植 `type` 显式写出
FastMCP 的 `transport`，这样选中的是声明的协议，而不是从 URL 拼写去猜。
`cwd` 会原样透传，并由 FastMCP 对 stdio server 生效。不带 `type` 的条目——
手写的 profile 条目——会完全按原样保留，FastMCP 自身的推断对它依然适用。

#### MCP 工具调用超时

Kimi CLI 默认的 MCP 工具调用超时是 60 秒
（`~/.kimi/config.toml` 中的 `tool_call_timeout_ms=60000`）。这对
`handoff` 操作来说太短了——它要创建 worker 终端、等待完成并
提取输出，经常超过 60 秒。

当配置了 MCP server 时，provider 会自动修改 `~/.kimi/config.toml`，
把 `tool_call_timeout_ms` 设为 `600000`，把超时提高到 600 秒（10 分钟），
与 museloop 默认的交接超时一致。原值会在 `cleanup()` 期间恢复。这与
Antigravity CLI provider 使用的直接改写配置文件模式相同
（`~/.gemini/config/mcp_config.json`）。

**为什么不用 `--config` 参数？** Kimi CLI 的 `--config` 参数会让它绕开
默认配置文件（`~/.kimi/config.toml`），从而破坏 OAuth 认证——
CLI 会显示 "model: not set"，`/login` 也无法工作。直接修改配置文件可以避免这个问题。

没有这个覆盖，supervisor Kimi CLI agent 在 60 秒后就会收到
`ToolError("Timeout while calling MCP tool handoff")`，尽管 worker 仍在处理中。

注意与 Kimi Code 的对比：后者完全不需要改写配置文件——
它的超时通过启动作用域的环境绑定传递。

#### MUSELOOP_TERMINAL_ID 转发

Kimi CLI 不会自动把父 shell 的环境变量转发给 MCP 子进程。provider 显式把
`MUSELOOP_TERMINAL_ID` 注入每个 MCP server 配置的 `env` 字段，使 `handoff`、`assign`
这类工具能在同一个 tmux 会话中创建新的 agent 窗口（而不是创建独立会话）。
已有的 `env` 条目会被保留，已存在的 `MUSELOOP_TERMINAL_ID` 取值永远不会被覆盖。

### 命令参数

| 参数 | 用途 |
|------|---------|
| `--yolo` | 自动批准所有工具动作确认 |
| `--agent-file FILE` | 自定义 agent YAML 文件 |
| `--mcp-config TEXT` | MCP server 配置（JSON，可重复） |
| `--work-dir DIR` | 设置工作目录 |
| `--no-thinking` | 关闭思维模式（提示符变为 ✨） |

## 实现说明

### Provider 生命周期

**Legacy：**

1. **初始化**：创建唯一临时目录 → 在
   `~/.kimi/config.toml` 中设置 MCP 超时（若配置了 MCP server）→ 等待 shell → 发送
   `cd <tempdir> && env -u COLORTERM TERM=xterm-256color kimi --yolo` → 等待
   IDLE 或 COMPLETED（最多 120 秒）
2. **状态检测**：检查底部 50 行中的空闲提示符模式
   （行尾锚定）
3. **消息提取**：基于行的方案，同时映射原始输出与净化输出，
   用于思维过滤
4. **退出**：发送 `/exit` 命令
5. **清理**：删除临时 agent 文件，恢复 `config.toml` 中的 MCP 超时，
   重置状态

**Kimi Code：**

1. **初始化**：在启动 shell 中探测二进制 + 方言 + 源
   `KIMI_CODE_HOME` → 构建运行时 home 并合并 MCP server → 在终端真实 cwd 中启动
   `env -u COLORTERM KIMI_CODE_HOME=… MUSELOOP_TERMINAL_ID=… TERM=xterm-256color
   KIMI_MCP_*_TIMEOUT_MS=… KIMI_*_NO_AUTO_UPDATE=1 <binary> --auto [--model M]
   [--agent-file P]` → 回答工作区信任对话框（仅在显式启用时）和升级提示 → 等待 IDLE 或 COMPLETED
2. **状态检测**：缓冲区路径与渲染屏幕路径，两者共用一个
   分类器
3. **消息提取**：按布局定位区域（输入区位于记录*下方*），
   各行由共享的分类器分类
4. **清理**：删除临时目录和运行时 home

### 状态检测细节（两种方言通用）

Kimi Code TUI 上的就绪状态是状态栏/上下文页脚。出现**盲文**指示符即表示有轮次正在进行；
在 Kimi Code 语义下，月亮不是正在干活的证据，因为该方言会在*空闲*提示行轮播月亮。
legacy 的单独月亮信号原样保留。

存在两条独立路径，且必须给出一致结论：

- `get_status(output)` —— 原始滚动缓冲区。它先剥离 pipe-pane 转义，
  让行尾锚定的检查看到的是按行组织的文本。
- `get_status_from_screen(screen_lines)` —— 由 pyte 合成的、**无转义**行构成的视口。
  通过 `supports_screen_detection = True` /
  `MUSELOOP_PYTE_STATUS` 启用。由于这些行不携带样式，这里的任何规则都不得依赖 ANSI。

回复项目符号会锁存「已收到输入」，因此一个把项目符号滚出缓冲区的长回复
仍会读作 COMPLETED 而非 IDLE。初始化时没有任何锁存，所以刚启动的终端读作 IDLE。
项目符号只有在携带**载荷**时才计数：在窄终端上状态栏会折行，一行可能以裸的
`●` 或 `•` 开头并跟一个标点（`●)`）。把它当作助手输出来匹配，
会让一个从未收到任何东西的终端被锁存并报成 COMPLETED。因此两种方言共用一条
项目符号规则：`BULLET_ANY_RE = ^[^\S\n]*[•●][^\S\n]+`。

装饰元素的分类是**结构性的**，绝不基于子串。一行之所以是启动装饰或页脚装饰，
取决于它实测的形态——整行锚定、框架颜色、分段数量——而不是因为它提到了启动相关的词汇。
这一点很重要，因为 `_locate_response_region()` 会把这些行用作结束锚点，
所以基于子串的规则会截断任何引用了它们的答案：

```
● First line
connecting to mcp servers is only a phrase   <- must survive
Final line                                   <- must survive
```

启动消息的标点/空白后缀与任意细节字段是分开的。在细节字段接受尾部换行后缀的地方，
换行边界可以防止两个字段反复匹配同一段空白。MCP 计数数字和可选的折叠输出条目
同样避免了重叠重复。现有的标点、Unicode 空白、尾部换行行为以及两种项目符号
仍然被接受；这不会增加记录长度上限，也不改变答案内容与装饰元素之间的区分。

页脚提示是在各个携带页脚颜色的转义分隔段内检查的；后面的颜色或重置不能把它的文本
借给更早的段。原生 swarm 状态解析匹配既有的字形/状态前缀，并单独读取其细节，
同样不产生重叠的空白重复。它在行边界处拒绝内嵌换行，同时保留面板、颜色
以及引用内容的检查。

### 终端输出格式（v1.20.0+，legacy）

```
╭────────────────────────────────────────────────────────╮
│ Welcome to Kimi Code CLI!                              │
╰────────────────────────────────────────────────────────╯
💫 create a function
• [thinking] Let me create the function...
• Here is the function:

def greet(name):
    return f"Hello, {name}!"

💫
```

### Kimi CLI v1.20.0 兼容性

provider 处理了 v1.20.0 的若干行为变化：

- **提示符格式**：从 `user@dirname💫` 改为纯 `💫`。空闲
  模式使用可选前缀。
- **输入显示**：移除了带边框的输入框（`╭─...╰─`）。用户输入现在
  行内出现在提示符行（`💫 message text`）。
- **TERM 变量**：当 `TERM=tmux-256color`（tmux 默认值）时，Kimi CLI 会静默退出。
  provider 用 `TERM=xterm-256color` 覆盖它。
- **颜色深度**：提取器的调色板是实测的（推理 244，最终答案 253，已提交输入 222）。
  当继承的环境声明支持 24 位颜色时，TUI 会渲染 `38;2;r;g;b`，答案项目符号
  就变成一种近似灰色、被推理规则判为推理，从而导致提取退化。因此两种方言
  都在启动时取消 `COLORTERM`，与固定 `TERM` 的做法一致。
- **按目录锁**：一个目录中只能运行一个 Kimi 实例。
  每个 provider 实例通过 `cd` 使用自己的临时目录。

## E2E 测试

```bash
# Run all Kimi CLI E2E tests
uv run pytest -m e2e test/e2e/ -v -k kimi_cli

# Run specific test type
uv run pytest -m e2e test/e2e/test_handoff.py -v -k kimi_cli
uv run pytest -m e2e test/e2e/test_assign.py -v -k kimi_cli
uv run pytest -m e2e test/e2e/test_send_message.py -v -k kimi_cli
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py -v -k KimiCli -o "addopts="
```

E2E 测试的前置条件：
- museloop server 正在运行（`museloop-server`）
- `kimi` CLI 已认证（`kimi login`）
- agent profile 已安装（`museloop install developer`）
- 对 Kimi Code：在正常 Kimi 中预信任测试仓库（方式 A，推荐），或在 server 环境中设置
  `MUSELOOP_KIMI_CODE_TRUST_WORKSPACE=1`（方式 B）—— 见上文
  *工作区信任*

## 故障排查

### 检测不到 Kimi CLI

```bash
# Verify kimi is on PATH (command is `kimi`, not `kimi-cli`)
which kimi
kimi --version
```

### 方言解析为 UNKNOWN

provider 拒绝启动而不是猜测。请确认该二进制文件的选项
表完整：

```bash
kimi --help    # expect --auto / --agent-file, or --mcp-config
```

`UNKNOWN` 结论永不缓存，所以修好二进制文件就够了——重试
不需要重启 `museloop-server`。

### "Kimi Code is asking to trust this folder and museloop will not answer it"

这是预期行为。该文件夹在你真实的 `KIMI_CODE_HOME` 中未受信任。
要么在正常 Kimi 中预信任那一个仓库（方式 A，推荐——该决定会被继承，
提示也不会再出现），要么在 museloop-server 环境中设置
`MUSELOOP_KIMI_CODE_TRUST_WORKSPACE=1` 并重启它
（方式 B——范围更广，信任终端启动所在的任何文件夹）。为什么两者都不是自动的，
见*工作区信任*。

如果你*确实*已经预信任了该文件夹却仍看到这个提示，请检查信任存储
是否可继承：本身是符号链接的 `workspace-trust` 会被按设计拒绝，
provider 日志中会出现
`kimi_runtime_home_trust_skip reason=top-level-symlink`。

### 对话框已回答，终端仍然超时

处理逻辑在工作区不匹配时失败即关闭：Kimi 指明的文件夹必须
等于 pane 的实际工作目录。请在 provider 日志中查找
`kimi_trust_pane_cwd_unavailable` 或工作区不匹配的消息。

### 认证问题

```bash
# Re-authenticate
kimi login
```

### 初始化超时

如果 Kimi CLI 启动过慢，请检查：
- 网络连通性（Kimi 需要访问 API）
- 认证状态（`kimi login`）
- provider 最多等待 120 秒完成初始化
- 对 Kimi Code，是否有项目 MCP server 卡住了启动 —— 其上限由
  `KIMI_MCP_STARTUP_TIMEOUT_MS`（60 秒）界定

### 检测不到状态栏

provider 会在底部 50 行中查找空闲提示符
（`IDLE_PROMPT_TAIL_LINES = 50`）。这是为了应对 Kimi 的 TUI 在提示符与状态栏
之间的填充行数会随终端高度变化（例如 46 行的终端约有 32 行空白填充）。
如果 Kimi 的 TUI 布局发生明显变化，这个常量可能需要调整。

### 已完成的答案被提取为空，或抛出提取错误

提取会抛出 `OutputExtractionError`，而不是返回一个看似合理但错误的结果。
两个常见原因：

- 每个候选行都像是推理——museloop 拒绝把私有推理作为 agent 的消息返回；
- 答案引用了 TUI 装饰元素，而区域锚点落在了引用内部。该情形有
  回归测试覆盖；如果再次出现，说明行形态已变，需要在
  `providers/kimi_transcript.py` 中为共享分类器补上新的测量值。
