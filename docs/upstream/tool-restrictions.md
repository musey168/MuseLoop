# 工具限制

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概念总览

museloop 通过一套两层系统控制智能体可以使用哪些工具：

```
                ┌─────────────────────────────────┐
  High-level    │           role                   │  "What kind of agent is this?"
                │   supervisor, developer, ...     │  A named bundle of allowedTools
                └──────────────┬──────────────────┘
                               │ maps to
                ┌──────────────▼──────────────────┐
  Low-level     │        allowedTools              │  "What tools can this agent use?"
                │  execute_bash, fs_read, ...      │  Fine-grained tool list
                └─────────────────────────────────┘
```

- **`role`** — 高层抽象。一个具名预设，映射到一组默认的 `allowedTools`。可以理解
  为「这是什么类型的智能体？」内置 role 随 museloop 一起发布；用户也可以定义自定义
  role。
- **`allowedTools`** — 低层控制。智能体可使用工具的显式列表。设置后总是覆盖 `role`。
- **`--yolo`** — 逃生舱。绕过**所有**限制并跳过确认提示。智能体可以做任何事。

## 默认行为

**如果不设置 `role` 或 `allowedTools`，智能体默认使用 `developer` role 的权限**
（`@builtin`、`fs_*`、`execute_bash`、`web_fetch`、`@museloop-mcp-server`）。这既给了
完整的编码访问能力，又仍然走一遍限制系统。启动确认提示会提醒你在 profile 里加上
`role` 或 `allowedTools`。

## 三个控制项

### 1. `role` — 简单的方式

在智能体 profile 的 frontmatter 里设置 `role`。museloop 会自动把它映射到一组合理的
`allowedTools`。

```yaml
---
name: code_supervisor
description: Orchestrates worker agents
role: supervisor
---
```

#### 内置 role

| Role | 默认 `allowedTools` | 默认 `delegateTools`（上限） | 该智能体能做什么 |
|------|----------------------|-----------------------------------|----------------------|
| `supervisor` | `@museloop-mcp-server`, `fs_read`, `fs_list` | `*` | 编排 worker 并读文件获取上下文；可以启动持有任意工具的 worker |
| `developer` | `@builtin`, `fs_*`, `execute_bash`, `web_fetch`, `@museloop-mcp-server` | 它自己的列表 | 完全访问：读、写、执行、抓取、编排 |
| `reviewer` | `@builtin`, `fs_read`, `fs_list`, `@museloop-mcp-server` | 它自己的列表 | 只读：评审代码，不写入、不执行、不联网；只能启动只读的 worker |
| `workflow_scout` | `@builtin`, `fs_read`, `execute_bash`, `@museloop-mcp-server` | 它自己的列表 | 定位已有的 workflow 规格（`museloop workflow list` / `get`）。不授予 `fs_write` 与 `web_fetch`；`execute_bash` 仍是完整 shell |

