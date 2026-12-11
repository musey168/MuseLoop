---
sidebar_position: 1
---

# museloop

museloop 是一个轻量的编排系统，用于在 herdr-core 终端里管理多个 AI 智能体会话。它通过 supervisor 与 worker 智能体模式，实现层级化的多智能体协作。

## 为什么选 museloop？

- **智能体隔离** —— 每个智能体跑在自己的 herdr-core 终端里，上下文完全分离
- **多种编排模式** —— Handoff（同步）、Assign（异步）、Send Message（直接通信）
- **支持多个 provider** —— 兼容 13 个 CLI 智能体 provider
- **定时流程** —— 类 cron 的任务调度，用于自动化工作流
- **MCP Server** —— 把编排能力暴露给任何兼容 MCP 的客户端
- **Web UI** —— 在浏览器面板里监控和管理智能体会话
- **Profile 系统** —— 动态发现并配置智能体 profile

## 支持的 provider

| Provider | 标识符 |
|----------|------------|
| Claude Code | `claude_code` |
| Kiro CLI | `kiro_cli` |
| Codex | `codex` |
| Kimi CLI | `kimi_cli` |
| Qwen Code | `qwen_cli` |
| GitHub Copilot CLI | `copilot_cli` |
| OpenCode CLI | `opencode_cli` |
| Oh My Pi | `omp` |
| Hermes | `hermes` |
| Cursor CLI | `cursor_cli` |
| Antigravity CLI | `antigravity_cli` |
| Grok Build CLI | `grok_cli` |
| MiniMax Code | `mcode` |

> **注意：** Antigravity CLI 是 Google 支持的 provider（原 Gemini CLI）。

## 安装

```bash
uv tool install museloop
```

## 快速开始

```bash
# 启动 API 服务（必需 —— 在单独的终端里跑）
museloop-server

# 用 profile 拉起一个会话（使用你的默认 provider）
museloop launch --agents code_supervisor --session-name my-session

# 给会话发一条后续消息
museloop session send museloop-my-session "Start the code review workflow"

# 用完后关掉
museloop shutdown --all
```

**profile** 定义智能体的角色、工具和系统提示词。运行 `museloop profile list` 查看有哪些可用。完整走查见 [快速开始指南](getting-started/quick-start.md)。

## 核心概念

| 术语 | 含义 |
|------|---------|
| **Session** | 一个会话，里面装着一个或多个智能体终端。由 `museloop launch` 创建。 |
| **Terminal** | herdr-core 里跑着的单个智能体。由 8 位十六进制 ID 标识。 |
| **Conductor** | 会话里的第一个终端 —— 通常就是你的 supervisor 智能体。 |
| **Profile** | 一个 markdown 文件，定义智能体的角色、系统提示词、provider 和工具权限。 |
| **Provider** | 给智能体供能的 AI CLI 后端（如 `claude_code`、`kiro_cli`）。 |
| **MCP** | [Model Context Protocol](https://modelcontextprotocol.io) —— 把 AI 智能体接到工具上的开放标准。museloop 把自身的编排能力暴露成 MCP 工具，智能体因此可以拉起或给其他智能体发消息。 |

## 快速链接

- [安装](getting-started/installation.md)
- [快速开始](getting-started/quick-start.md)
- [编排模式](patterns/handoff.md)
- [CLI 参考](reference/cli-commands.md)
- [GitHub 仓库](https://github.com/musey168/museloop)
