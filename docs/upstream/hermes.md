# Hermes provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 可以把 Hermes Agent 作为内置 provider 启动。默认情况下启动的是主 `hermes` 命令。museloop 的 agent profile 可以选择设置 `hermesProfile`，让该 agent 通过指定的 Hermes profile 包装器运行。

## 前置条件

- Hermes Agent 已安装并完成鉴权。
- Hermes Agent 在 `PATH` 中。
- 若要在 Hermes 内部使用 museloop 的多 agent 编排，需要在所选的 Hermes profile 中配置 museloop MCP server。museloop 不会改写 Hermes 的 `config.yaml`，也不会自动注入 `mcpServers`。
- 可选：若希望该 museloop profile 使用非默认的 Hermes profile，则需要一个在 `PATH` 中的 Hermes profile 包装器：

```bash
hermes profile alias test-worker
which test-worker
```

## museloop 智能体 profile

创建一个选择 Hermes provider 的 museloop agent profile：

```yaml
---
name: hermes_default
description: Developer backed by the default Hermes profile
provider: hermes
role: developer
---

You are a helpful developer agent.
```

若要使用指定的 Hermes profile 包装器，加上 `hermesProfile`：

```yaml
---
name: hermes_developer
description: Developer backed by a Hermes worker profile
provider: hermes
hermesProfile: test-worker
role: developer
---

You are a helpful developer agent.
```

`hermesProfile` 是 museloop 启动时执行的 shell 命令，用来替代 `hermes`。在上面的例子中，它是 `hermes profile alias test-worker` 创建的 profile 别名。

这个字段要与 `codexProfile` 分开。Codex profile 指定的是一个 `$CODEX_HOME/<name>.config.toml` 文件（默认是 `~/.codex/<name>.config.toml`），并以 `codex --profile <name>` 的形式传入。Hermes 的 profile 别名是可执行的包装命令，因此 museloop 会直接以 `<alias> chat ...` 的形式启动该别名。使用 Hermes 专属字段，可以把这种命令包装器的行为明确表达出来。

## 启动

```bash
museloop launch --agents hermes_developer --auto-approve
museloop launch --agents hermes_developer --yolo
```

不设置 `hermesProfile` 时，museloop 用以下命令启动 Hermes：

```bash
hermes chat --yolo --accept-hooks --source museloop
```

设置 `hermesProfile: test-worker` 时，museloop 用以下命令启动 Hermes：

```bash
test-worker chat --yolo --accept-hooks --source museloop
```

如果 museloop 的 agent profile 设置了 `model`，museloop 会追加 `--model <value>`。

## MCP 配置

Hermes 从所选 Hermes profile 的配置中读取 MCP server。museloop 启动 Hermes 时会设置好正确的 `MUSELOOP_TERMINAL_ID` 环境变量，但不会修改 Hermes 的 profile 文件，也不会创建临时叠加配置。

由于 museloop 不为 Hermes 写入任何 MCP 配置，已安装的 [agent plugin](agent-plugins.md) 所声明的 MCP server **不会**下发给 Hermes；`museloop install --provider hermes` 会逐条报告未能下发的那些（`mcp.provider_unsupported`）。agent plugin 的 *skills* 则正常下发。若要让 Hermes agent 用上某个 agent plugin 的 MCP server，请按下面的方式手工把它加到 Hermes profile 中。

若要让 Hermes 主管调用 `assign`、`handoff`、`send_message` 等 museloop 编排工具，把 `museloop-mcp-server` 加到 `hermesProfile` 所用的 Hermes profile 中：

```yaml
mcp_servers:
  museloop-mcp-server:
    enabled: true
    command: museloop-mcp-server
    env:
      MUSELOOP_TERMINAL_ID: ${MUSELOOP_TERMINAL_ID}
```

如果 Hermes 的 `PATH` 中没有 `museloop-mcp-server`，就用绝对路径：

```yaml
mcp_servers:
  museloop-mcp-server:
    enabled: true
    command: /absolute/path/to/museloop-mcp-server
    env:
      MUSELOOP_TERMINAL_ID: ${MUSELOOP_TERMINAL_ID}
```

