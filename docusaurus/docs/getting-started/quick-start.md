---
sidebar_position: 2
---

# 快速开始

读完这份指南，你会有一个跑在 herdr-core 终端里的 supervisor 智能体，它能把任务派给 worker 智能体。整个工作流大约花 2 分钟。

## 前置条件

开始之前，确认你已经有：
- 装好 museloop（`museloop --version` 应打印出版本号）
- 至少装了一个 AI CLI 智能体（比如 Claude Code、Kiro CLI 或 Codex）
- 为你的 provider 配好凭证（比如 Claude Code 要 `ANTHROPIC_API_KEY`，Kiro CLI 要 AWS 凭证）

## 1. 启动 server

在一个专门的终端里，启动 museloop API server：

```bash
museloop-server
```

应该会看到 `Uvicorn running on http://127.0.0.1:9889`。让它一直跑着。

## 2. 启动会话

打开一个**新终端**，用智能体 profile 启动会话：

```bash
museloop launch --agents code_supervisor --session-name my-session --provider claude_code
```

这会：
1. 给你看一个带智能体工具权限的确认提示
2. 你确认后，在 herdr-core 里开一个终端跑智能体
3. 智能体开始在自己的终端里处理

:::info[`museloop-` 前缀]
museloop 给每个会话加上 `museloop-` 前缀，所以 `--session-name my-session` 创建的会话叫
**`museloop-my-session`**。后面的命令（`museloop session status`、
`museloop session send`、`museloop shutdown --session`）都接受带前缀的完整名字——传
`my-session` 会得到 `No terminals found for session 'my-session'`。任何需要确切名字的时候，
跑 `museloop session list`。
:::

:::tip[选 provider]
`--provider` 标志告诉 museloop 用哪个 AI CLI。省略 `--provider` 时，museloop 用 profile 的
`provider:` 字段，再回落到 `kiro_cli`。否则就指定你装了的那个 CLI：
- `--provider claude_code` —— 用 Claude Code
- `--provider codex` —— 用 OpenAI Codex
- `--provider copilot_cli` —— 用 GitHub Copilot

跑 `museloop profile list` 查看所有可用 profile。
:::

### 常用 launch 标志

| 标志 | 说明 |
|------|-------------|
| `--agents` | 要启动的智能体 profile**（必填）** |
| `--session-name` | 会话名字（省略则自动生成） |
| `--headless` | 分离运行——不占用交互终端 |
| `--provider` | 要使用的 AI CLI provider。省略时取 profile 的 `provider:` 字段，再回落到 `kiro_cli` |
| `--engine` | 仅 Kiro CLI：`v2` 或 `v3`（[预览](https://github.com/musey168/museloop/blob/main/docs/upstream/kiro-cli.md#kiro-v3-preview)）。默认：取 profile 的 `engine`，否则 `v2` |
| `--async` | 发出消息后立即返回 |
| `--yolo` | **[危险]** 工具访问不受限制，跳过所有提示 |
| `--allowed-tools` | 覆盖本次会话的允许工具（可重复） |
| `--auto-approve` | 跳过启动确认提示 |
| `--memory` | 同时启动一个记忆管理终端 |
| `--working-directory` | 设置智能体的工作目录 |
| `--env KEY=VALUE` | 转发环境变量（可重复） |

## 3. 查看会话状态

```bash
museloop session status museloop-my-session
```

预期输出：
```
Session:  museloop-my-session
Terminal: a1b2c3d4
Agent:    code_supervisor
Provider: claude_code
Status:   idle
```

加 `--workers` 能看到 supervisor 派出的 worker 智能体，加 `--json` 得到机器可读的输出。

## 4. 列出所有会话

```bash
museloop session list
```

## 5. 发后续消息

```bash
museloop session send museloop-my-session "Add OAuth2 support to the auth module"
```

这条消息发给会话的 conductor（第一个终端——通常就是你的 supervisor 智能体）。命令会等智能体处理完并打印它的回复。

用 `--async` 发送后不等，或用 `--timeout 120` 设置自定义等待时间（默认 300s）。

## 6. 关闭

```bash
# 关闭指定会话
museloop shutdown --session museloop-my-session

# 或关闭所有会话
museloop shutdown --all
```

## 多智能体编排是怎么工作的

启动 supervisor 智能体后，它就拿到了用来派活的 **MCP 工具**。这些不是 CLI 命令——它们是智能体通过 [Model Context Protocol](https://modelcontextprotocol.io)（MCP，把 AI 智能体接到工具与数据的开放标准）在内部调用的工具。

| MCP 工具 | 行为 | 适用场景 |
|----------|----------|----------|
| `handoff` | 同步——阻塞直到被委派方做完 | 有依赖的串行任务 |
| `assign` | 异步——派完活继续往下走 | 相互独立的并行任务 |
| `send_message` | 给另一个智能体的收件箱发消息 | 智能体之间的协同 |

比如你让 supervisor「写一个 auth 模块」，它可能会：
- 用 `assign` 并行拉起一个 developer 智能体和一个测试编写智能体
- 用 `handoff` 委派代码评审并等结果
- worker 用 `send_message` 把结果报回 supervisor

**你**通过 CLI（`museloop launch`、`museloop session send`）跟 museloop 打交道。  
**智能体**之间通过 MCP 工具打交道。

## 疑难排查

| 问题 | 解决办法 |
|---------|----------|
| `Failed to connect to museloop-server` | 确认 `museloop-server` 在另一个终端里跑着 |
| `Profile 'X' not found` | 跑 `museloop profile list` 看有哪些可用 profile。用 `museloop install <path-to-profile.md>` 安装 |
| 智能体没反应 | 打开 Web 界面（`http://localhost:9889`）看这个终端的实时输出 |
| 端口 9889 已被占用 | 另一个 `museloop-server` 实例在跑。杀掉它，或用 `MUSELOOP_API_PORT=9890 museloop-server` |

## 下一步

- 了解 [Profile](../features/profiles.md) —— 智能体是怎么配置的
- 理解[架构](../core-concepts/architecture.md) —— 各组件如何拼在一起
- 深入看[编排模式](../patterns/handoff.md)
- 为自动化配置[定时流程](../features/scheduled-flows.md)
