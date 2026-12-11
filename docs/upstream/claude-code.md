# Claude Code provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概览

Claude Code provider 让 museloop 能通过你的 Anthropic API key 或 Claude 订阅与
**Claude Code**（Anthropic 的 CLI）协同工作，从而让你编排多个基于 Claude 的智能体。

## 快速开始

### 前置条件

1. **Anthropic API Key** 或 **Claude 订阅**：Claude Code 的鉴权方式
2. **Claude Code CLI**：安装该命令行工具
3. **tmux**：终端管理所需

```bash
# Install Claude Code CLI
npm install -g @anthropic-ai/claude-code

# Authenticate
claude setup-token
```

### 在 museloop 中使用 Claude Code provider

```bash
# Start the museloop server
museloop-server

# Launch a Claude Code-backed session
museloop launch --agents developer --provider claude_code
```

通过 HTTP API：

```bash
curl -X POST "http://localhost:9889/sessions?provider=claude_code&agent_profile=developer"
```

## 功能

### 状态检测

Claude Code provider 通过分析输出模式来判断终端状态：

- **IDLE**：终端显示 `>` 或 `❯` 提示符，可以接受输入
- **PROCESSING**：可见加载动画字符（`✶`、`✢`、`✽`、`✻`、`·`、`✳`）加省略号和状态文本
- **WAITING_USER_ANSWER**：Claude 显示带编号的选项，并有 `❯` 光标
- **COMPLETED**：出现响应标记 `⏺` + 可见的空闲提示符
- **ERROR**：没有可识别的输出状态

状态检测按优先级顺序匹配模式：PROCESSING → WAITING_USER_ANSWER → COMPLETED → IDLE → ERROR。

### 消息提取

该 provider 通过查找 `⏺` 响应标记来提取最后一条助手回复：

1. 找出输出中所有 `⏺` 标记
2. 取最后一个（最终回复）
3. 提取到下一个 `>` 提示符或分隔线（`────────`）为止的文本
4. 从结果中去掉 ANSI 代码

### 权限绕过

默认情况下，museloop 用 `--dangerously-skip-permissions` 启动 Claude Code，以绕过：
- **工作区信任对话框**：新目录出现时弹出的「Yes, I trust this folder」提示
- **工具权限提示**：文件编辑、命令执行等操作的批准对话框

这是安全的，因为 museloop 已经在 `museloop launch`（「Do you trust all the actions in
this folder?」）期间或通过 `--yolo` 标志确认过工作区信任。没有这个标志，通过
handoff/assign 派生出来的 worker 智能体会卡在信任对话框上，而且没有交互式接受的办法。

