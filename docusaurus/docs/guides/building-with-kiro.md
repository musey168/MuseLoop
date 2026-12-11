---
sidebar_position: 2
---

# 使用 Kiro CLI 构建

本指南介绍如何以 Kiro CLI（默认 provider）使用 museloop。Kiro CLI 是一个 AI 编程助手，通过带可自定义 profile 的智能体对话来工作。

## 前置条件

1. **AWS 凭证** —— Kiro CLI 通过 AWS 认证：
   ```bash
   aws configure
   # 或使用 SSO、IAM Identity Center、环境变量等
   ```
2. **已安装 Kiro CLI** —— 按 [kiro.dev](https://kiro.dev) 上的官方安装说明操作：
   ```bash
   kiro-cli --version
   ```
3. **已安装 museloop**，且 `museloop-server` 正在运行。

## 启动 Kiro CLI 会话

Kiro CLI 是默认 provider，所以不需要 `--provider` 参数：

```bash
# 启动服务
museloop-server

# 启动（kiro_cli 是默认值）
museloop launch --agents code_supervisor
```

显式指定 provider：

```bash
museloop launch --agents code_supervisor --provider kiro_cli
```

:::note
Kiro CLI **必须**有智能体 profile —— 没有 profile 就无法启动。始终使用 `--agents <profile>`。
:::

museloop 总是给 Kiro CLI 传 `--trust-all-tools`，这样智能体不会卡在工具权限提示上。museloop 从不传 `--legacy-ui`：它无法与 museloop 选定的引擎组合，而且单用会把 Kiro 降到一个不提供任何 MCP 工具的引擎。在 v2 引擎上，如果 kiro-cli 启动时弹出一次性的 `--trust-all-tools` 同意对话框，museloop 只在该会话里接受它。在 v3 上，museloop 不应答任何对话框，而是拒绝启动。

:::note[Kiro v3（预览）]
`museloop launch ... --engine v3` 运行 Kiro 的 v3 引擎。它需要显式开启，仍在预览阶段：museloop 在任何任务被敲进去之前检查智能体的上限，并拒绝它没有验证过的 kiro-cli 版本。Kiro 也能运行临时 helper，仅限 v3。参见 [Kiro v3（预览）](https://github.com/musey168/museloop/blob/main/docs/kiro-cli.md#kiro-v3-preview) 和 [v3 上的临时 helper](https://github.com/musey168/museloop/blob/main/docs/kiro-cli.md#ephemeral-helpers-on-v3)。
:::

## 双 UI 模式

Kiro CLI 支持两种 UI 模式，museloop 会自动检测当前是哪一种：

### 新 TUI（默认）

最新的 Kiro CLI 使用带这些元素的丰富终端 UI：
- 顶栏中显示智能体名称与模型
- `ask a question, or describe a task` 空闲提示符
- `Credits:` 完成标记
- 进度指示与 credits 统计

### 旧 UI

较旧版本或带 `--legacy-ui` 参数时显示：
- `[profile_name] >` 提示格式
- 绿色箭头（`>`）响应标记
- ANSI 彩色输出

museloop 的状态检测与消息提取在两种模式下都能正常工作。provider 先尝试旧版提取；如果找不到绿色箭头，就回退到 TUI 提取。

## Profile 要求

与 Claude Code（可以不带 profile 运行）不同，Kiro CLI 始终需要 profile。museloop 把 profile 名称传给 Kiro CLI 的 `--agent` 参数，它会解析到 `~/.kiro/agents/` 下的一个文件。

当你 `museloop install developer` 时，museloop 会把智能体 profile 转换成 Kiro 的原生 JSON 格式，并把 `.json` 文件放到配置的 Kiro agents 目录（默认 `~/.kiro/agents/`）。JSON 中包含系统提示词、模型、MCP server 和 skill 资源。

## 自定义智能体目录

更改 Kiro CLI 智能体 profile 的存放位置：

```bash
# 通过 settings.json
museloop config set agents.dirs.kiro_cli /path/to/my/agents

# 通过环境变量
export MUSELOOP_AGENTS_DIR=/path/to/my/agents
```

在 v3 引擎上，Kiro 只从 `~/.kiro/agents` 加载智能体，所以把 `MUSELOOP_AGENTS_DIR` 指向别处的 v3 启动会被拒绝（`kiro_v3_agents_dir_unsupported`）。v3 智能体请用默认目录。

## Skill 投递

museloop 的 skill 通过在智能体 JSON 中注册的原生 `skill://` 资源投递给 Kiro CLI。当你 `museloop install` 一个 profile 时，指向 `~/.aws/museloop/skills/` 的 skill URI 会被嵌进智能体配置。Kiro CLI 自动从这些 URI 加载 skill 元数据；完整的 skill 内容在运行时由智能体按需通过 `load_skill` MCP 工具获取。

## Kiro 上的跨 provider supervisor

一个常见做法：用 Kiro CLI 作 supervisor（利用它的 AWS 集成），把实现任务委派给 Claude Code 或 Codex worker：

```markdown
---
name: aws_supervisor
description: AWS-aware orchestrator
provider: kiro_cli
role: supervisor
---

You are a supervisor agent with AWS expertise. Delegate coding tasks to the
`developer` agent (runs on Claude Code) and review tasks to `reviewer`.
```

## 状态检测

Kiro CLI provider 会检测这些终端状态：

| 状态 | 指示 |
|--------|-----------|
| IDLE | 可见智能体提示符（`ask a question, or describe a task` 或 `[profile] >`） |
| PROCESSING | 找不到空闲提示符（智能体正在生成） |
| COMPLETED | 存在响应标记，且其后跟着空闲提示符 |
| WAITING_USER_ANSWER | 权限提示（`Allow this action? [y/n/t]:`） |
| ERROR | 已知的错误指示（例如 “Kiro is having trouble responding”） |

## 故障排查

| 问题 | 解决方案 |
|-------|----------|
| “No agent profile” 错误 | Kiro CLI 需要 profile。确认你用了 `--agents <name>`，且 profile 已装到 `~/.kiro/agents/`。 |
| AWS 认证失败 | 验证凭证：`aws sts get-caller-identity`。检查你的会话/角色是否有效。 |
| 状态卡在 PROCESSING | TUI 格式可能变了。把 Kiro CLI 和 museloop 更新到最新版。连到 tmux 查看输出。 |
| 找不到 profile | 运行 `museloop profile list` 查看可用的 profile。用 `museloop config get agents.dirs.kiro_cli` 检查扫描目录。 |
| 权限提示卡住 | 连到 tmux（`tmux attach -t museloop-<session>`）手动应答提示，或使用 `--yolo` 模式。 |
