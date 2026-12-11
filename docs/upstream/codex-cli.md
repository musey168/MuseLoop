# Codex CLI Provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概述

Codex CLI provider 让 museloop 能通过你的 OpenAI API key 与 **Codex CLI**（OpenAI 的编程
agent）协作，从而让你编排多个基于 Codex 的 agent。

## 快速开始

### 前置条件

1. **OpenAI API Key** 或 **ChatGPT 订阅**：Codex CLI 的鉴权方式
2. **Codex CLI**：通过 npm 安装这个 CLI 工具
3. **tmux**：终端管理所需

```bash
# Install Codex CLI
npm install -g @openai/codex

# Authenticate (set API key)
export OPENAI_API_KEY=your-key-here
# Or use interactive login
codex login
```

> **安全提示。** 如果 Codex 在 museloop 下启动时没有凭据，启动处理程序会把首次运行的
> 登录菜单留在屏幕上，等操作员去完成（它无法被自动应答）。那个活跃的登录面板 ——
> OAuth 设备码或 API key 粘贴 —— 像其他任何 museloop 终端一样，可以通过 Web UI 和 PTY
> WebSocket attach，所以在启动那些需要交互登录的 Codex worker 之前，先打开控制面鉴权。

### 在 museloop 中使用 Codex provider

用 Codex provider 创建一个终端：

```bash
# Start the museloop server in one terminal
museloop-server

# In another terminal, launch a Codex-backed museloop session
museloop launch --agents codex_developer --provider codex
```

你也可以通过 HTTP API 创建会话（查询参数）：

```bash
curl -X POST "http://localhost:9889/sessions?provider=codex&agent_profile=codex_developer"
```

## 功能

### 状态检测

Codex provider 会自动检测终端状态：

- **IDLE**：终端已准备好接收输入
- **PROCESSING**：Codex 正在思考或干活
- **WAITING_USER_ANSWER**：等待用户批准/确认
- **COMPLETED**：任务完成并给出了助手回复
- **ERROR**：执行过程中出错

该 provider 支持两种用于状态检测的输出格式：

- **标签风格**：`You ...` / `assistant: ...`（合成/测试格式）
- **项目符号风格**：`› user message` / `• response`（真实的 Codex 交互模式）

`USER_PREFIX_PATTERN` 使用 `[^\S\n]`（仅水平空白）以避免跨换行边界匹配，从而正确区分
`› `（空闲提示符）和 `› text`（用户输入）。

**完成页脚（Codex 0.155 及以后）。** Codex 流式输出最终答案时没有转圈动画，所以一个
正在流式输出的答案画面看起来就像一轮已结束。从 0.155 开始，Codex 会在每轮成功结束时
于最后一条消息下方加一个暗色页脚：`Worked for 32s • 4:19 PM`（0.159 及以后）、
`Worked for 1m 5s · done 4:19 PM` 或 `done 4:19 PM`（0.155），以及 0.156 到 0.158
上短轮次只有一个裸的 `4:19 PM`。页脚总会带时间。当 `initialize()` 在启动横幅里读到
这样一个版本、且底部 TUI 行与 `TUI_FOOTER_PATTERN` 匹配时，渲染出的屏幕遵循以下规则：

- 当编辑器上方最后一个相关行是完成页脚（位于一条回复行或工具行之下）时，这一轮就是
  COMPLETED。在该页脚与编辑器之间可能出现一条完整的
  `N background terminals running · /ps to view · /stop to close` 通知；只有在它前面
  有可识别的完成页脚时（允许有空行），museloop 才把它排除掉。当 museloop 记录了精确
  的已派发消息、在派发前的屏幕抓取之后能看到它完整的渲染回显、且其后跟着一个有效页脚
  而中间没有任何回复行时，一个空的轮次也算 COMPLETED。没有这种归属判定时，看起来
  空空的画面仍然是 UNKNOWN。一个错误单元格（`■ ...`）同样会结束一轮。