profile 可以通过设置 `permissionMode` 字段来选择更严格的行为，此时 provider 会传
`--permission-mode <值>` 而不是 `--dangerously-skip-permissions`。参见下面的
[权限模式覆盖](#权限模式覆盖)。`permissionMode` 的优先级高于 `--yolo`；
一旦设置，provider 无论是否处于 yolo 模式都始终使用 `--permission-mode <值>`。
以 root/sudo 运行时，即使在 yolo 模式下也会省略 `--dangerously-skip-permissions`，
因为 Claude Code 在 root 下拒绝接受它。

还有一个兜底的 `_handle_trust_prompt()` 方法会监视信任对话框并发送回车接受它，
以防该标志没覆盖到所有场景。

## 配置

### 与智能体 profile 的集成

以智能体 profile 启动时（例如 `--agents code_supervisor`），museloop 会：

1. 从智能体存储中加载该 profile
2. 从 Markdown 内容中提取系统提示词
3. 通过 `--append-system-prompt` 传入（换行转义成 `\n` 以兼容 tmux）
4. 如果 profile 定义了 `mcpServers`，则通过 `--mcp-config` JSON 注入 MCP server

### 启动命令

provider 通过 `_build_claude_command()` 构建命令：

```
claude --dangerously-skip-permissions [--append-system-prompt "..."] [--mcp-config "..."]
claude --permission-mode auto [--append-system-prompt "..."] [--mcp-config "..."]
```

### 权限模式覆盖

智能体 profile 上的 `permissionMode` 字段让你能把默认的 `--dangerously-skip-permissions`
绕过换成更严格的 Claude Code 权限档位。

可选值：`default`、`acceptEdits`、`plan`、`auto`、`bypassPermissions`。每一档具体做什么，
参见 [Claude Code 权限模式参考](https://code.claude.com/docs/en/permission-modes)。

设置后，provider 会传 `--permission-mode <值>` 而不是 `--dangerously-skip-permissions`。
`permissionMode` 的优先级高于 `--yolo`；字段一旦设置，provider 始终使用
`--permission-mode <值>`，即使在 yolo 模式下也是如此。

示例 —— 一个跑在 `auto` 权限分类器下、而不是无条件绕过的审查者：

```markdown
---
name: reviewer
description: Code Reviewer
provider: claude_code
role: reviewer
permissionMode: auto
---

You review code for quality and correctness.
```

### 工具限制

museloop 会把智能体的 `allowedTools` 转成 `--disallowedTools` 标志。完整映射见
[工具限制](tool-restrictions.md#工具限制是如何生效的实现细节)。

Claude Code 还有自己的一批工具，用于给其他智能体发消息、启动 subagent 工作流、
安排稍后执行的提示词以及切换进 git worktree：`SendMessage`、`ListAgents`、`SendFile`、
`FetchInboxMessage`、`Workflow`、`CronCreate`、`CronDelete`、`CronList`、`ScheduleWakeup`、
`RemoteTrigger`、`EnterWorktree`、`ExitWorktree`、`TeamCreate` 和 `TeamDelete`。
它们都不经过 museloop。所以 museloop 会把它们全部从每个授权不是 `"*"` 的
Claude Code 智能体上移除，`developer` 默认配置也包含在内。

原因是现实层面的。曾有一个 Claude Code 助手用 Claude Code 自己的 `SendMessage`
而不是 museloop 的 `send_message` 作了答复。那条答复哪儿也没去，它的主管等了个空。
museloop 自己的 MCP 工具（包括 `send_message`）不受影响。参见
[museloop 始终移除的 Claude Code 内置工具](tool-restrictions.md#museloop-总是移除的-claude-code-内置工具)。

## 主动收件箱投递

Claude Code 的 Ink TUI 即使在智能体处理中也会缓冲粘贴的输入。museloop 利用这一点，
在 PROCESSING 期间投递排队的收件箱消息，消除轮次之间的延迟。用
`MUSELOOP_EAGER_INBOX_DELIVERY=true` 启用。WAITING_USER_ANSWER 被排除在外：
Claude Code 的 Ink Select 组件会把粘贴内容当成对话框的答案吃掉（issue #896），
所以消息会一直压到对话框关闭才送出。

完整的架构、双开关门控以及如何为其他 provider 启用，见
[收件箱投递](inbox-delivery.md)。

## 原生智能体路由

当 museloop profile 指定了 `native_agent` 字段时，provider 会把 `--agent <名称>`
直接传给 Claude Code 的原生智能体存储（`~/.claude/agents/`）。这是一种薄包装模式，
所有配置（MCP server、钩子、工具、模型）都由 Claude Code 负责。

如果给定智能体名找不到对应的 museloop profile，provider 也会回退到 `--agent <名称>`，
假定它存在于原生存储中。

```markdown
---
name: my-wrapper
description: Thin wrapper for a native Claude Code agent
provider: claude_code
native_agent: my-native-agent
---
```

## museloop 如何知道 Claude Code 已经启动

museloop 把 `claude` 命令敲进新窗格，回答它已知的启动对话框
（绕过权限、工作区信任、Bedrock 模型升级提示），然后等待智能体就绪。
每次等待都由 `provider_init_timeout` 封顶（默认 60 秒）。

- **全新启动**：屏幕上出现 `Claude Code v…` 横幅就算就绪。
- **恢复的会话**（`museloop launch --resume-session-id`）：屏幕上出现空输入框就算就绪。
  Claude Code 会把恢复的会话全屏显示，没有回滚历史，所以长会话之后横幅就不再在屏幕上了。
  在有人意识到这一点之前，每次恢复启动都要先等满整个 `provider_init_timeout`。
- **等待超时时仍在工作的主管**——如果它的状态是 processing **并且**有证据表明
  真正的工作已经开始，仍然算作已启动：museloop 在本次启动中早些时候见过它就绪，
  并且你此后在它里面输入过东西；或者它已经发起过一次被服务器记录的 museloop 调用
  （一次 `assign`、一次 `handoff` 或一次 `create_ephemeral_agent`）。Claude Code 也
  必须仍在该窗格里运行，而不是窗格已经退回 shell。museloop 会记一条警告并结束本次
  启动。不会延长截止时间。没有这些证据，启动照旧失败。

如果启动确实失败，它已经启动的智能体会被保留。参见
[启动过程中失败时](terminal-lifecycle.md#启动过程中失败时)。

## 实现说明

- **提示词模式**：`IDLE_PROMPT_PATTERN` 同时匹配旧的 `>` 和新的 `❯` 提示符样式，
  包括不换行空格（`\xa0`）
- **ANSI 处理**：所有模式匹配都先用 `ANSI_CODE_PATTERN` 去掉 ANSI 代码
- **处理中检测**：`PROCESSING_PATTERN` 同时匹配旧格式
  （`✽ Cooking… (esc to interrupt)`）和新版 Claude Code 2.x 格式
  （`✽ Cooking… (6s · ↓ 174 tokens · thinking)`）
- **信任提示排除**：`TRUST_PROMPT_PATTERN`（"Yes, I trust this folder"）被排除在
  WAITING_USER_ANSWER 检测之外，以避免初始化期间的误判
- **Shell 转义**：用 `shlex.join()` 安全地构造命令，支持多行提示词
- **退出命令**：通过 `POST /terminals/{terminal_id}/exit` 发送 `/exit`

### 状态取值

- `TerminalStatus.IDLE`：可以接受输入
- `TerminalStatus.PROCESSING`：正在处理任务
- `TerminalStatus.WAITING_USER_ANSWER`：等待用户输入
- `TerminalStatus.COMPLETED`：任务结束
- `TerminalStatus.ERROR`：发生错误

## 端到端测试

E2E 测试套件验证 Claude Code 的 handoff、assign 和 send_message 流程。

### 运行 Claude Code E2E 测试

```bash
# Start museloop server
uv run museloop-server

# Run all Claude Code E2E tests
uv run pytest -m e2e test/e2e/ -v -k claude_code

# Run specific test types
uv run pytest -m e2e test/e2e/test_handoff.py -v -k claude_code
uv run pytest -m e2e test/e2e/test_assign.py -v -k claude_code
uv run pytest -m e2e test/e2e/test_send_message.py -v -k claude_code
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py -v -k ClaudeCode -o "addopts="
```

## 故障排查

### 常见问题

1. **信任对话框卡住**：
   - Claude Code 启动时应该自动带上 `--dangerously-skip-permissions`
   - 如果信任对话框仍然出现，检查 provider 代码里有没有带上这个标志

2. **处理中检测失败**：
   - 确认 Claude Code CLI 版本（`claude --version`）
   - 较新的版本可能用了不同的加载动画格式——检查 `PROCESSING_PATTERN`

3. **鉴权问题**：
   ```bash
   claude setup-token
   # Or set ANTHROPIC_API_KEY environment variable
   ```

4. **状态卡在 ERROR**：
   - attach 到 tmux 会话并查看终端输出
   - 先确认 Claude Code 在普通终端里能正常启动

5. **某个智能体的答复一直没到，而且它的窗格显示
   `Not sent — no agent named '<id>' is reachable`**：
   - 该智能体用了 Claude Code 自己的 `SendMessage`，而不是 museloop 的 `send_message`
   - museloop 在启动时就用[始终移除列表](tool-restrictions.md#museloop-总是移除的-claude-code-内置工具)
     砍掉了那个工具；请在这样的构建上重新启动该智能体

### 智能体插件的 MCP 工作目录

它的 MCP 配置格式没有工作目录键（已对照厂商自己的 MCP 文档核实，2026-09-16），
所以 museloop 通过 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"'` 启动 server，
以此带上智能体插件声明的 `cwd`。`exec` 替换掉 shell，环境变量原样透传，
参数边界也保住了，因为每个参数仍是独立的 argv 元素。在没有 `/bin/sh` 的主机上，
这类 server 会被跳过并记 `mcp.cwd_unsupported`，而不是在错误的目录里启动。
完整的逐 provider 表格见 [智能体插件](agent-plugins.md)。
