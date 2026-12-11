---
name: mcp-apps-builder
description: 从 github.com/modelcontextprotocol/ext-apps 加载官方 MCP Apps 构建技能（create-mcp-app、migrate-oai-app、add-app-to-server、convert-web-app）。当用户说"构建一个 MCP App"、"给我的 MCP 服务器加一个 ui:// 视图"、"从零做一个交互式 MCP App"、"从 OpenAI Apps SDK 迁移到 MCP"、"把我的 Web 应用改成混合式 MCP App"时使用。只针对 MCP Apps SDK（SEP-1865 ui:// 资源）。不适用于普通 Web 前端、REST API、museloop provider 适配器、SKILL.md 编写或插件。
compatibility: 安装 ext-apps 技能需要 Node.js。使用 museloop 视图还需要 MUSELOOP_MCP_APPS_ENABLED=true。
---

# MCP Apps Builder（ext-apps Agent Skills 桥接）

Model Context Protocol 的 [ext-apps](https://github.com/modelcontextprotocol/ext-apps)
仓库自带**四个官方 Agent Skills**，教 AI 编程助手如何构建
[MCP Apps](https://modelcontextprotocol.io/extensions/apps/overview)
（SEP-1865 —— 在聊天宿主内渲染的交互式 `ui://` UI）。本技能说明什么时候该用它们、
怎么安装，让 MCP App 相关工作遵循权威且最新的指引，而不是靠猜。

## 四个构建技能

| 技能 | 什么时候用… |
|---|---|
| [`create-mcp-app`](https://github.com/modelcontextprotocol/ext-apps) | 从零搭一个**新的** MCP App（服务端 + 交互式 UI）。 |
| [`add-app-to-server`](https://github.com/modelcontextprotocol/ext-apps) | 给**已有** MCP 服务器的工具加一个交互式 `ui://` 视图。 |
| [`migrate-oai-app`](https://github.com/modelcontextprotocol/ext-apps) | 把已有的 **OpenAI Apps SDK** 应用转成 MCP App。 |
| [`convert-web-app`](https://github.com/modelcontextprotocol/ext-apps) | 把已有的 **Web 应用**改成 Web + MCP 的混合式 MCP App。 |

## 安装 / 加载

挑跟你驱动的 agent 相配的那一种（技能放在 agent 的技能目录里 —— 装一次，
之后让 agent 去构建就行）：

- **Claude Code**（插件市场）：
  ```
  /plugin marketplace add modelcontextprotocol/ext-apps
  /plugin install mcp-apps@modelcontextprotocol-ext-apps
  ```
- **任意 agent**（Vercel Skills CLI）：
  ```
  npx skills add modelcontextprotocol/ext-apps
  ```
- **手动**（克隆后复制到 agent 的技能目录）：
  ```
  git clone https://github.com/modelcontextprotocol/ext-apps.git
  cp -r ext-apps/plugins/mcp-apps/skills/create-mcp-app ~/.kiro/skills/create-mcp-app
  # …repeat for add-app-to-server / migrate-oai-app / convert-web-app
  ```
  各 agent 的技能目录：Kiro CLI `~/.kiro/skills/`、Claude Code `~/.claude/skills/`、
  VS Code/Copilot `~/.copilot/skills/`、Gemini CLI `~/.gemini/skills/`、
  Codex `~/.codex/skills/`、Cursor `~/.cursor/skills/`、Goose
  `~/.config/goose/skills/`。验证方式：问 agent "what skills do you have?"

完整的逐 agent 安装说明和排障见 [references/installation-per-agent.md](references/installation-per-agent.md)。

## 在 museloop 里构建（做 `ui://museloop/*` 相关工作时先读这段）

museloop 自己的视图（`ui://museloop/dashboard` / `agent` / `event-stream`）是手写的
单文件 React bundle —— **不是** `create-mcp-app` 生成的 —— 因为 museloop 对不变量的要求
比脚手架模板更严。加新的 museloop 视图时，用 `add-app-to-server` 的检查清单确认形状
符合规范，但 museloop 自己的护栏要保留：

- **默认关闭**：由 `MUSELOOP_MCP_APPS_ENABLED` 控制（端到端）。
- **bundle 不含 JIT**（没有 `eval` / `new Function`；宿主 CSP 禁止这两者；否则
  `scan:jit` 这道门禁会失败）。
- **仅 HTTP 边界**：`mcp_server/*` 只能通过 HTTP 触达状态（AST 护栏
  `test/test_http_only_boundary.py`）。
- 不要超出 **bundle 体积预算**（`check:size`）和**覆盖率棘轮**（`coverage:ratchet`）。
- 用 `ui_meta(...)` 标记工具（资源 `_meta.ui`：`csp` / `permissions` / `domain` /
  `prefersBorder`；工具 `_meta.ui`：`resourceUri` / `visibility`）。

完整的护栏检查清单和各项 CI 门禁的本地跑法见 [references/museloop-view-guardrails.md](references/museloop-view-guardrails.md)。

运维与扩展手册（怎么开启、怎么排障、`submit_command` 这个卡点、宿主代理的动作），
请加载 **`museloop-mcp-apps`** 技能。

## 权威来源

- [MCP Apps 概览](https://modelcontextprotocol.io/extensions/apps/overview) ·
  [构建 MCP App](https://modelcontextprotocol.io/extensions/apps/build)
- 稳定版规范 [`2026-01-26/apps.mdx`](https://github.com/modelcontextprotocol/ext-apps/blob/main/specification/2026-01-26/apps.mdx) ·
  SDK [`@modelcontextprotocol/ext-apps`](https://www.npmjs.com/package/@modelcontextprotocol/ext-apps)（v1.7.4）·
  [API 参考](https://apps.extensions.modelcontextprotocol.io/api/index.html)
- [ext-apps 仓库](https://github.com/modelcontextprotocol/ext-apps) ·
  [客户端矩阵](https://modelcontextprotocol.io/extensions/client-matrix)

## 坑点

- **museloop 视图不是 create-mcp-app 生成的：** museloop 自己的 `ui://museloop/*` 视图是手写的单文件 React bundle，不变量比脚手架模板更严。用 `add-app-to-server` 确认形状符合规范，同时执行 museloop 的护栏（无 JIT、bundle 体积预算、仅 HTTP 边界）。
- **无 JIT 对 museloop 是硬要求：** 宿主 CSP 禁止 `eval` / `new Function`。CI 的 `scan:jit` 门禁发现任何 JIT 构造就会让构建失败。
- **仅 HTTP 边界：** `mcp_server/*` 只能通过 HTTP 触达 Backplane 状态。AST 护栏测试（`test/test_http_only_boundary.py`）强制这一点 —— 直接读状态就绕过了治理。

## 构建 → 测试 → 录制流程

构建或扩展 museloop MCP Apps 视图时，始终走完这一整圈：

```bash
cd museloop_mcp_apps
npm run build:all         # Build all view bundles (single-file HTML)
npm test                  # Unit tests (vitest)
npm run test:e2e          # Playwright E2E against built bundles
npm run demo              # Record demo video + screenshots + GIF
```

`npm run demo` 这一步会把所有视图（包括统一的集群指挥中心）的当前状态录到
`docs/media/` —— README.md 和 docs/mcp-apps.md 展示的就是这些。**改过视图后一定要重新生成**，
否则文档就过期了。

museloop 专属视图（`ui://museloop/*`）还要额外验证：
- bundle 体积在预算内：`npm run check:size`
- 没有 JIT 构造：`npm run scan:jit`
- TypeScript 严格模式：`npx tsc --noEmit`

各 agent 宿主的安装细节见 [references/installation-per-agent.md](references/installation-per-agent.md)。
museloop 视图护栏见 [references/museloop-view-guardrails.md](references/museloop-view-guardrails.md)。