- 内容拒答同样会结束一轮，只要编辑器画在它下面；Codex 不在它下面画页脚。该单元格是
  第 0 列的 `ⓘ This content can’t be shown`，标题在同一行，正文和链接缩进两格。它只
  在是该轮最后一个单元格时才计数：后面出现 `•`、`◦` 或 `└` 行说明这一轮还在继续，
  后面出现 `■` 错误单元格则照常结束这一轮。缩进的副本（比如引用了该通知的回复）永远
  不会结束一轮。
- 新的拒答可能和屏幕上还留着的一条旧拒答长得一模一样，所以 museloop 在发送消息之前
  会读一次面板。如果那时屏幕上没有拒答，那么现在出现的拒答就结束这一轮，即使回显
  已经滚出屏幕。如果当时有拒答，那么只有在这条消息有一次新的回显时，拒答才结束这一
  轮：回显滚出屏幕的一轮会等待，同一条消息在前一次回显还在屏幕上时的重试也会等待，
  因为这两者无法区分。在那次读取完成之前，或者读取失败或返回空时，拒答根本不结束
  这一轮。一个正在等待的轮次读作 UNKNOWN 并保持它最后的状态，通常是 PROCESSING 直到
  这一轮超时。面板变长可能让更早的一次消息回显、或一条旧拒答的标题重新进入视野，
  这些也算数，就像更早的回显对完成页脚也算数一样。
- 在 Disabled 通知（`Daybreak is currently off. …`）之后，Codex 通常会打开一个
  `Turn on Daybreak for your next request?` 选择器。它的提示默认是
  `enter select · esc back`，按键来自用户的键位映射。在它打开期间，终端是
  WAITING_USER_ANSWER，所以 museloop 不会把排队的消息打进去。在 Codex 还在画这个
  选择器时读到的画面（只有标题或第一个选项）不会结束这一轮。当两个按键中有一个未绑定
  时，Codex 只画一半的提示，于是这个打开的选择器读作 UNKNOWN，从而保持最后的状态。
- 一条下面有若干行、但既没有页脚也没有拒答的用户消息是 PROCESSING。一条下面什么都没有
  的用户消息是 UNKNOWN，保持最后的状态。
- 没有可识别的底部 TUI 行的画面可能是重绘：UNKNOWN，除非转圈动画、上方的完成页脚
  或编辑器上方的拒答能作决定。可配置的状态行可能不存在；快捷键提示仍然可以标识出
  TUI 区域。
- 已结束轮次的页脚之上的转圈动画属于历史内容（例如，工具结果引用中的一行转圈）。
- 提取会把页脚行从回复中去掉。对于有归属判定的空轮次，它返回 `""`；手动输入、不完整
  的回显、过期的屏幕和有歧义的抓取都不代表空答案。当一轮以拒答结束时，提取只返回
  拒答单元格，在空行、下一条第 0 列的行或编辑器处停下。provider 错误分类器把它读作
  `content_filtered`，所以收到拒答的工作流步骤会以 provider 错误失败。`ⓘ` 行是否
  由 Codex 自己画出的，是根据渲染后的面板读取来判断的，因为原始流里的光标移动会隐藏
  列位置。如果那次读取失败，该步骤会像以前一样把拒答文本当成答案。

原始流（`MUSELOOP_PYTE_STATUS=false`）保留旧的规则，因为它保留了每一次重绘。museloop-server
重启之后重建的 provider 不会跑 `initialize()`，因此也保留旧的规则。Daybreak 选择器在
两种情况下都读作 WAITING_USER_ANSWER。

### 消息提取

该 provider 用一种两阶段方法自动从终端输出里提取最后一条助手回复：

1. **主路径**：找到最后一条用户消息（`You ...` 或 `› text`），提取它与下一个空闲提示符
   之间的全部内容
2. **兜底**：找不到用户消息时，使用助手标记（`assistant:` 或 `•`）

这对标签格式（`assistant: response`）和 Codex 原生的项目符号格式
（`• response with multiple bullets`）都有效。

## 配置