请在 `hermesProfile` 所选中的 Hermes profile 里做这件事（例如使用 `test-worker` 别名时的 `~/.hermes/profiles/test-worker/config.yaml`）。`MUSELOOP_TERMINAL_ID` 这一环境变量项是必需的，这样每个由 Hermes 启动的 MCP server 在调用 `send_message`、`assign` 或 `handoff` 时，才能识别出自己所属的 museloop terminal。

## 提示符检测

Hermes 的主题可以自定义可见提示符、提示符符号和助手分隔线。因此该 provider 避免硬编码具体的提示符字符串。默认策略优先使用稳定的状态栏信号，而不是提示符符号：

- 空闲：连续两次轮询之间，状态栏的空闲计时器 `⏲ <duration>` 没有变化
- 处理中：诸如 `msg=interrupt`、`/queue`、`/bg`、`Ctrl+C cancel`、`musing...`、`Initializing agent` 之类的提示符占位符/状态文本，或处于活动状态的计时提示
- 回复提取：优先使用助手分隔线；没有分隔线时，取最后一条用户消息之后的最后一个非状态内容块

如果你的 Hermes profile 使用了差异很大的主题，可以覆盖这些匹配模式：

```bash
export MUSELOOP_HERMES_IDLE_PROMPT_REGEX='^my-worker > $'
export MUSELOOP_HERMES_PROCESSING_REGEX='working|thinking|interrupt'
export MUSELOOP_HERMES_ASSISTANT_HEADER_REGEX='^--- assistant ---$'
export MUSELOOP_HERMES_USER_PREFIX_REGEX='^User: '
```

## 交互式提示符应答

Hermes 目前是仓库内唯一会上报 `WAITING_USER_ANSWER`、并对结构化审批提示和澄清选项选择器使用按键导航的 provider。主管可以用 `answer_user_prompt(terminal_id, answer)` 应答这些提示符。

对于澄清选项选择器，数字应答通过 `Down`/`Enter` 键选中对应选项。自由文本应答会先导航到 `Other` 选项，再提交文本输入。其他 provider 可能会在终端输出中显示提示符，但目前并未暴露同样的结构化 `WAITING_USER_ANSWER` 行为。当 museloop 把该行为加到另一个 provider 上时，应同步更新本文档，写明该 provider 的提示符契约。

`answer_user_prompt` 会绑定到调用者在 assign/handoff 树中的位置。由 `MUSELOOP_TERMINAL_ID` 标识的 terminal 可以应答自己的提示符，或应答它通过 `assign`、`handoff` 创建出来的 terminal 上的提示符；其他任何目标都会在应答发出之前被拒绝。没有 `MUSELOOP_TERMINAL_ID` 的外部 MCP 客户端（即操作者自己的 shell）不受绑定约束。同一条规则也适用于 `delete_terminal`（无论是本地调用还是作用于 `target_host` 节点——后者通过它记录的回调 id 识别创建者），以及带显式 `receiver_id` 的 `send_message`——后者也可以指向调用者自己的创建者，或者在 profile 授予 `discovery` 权限时指向 `list_siblings` 返回的同级 terminal。该检查在 MCP server 中、紧邻 agent 处执行；HTTP API 仍然只按 scope 授权，因此 profile 作者仍应只把该 MCP server 暴露给被信任可以协调会话的 agent。

## 工具限制

Hermes 目前没有暴露等价于 Claude Code `--disallowedTools` 或 Copilot `--deny-tool` 的 museloop 原生硬拒绝开关。museloop 会在 `--yolo` 模式下启动所配置的 Hermes 命令，用于无人值守的编排。当需要更严格的 worker 时，请在所选 Hermes profile 内部限制工具。

## 备注

- Hermes 没有用于工具限制的 museloop 原生硬拒绝开关。请把严格的工具策略保留在所选的 Hermes profile 内部。
- 运行时 skills 和 MCP server 必须在所选的 Hermes profile 中配置。museloop 刻意不去修改 Hermes 的 profile 配置，好让 Hermes 的会话历史始终挂在用户自己选定的 profile 上。
