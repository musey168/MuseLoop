---
sidebar_position: 1
---

# 多 provider 支持

museloop 可以在同一个会话里编排来自多个 provider 的 AI 编码 CLI 智能体。某个 provider 上的 supervisor 可以把任务委派给跑在完全不同 provider 上的 worker，让你用上每个工具的长处。

## 支持的 provider

| Provider | 枚举值 | 认证方式 | 文档 |
|----------|-----------|----------------|---------------|
| **Kiro CLI**（默认） | `kiro_cli` | AWS 凭据 | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/kiro-cli.md) |
| **Claude Code** | `claude_code` | Anthropic API key 或订阅 | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/claude-code.md) |
| **Codex CLI** | `codex` | OpenAI API key | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/codex-cli.md) |
| **Hermes Agent** | `hermes` | Hermes 认证 | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/hermes.md) |
| **Kimi CLI** | `kimi_cli` | Moonshot API key | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/kimi-cli.md) |
| **GitHub Copilot CLI** | `copilot_cli` | GitHub 认证 | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/copilot-cli.md) |
| **OpenCode CLI** | `opencode_cli` | 按模型区分的 API key | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/opencode-cli.md) |
| **Oh My Pi** | `omp` | 已认证的 OMP 模型账号 | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/omp-cli.md) |
| **Cursor CLI** | `cursor_cli` | Cursor 订阅 / API key | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/cursor-cli.md) |
| **Antigravity CLI** | `antigravity_cli` | Google 账号 | [provider 文档](https://github.com/musey168/museloop/blob/main/docs/antigravity-cli.md) |

## 指定 provider

### 启动时（CLI 参数）

```bash
# 用指定 provider 启动
museloop launch --agents code_supervisor --provider claude_code

# 合法取值：kiro_cli | claude_code | codex | antigravity_cli |
#              hermes | kimi_cli | copilot_cli | opencode_cli | omp | cursor_cli
```

### 在智能体 profile 里（frontmatter）

把 profile 固定到某个 provider，这样无论会话怎么启动，它总跑在那个 CLI 上：

```markdown
---
name: developer
description: Developer Agent
provider: claude_code
---

You are a developer agent. Write clean, tested code.
```

### provider 继承

worker 默认继承 supervisor 的 provider。优先级链：

1. profile 的 `provider` 字段（有效时）
2. supervisor 的 provider（继承而来）
3. `museloop launch` 的 `--provider` 参数（仅初始会话）
4. 默认：`kiro_cli`

## 跨 provider 编排示例

一个 Kiro CLI supervisor 委派给一个 Claude Code 开发者和一个 Codex 审查者：

**supervisor.md**
```markdown
---
name: cross_provider_supervisor
description: Orchestrates cross-provider work
provider: kiro_cli
role: supervisor
---

You coordinate developer and reviewer agents.
```

**developer.md**
```markdown
---
name: developer
description: Developer Agent
provider: claude_code
role: developer
---

You implement features based on specifications.
```

**reviewer.md**
```markdown
---
name: reviewer
description: Code Reviewer
provider: codex
role: reviewer
---

You review code for quality and correctness.
```

```bash
# 安装 profile
museloop install cross_provider_supervisor
museloop install developer
museloop install reviewer

# 启动 -- supervisor 跑在 kiro_cli 上，worker 自动选用各自声明的 provider
museloop launch --agents cross_provider_supervisor
```

当 supervisor 调用 `handoff("developer", "Implement login page")` 时，museloop 读取 developer 的 profile，看到 `provider: claude_code`，于是用 Claude Code 派生这个 worker——不管 supervisor 自己的 provider 是什么。

## 各 provider 的特性

每个 provider 在 museloop 内都保留自己的原生能力：

- **Claude Code** -- 子智能体、`--permission-mode`、原生智能体路由、MCP 配置注入
- **Kiro CLI** -- 自定义智能体（`~/.kiro/agents/`）、skill 资源、v2 引擎上的默认 TUI，v3 引擎处于预览（[Kiro v3](https://github.com/musey168/museloop/blob/main/docs/kiro-cli.md#kiro-v3-preview)）
- **Codex** -- 具名 profile（`--profile`）、内联配置覆盖（`-c key=value`）
- **Hermes** -- profile 别名、结构化审批提示（`answer_user_prompt`）
- **Copilot CLI** -- 内置的 `.agent.md` skill 下发
- **OpenCode** -- museloop 托管的配置根目录、临时的 inbox 轮询兜底
- **Oh My Pi** -- 保留原生 `.omp` 配置与 skills；museloop 的上下文/MCP 是叠加的

## 状态检测

每个 provider 实现自己的状态检测模式。museloop 的 StatusMonitor 交给 provider 专属的 `get_status()` 方法处理，该方法分析滚动的输出缓冲区，寻找该 CLI 特有的模式（提示符、spinner、响应标记、错误指示）。