museloop 的 Codex provider 用兼容 tmux 的参数启动 `codex`，并依赖你已有的 Codex CLI
配置/鉴权。

- `--provider codex` 选择该 provider。
- `--agents <name>` 指定 agent profile。当提供带 `system_prompt` 的 agent profile 时，
  它会通过 `-c` 配置覆盖参数以 `developer_instructions` 的形式注入 Codex。
- 模型/超时/审批设置在 Codex CLI 自身里配置（在 museloop 之外）。

### Agent Profile 集成

当你用 agent profile 启动时（例如 `--agents code_supervisor`），museloop 会：

1. 从 agent store（内置或 `~/.aws/museloop/agent_store/`）加载 agent profile
2. 从 profile 的 Markdown 内容里提取 `system_prompt`
3. 通过 `-c developer_instructions="<prompt>"` 传给 Codex，Codex 会把它作为一条
   developer 角色的消息注入

这让 Codex 能像其他 provider 一样按角色执行（主管、开发者、评审员等）。

### MCP Server 集成

如果 agent profile 里包含 `mcpServers`，museloop 会通过
`-c mcp_servers.<name>.<field>=<value>` 配置覆盖把每个 MCP server 注入 Codex。这是
per-session 的，不会修改用户的全局 `~/.codex/config.toml`。

例如，`code_supervisor` profile 里包含 `museloop-mcp-server`，它提供 `handoff` 和
`send_message` 工具。这让主管 agent 可以通过 museloop 的多 agent 编排把工作委派给
Developer 和 Reviewer agent。

museloop 把每个 server 的环境变量作为**一张带引号键名的 TOML 内联表**传递
（`-c mcp_servers.<name>.env={ "LOG.LEVEL" = "info" }`），而不是每个键一个覆盖项。
Codex 会把 `-c key=value` 的值那一侧按 TOML 解析，所以 [agent plugin](agent-plugins.md)
可能合法声明的任何环境变量键都能在那里表达。但 server 的*名字*不同：它会成为覆盖项
点号**路径**的一段，所以一个不是裸 TOML 键（`^[A-Za-z0-9_-]+$`）的名字会让这条条目
嵌套到错误的表下。带这种名字的 agent-plugin server 不会被投递给 Codex，并被报告为
`mcp.server_name_unsupported`；该 agent plugin 的其他 server 不受影响。

Codex 用 `env_vars` 从 agent 进程继承具名变量。museloop 为每个 MCP 条目都带上
`MUSELOOP_TERMINAL_ID`。当 profile 使用精确命令 `museloop-mcp-server` 时，museloop
还会带上这些 worker 变量：

- 回调路由用 `MUSELOOP_CALLBACK_TERMINAL_ID` 和 `MUSELOOP_CALLBACK_URL`。
- 弹性 worker 完成用 `MUSELOOP_ELASTIC_WORKER_ID`、`MUSELOOP_ELASTIC_BROKER_URL`
  和 `MUSELOOP_ELASTIC_RELEASE_TOKEN`。
- 共享记忆和 MCP 请求用 `MUSELOOP_MEMORY_API_URL`、`MUSELOOP_PROJECT_ID`
  和 `MUSELOOP_MCP_REQUEST_TIMEOUT`。

在 `mcp_servers`、`mcp_servers.<name>` 或该条目路径下出现的 `codexConfig` 键会禁用
该条目的自动 worker 列表。这包括 `mcp_servers.<name>.tool_timeout_sec` 这类超时设置。
对于这些覆盖项，或者当通过绝对路径或 `uvx` 启动 museloop server 时，要在 profile 条目的
`env_vars` 里列出所需的变量名。凭据值要留在 worker 环境里。

对于 museloop server，museloop 还会设置 `omit_tools_from=["deferred"]`。Codex 把 MCP
工具藏在它的 `tool_search` 工具后面，而一次 `assign handoff` 搜索可能把其他 museloop
工具排在前面；于是主管会报告 `museloop-mcp-server` 启动失败。有了这个设置，museloop
的工具就在初始工具列表里。这个键从 Codex 0.150 起存在。

