<p align="center">
  <img src="docusaurus/static/img/museloop-social-card.png" alt="museloop" width="640">
</p>

# museloop

**museloop** 是一个本地优先的多智能体编排框架，面向 Codex CLI 等 AI 编程命令行工具。
它把每个智能体运行在独立终端里，并通过 MCP（Model Context Protocol）以
supervisor-worker 模式协调它们。一个 supervisor 智能体可以并行、串行，
或以 swarm 方式把任务分派给多个专长不同的智能体。

## 快速开始

```bash
# 安装依赖
uv sync

# 初始化本地状态库
museloop init

# 启动服务（后端 + Web 界面）
museloop serve
```

Web 界面默认在 <http://127.0.0.1:8420>。

## museloop 是什么

museloop 位于你和常用 AI 编程命令行工具之间。你不再只能一次运行一个智能体，
而是可以让 supervisor 智能体启动、发送消息并协调多个 worker 智能体。
每个 worker 都是真实的命令行进程，运行在自己的终端里。

智能体之间通过 MCP 暴露的原语通信，包括 **handoff**、**assign** 和 **send_message**。
你可以通过 CLI、内置 Web 界面或 MCP 服务器来管理它们。

由于每个智能体都是完整的 CLI 进程，museloop 能保留原工具的行为、鉴权方式和高级能力。

## 常用入口

| 入口 | 面向 | 用途 |
|---|---|---|
| `museloop` | AI 智能体 | 命令行入口。`museloop --skill` 打印给 AI 的上手说明 |
| `museloop-server` | 系统 | 后端 HTTP 服务，Web 界面依赖它 |
| `museloop-mcp-server` | AI 智能体 | 对外 MCP 服务，暴露派工与终端原语 |
| `museloop-ops-mcp-server` | AI 智能体 | 运维 MCP 服务，暴露会话、配置档、决策 |

## 核心概念

| 概念 | 含义 |
|---|---|
| **会话（session）** | 一组终端及其中的智能体，由 supervisor 协调 |
| **终端（terminal）** | 跑着某个智能体的真实终端实例 |
| **配置档（profile）** | 描述某个智能体怎么启动的配置模板 |
| **工作流（workflow）** | 可复现的多步流水线，用 YAML 描述 |
| **交接（handoff）** | 把一个任务从当前智能体交给另一个智能体 |

## 常用场景

- **并行多智能体开发**：一个 supervisor 把前端、后端、测试分给不同专长的 worker
- **代码评审流水线**：定义 YAML 工作流，自动跑提交、审查、汇总
- **长任务交接**：把上下文交给下一个智能体接着做，不用从头讲

## 环境要求

- Python 3.11 或更高版本
- [uv](https://docs.astral.sh/uv/)：Python 包管理与虚拟环境
- Node.js 20+（只在自行构建 Web 界面时需要）

## 开发

```bash
uv sync
uv run pytest -v
cd web && npm install && npm run build
```

## 文档

- 用户文档：`docusaurus/`
- 技术文档：`docs/upstream/`
- 功能规格：`docs/功能规格-P0.md`

## 许可

MIT，见 [LICENSE](LICENSE)。
