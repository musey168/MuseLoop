---
name: museloop-mcp-apps
description: 启用、运维和扩展 museloop 的 MCP Apps 入口 —— 即在 MCP App 宿主（Claude Desktop、ChatGPT、VS Code Copilot、Goose、Postman）里渲染的集群仪表盘。当用户说"在 museloop 里启用 MCP Apps"、"ui://museloop 视图渲染不出来"、"重新构建 MCP Apps bundle"、"新增一个 ui://museloop/* 视图"、"配置 MCP Apps 的 OAuth 权限层"时使用。作用对象是 MUSELOOP_MCP_APPS_ENABLED 这个开关和 apps_static/ 下预构建的产物树。不适用于 localhost:9889 的浏览器仪表盘，也不适用于插件、provider 或会话管理。
compatibility: 需要 MUSELOOP_MCP_APPS_ENABLED=true、需要 museloop-server 在跑，还需要支持 MCP App 的宿主（SEP-1865）。
---

# museloop MCP Apps

museloop 宿主端渲染集群 UI 的运维 + 开发手册。参考文档：
[`docs/mcp-apps.md`](https://github.com/musey168/museloop/blob/main/docs/mcp-apps.md)；
示例：[`examples/mcp-apps/`](https://github.com/musey168/museloop/tree/main/examples/mcp-apps)。

**权威规范与来源：**
[MCP Apps 概览](https://modelcontextprotocol.io/extensions/apps/overview) ·
[构建 MCP App](https://modelcontextprotocol.io/extensions/apps/build) ·
[能力协商](https://modelcontextprotocol.io/extensions/overview#negotiation) ·
[客户端矩阵](https://modelcontextprotocol.io/extensions/client-matrix) ·
稳定版规范 [`2026-01-26/apps.mdx`](https://github.com/modelcontextprotocol/ext-apps/blob/main/specification/2026-01-26/apps.mdx)
（SEP-1865，状态：Stable）·
SDK [`@modelcontextprotocol/ext-apps`](https://www.npmjs.com/package/@modelcontextprotocol/ext-apps) v1.7.4
（[API 参考](https://apps.extensions.modelcontextprotocol.io/api/index.html) ·
[仓库](https://github.com/modelcontextprotocol/ext-apps)）·
出处 [PR #1865](https://github.com/modelcontextprotocol/modelcontextprotocol/pull/1865)。

## 开启

这个入口**默认关闭**。开启并运行：

```bash
export MUSELOOP_MCP_APPS_ENABLED=true
uv run museloop-server        # :9889 (REST + SSE /events)
uv run museloop-mcp-server    # registers tools/resources via the mcp_apps plugin
```

它以内置插件 `mcp_apps`（`museloop.plugins` entry-point）的形式打包。插件的
`on_mcp_server` 钩子注册 `ui://museloop/*` 资源、五个 app 工具、拓扑组件，
并声明 `io.modelcontextprotocol/ui` 能力 —— 尽力而为且默认关闭，所以开关没设时什么都不会变。

要检查一个正在跑的服务端，跑本技能的 `scripts/validate.sh`。它会 curl `localhost:9889`，
报告拓扑组件、`/events` 流和 AG-UI 流是否有响应。没有服务端在跑时它打印 `SKIP` 并以 0 退出。

## 操作者能看到什么

- `ui://museloop/dashboard` —— 集群概览 + 变更操作的入口。
- `ui://museloop/agent` —— 单个终端的状态、输出尾部、收件箱、子 agent。
- `ui://museloop/event-stream` —— 实时治理流水（仅 app 内可见）。
- `museloop://widget/topology` + `/widgets/topology/` —— 免构建的实时事件视图。

所有变更都走 `submit_command(kind, payload)` —— kind 有：
`send_message`、`assign`、`create_session`（标准）；`interrupt`、`pause`、
`resume`（生命周期）；`shutdown_session`（破坏性）。
每个 kind 的完整载荷结构和权限要求见 [references/submit-command-kinds.md](references/submit-command-kinds.md)。

## 完整能力范围（视图用到的部分）

除了 `tools/call`，视图还用到规范里的双向通道：

- **宿主代理的打开链接**（`ui/open-link`）—— 仪表盘显示
  "Open full Web UI ↗" → `http://127.0.0.1:9889`，但**仅当**宿主声明了
  `hostCapabilities.openLinks` 时（判断条件是 `app.canOpenLinks()`；沙箱禁止
  `window.open`）。
- **显示模式**（`ui/request-display-mode`）—— 视图在 `ui/initialize` 时声明
  `availableDisplayModes: ["inline","fullscreen"]`。
- **流式工具入参**（`ui/notifications/tool-input` / `-partial`）—— 在结果到达之前先渲染。
- **模型上下文备注**（`ui/update-model-context`）—— 不含正文的手势摘要，让 agent 保持知情，
  又不泄露消息内容。

`preferredFrameSize` 和 `requiredScopes` 是 museloop 自己加的，**不是**规范里的
`_meta.ui` 字段（规范用 `containerDimensions` + `ui/notifications/size-changed` 定尺寸）；
museloop **不**申请任何提权的 `permissions`。

一个完整的 MCP Apps 接入示例见 [assets/mcp-apps-example.md](assets/mcp-apps-example.md)。

## 坑点

- **宿主没提供这些视图** → 确认 `MUSELOOP_MCP_APPS_ENABLED=true`，并且 `initialize`
  声明了 `io.modelcontextprotocol/ui`（宿主必须支持 SEP-1865）。不支持 SEP-1865 的宿主
  仍然会拿到纯文本的工具结果。
- **视图空白 / 加载失败** → 请求的 `ui://museloop/*` URI 没有对应的构建产物。本仓库只提供
  预构建的单文件 HTML，不带前端源码和构建工具链。把产物放进 `apps_static/`
  （或把 `MUSELOOP_MCP_APPS_STATIC_DIR` 指向存放它的目录）。拓扑组件不需要 bundle，
  是最快的冒烟测试（`curl /widgets/topology/topology.html`）。
- **变更操作被 403 拒绝** → 鉴权层已开启而 token 缺少 `museloop:write`/`museloop:admin`
  （`delete_session` 需要 `museloop:admin`）。取消 `AUTH0_DOMAIN`/`MUSELOOP_AUTH_JWKS_URI`
  即可关闭强制校验。
- **事件流不出来** → 直接检查 `GET /events`（SSE）；总线在消费端慢时会丢事件，
  消费端卡住就会静默丢事件 —— 用 `museloop_fetch_history` 重新补齐。

## 扩展界面

- **想让 agent 往这个入口发 UI 意图？** 加载 **`agui-author`** 技能
  —— 它讲怎么用六个白名单组件调用 `emit_ui`。你的 `emit_ui` 意图会喂给这些视图渲染的
  L2 构造。
- **要构建或迁移一个 MCP App？先加载 `mcp-apps-builder` 技能。**
  它提供了官方 ext-apps Agent Skills（`create-mcp-app`、`add-app-to-server`、
  `migrate-oai-app`、`convert-web-app`）和构建指南。新增 `ui://museloop/<name>` 视图时用
  `add-app-to-server`。
- **新增命令 kind** → 在 `mcp_server/app_tools.py` 里把 `submit_command` 的分类器和路由器
  加上它（映射到真实的 Backplane HTTP 端点；绝不要绕过仅 HTTP 边界），同时加进权限预检查。
- **新增视图** → 在 `ext_apps/apps.py` 里加一个 `ui://museloop/<name>` 资源，把构建好的
  单文件 HTML 产物放进 `apps_static/`，并用 `ui_meta(...)` 标记渲染它的工具。前端源码不属于
  本仓库，所以产物必须从外部拿。
  完整的分步建视图流程见 [references/extending-views.md](references/extending-views.md)。
- **新增宿主代理的动作** → 在 App 前端暴露的 bridge 上加一个薄方法，发出规范里的 `ui/*` 请求
  （例如 `openLink` → `ui/open-link`，`requestDisplayMode` → `ui/request-display-mode`）；
  用对应的 `hostCapabilities` 开关把控 UI，并补一个 `mockHost` 测试。bridge 跟前端源码在一起，
  不属于本仓库。
- **守住边界** → `mcp_server/*` 只能通过 HTTP 触达状态；AST 护栏测试
  （`test/test_http_only_boundary.py`）强制这一点。
- **保持 bundle 无 JIT** → 不许有 `eval`/`new Function`（宿主 CSP 禁止）；否则 CI 的扫描
  会让构建失败。

## 录制与验证

构建或改动视图之后，重新生成演示素材：

```bash
cd museloop_mcp_apps && npm run build:all && npm run demo
```

它会跑 `museloop_mcp_apps/scripts/record-demo.mjs`（在 museloop 仓库里，不在本技能里）：
1. 启动 E2E 测试服务端（在真实的 MCP 宿主 iframe 里提供构建好的 bundle）
2. 用 Chromium 走一遍：仪表盘 → agent 详情 → 统一视图 → event-stream
3. 录屏（`docs/media/mcp-apps-demo.webm`）
4. 截屏（`docs/media/mcp-apps-{dashboard,agent,unified,event-stream}.png`）
5. ffmpeg 可用时生成压缩过的 GIF（`docs/media/mcp-apps-demo.gif`）

`README.md` 和 `docs/mcp-apps.md` 里引用了这个 GIF —— 视图改过之后一定要重新生成，
否则文档就过期了。

**环境变量覆盖：** `CHROMIUM_BIN`（Chrome 路径）、`FFMPEG_BIN`（生成 GIF 用）、
`DEMO_PORT`。

完整 MCP Apps 入口跑起来的实例见 [assets/mcp-apps-example.md](assets/mcp-apps-example.md)。