museloop 还为每个 MCP server 设置 `tool_timeout_sec=600.0`（10 分钟），以允许像 handoff
这类长时间运行的操作。**重要**：该值必须是 TOML 浮点数（`600.0`，不是 `600`），因为
Codex 通过 `Option<f64>` 反序列化这个字段。TOML 整数会被静默拒绝，回退到 60 秒的默认值。

### 记忆注入

当 museloop 的记忆系统启用时，交互式 Codex 终端会通过 provider 起始提示词收到相关的
记忆。被编排的终端则在第一条由 museloop 投递的消息里收到它们。两条路径都不会改动项目
目录树。

旧式的项目文件路径只在 `memory.injection.write_project_files=true` 时可用。在该模式下，
内置的 `codex_memory` 事件插件会往 `<cwd>/AGENTS.md` 里写一个带分隔标记的块：

```markdown
<!-- museloop-memory:begin -->
<museloop-memory>
## Context from museloop Memory
- [project] testing-framework: Always use pytest for this project
...
</museloop-memory>
<!-- museloop-memory:end -->
```

因为 `AGENTS.md` 是用户自己写的、位于仓库根目录的文件，事件插件**只**拥有那个带分隔
标记的块，并在每次运行时原地替换它 —— 周围任何手写内容都会保留（与 Claude Code 的
`CLAUDE.md` 事件插件同样的做法，而不是 Kiro 那种整文件归属）。事件插件是只观察的：它在
终端创建之后运行，遇到任何错误就记日志并跳过，绝不会让 `museloop-server` 崩溃。记忆关闭
时，它不会检查、创建、重写或清理记忆文件。完整的记忆系统见 [memory.md](memory.md)。

### 启动参数

Codex provider 会自动加上这些参数以兼容 tmux：

- `--no-alt-screen`：让 Codex 以 inline 模式运行，输出留在普通回滚缓冲里，使
  `tmux capture-pane` 可靠
- `--disable shell_snapshot`：避免 tmux 中 shell_snapshot 子进程继承 stdin 造成的 TTY
  输入冲突（SIGTTIN）

