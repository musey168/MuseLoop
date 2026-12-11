---
sidebar_position: 1
---

# 使用 Claude Code 构建

本指南介绍如何以 Claude Code 作为 AI 智能体 provider 使用 museloop，包括权限模式、即时收件箱投递和原生智能体路由这些特性。

## 前置条件

1. **已安装 Claude Code CLI**：
   ```bash
   npm install -g @anthropic-ai/claude-code
   ```
2. **身份验证** —— 既可以交互式登录 Claude Code，也可以在环境里设一个
   API key。museloop 自己不处理认证；它完全交给 Claude Code CLI，所以
   能用 `claude` 的方式在这里都能用：
   ```bash
   export ANTHROPIC_API_KEY=your-key-here   # 或使用订阅登录
   ```
3. **已安装 museloop**，且 `museloop-server` 正在运行。

## 启动 Claude Code 会话

```bash
# 启动服务
museloop-server

# 以 Claude Code 作为 provider 启动
museloop launch --agents code_supervisor --provider claude_code
```

或者在 profile 中固定 provider：

```markdown
---
name: my_supervisor
description: Claude Code Supervisor
provider: claude_code
role: supervisor
---

You orchestrate developer and reviewer agents.
```

## 权限模式

默认情况下，museloop 会用 `--dangerously-skip-permissions` 启动所有 Claude Code 智能体（supervisor 和 worker 都是），这样它们不会卡在权限提示上。museloop 在 `museloop launch`（或 `--yolo`）时已经确认过工作区访问权限，所以对每个派生出来的智能体再问一遍是多余的。

要更细地控制，在 profile 中设置 `permissionMode`：

```markdown
---
name: careful_reviewer
description: Reviewer with auto permission mode
provider: claude_code
permissionMode: auto
---

You review code for quality. You cannot make edits without approval.
```

| 模式 | 行为 |
|------|----------|
| `default` | Claude Code 的常规权限提示 |
| `acceptEdits` | 自动接受文件编辑，命令仍需询问 |
| `plan` | 只读，不执行工具 |
| `auto` | 由 Claude 内置的权限分类器判断 |
| `bypassPermissions` | 跳过所有提示（等同于 `--dangerously-skip-permissions`） |

就启动参数而言，`permissionMode` 的优先级高于 `--yolo` —— 智能体收到的是
`--permission-mode <mode>`，而不是 `--dangerously-skip-permissions`。注意
`--yolo` 会另外把 `allowedTools` 设为 `*`，从而压掉工具限制那一遍处理，
所以两者同时使用，既得到你选定的权限模式，**也**得到不受限制的工具访问。

## 即时收件箱投递

Claude Code 的 Ink TUI 即使在智能体处理中也会缓冲粘贴进去的输入。museloop 可以利用这一点立即投递排队中的收件箱消息，省掉轮次之间的延迟。

```bash
export MUSELOOP_EAGER_INBOX_DELIVERY=true
museloop-server
```

开启即时投递后，消息会在 PROCESSING 阶段投递到 Claude Code 终端，智能体一结束当前轮次就能立刻取到。WAITING_USER_ANSWER 除外：Claude Code 的 Ink Select 控件会把粘贴内容当成对话框的答案（issue #896），所以消息会压到对话框关闭再投。

## 原生智能体路由

如果你已经在 Claude Code 的原生仓库（`~/.claude/agents/`）里定义了智能体，可以直接从 museloop profile 引用它们，不必重复一份配置：

```markdown
---
name: my-wrapper
description: Thin wrapper for native Claude Code agent
provider: claude_code
native_agent: my-native-agent
---
```

设置了 `native_agent` 后，museloop 会把 `--agent <name>` 传给 Claude Code，并跳过系统提示词 / MCP 配置的拆分。所有配置（模型、MCP server、hook、工具）都由 Claude Code 从它的原生智能体定义中处理。

如果某个智能体名找不到对应的 museloop profile，provider 还会回退去查原生仓库。

## Profile 集成细节

以 museloop 智能体 profile 启动时，Claude Code provider 会：

1. 加载 profile，把 markdown 正文提取为系统提示词。
2. 写入临时文件，并通过 `--append-system-prompt-file` 传入。
3. 通过 `--mcp-config` JSON（配合 `--strict-mcp-config`）注入 profile 中定义的任何 `mcpServers`。
4. 把 `allowedTools` 映射为 Claude Code 原生的 `--disallowedTools` 参数，以限制工具访问。

## 与 Claude Code Sub-Agent 组合

Claude Code 原生的 [sub-agent](https://docs.claude.com/en/docs/claude-code/sub-agents) 特性在 museloop 里照样可用。一个运行 Claude Code 的 museloop worker 可以在内部为特定任务派生自己的 sub-agent。这给你两层委派：

- **museloop 层** —— supervisor 委派给隔离终端里的 worker（跨 provider、完整的会话隔离）
- **Claude Code 层** —— 在单个 worker 内，Claude Code 派生轻量的 sub-agent（同一进程、共享上下文）

## 故障排查

| 问题 | 解决方案 |
|-------|----------|
| 信任对话框挡住 worker 启动 | 确认 `--dangerously-skip-permissions` 已传入（默认行为）。在 Web 界面里看这个终端的输出。 |
| 状态卡在 PROCESSING | 更新 Claude Code CLI（`npm update -g @anthropic-ai/claude-code`）。较新的版本可能用不同的 spinner 格式。 |
| 认证失败 | 单独运行 `claude` 登录，或导出 `ANTHROPIC_API_KEY`。 |
| 状态卡在 ERROR | 在 Web 界面里打开这个终端，直接看终端输出。 |
