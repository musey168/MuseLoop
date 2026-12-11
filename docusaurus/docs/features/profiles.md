---
sidebar_position: 3
---

# Profile

智能体 profile 是**带 YAML frontmatter 的 Markdown 文件**，用来定义智能体的身份、行为、工具权限与 provider 配置。Markdown 正文会成为智能体的系统提示词。

## Profile 格式

```markdown
---
name: developer
description: Developer Agent in a multi-agent system
role: developer
provider: claude_code
allowedTools:
  - "@builtin"
  - "fs_*"
  - "execute_bash"
  - "@museloop-mcp-server"
mcpServers:
  museloop-mcp-server:
    type: stdio
    command: museloop-mcp-server
    args: []
---

# Developer Agent

## Role and Identity
You are the Developer Agent. Write high-quality, maintainable code.

## Core Responsibilities
- Implement software solutions based on specifications
- Write clean, efficient, and well-documented code
- Create unit tests for your implementations
```

## 必填字段

| 字段 | 类型 | 说明 |
|-------|------|-------------|
| `name` | string | 智能体的唯一标识 |
| `description` | string | 智能体用途的简要说明 |

## 可选字段

| 字段 | 类型 | 作用范围 | 说明 |
|-------|------|-------|-------------|
| `role` | string | 全部 | `"supervisor"`、`"developer"`、`"reviewer"`、`"workflow_scout"` 或自定义角色 |
| `provider` | string | 全部 | 运行该智能体所用的 provider（例如 `"claude_code"`、`"kiro_cli"`） |
| `allowedTools` | array | 全部 | museloop 工具词表白名单；覆盖角色默认值 |
| `skills` | array | 全部 | 限制注入的 skill 目录（fnmatch 通配）；省略则注入完整目录 |
| `mcpServers` | object | 全部 | 为附加工具准备的 MCP server 配置 |
| `tools` | array | 全部 | 允许使用的工具列表；`["*"]` 表示全部 |
| `model` | string | 全部 | 使用的 AI 模型 |
| `permissionMode` | string | Claude Code | `"default"`、`"acceptEdits"`、`"plan"`、`"auto"`、`"bypassPermissions"` |
| `native_agent` | string | Claude Code | 原生 Claude Code 智能体的名字（thin-wrapper 模式） |
| `codexProfile` | string | Codex | 指向 `$CODEX_HOME/<name>.config.toml` 文件（不是 `config.toml` 里的 `[profiles.<name>]` 表，codex 会拒绝后者） |
| `codexConfig` | object | Codex | 以 `-c key=value` 传入的内联配置覆盖 |
| `hermesProfile` | string | Hermes | Hermes profile 包装命令 |

## 内置 Profile

museloop 在 agent store 里带了若干内置 profile：

```bash
# 列出可用 profile（内置 + 已安装）
museloop profile list
```

常见内置项：`code_supervisor`、`developer`、`reviewer`、`memory_manager`、`retrospector`、`workflow_scout`。

## 安装 Profile

```bash
# 按名称安装内置 profile
museloop install code_supervisor
museloop install developer
museloop install reviewer

# 从本地文件安装
museloop install ./my-custom-agent.md

# 从 URL 安装
museloop install https://example.com/agents/custom-agent.md
```

## Profile 管理命令

```bash
# 列出所有已安装的 profile
museloop profile list

# 查看某个 profile 的 frontmatter 与详细信息
museloop profile show developer

# 校验 schema 并检查是否有废弃项
museloop profile validate developer

# 列出脚手架模板
museloop profile templates

# 从模板生成 profile
museloop profile create -t aws/stepfunction -c config.json

# 移除已安装的 profile
museloop profile remove my-custom-agent
```

## Profile 查找

museloop 按下列顺序扫描目录查找 profile（先命中的优先）：

1. **本地 agent store** —— `~/.museloop/agent-store/`
2. **provider 专属目录** —— 在 `settings.json` 的 `agents.dirs` 下配置
3. **额外的自定义目录** —— 设置里的 `agents.extra_dirs`
4. **内置 store** —— 随 museloop 包一起提供

配置额外的扫描目录：

```bash
museloop config set agents.extra_dirs '["/path/to/my/agents"]'
```

## 工具限制

`role` 与 `allowedTools` 字段控制智能体能访问哪些 museloop 工具。各角色的默认值：

- **supervisor** —— `@museloop-mcp-server`、`fs_read`、`fs_list`
- **developer** —— `@builtin`、`fs_*`、`execute_bash`、`web_fetch`、`@museloop-mcp-server`
- **reviewer** —— `@builtin`、`fs_read`、`fs_list`、`@museloop-mcp-server`

设置 `allowedTools` 后总是覆盖角色默认值。`--yolo` 标志绕过所有限制。

## 示例：跨 provider 的 supervisor

```markdown
---
name: orchestrator
description: Cross-provider task orchestrator
role: supervisor
provider: kiro_cli
skills:
  - "museloop-supervisor-*"
allowedTools:
  - "handoff"
  - "assign"
  - "send_message"
  - "delete_terminal"
  - "memory_store"
  - "memory_recall"
  - "load_skill"
---

# Orchestrator

You are the supervisor agent. Delegate implementation to `developer` (runs on
Claude Code) and reviews to `reviewer` (runs on Codex). Collect results and
synthesize a final summary.
```