默认情况下，museloop 还会传 `--yolo`（`--dangerously-bypass-approvals-and-sandbox` 的
别名），因为 museloop 的 agent 跑在非交互式 tmux 会话里，审批提示会阻塞 handoff/assign
流程。profile 可以通过 `codexProfile` 选择不用它；见
[自定义 Codex Profile](#自定义-codex-profile)。任何不受限的 allowed-tools 配置
（`allowedTools: ["*"]`、`--allowed-tools '*'` 或 `museloop launch --yolo`）都会不管
profile 设置如何，强制加上 `--yolo`。

> **`--yolo` 会让你的 Codex 沙箱设置失效 —— 不要把它们当作约束手段来依赖。**
> 因为 `--yolo` 完全绕过了沙箱，你 `~/.codex/config.toml` 里 `[sandbox_*]` 表中的任何
> 设置对默认的 museloop worker 都不适用。这包括
> `[sandbox_workspace_write].network_access = false`：设置它并不能阻止 worker 访问网络，
> 也不能限制 Codex 内置的 web 后端工具 —— 那个工具跑在服务端，而不是作为一个受沙箱
> 约束的 shell 命令运行（见 [#707](https://github.com/musey168/museloop/issues/707)）。
> 一个读取不可信网页内容的 worker，可以在没有任何人参与的情况下把被注入的指令带进工作
> 目录树。
>
> 要真正约束住一个 Codex worker：
>
> - **`codexProfile`** 去掉 `--yolo`，这样你具名的 `$CODEX_HOME/<name>.config.toml`
>   就来管沙箱和审批。注意 `allowedTools: ["*"]` 会覆盖它并强制 `--yolo`；发生这种情况时
>   museloop 会记一条警告，所以这个丢弃不是无声的。
> - **`use_worktree=true`** 把写入放进一个待评审的一次性 git worktree，而不是实时工作树。
>   这限制了破坏范围；但它不能阻止网络访问。

### 自定义 Codex Profile

agent profile 上的 `codexProfile` 字段指定一个 profile 配置文件，
`$CODEX_HOME/<name>.config.toml`（默认是 `~/.codex/<name>.config.toml`）。设置它时，
museloop 会去掉 `--yolo`，改为传 `--profile <name>`；codex 会把该文件叠加在你的基础
`~/.codex/config.toml` 之上，让具名 profile 来管沙箱和审批行为。不受限的 allowed tools
（`allowedTools: ["*"]`、`--allowed-tools '*'` 或 `museloop launch --yolo`）会覆盖这个字段，
并总是强制 `--yolo`。

**不要在 `~/.codex/config.toml` 里使用 `[profiles.<name>]` 表。** 那是旧的布局方式，
codex 现在会直接拒绝：存在这样的表时，`codex --profile <name>` 会立即退出并报：

```
Error: --profile `<name>` cannot be used while ~/.codex/config.toml contains legacy
`profile = "<name>"` or `[profiles.<name>]` config; move those settings into
~/.codex/<name>.config.toml and remove the legacy profile selector/table.
```

已在 codex-cli 0.162.1 上验证。每个 profile 有自己的文件；键放在该文件的顶层，而不是
某个 `[profiles.*]` 标题下。另外注意，如果 `<name>.config.toml` 不存在，codex 照样会
启动并且什么都不叠加 —— 于是 `codexProfile` 里的一个拼写错误会得到一个运行在你*基础*
配置下、而非你本意沙箱下的 worker。请核对文件名是否匹配。

**重要 —— 仅限非交互式**：museloop 的状态检测器无法与 Codex 当前的框式审批 UI 交互
（`Command Approval Required / [a] Accept / [d] Decline`）。你引用的任何 `codexProfile`
都**必须**解析到一个非交互式的权限层级，否则 museloop 会话会一直等输入而等到超时。
安全的形态：

- **只读 / 审计 agent**：`approval_policy = "never"` + `sandbox_mode = "read-only"` ——
  写入/网络/逃逸尝试都会 fail closed，并把错误返回给模型。
- **允许写入的 agent**：`approval_policy = "never"` + `sandbox_mode = "workspace-write"` ——
  工作区内的写入可以进行；沙箱逃逸会 fail closed。
- **智能审批（分类器把关）**：`approval_policy = "on-request"` +
  `sandbox_mode = "workspace-write"` + `approvals_reviewer = "auto_review"` ——
  由自动评审分类器决定哪些要升级；拒绝时 fail closed 且不提示用户。

避免使用 `approval_policy = "untrusted"`，或在没有 `approvals_reviewer = "auto_review"`
的情况下使用 `approval_policy = "on-request"` —— 这些层级会提示用户，而 museloop 无法
应答。

示例 —— 一个跑在 Codex 只读沙箱下的评审员：

```markdown
---
name: reviewer
description: Code Reviewer
provider: codex
role: reviewer
codexProfile: museloop_reviewer
---

You review code for quality and correctness.
```

配套的 `~/.codex/museloop_reviewer.config.toml`（一个独立文件，以 profile 命名 ——
不是 `~/.codex/config.toml` 里的一个段落）：

```toml
sandbox_mode = "read-only"
approval_policy = "never"
```

### 内联 Codex 配置覆盖

agent profile 上的 `codexConfig` 字段是一组 Codex 配置覆盖，museloop 在启动时以
`-c key=value` 参数传入 —— 与 `developer_instructions` 和 `mcpServers` 用的是同一套机制。
它让 profile 可以设置按 agent 生效的 Codex 开关（推理强度、服务层级、快速模式、模型等），
**无需编辑全局 `~/.codex/config.toml`，也无需维护具名 profile 文件**。

- **键**可以是通向 Codex 配置 schema 的点号路径（例如 `model_reasoning_effort`、
  `service_tier`、`features.fast_mode`）。
- **值**会被序列化成 TOML 标量：字符串加引号，布尔和数字裸写。所以
  `model_reasoning_effort: "xhigh"` 变成 `-c model_reasoning_effort="xhigh"`，
  `features.fast_mode: true` 变成 `-c features.fast_mode=true`。
- 覆盖项在默认的 `--yolo` 路径和 `--profile <codexProfile>` 路径上**都**生效，所以不管
  有没有具名 profile 管沙箱/审批，推理强度/快速模式这些开关都可用。
- `codexConfig` 与 `codexProfile` 是**组合**关系。因为 Codex 最后才应用 CLI 的 `-c`
  覆盖，两边都设了的键由 `codexConfig` 胜出。
- 作用域是 per-session：不会往用户的全局 `~/.codex/config.toml` 写任何东西。

示例 —— 一个被固定到高推理强度和快速模式的开发者 agent：

```markdown
---
name: backend-developer
description: Backend developer agent
provider: codex
role: developer
codexConfig:
  model_reasoning_effort: "xhigh"
  service_tier: "fast"
  features.fast_mode: true
---

You implement backend changes from a task spec.
```

这会以 `codex --yolo … -c model_reasoning_effort="xhigh" -c service_tier="fast" -c features.fast_mode=true`
启动 Codex，把推理强度和快速模式设置只作用于那个 agent。

## 工作流

### 1. 交互式单 agent 任务

```bash
museloop launch --agents codex_developer --provider codex
```

在 tmux 窗口里，于 Codex 提示符处输入你的提示词。

要拿到 museloop 的终端 id（对 API 自动化 / MCP 有用），运行：

```bash
echo "$MUSELOOP_TERMINAL_ID"
```

### 2. 通过 HTTP API 自动化 send/get-output

```bash
python3 - <<'PY'
import time

import requests

terminal_id = "<terminal-id>"

requests.post(
    f"http://localhost:9889/terminals/{terminal_id}/input",
    params={"message": "Please review this Python code for security issues"},
).raise_for_status()

# Poll status until completion
while True:
    status = requests.get(f"http://localhost:9889/terminals/{terminal_id}").json()["status"]
    if status in {"completed", "error", "waiting_user_answer"}:
        break
    time.sleep(1)

resp = requests.get(
    f"http://localhost:9889/terminals/{terminal_id}/output",
    params={"mode": "last"},
)
resp.raise_for_status()
print(resp.json()["output"])
PY
```

## 鉴权

### OpenAI API Key 配置

1. **安装 Codex CLI**：
   ```bash
   npm install -g @openai/codex
   ```

2. **完成鉴权**（二选一）：
   ```bash
   # Option 1: Set environment variable
   export OPENAI_API_KEY=your-key-here

   # Option 2: Interactive login
   codex login
   ```

3. **验证安装**：
   ```bash
   codex --version
   ```

## 故障排查

### 常见问题

1. **鉴权失败**：
   ```bash
   # Re-authenticate
   codex logout
   codex login
   # Or set API key directly
   export OPENAI_API_KEY=your-key-here
   ```

2. **超时 / 任务挂起**：
   - 确认 `codex` 在普通 shell 里能正常工作（跑 `codex`，然后退出）
   - attach 到 tmux 会话，检查 Codex 是否在等待输入/审批
   - 检查你的 OpenAI API key 或 ChatGPT 订阅，以及网络连通性

3. **状态检测问题**：
   - 检查终端历史里有没有意料之外的提示
   - 确认 Codex CLI 版本兼容性
   - 复核自定义提示词模式

## 实现说明

- 命令构造由 `CodexProvider._build_codex_command()` 负责，它用相应参数和可选的
  `developer_instructions` 构造启动命令。
- 在启动 Codex 之前会先发一条 `echo ready` 预热命令，避免在全新的 tmux 会话里立刻退出。
- 工作区信任提示在初始化期间由 `CodexProvider._handle_trust_prompt()` 自动接受。
- 状态检测采用取底部 N 行的方式（`IDLE_PROMPT_TAIL_LINES = 5`）来检查最后几行里的空闲
  提示符，因为 `--no-alt-screen` 模式会把历史保留在回滚缓冲里。
- `ASSISTANT_PREFIX_PATTERN` 同时匹配 `assistant:`（标签风格）和 `•`（Codex 项目符号
  风格），用来在用户消息之后检测助手回复。
- `USER_PREFIX_PATTERN` 同时匹配 `You`（标签风格）和 `› text`（Codex 交互提示符），并用
  `[^\S\n]` 避免跨越换行边界。
- `IDLE_PROMPT_STRICT_PATTERN` 只匹配空的提示符行（`› ` 或 `❯ ` 且后面没有文本），用于
  检测提取边界。
- 输出模式 `last` 使用 `CodexProvider.extract_last_message_from_script()`，它提取最后一条
  用户消息与下一个空闲提示符之间的文本。
- 退出 Codex 终端使用 `/exit`（`POST /terminals/{terminal_id}/exit`）。
- **退出检查**：当面板里的命令又变回运行 Codex 之前那个 shell 时，状态为 ERROR，这样收件箱
  就不会把内容打进 shell 里。这次查询大约花 0.1 秒的 tmux 调用，所以「已就绪」的判定
  （IDLE 或 COMPLETED）每次都会读它，其他判定最多每 2 秒读一次
  （`EXIT_CHECK_INTERVAL_S`）。
- **handoff 消息上下文**：`_handoff_impl()` 会在任务消息前面加上 `[museloop Handoff]`
  前缀，好让 worker agent 知道这是一次阻塞式 handoff。否则 Codex agent 会主动尝试用
  `send_message` 通知主管，而这会失败，因为 worker 没有主管的终端 id。这个前缀告诉
  agent 只需输出结果然后结束 —— 编排器会自动捕获回复。
- **TUI 页脚处理**（`--no-alt-screen` 模式）：编辑器和底部 TUI 行与编辑器上方的完成页脚
  是不同的东西。较旧的格式包括 `› [suggestion hint]` + `? for shortcuts` +
  `N% context left`（v0.110 及更早）和 `› [suggestion hint]` + `model · N% left · path`
  （v0.111+，PR #13202）。在 0.169 里编辑器之后是状态行，再之后是快捷键提示；可配置的
  状态行可能不存在。`TUI_FOOTER_PATTERN` 识别已知的底部行，`_compute_tui_footer_cutoff()`
  用它们在 `get_status()` 和 `extract_last_message_from_script()` 里把 TUI 装饰排除在
  用户消息匹配之外。这是一个视觉启发式：模仿完成页脚和后台终端通知的回复文本可能被误判
  成装饰。被截断的通知无法被识别，会让一个已完成的轮次看起来仍是 PROCESSING；变窄或
  被调整大小的视图也可能隐藏掉那些标识行。
- **带边框的空闲编辑器（Codex 0.174.0）**：Codex 可以在空闲输入区周围画水平边框。
  museloop 在以下情况下识别这种布局：
  - 上下边框在去掉周围空白后彼此匹配。
  - 每条边框至少含三个 `─` 字符。
  - 被围起来的那一行含有一个已知的空闲占位符。

  下边框与状态栏之间可以有若干空行。检测也能处理没有工作目录路径的状态行，以及没有可见
  状态栏的带边框编辑器。一个被识别的编辑器本身并不足以判定完成；既有的轮次完成检查
  依然适用。

  当完成页脚位于通知之前时，紧贴编辑器之前的后台终端通知会被排除。在为响应提取定位
  页脚时，末尾的空视口行会被忽略。

  这仍然是一个视觉启发式。转录文本可能模仿出同样的布局。未知占位符、格式错误的边框
  和已键入的草稿都不会被识别为带边框的空闲编辑器。既有的响应归属限制也可能把引用的
  worker 响应一并放进提取出的输出里。

  完成页脚的测试覆盖了一份脱敏的 Codex 0.174.0 抓取和合成的布局变体。这些测试并不
  确立实时的收件箱投递行为。
- **TUI 进度转圈**：处理过程中，Codex 会内联显示 `• [text] (Ns • esc to interrupt)`。
  这个 `•` 会误匹配 `ASSISTANT_PREFIX_PATTERN`，而 TUI 的 `›` 提示会匹配空闲提示符 ——
  于是触发假的 COMPLETED。`TUI_PROGRESS_PATTERN` 会检测这个转圈，在 COMPLETED 检查
  之前就返回 PROCESSING。codex-cli 0.153.x 在转圈动画期间会在 `•` 和 `◦` 之间交替，
  所以该模式两者都接受；以前落在空心字形上的画面会被读作 IDLE。

### 状态值

- `TerminalStatus.IDLE`：已准备好接收输入
- `TerminalStatus.PROCESSING`：正在处理任务
- `TerminalStatus.WAITING_USER_ANSWER`：等待用户输入
- `TerminalStatus.COMPLETED`：任务完成
- `TerminalStatus.ERROR`：出错

## 最佳实践

### 1. Agent 命名

给 Codex agent 起描述性的名字：
- `codex-frontend-dev` —— 前端开发
- `codex-security-reviewer` —— 安全代码评审
- `codex-api-designer` —— API 设计与文档

### 2. 任务拆解

把复杂任务拆成更小、更聚焦的提示词：
```python
# Instead of:
"Build a complete web application"

# Use:
"Design the database schema for user authentication"
"Implement the authentication API endpoints"
"Create the login form component"
"Write tests for the authentication flow"
```

## 端到端测试

E2E 测试套件针对真实 CLI provider 验证 handoff、assign 和 send_message 流程。

### 测试结构

```
test/e2e/
├── conftest.py                        # Shared fixtures (server health, CLI checks, helpers)
├── test_handoff.py                    # Worker lifecycle tests (handoff) — 10 tests (2 per provider)
├── test_assign.py                     # Worker lifecycle tests (assign) — 10 tests (2 per provider)
├── test_send_message.py               # Inbox delivery tests — 5 tests (1 per provider)
└── test_supervisor_orchestration.py   # Supervisor→worker delegation tests — 10 tests (2 per provider)
```

### 前置条件

- 运行中的 museloop server：`uv run museloop-server`
- 已完成鉴权的 CLI 工具：`codex`、`claude`、`kiro-cli`
- 已安装 tmux
- 已安装的 agent profile：`analysis_supervisor`、`data_analyst`、`report_generator`
  ```bash
  museloop install examples/assign/analysis_supervisor.md
  museloop install examples/assign/data_analyst.md
  museloop install examples/assign/report_generator.md
  ```

### 运行 E2E 测试

```bash
# Run all E2E tests (all providers)
uv run pytest -m e2e test/e2e/ -v

# Run for a specific provider
uv run pytest -m e2e test/e2e/ -v -k codex
uv run pytest -m e2e test/e2e/ -v -k claude_code
uv run pytest -m e2e test/e2e/ -v -k kiro_cli

# Run a specific test type
uv run pytest -m e2e test/e2e/test_handoff.py -v
uv run pytest -m e2e test/e2e/test_assign.py -v
uv run pytest -m e2e test/e2e/test_send_message.py -v
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py -v -o "addopts="
```

E2E 测试通过 `pyproject.toml` 里 `-m 'not e2e'` 的 addopts 从默认的 `pytest` 运行中排除。

## 示例

`examples/` 目录里有一个分步骤的演示：
- `examples/codex-basic/` —— Codex 基本用法（含三个 agent profile）
- `examples/assign/` —— 带数据分析师和报告生成器的 Assign（异步并行）工作流

## 贡献

要参与 Codex provider 的开发：

1. Fork 仓库
2. 创建一个特性分支
3. 为新功能添加测试
4. 更新文档
5. 提交 pull request

## 支持

有问题和疑问：
- GitHub Issues：[museloop](https://github.com/musey168/museloop/issues)
- 文档：[Codex CLI Provider 文档](https://github.com/musey168/museloop/blob/main/docs/codex-cli.md)
