# MCP Apps — 由宿主渲染的集群 UI

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 可以暴露一层**沙箱化的、由宿主渲染的 UI**（[MCP Apps](https://modelcontextprotocol.io/extensions/apps/overview) 扩展，SEP-1865），让操作者能够**在任何支持 MCP App 的宿主内部观察并操控一个 museloop 集群**——ChatGPT、Claude / Claude Desktop、VS Code（GitHub Copilot）、Microsoft 365 Copilot、Goose、Postman、MCPJam、Archestra.AI（权威且最新的列表见[客户端支持矩阵](https://modelcontextprotocol.io/extensions/client-matrix)）。它包含三个单文件 HTML 视图加一个轻量拓扑挂件，由一小批 MCP 工具驱动，底层是一个进程内事件环形缓冲区。

在本文以及 [AG-UI 文档](agui.md#事件流)中，**集群**指的是一个 `museloop-server` 能看到的会话与 terminal。*runner* 指 terminal 执行所在的位置：看板快照里的每个 terminal 都带一个 `runner_id`，本地 terminal 为 `null`。

整个界面**默认关闭且不改变现有行为**：未设置 `MUSELOOP_MCP_APPS_ENABLED` 时，什么都不注册，museloop 的行为与今天逐字节一致（仅监听 `127.0.0.1:9889`）。

## 演示

| 看板 | agent 详情 | 实时事件流 |
|---|---|---|
| ![dashboard](media/mcp-apps-dashboard.png) | ![agent](media/mcp-apps-agent.png) | ![event stream](media/mcp-apps-event-stream.png) |

完整的动态演示：[`media/mcp-apps-demo.webm`](media/mcp-apps-demo.webm)
（看板 → agent 详情 → 由推送事件实时刷新的事件流）。

这些素材由 [`museloop_mcp_apps/scripts/record-demo.mjs`](../museloop_mcp_apps/scripts/record-demo.mjs) 录制：它会启动 e2e 宿主测试框架（`e2e/server.mjs`）——在 MCP 宿主 iframe 内提供**真实构建产物视图包**，并通过与宿主相同的 postMessage/SSE 契约提供实时宿主数据——驱动一段操作流程并录制下来。用 `cd museloop_mcp_apps && npm run build:all && node scripts/record-demo.mjs` 重新生成（机器上有支持 gif 的 ffmpeg/gifski 时，录制器还会额外输出一个优化过的 `mcp-apps-demo.gif`）。录制器会挑一个空闲端口，所以它绝不会占用 `9889`；设置 `DEMO_PORT` 可以指定端口。只要 `9889` 上还有任何东西在应答，它就拒绝启动，因此正在运行的 `museloop-server` 不会被录进去。真正的宿主内渲染（Claude Desktop / Cursor / Goose）无法无头捕获，所以这个测试框架是一个忠实的替身。

## 启用

```bash
export MUSELOOP_MCP_APPS_ENABLED=true   # default: false
uv run museloop-server                  # FastAPI + /events on :9889
uv run museloop-mcp-server              # registers the MCP App tools/resources
```

这一层被打包为内置的 **`mcp_apps` 事件插件**（通过 `museloop.plugins` 入口点分组被发现）。MCP server 启动时，该事件插件的 `on_mcp_server` 钩子会注册工具、`ui://museloop/*` 资源、拓扑挂件以及能力声明——全部为尽力而为，因此较旧的 FastMCP 构建或缺失的前端构建只会优雅降级（记录日志，绝不致命）。

## 界面

| 界面 | URI | 展示内容 |
|---|---|---|
| 看板 | `ui://museloop/dashboard` | 会话、terminal、provider 状态、集群总览；变更操作的入口。 |
| agent 详情 | `ui://museloop/agent` | 单个 terminal：状态、最近输出尾部、收件箱深度、子 agent。 |
| 事件流 | `ui://museloop/event-stream` | 归一化集群事件的紧凑版、仅供应用使用的治理看板。 |
| 拓扑挂件 | `museloop://widget/topology` | 原生 JS 的实时事件视图；同时也通过 `/widgets/topology/` 提供，作为不渲染完整 React 视图的宿主/旧客户端的无构建兜底。 |

## MCP 工具（`mcp_server/app_tools.py`）

- `render_dashboard` / `render_agent_view` —— 返回快照，由宿主渲染到对应的 `ui://museloop/*` 视图。
- `museloop_fetch_history` —— 从环形缓冲区回放归一化事件（仅供应用使用；用于 iframe 重新挂载后的补数据）。
- `subscribe_events` —— 返回实时 SSE 端点描述符。它的 `base_url` 是服务端地址；通配绑定（`MUSELOOP_API_HOST=0.0.0.0`）会按 `127.0.0.1` 上报。视图的 CSP 只允许 `127.0.0.1:9889` 和 `localhost:9889`（`ext_apps/apps.py` 中的 `connectDomains`），因此事件流只能在 9889 端口上访问：换成任何其他 `MUSELOOP_API_PORT`，执行 CSP 的宿主都会拦截它。
- `submit_command` —— **唯一的变更操作收口点**：对命令种类分类，做 scope 预检，并路由到真实的 Backplane HTTP 端点。

`visibility` 中省略了 `"model"` 的工具（`museloop_fetch_history`、`subscribe_events`、`submit_command`）不会出现在 `tools/list` 中，并且 `tools/call` 对所有客户端（包括 MCP App 宿主）都以未知工具拒绝。这是 FastMCP 3 自身施加的过滤；FastMCP 4 把它交给宿主处理，而 agent CLI 不施加该过滤，因此 `register_app_tools` 加了一个中间件来维持它。

每个渲染工具都带 `_meta.ui` 注解。**规范标准的**工具字段是 `resourceUri` + `visibility`；规范标准的*资源*字段是一组结构化的 `csp`、`permissions`、`domain` 和 `prefersBorder`，MIME 为 `text/html;profile=mcp-app`，依据稳定的 [2026-01-26 规范](https://github.com/modelcontextprotocol/ext-apps/blob/main/specification/2026-01-26/apps.mdx)（SEP-1865，状态：Stable）。`preferredFrameSize` 和 `requiredScopes` 是 museloop 对 `_meta.ui` 的**专属**补充，不属于规范 schema——规范改用宿主的 `containerDimensions` 和 View 的 `ui/notifications/size-changed` 通知来定尺寸，而 museloop 按设计**不声明任何提权的 `permissions`**（摄像头/麦克风/地理位置/剪贴板）。

## 架构与数据流

```
lifecycle events ─▶ event_log_publisher (observer plugin)
                      │  normalize to 6 primitives
                      ▼
                 event_log_service (500-event / 24h ring buffer)
                      │
        ┌─────────────┴─────────────┐
        ▼                           ▼
   sse_bus (/events, drop-on-slow)   museloop_fetch_history (/events/history)
        │                           │
        ▼                           ▼
   iframe live stream          iframe backfill on re-mount
        ▲
   render_dashboard / render_agent_view  ── snapshot + RFC-6902 JSON Patch deltas
        │
   submit_command ─▶ scope pre-check ─▶ Backplane mutation endpoint (HTTP-only)
```

- **语义词表**（`services/event_primitives.py`）：生命周期事件归一化为 `{launch, handoff, a2a_delegation, file_mod, completion, error}`（另有 `other`）。
- **快照 + 差异**（`services/ui_state_service.py`）：纯投影 + RFC-6902 JSON Patch，让 iframe 应用增量更新。
- **SSE 扇出**（`services/sse_bus.py`）：每个订阅者一个有界队列；慢订阅者直接丢弃，这样一个卡住的 iframe 永远不会对编排器形成反压。跨线程发布通过 `call_soon_threadsafe` 转发到各订阅者自己的事件循环（`asyncio.Queue` 不是线程安全的）。

## 能力协商

启用后，服务端会在 `initialize` 握手中声明 `io.modelcontextprotocol/ui` 扩展，让 MCP App 宿主能发现这层界面（`ext_apps/sep2133.py`）。该扩展通过标准 MCP [扩展能力机制](https://modelcontextprotocol.io/extensions/overview#negotiation)协商（`capabilities.extensions["io.modelcontextprotocol/ui"]`，带有 REQUIRED 的 `mimeTypes: ["text/html;profile=mcp-app"]`）；已安装的 MCP SDK 只暴露 `experimental`，所以 museloop 在那里声明，而 `client_supports_mcp_apps` **两种位置都接受**（向前兼容）。`negotiate_capabilities` 提供对应的推送模型写法。

## 安全

- **仅 HTTP 边界。** 每个 `mcp_server` 模块只通过 FastAPI 的 REST/SSE 界面访问状态（不直接 import `clients.tmux` / `clients.database`）；有一个 AST 守卫测试（`test/test_http_only_boundary.py`）强制这一点。
- **沙箱。** 视图不含 JIT（没有 `eval` / `new Function`），因此能在 `allowUnsafeEval:false` 的严格宿主 CSP 下运行；CI 扫描一旦发现违规就让构建失败。
- **鉴权（默认关闭）。** 一层通用的 OAuth 2.1 / RFC 9728（`security/auth.py`）把令牌映射到 `{museloop:read, museloop:write, museloop:admin}` 分类。未设置 `AUTH0_DOMAIN` / `MUSELOOP_AUTH_JWKS_URI` 时，每条路径都会返回完整 scope 集合，什么都不强制执行。启用后，变更类端点要求 `museloop:write`/`museloop:admin`，`delete_session` 要求 `museloop:admin`（通过 `require_any_scope` 依赖强制），只读的事件端点（`/events`、`/events/history`）至少要求 `museloop:read`。令牌校验除了 RS256 签名和 `exp` 之外，还钉死**签发者**（`iss`，对照配置的授权服务器）和**受众**（`aud`）——受众会回落到 PRM 资源 id（`API_BASE_URL`），因此在开启鉴权时它绝不会在无人校验的情况下通过。参见[关键决策与推迟的加固](#关键决策与推迟的加固)。
- **事件端点属于默认关闭的界面的一部分。** `/events` 和 `/events/history`（以及喂给它们的观察器）会暴露集群元数据（terminal id、会话名、路由/启动/终止拓扑）。**除非设置了 `MUSELOOP_MCP_APPS_ENABLED`，否则它们返回 404**，且 `event_log_publisher` 观察器在禁用时不做任何事——因此关闭这层界面的 museloop 不会保留任何集群事件历史，也不暴露事件时间线。
- **默认姿态。** 当 `MUSELOOP_MCP_APPS_ENABLED=true` 但没有配置任何凭证（既无 IdP 也无 `MUSELOOP_AUTH_LOCAL_TOKEN`）时，这层界面（包括 `submit_command` 的变更操作）沿用 museloop 未鉴权、仅本机的信任模型——请把它放在可信的回环主机上，并在更广泛暴露之前配置 IdP 或独立的 `MUSELOOP_AUTH_LOCAL_TOKEN`；服务端在这种状态下会打印启动告警。

## 配置

| 变量 | 默认值 | 用途 |
|---|---|---|
| `MUSELOOP_MCP_APPS_ENABLED` | `false` | 整层界面的总开关。 |
| `MUSELOOP_MCP_APPS_STATIC_DIR` | — | 覆盖内置的 `apps_static/` 位置。 |
| `AUTH0_DOMAIN` / `MUSELOOP_AUTH_JWKS_URI` | — | 启用鉴权层（IdP 模式）。 |
| `MUSELOOP_AUTH_AUDIENCE`、`MUSELOOP_AUTH_ISSUER` | — | 用于校验和 PRM 的令牌受众/签发者（IdP 模式）。 |
| `MUSELOOP_AUTH_LOCAL_TOKEN` | — | 单独设置：把鉴权层启用为每个调用方都必须提供的共享密钥 bearer。与 IdP 同时设置：这是 MCP server 在其对 museloop API 的内部调用中转发的服务 JWT（见下方 H3）。两种模式下，启用鉴权后的变更操作都需要它。 |

### 启用鉴权时的变更操作（`MUSELOOP_AUTH_LOCAL_TOKEN`）

鉴权层启用后，MCP server 通过回环 HTTP 访问 FastAPI 应用来触达 Backplane 状态，而那些变更端点现在会*强制执行* scope。因此内部这一跳需要凭证，而该凭证始终是 `MUSELOOP_AUTH_LOCAL_TOKEN`；MCP server 在其内部的 `submit_command` / 读取调用上把它作为 `Authorization: Bearer <token>` 附上。

- **IdP 模式**（设置了 `AUTH0_DOMAIN` / `MUSELOOP_AUTH_JWKS_URI`）：从同一个 IdP 签发一个**机器令牌**，按这层界面所需的权限（`museloop:write` / `museloop:admin`）授予 scope，并把它设为 `MUSELOOP_AUTH_LOCAL_TOKEN`。
- **本地令牌模式**（设置了 `MUSELOOP_AUTH_LOCAL_TOKEN`，无 IdP）：该变量本身就是凭证。把同样的值导出到 `museloop-server` 的环境以及每个必须访问它的客户端的环境中；匹配即授予完整 scope 集合。

如果开启了鉴权但未设置 `MUSELOOP_AUTH_LOCAL_TOKEN`，`submit_command` 会返回结构化、可操作的错误（`{"success": false, "error": "auth enabled but MUSELOOP_AUTH_LOCAL_TOKEN is not set: …"}`），而不是直接抛出原始的 `401`。鉴权关闭（默认）时不附加任何头部，行为不变。

## 构建前端

三个视图是由 `museloop_mcp_apps/` 构建出的单文件 HTML：

```bash
cd museloop_mcp_apps && npm ci && npm run build:all   # emits src/.../ext_apps/apps_static/*.html
```

构建产物（以及已提交的 `ext_apps/static/` 拓扑挂件）通过 `[tool.hatch.build].artifacts` 的 force-include 打进 wheel。如果产物缺失（未构建的开发树），资源注册会优雅降级，而拓扑挂件仍然可用（它不需要构建步骤）。

## 关键决策与推迟的加固

这层界面通过 PR [#332](https://github.com/musey168/museloop/pull/332) 落地。一轮评审（Copilot + 人工审查）催生了以下决策；记录在此，是因为它们会影响 MCP Apps 这层界面未来该如何演进。

**本层界面已落实的决策**

- **整层界面端到端地受 `MUSELOOP_MCP_APPS_ENABLED` 控制。** 除了工具/资源/挂件之外，`event_log_publisher` 观察器以及 `/events` + `/events/history` HTTP 端点也*同样*受控，所以「默认关闭」意味着集群元数据*零留存、零暴露*，而不只是「没有 UI」。任何新界面（端点、事件插件钩子、后台任务）都必须遵守这个开关。
- **鉴权一旦启用，会校验签发者和受众**（不只是签名/有效期），受众默认取 PRM 资源 id。新的受保护资源应复用 `security/auth.py`（`get_current_scopes` / `require_any_scope`），而不是重新推导校验逻辑。
- **读操作要求 `museloop:read`；写操作要求 `museloop:write`/`museloop:admin`。** 保持这套分类有意义：每个新的、经 MCP Apps 可达的读操作至少要 `museloop:read`，每个变更操作都要 write/admin。
- **H3 — 内部 MCP→API 鉴权（已解决）。** 鉴权启用后，MCP server 在其对 FastAPI 变更端点的回环调用上转交 `MUSELOOP_AUTH_LOCAL_TOKEN` 作为 bearer，因此 `submit_command` 能端到端成功；缺少本地令牌会得到结构化、可操作的错误，而不是原始的 `401`。参见[启用鉴权时的变更操作](#启用鉴权时的变更操作museloop_auth_local_token)。
- **H4 — 完整的 scope 覆盖（已解决）。** 每条会变更状态的路由（flows、workflows、memory、terminal 生命周期、settings、profile 安装、run-step）现在都带 `require_any_scope` 依赖——创建/更新/运行用 `museloop:write`，破坏性删除用 `museloop:admin`——因此在启用鉴权时，只有 `museloop:read` 的令牌在整个 API 上都会得到 `403`。路由覆盖守卫测试（`test/api/test_scope_coverage.py`）会在将来新增了没有 scope 依赖的变更路由时让测试失败。
- **JWKS 健壮性。** 遇到未知 `kid` 时，JWKS 缓存会强制刷新一次并重试（密钥轮换不再要等完 1 小时 TTL），并把「不可达时复用」限制在 24 小时陈旧上限内，从而选择失败关闭，而不是无限期信任陈旧密钥。
- **事件历史输入加固。** `/events/history` 会把 `limit` 夹到 `[0, RING_CAPACITY]`，并把每个 `kinds` 词元对照封闭的事件词表校验（未知 kind → `400`）。

## 相关文档

- `examples/mcp-apps/` —— 一个可直接照做的启用与驱动示例。
- [Kiro Crew](kiro-crew.md) —— museloop Shelf，一个常驻的 Kiro Crew 页面，与 `ui://museloop/dashboard` 互补。
- `skills/museloop-mcp-apps/SKILL.md` —— 操作者手册。
- **权威规范与事实来源：**
  - [MCP Apps — 概览](https://modelcontextprotocol.io/extensions/apps/overview) ·
    [构建一个 MCP App](https://modelcontextprotocol.io/extensions/apps/build)
  - [扩展概览](https://modelcontextprotocol.io/extensions/overview) ·
    [能力协商](https://modelcontextprotocol.io/extensions/overview#negotiation) ·
    [客户端支持矩阵](https://modelcontextprotocol.io/extensions/client-matrix)
  - 稳定规范 **2026-01-26**（SEP-1865，状态：Stable）：
    [`specification/2026-01-26/apps.mdx`](https://github.com/modelcontextprotocol/ext-apps/blob/main/specification/2026-01-26/apps.mdx)
  - SDK [`@modelcontextprotocol/ext-apps`](https://www.npmjs.com/package/@modelcontextprotocol/ext-apps)
    (v1.7.4) · [API 参考](https://apps.extensions.modelcontextprotocol.io/api/index.html) ·
    [仓库](https://github.com/modelcontextprotocol/ext-apps)
  - 来源与讨论：[SEP-1865 PR #1865](https://github.com/modelcontextprotocol/modelcontextprotocol/pull/1865)

## 待跟进项

以下是 MCP Apps 安全审查期间记下的小事项。已解决的做了标注；未解决的在这里列出以便追踪。

- **`pause`/`resume` 手势。** 未解决（前端）。`TaskControl` 会渲染这些按钮，但 `submit_command` 返回 `unsupported`（没有对应的 Backplane 路由）；在路由存在之前，请在 `museloop_mcp_apps/` 里隐藏或禁用它们。
- **`topology.js` 断线重连。** 未解决（前端）。SSE 流断开后应以有上限的退避策略重连；给 `topology.html` 加上限制性的 CSP / `frame-ancestors`。
- **未使用的 `requires_scopes` 装饰器。** 未解决。`security/decorators.py` 没有接进生产工具路径（`submit_command` 这个收口点自己做了内联 scope 预检）——要么接上，要么删掉。
- **保留的原语。** 未解决。`file_mod` 和 `error` 在 `PRIMITIVES` 词表里，但 `normalize_kind` 从不产出它们；要么把它们记为保留项，要么把产生它们的事件接上。
- **`submit_command` 审计轨迹（可选）。** 未解决的增强项。这个收口点目前不产生审计记录；如果需要审计轨迹，就加一条。
