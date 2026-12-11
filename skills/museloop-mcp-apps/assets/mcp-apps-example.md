# 示例：MCP Apps 集群 UI

一次最小化的走查：启用 museloop 宿主端渲染的 MCP Apps 入口并驱动它。完整参考：
[`docs/mcp-apps.md`](https://github.com/musey168/museloop/blob/main/docs/mcp-apps.md)。

## 1. 开着这个入口启动 museloop

```bash
export MUSELOOP_MCP_APPS_ENABLED=true
uv run museloop-server        # FastAPI + SSE /events on http://127.0.0.1:9889
uv run museloop-mcp-server    # registers the MCP App tools/resources/widget
```

## 2. 确认入口是活的

```bash
# Topology widget (build-free; works without the React bundles):
curl -s http://127.0.0.1:9889/widgets/topology/topology.html | grep -i topology

# Live event stream (Server-Sent Events):
curl -N http://127.0.0.1:9889/events

# Replay recent normalized events:
curl -s "http://127.0.0.1:9889/events/history?limit=20"
```

## 3. 从 MCP App 宿主里使用

把一个支持 MCP App 的宿主（Claude / Claude Desktop、ChatGPT、VS Code GitHub
Copilot、Microsoft 365 Copilot、Goose、Postman、MCPJam、Archestra.AI —— 见
[客户端矩阵](https://modelcontextprotocol.io/extensions/client-matrix)）
指向 `museloop-mcp-server`。宿主会在 `initialize` 期间发现
`io.modelcontextprotocol/ui` 能力，并提供这些视图：

- **仪表盘**（`ui://museloop/dashboard`）—— 调用 `render_dashboard` 看会话、
  终端和 provider 状态，然后对集群下手。
- **agent 详情**（`ui://museloop/agent`）—— 调用 `render_agent_view` 看单个终端。
- **事件流**（`ui://museloop/event-stream`）—— 实时治理流水。

所有状态变更都走同一个 `submit_command` 卡点，例如：

```jsonc
// send a message to a terminal's inbox
{ "kind": "send_message", "payload": { "terminal_id": "<id>", "message": "re-run with -v" } }

// shut a session down (requires museloop:admin when auth is enabled)
{ "kind": "shutdown_session", "payload": { "session_name": "museloop-demo" } }
```

除了工具调用，这些视图还用到规范里的双向通道：

- **宿主代理的打开链接** —— 当宿主声明了 `openLinks`
  能力（通过 `McpUiInitializeResult.hostCapabilities` 返回）时，
  仪表盘会显示一个 **"Open full Web UI ↗"** 按钮，调用 `ui/open-link`
  把 museloop 自带的浏览器 UI（`http://127.0.0.1:9889`）从聊天宿主里弹出来。
  沙箱禁止 `window.open`，所以这件事交给宿主代劳。
- **显示模式** —— 视图在 `ui/initialize` 里声明
  `availableDisplayModes: ["inline", "fullscreen"]`，也可以通过
  `ui/request-display-mode` 请求切换（宿主会返回实际生效的模式）。
- **流式工具入参** —— 视图注册 `ui/notifications/tool-input`
  （并容忍 `tool-input-partial`），这样宿主一开始流式推送工具参数就能渲染，
  不必等结果。
- **静默的模型上下文备注** —— 一次有实质影响的手势之后，视图会发一条不含正文的
  `ui/update-model-context` 摘要，让 agent 知道操作者做了什么，又不泄露消息内容。

## 4.（可选）开启鉴权

```bash
export MUSELOOP_AUTH_JWKS_URI="https://your-idp/.well-known/jwks.json"
export MUSELOOP_AUTH_AUDIENCE="museloop-api"
```

配了 IdP 之后，会改状态的端点需要 `museloop:write`/`museloop:admin`
（`delete_session` 需要 `museloop:admin`）；只读的 `museloop:read` token 会拿到 403。
不设 IdP 时这一层是关的，localhost 下的行为不变。

## 5. museloop 如何对应 MCP Apps 能力面

这个示例是**自用**（dogfooding）整套扩展：把 museloop 的入口对照稳定的
[2026-01-26 规范](https://github.com/modelcontextprotocol/ext-apps/blob/main/specification/2026-01-26/apps.mdx)：

| MCP Apps 能力（规范） | museloop 对应物 |
|---|---|
| `ui://` UI 资源 + `text/html;profile=mcp-app` | `ui://museloop/dashboard`、`ui://museloop/agent`、`ui://museloop/event-stream` |
| 工具→UI 关联（`_meta.ui.resourceUri` + `visibility`） | `render_dashboard` / `render_agent_view` 携带 `_meta.ui` |
| 资源 `_meta.ui` 的 `csp` / `permissions` / `domain` / `prefersBorder` | 结构化的回环 `csp`；设计上**不申请提权的 `permissions`**；按视图的 `domain`；`prefersBorder` |
| `ui/initialize` 握手 + `appCapabilities.availableDisplayModes` | bridge 握手，声明 `inline` + `fullscreen` |
| 来自 app 的 `tools/call` | 所有读操作/轮询 + `submit_command` 卡点 |
| `ui/open-link`（宿主代理） | "Open full Web UI ↗" → `http://127.0.0.1:9889` |
| `ui/request-display-mode` | `requestDisplayMode(...)` |
| `ui/update-model-context` | 不含正文的手势备注 |
| `ui/notifications/tool-input`（+ `-partial`）/ `tool-result` | 实时填充 + 流式入参处理 |
| `ui/notifications/host-context-changed` / `resource-teardown` | 主题/尺寸合并 + 监听器拆卸 |
| 能力协商（`io.modelcontextprotocol/ui`） | 在 `initialize` 时声明（见下文） |

museloop 自己的（非规范）新增：`preferredFrameSize`（一个附加的尺寸提示
—— 规范用 `containerDimensions` + `ui/notifications/size-changed` 定尺寸）
和 `requiredScopes`（供 `submit_command` 的权限预检查读取）。

## 6. 能力协商

只有宿主在 `initialize` 期间通过标准
[extensions 机制](https://modelcontextprotocol.io/extensions/overview#negotiation)
声明支持之后，这个入口才会被提供：

```jsonc
{ "method": "initialize", "params": { "capabilities": { "extensions": {
  "io.modelcontextprotocol/ui": { "mimeTypes": ["text/html;profile=mcp-app"] }
} } } }
```

不支持 MCP Apps 的宿主会拿到纯文本的工具结果（优雅降级）。

## 7. 构建你自己的 MCP App

museloop 的视图是手写的（单文件、无 JIT），但遵循同一套规范。要搭自己的，
见[构建指南](https://modelcontextprotocol.io/extensions/apps/build)
和官方 [ext-apps Agent Skills](https://github.com/modelcontextprotocol/ext-apps)
（`create-mcp-app`、`migrate-oai-app`、`add-app-to-server`、`convert-web-app`），
或者用 [`@modelcontextprotocol/ext-apps`](https://www.npmjs.com/package/@modelcontextprotocol/ext-apps)
SDK（v1.7.4）和它的 [API 参考](https://apps.extensions.modelcontextprotocol.io/api/index.html)。

**权威来源：** [MCP Apps 概览](https://modelcontextprotocol.io/extensions/apps/overview) ·
[构建](https://modelcontextprotocol.io/extensions/apps/build) ·
[客户端矩阵](https://modelcontextprotocol.io/extensions/client-matrix) ·
[稳定版规范 2026-01-26](https://github.com/modelcontextprotocol/ext-apps/blob/main/specification/2026-01-26/apps.mdx) ·
[SEP-1865 PR #1865](https://github.com/modelcontextprotocol/modelcontextprotocol/pull/1865)。