第三列是该 role 的**委派上限**：一个该 role 的智能体最多能通过 `assign`、`handoff`
或 workflow 步骤授予它所创建的 worker 什么。只有 `supervisor` 默认放宽；规则见
[跨 provider 继承](#跨-provider-继承)，覆盖方式见 `delegateTools`。

`workflow_scout` 查找已有规格（`museloop workflow list` / `museloop workflow get`），
好让编写型智能体扩展它们而不是重复造。允许名单扣下了文件写入类别（`fs_write`）和
网络抓取类别（`web_fetch`）。它仍然授予 `execute_bash`，而后者映射到一个完整 shell
（取决于 provider，是 `Bash`、`shell` 还是 `run_shell_command`）。被允许的 shell 命令
可以写文件、可以访问网络。profile 提示词要求 scout 保持只读；那是一种约定，不是沙箱。

#### 自定义 role

在 `~/.aws/museloop/settings.json` 里定义自己的 role：

```json
{
  "roles": {
    "data_analyst": ["fs_read", "execute_bash", "@museloop-mcp-server"],
    "secure_dev": ["fs_read", "fs_write", "@museloop-mcp-server"]
  }
}
```

然后在任何 profile 里使用它们：

```yaml
---
name: my_analyst
role: data_analyst
---
```

自定义 role 遵循与内置 role 相同的规则——它们只是一个具名的 `allowedTools` 列表。
与内置 role 同名的自定义 role 会替换它：使用 `settings.json` 里的列表，museloop 会
记一条指名该 role 的警告，所以在同名内置 role 发布之前保存的策略仍按保存的样子解析。
替换是双向彻底的：settings 条目既可以收窄内置 role，也可以放宽它，直到 `["*"]`
（不受限，同时也会关掉原生工具拒绝）。`roles` 键只由 `museloop config set` 或手工
写入（没有 REST 或 MCP 路由会碰 `agents.roles`），所以要把它当作受运维方信任的配置。

自定义 role 的委派上限默认是它自己的列表，只有一个例外：一个字面命名为 `supervisor`
的自定义 role 保留内置的 `*` 上限，因为默认表是按 role 名做键的。想换成别的，就在
profile 上声明 `delegateTools`。

### 2. `allowedTools` — 精确的方式

直接在 profile 的 frontmatter 里设置 `allowedTools` 以获得细粒度控制。它总是覆盖
`role`，而且**可以不带 `role` 单独使用**。

```yaml
---
name: restricted_developer
description: Developer with no bash access
role: developer
allowedTools: ["@builtin", "fs_*", "@museloop-mcp-server"]
---
```

在这个例子中，`role: developer` 通常会包含 `execute_bash`，但 `allowedTools` 明确
排除了它。显式列表胜出。

你也可以不带 `role` 使用 `allowedTools`：

```yaml
---
name: read_only_agent
description: Agent with only read and bash access
allowedTools: ["fs_read", "fs_list", "execute_bash"]
---
```

不需要 `role`——`allowedTools` 就是智能体可用工具的完整规格。

#### 工具词汇表

| 工具 | 允许什么 | 示例：Claude Code | 示例：Copilot CLI |
|------|---------------|---------------------|-------------------|
| `execute_bash` | 运行 shell 命令 | `Bash` | `shell` |
| `fs_read` | 读文件 | `Read` | `read` |
| `fs_write` | 写/改文件 | `Edit`, `Write` | `write` |
| `fs_list` | 搜索/列出文件 | `Glob`, `Grep` | `list`, `grep` |
| `fs_*` | 所有文件系统操作 | 以上全部 | 以上全部 |
| `web_fetch` | 抓取 URL / 搜索网络 | `WebFetch`, `WebSearch` | `url`，或 shell 授权下的 `web_fetch` 工具 |
| `@builtin` | 指代 provider 自带工具集的选择器；在任何 provider 上**它本身不授予任何东西**。保留在 role 默认值里是为了可读性；想要什么访问权限就显式列出 `fs_*`/`execute_bash` | （无作用） | （无作用） |
| `@museloop-mcp-server` | 全部 museloop MCP 工具：`handoff`、`assign`、`send_message`、通过 `answer_user_prompt` 作答 Hermes 提示、记忆（`memory_store`/`memory_recall`/`memory_related`/`memory_forget`，以及服务器启动时 `memory.supersede.auto` 打开时的 `memory_restore`）、workflow、`delete_terminal`，以及 `museloop-mcp-server` 界面上的其余工具 | 同左 | 同左 |
| `@museloop-ops-mcp-server` | 全部运维控制面工具：`launch_session`、`install_profile`、`shutdown_session`、`send_session_message`、会话/终端读取器，以及 `decisions_*` 控制。**不由 `@museloop-mcp-server` 隐含** | 同左 | 同左 |
| `discovery` | 同级发现/元数据（`list_siblings`、`update_metadata`） | 同左 | 同左 |
| `*` | 全部（不受限） | 所有工具 | 所有工具 |

museloop 会自动把这些翻译成各 provider 的原生工具名。你只写一套词汇，它在所有受
支持的 provider 上都能用。

#### `@museloop-mcp-server` 门控整个 museloop MCP 工具界面，不只是委派

`museloop-mcp-server` 注册的每个工具，对一个有效允许名单里既没有 `@museloop-mcp-server`
也没有 `*` 的绑定终端都是被拒绝的（#671）——不只是那些此前就自带检查的委派工具
（`assign`、`handoff`、`assign_elastic`、`workflow_run` 系列、`create_ephemeral_agent`）。
一个 `on_call_tool` 中间件在每个工具之前统一执行一次，所以后来注册的工具默认也被
覆盖。有四个工具无论是否授权都保持可达，因为它们是被分配的 worker 用来回报所依赖的
回调协议，不会被误认为是一项能力：`send_message`、`complete_assignment`、
`workflow_return`、`answer_user_prompt`。那两个由 `discovery` 门控的工具
（`list_siblings`、`update_metadata`）按下面的例外条款，仅凭 `discovery` 就能通过这道
门——它们不需要 `@museloop-mcp-server`。

#### `@museloop-ops-mcp-server` 单独门控运维控制面

`museloop-ops-mcp-server`（控制面 server——见[控制面](control-planes.md)）在自己的
选择器 `@museloop-ops-mcp-server` 上带着同样的门控（#1062）。#671 落地时它是被
刻意不做门控的，而那个缺口是真实存在的：`MUSELOOP_TERMINAL_ID` 会被转发到 profile 的
`mcpServers` 映射里的**每一个** server，所以一个列出该 server 的 profile，会在允许名单
完全没被查阅的情况下，把 `launch_session`、`install_profile`、`shutdown_session`、
`send_session_message` 和七个 `decisions_*` 控制交给绑定终端，**包括那些显式
`allowedTools` 把该 server 排除在外的 profile**。现在这道门会查阅它。

**列出该 server 仍可能授予它。** 一个没有显式 `allowedTools:`（启动时也没有
`--allowed-tools`）的 profile，仍会为它自己声明的每个 server 追加 `@<server>`
（#772，见[覆盖规则如何生效](#覆盖规则如何生效)），所以一个用 role 默认值
（developer、`supervisor` 或 `reviewer`）却以 `museloop-ops-mcp-server` 为键声明了该
server 的 profile，就持有 `@museloop-ops-mcp-server` 并能触达所有工具——除非解除
halt。**要声明该 server 又扣住控制面，就 pin 住 `allowedTools:` 而不给它授权。**
Kiro 的 `tools:` 字段是另一份列表，在这里不扣住任何东西。

这道门读的是固定的选择器，不是 server 被声明时所用的键。一个把该 server 以另一个
键声明的 profile（就像[控制面](control-planes.md)示例里的 `museloop-ops-mcp`）会被
追加 `@<那个键>`，门控会拒绝它。智能体插件提供的 server（operator agent-plugin 的
`museloop-ops`）永远不会被追加；由 operator 点名。无论哪种情况，profile 也会同时
点名 `@museloop-ops-mcp-server`。一个同时覆盖两个名字的 glob（`@museloop-ops*`）
能同时满足这道门和 museloop 自己的 server 选择；至于收到这条目后原样展开 server
glob 的 provider 会怎么做，那是该 provider 的行为，所以两条显式条目才是可移植的形式。

这两个界面是独立授予的，谁也不隐含谁：`@museloop-mcp-server` 是在调用方自己的
assign/handoff 树内做委派，`@museloop-ops-mcp-server` 作用于节点。一个同时覆盖两个
名字的 glob（`@museloop-*`、`@*`）两个都授予，所以一个同时列出两个 server 而只想
要委派的 profile 应该点名 `@museloop-mcp-server`。有两个例外条款，与上面的回调豁免
相呼应：

- `decisions_off` 没有授权也保持可达。它没有参数且只能关闭——是 operator 的急停
  开关（#955）——需要授权才能用的东西就不是失效保护。这个调用不被授权，但会被记录：
  做出该调用的绑定终端会以其声明的 `MUSELOOP_TERMINAL_ID` 被点名，记在运维 server
  日志的一条 WARNING 里。
- 对任何绑定终端，解除 halt 都会被拒绝，无论是否授权。`decisions_set_point` 设为
  `shadow` 或 `on` 会移除 halt 标记，所以在这里允许它，就等于让调用方通过同一个界面
  撤销 operator 的 `museloop decisions off`。CLI 路径不受影响。见[决策](decisions.md)。

operator 上下文——一个没有 `MUSELOOP_TERMINAL_ID` 的 MCP host，其中包括客户端在
museloop 之外运行 operator agent-plugin 里的 `museloop-ops`——在两个界面上都不变。
判据是 server 的环境，而不是它如何被配置：一个看到 `MUSELOOP_TERMINAL_ID` 的
`museloop-ops-mcp-server` 进程就是绑定的、就要受门控。当 museloop 把 agent 插件投递给
它启动的智能体时（`museloop install <profile>`）就是这种情况；该 profile 需要的两条
条目见[智能体插件](agent-plugins.md)。

#### `discovery` 是独立的选项，不属于 `@museloop-mcp-server`

`discovery` 独立于 `@museloop-mcp-server` 门控 `list_siblings`/`update_metadata`。
一个带 `@museloop-mcp-server`（handoff/assign/send_message）的 profile **不会**自动
获得同级发现能力，反之亦然——没有任何内置 role（`supervisor`、`developer`、
`reviewer`、`workflow_scout`）包含 `discovery`；如果 profile 需要点对点发现，就显式
加上它。正是这项授权让 `send_message` 能把一个已发现的同级指名为 `receiver_id`：
没有它，显式接收方必须是调用方自己创建的终端，或调用方的创建者（见
[发现工具共存](discovery-tool-coexistence.md)「两种拓扑如何相遇」）。

这是有意为之（见 [issue #432](https://github.com/musey168/museloop/issues/432) 上的
设计讨论）：supervisor/worker 层级的 `handoff`/`assign`/`send_message`，以及扁平
peer 层引入的 `group`/`list_siblings`/`update_metadata`，是两种不同的通信拓扑。
一个 profile 应该能只要其中一个而不要另一个。完整的理由、执行机制与待办后续见
[发现工具共存](discovery-tool-coexistence.md)。

**`group` 是组织标签，不是安全边界。** 在默认安装且关闭鉴权的环境里，worker 本来
就有本地 shell 访问权限，所以 `discovery`/`group`/会话作用域即使一起使用也不提供
任何隔离保证——见 [docs/api.md](api.md) 与上文链接的共存说明。

#### `delegateTools` — 智能体可以向下授予什么

`allowedTools` 界定智能体**能调用**什么。`delegateTools` 界定它**能创建**什么：
它通过 `assign`、`handoff` 或 workflow 步骤启动的 worker，最多能被授予什么。
子级解析出的 `allowedTools` 必须落在父级的上限之内，否则启动会被拒绝。没有该字段时
适用 role 默认值（`supervisor` → `*`，其他每个 role → 它自己的 `allowedTools`），
而且上限总是包含智能体自己的列表：智能体可以把自身持有的权限向下授予。

```yaml
---
name: build_reviewer
description: Reviews code and may run a build worker
role: reviewer                       # read-only itself
delegateTools: ["fs_read", "fs_list", "execute_bash", "@museloop-mcp-server"]
---
```

这个 reviewer 自己仍然没有 shell，但它可以 `assign` 一个有 shell 的 worker。用与
`allowedTools` 相同的词汇；`*` 表示它可以启动任何东西。和 `allowedTools` 一样，你
写的列表就是完整规格（#772）：一个持有 `fs_write` 的 worker 在这里会被拒绝，因为
上限里没有它。

### 3. `--yolo` — 逃生舱

```bash
museloop launch --agents code_supervisor --yolo
```

`--yolo` 做两件事：
1. 设置 `allowedTools: ["*"]`——智能体可以使用**全部**工具
2. 跳过确认提示——显示一条警告后立即启动

**想要零限制时使用 `--yolo`。** 它覆盖一切——role、allowedTools、CLI 标志。智能体
可以执行任何命令：`aws`、`rm -rf`、`curl`、读取凭据，任何东西。

仍然会显示一条警告，让你知道正在发生什么：

```
[WARNING] --yolo mode enabled
  Agent 'code_supervisor' launching UNRESTRICTED on claude_code.
  Agent can execute ANY command (aws, rm, curl, read credentials).
  Directory: /home/user/my-project
```

## 启动确认提示

不带 `--yolo` 或 `--auto-approve` 运行 `museloop launch` 时，museloop 会显示解析后
的工具限制摘要并请求确认：

```
Agent 'code_supervisor' launching on claude_code:
  Allowed:  @museloop-mcp-server, fs_read, fs_list
  Blocked:  Agent, Bash, BashOutput, CronCreate, CronDelete, CronList, Edit, EnterWorktree, ExitWorktree, FetchInboxMessage, GetTask, KillShell, ListAgents, Monitor, NotebookEdit, PowerShell, RemoteTrigger, ScheduleWakeup, SendFile, SendMessage, Task, TaskStop, TeamCreate, TeamDelete, WebFetch, WebSearch, Workflow, Write
  Delegates: ALL TOOLS (unrestricted)
  Enforcement: native (the provider refuses blocked tools)
  Directory: /home/user/my-project

  To skip this prompt next time, relaunch with --auto-approve
  To remove all restrictions, relaunch with --yolo

Proceed? [Y/n]
```

如果 profile 里没有设置 `role` 或 `allowedTools`，提示里会额外加一条提醒：

```
Agent 'my_agent' launching on claude_code:
  Allowed:  @builtin, fs_*, execute_bash, web_fetch, @museloop-mcp-server
  Blocked:  CronCreate, CronDelete, CronList, EnterWorktree, ExitWorktree, FetchInboxMessage, ListAgents, RemoteTrigger, ScheduleWakeup, SendFile, SendMessage, TeamCreate, TeamDelete, Workflow
  Delegates: @builtin, fs_*, execute_bash, web_fetch, @museloop-mcp-server
  Enforcement: native (the provider refuses blocked tools)
  Directory: /home/user/my-project

  Note: No role or allowedTools set — defaulting to 'developer'.
  Add 'role' or 'allowedTools' to your agent profile to control tool access.
  Docs: https://github.com/musey168/museloop/blob/main/docs/tool-restrictions.md

  To skip this prompt next time, relaunch with --auto-approve
  To remove all restrictions, relaunch with --yolo

Proceed? [Y/n]
```

在 Claude Code 上，即使是完全的 `developer` 授权也会拦掉一小份 Claude Code 自带的
消息与智能体工具。原因见[museloop 总是移除的 Claude Code 内置工具](#museloop-总是移除的-claude-code-内置工具)。

### `--auto-approve` 与 `--yolo` 的区别

| | 提示处按 `Y` | `--auto-approve` | `--yolo` |
|---|---|---|---|
| **确认提示** | 显示 | 跳过 | 跳过 |
| **工具限制** | 生效 | 生效 | 移除 —— `["*"]` |
| **适用场景** | 交互式启动 | 自动化流程、脚本、智能体之间 | 不受限访问 |

```bash
museloop launch --agents my_agent                  # interactive — shows prompt
museloop launch --agents my_agent --auto-approve   # automated — skips prompt, keeps restrictions
museloop launch --agents my_agent --yolo           # unrestricted — skips prompt AND removes restrictions
```

确认提示是一个**评审关卡**——它展示解析后的 role 与允许的工具，然后让你继续或取消。
`--auto-approve` 跳过这道关卡，但保持所有限制生效——适合 museloop 流程、脚本化启动
和智能体之间的工作流。`--yolo` 位于覆盖层级的顶端——它**同时覆盖 role 和
allowedTools**，授予不受限访问（`["*"]`），并完全跳过提示。

### 工具限制是如何生效的（实现细节）

museloop 定义了一套通用工具词汇（`execute_bash`、`fs_read`、`fs_write`、`fs_list`）。
然而并非所有 provider 都原生理解这套词汇。有两类：

**需要翻译的 provider**——Claude Code、Copilot CLI 与 Grok Build CLI 各自有自己的
原生工具名（例如 Claude Code 和 Grok 把 bash 执行叫作 `Bash`，而 Copilot 叫它
`shell`）。museloop 用一份内部的 `TOOL_MAPPING` 把 museloop 词汇翻译成 provider 原生
名称，然后算出哪些原生工具要拦掉，并作为 CLI 标志传下去（例如 `--disallowedTools Bash`、
`--deny-tool shell` 或 `--deny Bash`）。

| museloop 工具 | Claude Code | Copilot CLI | Grok Build CLI | Kiro CLI（安装时的 `tools`） |
|----------|-------------|-------------|----------------|-------------------------------|
| `execute_bash` | `Bash` 及其家族（见[已知限制 #1](#已知限制)） | `shell` | `Bash` | `shell`、`subagent`、`use_aws`（+ 别名 `execute_bash`） |
| `fs_read` | `Read`、`LSP` | `read` | `Read`、`NotebookRead` | `read`、`knowledge`（+ 别名 `fs_read`） |
| `fs_write` | `Edit`、`Write` | `write` | `Edit`、`Write`、`NotebookEdit` | `write`、`code`（+ 别名 `fs_write`） |
| `fs_list` | `Glob`、`Grep` | `list`、`grep` | `Grep`、`Glob` | `glob`、`grep` |
| `web_fetch` | `WebFetch`、`WebSearch` | `url`（shell 授权下用 `web_fetch` 工具）+ 关闭内置 MCP server | `WebFetch`、`WebSearch` + 关闭网络搜索 | `web_fetch`、`web_search` |
| `@builtin` | （选择器） | （选择器） | （选择器） | 仅 `goal`、`introspect`、`todo_list`；裸 `@builtin` 会意味着所有内置工具，包括 shell |

**直接接受 museloop 词汇的 provider**——Kimi CLI、MiniMax Code 与 Codex 用系统提示
指令来执行限制，museloop 直接把 `allowedTools` 列表传下去而不做翻译，所以它们没有
对应的 `TOOL_MAPPING` 条目。Kiro CLI *也* 在 `allowedTools` 里接受 museloop 词汇，
但在 Kiro 中那个列表只指出哪些工具运行时*不需要审批提示*；智能体究竟能用什么是
`tools`，所以 museloop 在安装时把解析出的策略翻译进 `tools`（见上表以及下面的 Kiro 条目）。

#### 对会启动智能体的工具做 MCP 侧强制

Provider 原生的限制触及不到 museloop 自己的 MCP 工具。`TOOL_MAPPING` 把 museloop
词汇翻译成原生工具名，而 MCP server 引用没有对应的原生名，所以 `get_disallowed_tools`
会跳过每个 `@` 前缀的条目。因此一个没有 `@museloop-mcp-server` 的 profile 仍能触达
`assign`、`handoff` 与 `assign_elastic`，而它们会按调用方选定的 profile 启动一个智能体。
`workflow_run`、`workflow_resume` 与 `workflow_start` 可以通过 workflow 派发智能体，
需要同样的权限。

这些工具自己在 MCP 边界上检查调用方：

- 生效的策略是调用终端记录的 `allowedTools`，在没有记录时则是它所代表的 profile 解析
  结果。它就是 `--allowed-tools`、`role` 默认值与 `--yolo` 已经产出的同一份列表，
  不是第二份允许名单。
- 授权是 `@museloop-mcp-server` 或 `*`。裸工具名不授予 MCP 工具，因为裸名是
  provider 原生词汇。
- 检查失败时默认拒绝。没有 `MUSELOOP_TERMINAL_ID` 运行是被支持的 operator 上下文
  （`museloop assign` 与 `museloop handoff`），不受限制；但一旦调用方给出了身份，
  任何导致它无法被解析的情况都会拒绝该调用，而不是放行。

命令行上的 `museloop assign` 与 `museloop handoff` 不受影响：operator 不是智能体，
不适用 profile 允许名单。

带显式受限允许名单的已安装 workflow 调用方必须包含 `@museloop-mcp-server` 才能执行
或恢复 workflow；已安装的 profile 不能绕过这项检查。临时调用方还要额外受
`ephemeral.child_may_delegate` 约束。只读的 workflow 查看不受影响。

持有 `@museloop-mcp-server` 让调用方能够*触达* `assign`、`handoff` 和 workflow
工具。那些工具能启动什么，是第二道检查，也就是下面的委派上限：MCP 层会把子级解析
出的工具与调用方记录的上限做预检查并提前返回拒绝，而 museloop-server 在任何终端存在
之前，还会依据调用方存储的那一行再查一遍。服务端是权威。

## 覆盖规则如何生效

设置了多个控制项时，优先级最高者胜出：

```
Priority (highest to lowest):

  1. --yolo                    → ["*"] (unrestricted, no prompts)
  2. --allowed-tools CLI flag  → explicit list at launch time
  3. allowedTools in profile   → explicit list in frontmatter
  4. role in profile           → maps to built-in/custom role defaults
  5. (nothing set)             → developer defaults
```

注意：`--auto-approve` **不在**这条优先级链里——它只控制是否显示确认提示，不控制
施加什么限制。

无法识别的 `role` 会在安装、启动和委派时抛 `ValueError`。它不会顺势放成 `["*"]`。
在 `agents.roles` 下定义该名字，或者省略 `role` 以使用 developer 默认值。显式的
`allowedTools` 列表会被应用，不会抛错。

注意：profile 在 `mcpServers` 中声明的 MCP server 只在第 4、5 级被自动加入解析后的
列表。在第 2、3 级，你写什么列表就得到什么列表，所以一个既声明了 server 又设置了
`allowedTools` 的 profile，必须点名 `@<server>` 才能获得它。这正是让一个 profile 能
配置某个 server 却不授予它的机制，也让 `--allowed-tools` 与 `allowedTools` 解析出
同一份列表、同一份策略。

示例：

```bash
# Profile has role: supervisor → restricted to @museloop-mcp-server + fs_read + fs_list
museloop launch --agents code_supervisor

# Same, but skip the confirmation prompt (restrictions still enforced)
museloop launch --agents code_supervisor --auto-approve

# CLI flag overrides the role
museloop launch --agents code_supervisor --allowed-tools execute_bash --allowed-tools fs_read

# --yolo overrides everything
museloop launch --agents code_supervisor --yolo
```

## Provider 强制机制

如[工具限制是如何生效的](#工具限制是如何生效的实现细节)所述，
有些 provider 要求 museloop 把 `allowedTools` 翻译成原生工具名（通过 `TOOL_MAPPING`），
另一些则直接接受 museloop 词汇。下表展示各 provider 如何执行限制：

| Provider | 强制方式 | 工作原理 |
|----------|------------|-------------|
| **Claude Code** | 硬 | `--disallowedTools` 标志拦掉特定工具 |
| **Kiro CLI** | 硬（安装时） | agent JSON 里的 `tools` 由 `museloop install` 依据解析出的 `allowedTools` 写入；`--trust-all-tools` 只抑制剩余工具的提示；启动时的 `--allowed-tools` 与 role 覆盖只选择要安装的 agent，不改变它的 `tools`。本次改动之前安装的 profile 仍带 `tools: ["*"]`，直到重新安装 |
| **Copilot CLI** | 硬 | `--deny-tool` 标志覆盖 `--allow-all` |
| **OpenCode CLI** | 硬 | `permission:` YAML frontmatter 在安装时原生生效；启动时的 `--allowed-tools` 与 role 覆盖只选择要安装的 agent，不改变它的权限 |
| **Grok Build CLI** | 原生（映射后的族） | 受限 profile 使用默认拒绝的 `--permission-mode dontAsk`，显式允许映射后的原生/MCP 工具并加纵深防御式的拒绝；原生 subagent 被禁用 |
| **Kimi CLI** | 软 | 仅靠安全系统提示 |
| **Qwen Code** | 软 | 仅靠安全系统提示；工具调用自动批准 |
| **MiniMax Code** | 软 | 仅靠安全 bootstrap 提示 |
| **OMP** | 软 | 仅靠安全系统提示 |
| **Codex** | 软 | 仅靠安全系统提示 |
| **Antigravity CLI** | 软 | 仅靠安全系统提示 |
| **Hermes** | 由 profile 定义 | museloop 启动默认的 `hermes` 或 museloop profile 声明的可选 `hermesProfile` 包装器；在那个 Hermes profile 里限制工具 |
| **Cursor CLI** | 不强制（v2026） | `allowedTools` 目前被忽略——既没有生效的原生标志，也没有生效的系统提示路径；见 [Cursor CLI 工具限制](cursor-cli.md#工具限制) |

**硬强制** = 智能体在物理上无法使用被拒的工具，由 provider 运行时执行。

**软强制** = 由系统提示告诉智能体不要使用某些工具。智能体仍可能尝试使用。安全关键的
工作请使用硬强制的 provider。

**临时智能体**有自己的 provider 表，因为不是每个 provider 都支持它们。创建响应里的
`enforcement` 字段在 Claude Code 与 Kiro CLI 上报 `hard`，在 Codex 上报 `advisory`。
一个 Kiro CLI 临时助手是硬强制（v3，每次启动一个文件）：museloop 在每次启动专用的
`KIRO_HOME` 下写一个通用 agent 文件，它的 `tools` 与 `excludedTools` 限定 v3 暴露
什么，它的规则拒绝授权之外的每项能力，并且在任务开始前检查 TUI 头部以及 `/tools`
与 `/mcp list` 面板；`--trust-all-tools` 只移除提示。见[临时智能体](ephemeral-agents.md#kiro-helper)。

### 各 provider 上「硬」是什么样

**Claude Code**——在启动命令上加 `--disallowedTools` 标志：
```bash
claude --dangerously-skip-permissions --disallowedTools Bash --disallowedTools Edit --disallowedTools Write
```

在每个受限授权下，这个列表还会带上[museloop 总是移除的 Claude Code 内置工具](#museloop-总是移除的-claude-code-内置工具)中描述的那些。

`permissionMode` 与 `--disallowedTools` 是两个独立的轴：`permissionMode` 控制会话
运行在哪一档权限下（无条件放行还是像 `auto` 那样由分类器把关的分档），而
`--disallowedTools` 执行逐工具拒绝名单。两者是叠加的——一个 profile 可以同时设置
`permissionMode: auto` *和*一份工具拒绝名单，两者都会出现在启动命令上。完整细节见
[权限模式覆盖](claude-code.md#权限模式覆盖)。

#### museloop 总是移除的 Claude Code 内置工具

**为什么。** Claude Code 有自己的一套工具，用来与其他智能体对话、启动智能体以及
调度工作。它们没有一个走 museloop。一个使用它们的 museloop 智能体会跨出 museloop
能看见和控制的范围，而以那种方式发回的回答永远到不了提问的那个 museloop 终端。
这在实机上被观察到：一个 Claude Code 助手用 Claude Code 自己的 `SendMessage` 而不是
museloop 的 `send_message` 发送了回答。Claude Code 回复
`Not sent — no agent named '<supervisor id>' is reachable`，而 supervisor 从未收到
那个回答。

**museloop 做什么。** 每当一个智能体的授权是受限的（即任何不是 `"*"` 的授权），
museloop 就把这些工具加进 `--disallowedTools`，不管该授权还允许什么。`developer`
默认值也包含在内。

| Claude Code 工具 | 它做什么 | museloop 自己的做法 |
|------------------|--------------|------------------------|
| `SendMessage`、`ListAgents` | 向 Claude Code 的 subagent、队友、同一台机器上的其他 Claude 会话以及账号的云端会话发送消息与列出它们 | `send_message`；带 `discovery` 授权的 `list_siblings` |
| `SendFile`、`FetchInboxMessage` | 向另一个 Claude Code 会话发送文件；读取从它转发来的消息 | `send_message` |
| `Workflow` | 运行一个启动并协调许多 subagent 的脚本 | [Workflows](workflows.md)、`assign`、`handoff` |
| `CronCreate`、`CronDelete`、`CronList`、`ScheduleWakeup` | 为会话安排稍后运行的提示，在 museloop 看到本轮结束之后 | [Flows](flows.md)（定时任务） |
| `RemoteTrigger` | 管理云端定时 agent 例程 | （无；超出 museloop 智能体的范围） |
| `EnterWorktree`、`ExitWorktree` | 创建 git worktree 并把会话移出 museloop 启动它的那个目录 | 启动时的工作目录 |
| `TeamCreate`、`TeamDelete` | 智能体团队，在仍带它们的 Claude Code 版本里 | `assign`、`handoff` |

**不受影响的部分。**

- museloop 自己的 MCP 工具。Claude Code 的拒绝项按精确名称、旧别名、`*` glob 或
  `mcp__<server>` 前缀匹配工具。museloop 添加的每个名字都是裸的内置名称，所以没有
  一个能触及 museloop 的 `send_message`——它的名字是
  `mcp__museloop-mcp-server__send_message`；对任何获得 `@museloop-mcp-server` 授权的
  智能体它都保持可用。
- `ToolSearch`。Claude Code 可能通过它加载 MCP 工具，包括 museloop 的。
- 不受限的智能体（`"*"` 或 `--yolo`）。它们像以前一样保留所有工具。
- Claude Code 的 subagent 工具（`Agent`，原名 `Task`）。它仍然遵循
  `execute_bash`，如[已知限制 #1](#已知限制)所述。一个 subagent 可以被指定
  自己的模型和思考强度，可以是 operator 的 Claude Code agent 仓库或插件里的任意
  智能体，并且在 Claude Code 2.1.318 上于后台运行，所以它的工作在 museloop 的容量
  估算与记录之外。因为 `SendMessage` 被移除了，智能体不再能给自己启动的 subagent
  发后续消息；subagent 仍会返回结果。临时 Claude Code 助手无论有什么授权都拿不到
  subagent 工具；见[临时智能体](ephemeral-agents.md#认领启动与释放)。

其中一些工具只在部分账号或设置下开启。某个工具关闭时，它的拒绝项没有东西可移除。
Claude Code 2.1.318 认识列表上的每个名字（`TeamCreate` 与 `TeamDelete` 作为被移除的
工具），所以不会为其中任何一个发警告。

缺少这些名字的旧版 Claude Code 在启动时会打印
`Permission deny rule "<name>" matches no known tool — check for typos.`。这条警告
无害：对一个该版本没有的工具的拒绝项不移除任何东西。

| 症状 | 原因 | 修复 |
|---------|-------|-----|
| 一个 Claude Code 智能体的窗格显示 `Not sent — no agent named '<id>' is reachable`，而它的 supervisor 什么都没收到 | 该智能体用了 Claude Code 自己的 `SendMessage`，而 museloop 构建早于这次裁剪 | 升级 museloop，然后重新启动该智能体：裁剪在启动时生效 |

**Kiro CLI**——在安装时把 `allowedTools` 与 `tools` 都写进 agent JSON：
```json
{
  "allowedTools": ["@museloop-mcp-server", "fs_read", "fs_list"],
  "tools": ["@museloop-mcp-server", "fs_read", "glob", "grep", "knowledge", "read"]
}
```
在 Kiro 中，`allowedTools` 只指出哪些工具运行时不带审批提示（而 museloop 会传
`--trust-all-tools`，所以剩下的每个工具都无提示运行）；`tools` 决定智能体拥有什么，
museloop 的策略就应用在那里。不受限的策略会写 `tools: ["*"]`；自己设置了 `tools`
列表的 profile 保持自己的列表。因此强制是在安装时发生的：改了 profile 就重新跑
`museloop install`。在 museloop 写下 `tools` 之前安装的 profile 仍带 `["*"]`；
`museloop launch` 发现这种 profile 时会给出警告。

因为 `tools` 会隐藏它没列出的所有东西，一个声明了 `museloop-mcp-server` 却把
`allowedTools` 钉住且不含 `@museloop-mcp-server` 的 profile，也会隐藏 museloop 工具
门控总是允许的那四个回调工具（`send_message`、`complete_assignment`、
`workflow_return`、`answer_user_prompt`）。所以 `museloop install` 会为授权尚未覆盖的
每一个，在 `allowedTools` 与 `tools` 中都加上 `@museloop-mcp-server/<tool>`。不会添加
其他 museloop 工具，而自己设置了 `tools` 列表的 profile 保持不变。委派上限把这四条
引用视为不授予任何新东西，因为门控对每个绑定终端都允许它们。本次改动之前安装的
profile 缺少它们，直到重新安装。

**Kiro CLI，v3 引擎（预览，等待 operator 检查清单）**——`museloop install … --engine v3`
写出一个通用文件：上面那些 v2 字段，加上 `excludedTools` 与 `permissions.rules`。
v3 按 id 和按标签选择工具，而它的 `read` 标签还会带上 `code`，后者可以写文件。
所以对 v3：

| museloop 原子 | 加入 `tools` 的内容（v3 id） | 智能体得到的 v3 工具 | 未授权时被拒绝 |
|---|---|---|---|
| `fs_read` | `read_file`、`list_directory` | 同左 | `fs_read`、`diagnostics`、`context`、`skill`（当 `fs_list` 也没被授权时） |
| `fs_list` | `file_search`、`grep_search` | 同左 | 同 `fs_read` |
| `fs_write` | `fs_append`、`str_replace`、`delete_file` | 这些，以及 `fs_write` 和 `code` | `fs_write` |
| `execute_bash` | `invoke_sub_agent` | 它，以及 `execute_bash` 和逐 agent 的 `subagent/…` 工具 | `shell`、`subagent` |
| `web_fetch` | `remote_web_search` | 它和 `web_fetch` | `web_fetch`、`web_search` |
| `@builtin` | 无（v2 的 `goal`、`introspect` 与 `todo_list` 保留） | `introspect` | 自身没有任何能力 |
| `@server`、`@server/tool` | 不变 | 该 server（或该工具）的 MCP 工具 | 其他所有 MCP 工具 |

`tools` 里永远不含 `read` 标签；`excludedTools` 会移除剩余条目在授权之外可能触达的
一切（未授权 `fs_write` 时的 `code`，以及始终被移除的 `knowledge`）。该文件只配置
授权点名的 MCP server。仅由单个工具点名的 server（`@museloop-mcp-server/send_message`）
也会被配置，而它的规则只允许那些工具。授权之外的每项能力都无条件被拒绝，`power` 与
`workflow` 始终被拒绝。museloop 每次 v3 启动时都检查磁盘上的文件，发现不一致就拒绝，
所以 v3 上的强制是安装时加上启动时的检查，而窗格自带的 `/tools` 与 `/mcp` 面板会在
第一个任务之前被读取。见 [Kiro v3（预览）](kiro-cli.md#kiro-v3预览)。

**Copilot CLI**——添加覆盖 `--allow-all` 的 `--deny-tool` 标志：
```bash
copilot --allow-all --deny-tool shell --deny-tool url --deny-tool write \
  --disable-builtin-mcps --disable-mcp-server computer-use
```

既没有 `web_fetch` 也没有 `execute_bash` 的授权会加上 `--deny-tool url`。这条规则
拦掉 Copilot 的网络抓取工具对 URL 的访问。它还覆盖 Copilot 会检查 URL 的那些 shell
命令。所以带 `execute_bash` 的授权改为得到 `--excluded-tools web_fetch`，它只隐藏
抓取工具。这样 shell 仍保有它的 URL 访问能力，与其他 provider 一样。`museloop launch`
提示里的 `Blocked` 行会点名适用的规则：shell 授权是 `web_fetch`，没有 shell 的授权
是 `url`。

两条规则都触及不到 MCP 工具。所以没有 `web_fetch` 的授权也会关掉 Copilot 的内置
MCP server，例如 `github-mcp-server`。当授权点名了某个内置 server 时（例如
`@github-mcp-server`）也一样；要保留它们就加上 `web_fetch`。`--disable-builtin-mcps`
不覆盖 `computer-use`，所以 museloop 按名字关掉那个 server。`museloop-mcp-server`
保持开启。此时 `museloop launch` 提示的 `Blocked` 行以 `built-in MCP servers` 结尾。

**Grok Build CLI**——对受限 profile 使用默认拒绝的 `--permission-mode dontAsk`，
显式授予映射后的原生工具与已配置的 MCP server，添加原生 `--deny` 规则作为纵深
防御，并默认禁用 Grok 原生的 worker 路径：

```bash
GROK_SUBAGENTS=0 GROK_WORKFLOWS=0 GROK_GOAL=0 \
  grok --permission-mode dontAsk --no-subagents \
  --allow Read --allow Grep --allow 'MCPTool(museloop-mcp-server__*)' \
  --deny Bash --deny Edit --deny Write
```

`allowedTools: ["*"]` 仍是不受限路径，使用 `--always-approve`。在某些权限模式下
Grok 可能保留内置的只读操作；这一 provider 限制在 museloop 的 `allowedTools` 词汇
中没有对应表达。显式的空允许名单会发出 `--deny *`，而受限 profile 则显式授予
映射后的原生/MCP 族与字面的、已配置的 server 名（再加上 `museloop-mcp-server`）。

只有在有意允许 museloop 编排统计之外的 Grok 原生 worker 时，才在 Grok 的 agent
profile 里设置 `grokNativeWorkflows: true`。它与 `allowedTools` 无关，
`allowedTools: ["*"]` 也无关。

完整的映射与隔离行为见 [Grok Build CLI provider 指南](grok-cli.md#工具限制)。

**Kimi CLI / MiniMax Code / Codex**——在系统提示或 bootstrap 提示前加上：
```
You may ONLY use these tools: @museloop-mcp-server, fs_read, fs_list
Do NOT attempt to use: execute_bash, fs_write
```

## 跨 provider 继承

当 supervisor 通过 `handoff()` 或 `assign()` 委派工作时，子智能体得到它自己从 profile
解析出的 `allowedTools`，**并受父级委派上限约束**。规则一句话说清：

> 子级的 `allowedTools` 必须落在其创建者的上限之内，而且子级自己的上限是它声明的
> 上限与创建者上限的交集。

上限是从**创建者的终端记录**读取的，那个记录在该终端被创建时写入，绝不从 profile
重新推导。所以一个启动了声明 `role: supervisor` 的 profile 的 reviewer，会得到一个
记录上限仍是 reviewer 的 worker，而那个 worker 也不能启动 developer。上限只会沿着
一棵树向下收窄。

```
Supervisor (role: supervisor → @museloop-mcp-server, fs_read, fs_list; delegates *)
  │
  ├─ assign("developer")
  │    → Developer profile: role: developer → full access, fits inside *
  │    → Claude Code launched with only the always-removed Claude Code built-ins in
  │      --disallowedTools (see "Claude Code built-ins museloop always removes"); its ceiling: its own list
  │
  └─ handoff("reviewer")
       → Reviewer profile: role: reviewer → read-only, fits inside *
       → Claude Code launched with --disallowedTools Bash Edit Write

Reviewer (role: reviewer → @builtin, fs_read, fs_list, @museloop-mcp-server; delegates its own list)
  │
  ├─ assign("developer")
  │    → REFUSED: "Delegation refused: terminal 3f9a… (profile 'reviewer') may not
  │       launch 'developer' with tools it cannot delegate: fs_*, execute_bash, web_fetch.
  │       … Remedy: declare `delegateTools` on the parent's profile …"
  │
  └─ assign("reviewer")
       → fits; the worker's ceiling is the reviewer's list
```

比较的是什么：`*` 只能由 `*` 满足；`fs_*` 由 `fs_*` 或 `fs_read`、`fs_list`、
`fs_write` 三者齐全满足；`@builtin` 在任何 provider 上都不授予任何东西，因而被忽略
（所以从不列出它的 `supervisor` 可以启动列出了它的 `reviewer`）。MCP 引用使用与
provider 解析器在启动时授予 server 相同的选择器语义：上限 `@search-*` 覆盖子级的
`@search-web`（大小写敏感的 glob，精确名总是匹配），整 server 授权 `@server` 覆盖
`@server/tool`，而逐工具授权永远不覆盖整个 server。子级里本身是模式的条目
（`*`、`?` 或 `[`）是一种语言而不是一个名字：只有逐字节相同的授权或裸 `*` 授权
（`@*`、`@server/*`）才能覆盖它，绝不会因为文本匹配而覆盖，所以 `@search-?` 不接受
`@search-*`。其他所有条目，包括 `discovery`，都必须按名出现；未知或大小写异常的
名字算多余。一个声明 `allowedTools: ["*"]` 的子级 profile 只在 `*` 上限下才被采纳
（issue #141，在上限之内）；在受限父级下，启动会被拒绝而不是被悄悄收窄。

同一条规则覆盖终端创建的每一种途径：`assign` 与 `handoff`（本地和 `target_host`）、
会话内 HTTP 创建（`POST /sessions/{name}/terminals` 现在**要求** `caller_id`；客户端
提供的 `allowed_tools` 字符串会针对该调用方记录的上限校验，绝不被超出信任；operator
往已有会话里加终端——Web 界面的 **Add Agent** 就是这么做的——走的是独立的
`POST /sessions/{name}/terminals:operator` 子路径，它像 `POST /sessions` 一样记录
profile 声明的上限，并对任何同时点名调用方的请求返回 400）、`museloop agent run-step`、
两层上的 workflow 步骤（YAML 步骤，以及 run-step 调用由 `.py` 脚本派发的那一层），
它们继承运行 `workflow_run`、`workflow_start`、`workflow_resume` 或 `museloop workflow`
CLI 的那个终端的上限，以及诸如 `memory_manager` 边车这样的辅助终端，它们受主终端
记录的上限约束。被拒绝的 workflow 步骤会以 FAILED 结算并附上拒绝文本；这次运行像
其他任何失败一样结束。operator shell（没有 `MUSELOOP_TERMINAL_ID`）没有上限：
命令行上的 `museloop launch`、`museloop assign` 与 `museloop handoff` 保持不变，
新终端记录的是 profile 声明的上限。临时智能体（`docs/ephemeral-agents.md`）从发布
起就有这条规则；现在已安装的 profile 也遵循同样的比较。

安装时型 provider 运行的是 `museloop install` 写下的策略，而不是某个创建请求解析
出的列表。对于受**受限**上限约束的创建，在 Kiro CLI 上已安装智能体的 `tools`、
在 OpenCode CLI 上已安装智能体的 `permission:` 块，都必须落在受限允许名单之内；
更宽的已安装文件会在任何东西被分配之前被拒绝，并给出补救办法（用更窄的策略重新
安装 profile，或者不要覆盖 `allowed_tools`）。当 museloop 完全读不到已安装的策略时
——没有 agent 文件，或（Kiro）一个没有 `tools` 列表的文件，或（OpenCode）一个没有
字典型 `permission:` 块的、或 front matter 解析不了的文件——同样受限的创建会以安装
补救办法被拒绝，而不是跳过比较。operator 启动与不受限的委派方保持现有的启动时警告。

启动 workflow 的终端会被记录在这次运行的 journal 行上，所以一次在服务器重启之后
由 operator 或另一个智能体恢复的运行，会重新绑定到**原始**调用者的上限，绝不会被
放宽。一个脚本层步骤，若其运行已入 journal 但服务器上没有存活记录（服务器在脚本
运行中重启了），会被以 403 拒绝而不是无界启动；`museloop workflow resume <run_id>`
从 journal 重建这次运行。

远程放置（带 `target_host` 的 `assign`/`handoff`）：目标节点没有 supervisor 的记录，
所以 supervisor 记录的上限随请求以 `caller_ceiling` 传过去，由远程节点据此约束
worker。调用方先检查目标的 `/health` 看是否具备 `delegation_ceiling` 特性，并**拒绝
把工作放到缺少该特性的节点上**，因为更旧的节点会接受请求并无界启动 worker。在接收
一侧，一个携带远程 assign 回调环境（`MUSELOOP_CALLBACK_TERMINAL_ID`）的创建
**必须**携带 `caller_ceiling`；当那个回调终端在接收节点上有一行记录时（单节点或
回环机群），所声明的上限也必须落在该行记录的范围内。两个节点要一起升级，或者省略
`target_host`。

**`memory_manager` 边车需要有一个覆盖它的主终端。** `museloop launch --memory`
（`POST /sessions?memory_manager=true`）会在主终端旁边启动一个 `memory_manager`
助手，受主终端记录的上限约束。边车的 profile 解析为
`@museloop-mcp-server, fs_read, fs_list`，所以主终端的上限必须覆盖这三个：内置的
`supervisor`、`reviewer` 与 `developer` role 都覆盖；`workflow_scout`（没有 `fs_list`）
以及显式 `allowedTools` 列表里不含 `@museloop-mcp-server` 的 profile（例如
`examples/tool-restrictions/tool_restrictions_custom_restricted.md`）不覆盖。在这种
主终端下边车会被拒绝，主终端仍会启动，响应里带着
`memory_manager: {"state": "refused", "detail": ...}`，`museloop launch` 会把拒绝
作为警告打印出来。要修好，就在主终端的 profile 里加上覆盖这三个工具的
`delegateTools`，或者不带 `--memory` 启动。

**服务器能知道什么、不能知道什么。** `caller_id` 与 `caller_ceiling` 是持有共享
bearer 的客户端所作的断言。服务器在智能体使用的路径上拒绝它们的*缺失*，并在存在
对应行的地方按存储的行来约束它们，但它无法区分 supervisor 的 MCP 进程与任何其他
出示同一 bearer 的 API 客户端：一个替换了别的终端 id 的客户端，或发送了没有回调
环境的 operator 形态 `POST /sessions`（或 `POST /sessions/{name}/terminals:operator`）
的客户端，会被当成那个终端或当成 operator。把调用方身份绑定到已认证的终端（逐终端
凭据）是后续工作，在 issue [#965](https://github.com/musey168/museloop/issues/965)
中公开跟踪；在那之前，把 API 访问当作 operator 访问。「受限」也意味着在 provider
实际执行的层面受限：在上表那些软强制 provider（Codex、Antigravity CLI 以及其他
纯提示型 provider）上，一个请求符合上限的子级仍然只受提示约束，所以一个 Codex
子级可以持有它的上限声称它不该用的 shell。上限界定的是被*授予*什么；决定被*执行*
什么的是 provider。

**迁移。** 上限被记录在 terminals 表新加的 `delegate_tools` 列里，服务器启动时自动
添加。升级之前创建的终端没有记录的上限，在重新启动之前受它们自己记录的
`allowedTools` 约束：升级前启动的 supervisor 在你重新启动它之前不能
`assign("developer")`（拒绝信息会这么说）。连允许名单都没记录的升级前行（profile
无法解析的启动）完全没有委派权限，会被拒绝直到重新启动；磁盘上的 profile 绝不会
为已有终端去查，所以改它也不能放宽任何一个。每个随附的示例都继续可用，因为它们
教的就是 supervisor → developer 这个模式。如果你写了一个会启动更宽 worker 的受限
profile，给它加上 `delegateTools`；错误信息会点名要加哪些工具。

## 快速参考

| 我想要…… | 就这么做 |
|-------------|---------|
| 把 supervisor 限制为编排 + 读取 | `role: supervisor` |
| 给 developer 完全访问权限 | `role: developer`（或者什么都不设） |
| 只读的 reviewer | `role: reviewer` |
| 自定义工具集 | `allowedTools: ["fs_read", "execute_bash"]` |
| 可复用的自定义预设 | 在 `settings.json` 的 `roles` 里定义，用 `role: my_preset` |
| 让受限智能体启动更宽的 worker | 在该智能体的 profile 上加 `delegateTools: [...]`，然后重新启动它 |
| 在启动时覆盖 role | `--allowed-tools fs_read --allowed-tools @museloop-mcp-server` |
| 在脚本/自动化里跳过确认 | `--auto-approve`（限制仍然生效） |
| 完全不要限制 | `--yolo` |
| 启动前查看允许了什么 | 不带 `--yolo` 或 `--auto-approve` 启动——提示会显示摘要 |

## 安全建议

1. **编排者用 `role: supervisor`。** 它们只需要 MCP 工具加上为上下文读文件。
2. **不要在生产环境用 `--yolo`。** 它授予不受限访问并跳过所有安全提示。
3. **敏感负载优先用硬强制 provider**（Claude Code、Copilot CLI、Grok Build CLI、
   OpenCode CLI、Kiro CLI）。Kiro CLI 与 OpenCode CLI 在安装时强制：改了策略就重新
   安装 profile。
4. **看清确认提示。** 它在你继续之前会准确展示哪些工具被允许、哪些被拦掉。
5. **纯提示型 provider（Kimi CLI、MiniMax Code、Codex、Antigravity CLI、OMP；见表）
   用的是软强制**——只把它们用于非关键任务。

## 已知限制

1. **Claude Code 的工具映射基本完整，剩下的缺口是 MCP 工具。** 当前映射覆盖 `Bash`
   （及其 `Task`/`Agent`/`Monitor`/`BashOutput`/`KillShell`/`TaskStop`/`GetTask`/
   `PowerShell` 执行家族）、`Read` 与 `LSP`、`Edit`、`Write`、`Glob`、`Grep`，
   以及通过 `web_fetch` 的 [`WebFetch`](https://code.claude.com/docs/en/permissions#webfetch)
   与 `WebSearch`。`TaskStop` 与 `GetTask` 是 Claude Code 目前给后台任务伴生工具的
   名字（`KillShell` 现在是 `TaskStop` 的别名），而 `LSP` 读源文件来回答定义、引用
   与悬停文本。Claude Code 自己的消息与智能体工具不属于任何授权：museloop 总是
   移除它们（见[museloop 总是移除的 Claude Code 内置工具](#museloop-总是移除的-claude-code-内置工具)）。
   subagent 工具有意**不**作为单独类别：它被折进 `execute_bash`，因为 subagent
   会带着自己的完整工具集启动并且能跑 shell，所以单独暴露它会让 profile 能在没有
   `execute_bash` 的情况下授予 subagent 访问权，重新打开那个逃生口。Claude Code
   **把这个工具从 `Task` 改名为 `Agent`**，所以两个名字都被拒绝——当前版本只暴露
   `Agent`，只拒绝 `Task` 会是一次静默的空操作。Provider 的 MCP 工具仍未映射
   （见限制 #2）——它们无法通过 `--disallowedTools` 拦掉。

2. **`@museloop-mcp-server` 是 server 级别的控制，不是逐工具控制。** Grok 的受限
   profile 把它翻译成已配置 museloop MCP server 的一条允许规则；其他 provider 通常
   把它当作一个意图标记。目前没有 provider 会拦掉单个 MCP 工具：一旦该 server
   可用，它的 `handoff`、`assign`、`send_message` 和 `answer_user_prompt` 工具就全部
   暴露出来。**museloop 在自己这边对 `assign`、`handoff` 与 `assign_elastic` 强制
   这个 server 级授权**（见上面的[MCP 侧强制](#对会启动智能体的工具做-mcp-侧强制)），
   所以没有 `@museloop-mcp-server` 的 profile 即便在 provider 仍暴露这些工具的地方
   也用不了它们。`send_message` 与 `answer_user_prompt` 不以这种方式门控。
   `answer_user_prompt` 由 MCP server 暴露，但它那套结构化的提示导航行为目前是为
   会上报 `waiting_user_answer` 的 Hermes worker 实现的；其他 provider 在实现等价
   的提示状态之前只会收到普通的文本输入。未来的版本可能支持
   `@museloop-mcp-server:send_message` 语法来做逐工具的 MCP 控制。

3. **软强制是尽力而为。** 上表中的纯提示型 provider（Kimi CLI、MiniMax Code、
   Codex、Antigravity CLI、OMP）依赖提示指令来限制工具。智能体可能无视这些限制。
   安全关键的工作不要依赖软强制。

## 示例 profile

带 `role` 与 `allowedTools` 的完整可用示例见 [examples 目录](../examples/)：

- **[tool-restrictions/](../examples/tool-restrictions/)** —— supervisor/developer/reviewer
  的 role 默认值加上一处显式的 `allowedTools` 覆盖，并逐次启动说明允许了什么、被拒了什么
- **[assign/](../examples/assign/)** —— 带基于 role 的限制的 supervisor + worker 智能体
- **[cross-provider/](../examples/cross-provider/)** —— 带逐智能体工具限制的混合 provider 工作流
- **[codex-basic/](../examples/codex-basic/)** —— 软强制的 Codex 智能体
