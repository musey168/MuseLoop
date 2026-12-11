# 知识图谱——图谱层与如何查看它

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 可以把某个子系统的状态（首先是记忆）投影成一张**标准的、带类型的图**，
然后交给你想用的任何引擎去渲染或存储。这条主张刻意做得很小：

> **museloop 输出一份标准的 `GraphView`；引擎由你带来。**

**查看图谱的主要方式是 Web 界面**：`web/` 单页应用有一个 **Memory 标签页**，带一个
List⇄Graph 切换开关，用它渲染你真实的记忆图谱，可以拖拽、点击节点来读记忆，还能
导出到 Obsidian——这一切都基于同一份 `GraphView` 契约。在这第一个自家查看器之外，
同样的形态还会分发到你指定的 sink：一个你用 Obsidian/Gephi 打开的文件，或者
MCP-Apps 宿主里的内置 Sigma 渲染器。本文先解释设计（给「这是怎么搭出来的」读者），
然后给出可以直接照抄的步骤来真正看到你的图谱（给「直接给我看」读者）。

> **本文中的端口只是示例。** `museloop-server` 默认是 `127.0.0.1:9889`
>（`MUSELOOP_API_PORT`）；Web 开发服务器跑在 `5173` 并代理到它——请对上你自己的
> `MUSELOOP_API_PORT`。

## 设计概要

`GraphView` 契约两侧各有一条可插拔的轴：

- **Providers**——把*某个子系统*投影成一份 `GraphView`。`memory` 是第一个
（也是目前唯一真实存在的）provider；`stub` 的存在是为了证明这条接缝是异质的。
  用 `@register_provider("name")` 注册更多。
- **Sinks（落地方）**——消费一份 `GraphView` → *某个目标*。内置的有：宿主内的
  Sigma **渲染器**（`ui://museloop/graph`），加上三个文件导出器——**OKF**、
  **Obsidian** 和 **GraphML**。用 `@register_sink("name")` 注册更多。

```
                         ┌──────────────────────────┐
   subsystem state  ───▶ │  GraphProvider.project()  │ ───▶  GraphView
   (memory wiki, …)      └──────────────────────────┘        {nodes, edges, meta}
                                                                    │
             ┌──────────────────┬──────────────────────────────────┼─────────────────────┐
             ▼                  ▼                     ▼              ▼                     ▼
     web/ Memory tab    render_graph_view       OKF sink      Obsidian sink         GraphML sink
     (Sigma in the      (ui://museloop/graph,        (md bundle)   (wiki-linked vault)   (.graphml XML)
      React SPA)         Sigma in MCP host)          │              │                     │
                                                     └──── files under MUSELOOP_GRAPH_EXPORT_ROOT ┘
```

*文字描述：* 一个 provider 把一个子系统投影成单份 `GraphView`（节点 + 边 + 元数据）。
这一种形态随后喂给任何消费方：第一个自家的 **web/ Memory 标签页**（React SPA 里的
Sigma）、内置的 Sigma 渲染器（在 MCP-Apps 宿主里渲染），或者 OKF / Obsidian / GraphML
文件导出器（它们写在图谱导出根目录之下）。API 路由里**完全没有**对 provider 或 sink
名字做分支——名字通过注册表解析。

### `GraphView` 契约

源码：`src/museloop/graph/models.py`。

| 字段 | 类型 | 说明 |
|---|---|---|
| `Node.id` | `str` | 在一份视图内唯一（重复 id 会被拒绝）。对记忆来说，这就是主题键。|
| `Node.kind` | `str` | 小写 snake-case（`^[a-z][a-z0-9_]*$`）。记忆用 `"topic"`，stub provider 用 `"stub"`。|
| `Node.label` | `str` | 显示文本。**不受信任**——可能是 LLM 摘要；sink 与 Web 界面在输出时会转义或按纯文本渲染。|
| `Node.status` | `NodeStatus` | `active`（默认）、`proposal`、`observation`、`superseded`。|
| `Node.attrs` | `dict` | 自由形式。记忆会设置 `is_hub` 和/或 `is_orphan`（见下文）。|
| `Edge.source` / `Edge.target` | `str` | 必须引用已知的节点 id（有校验）。|
| `Edge.type` | `EdgeType` | 封闭分类——见下文。|
| `Edge.attrs` | `dict` | 自由形式（例如 `{"source": "related_keys"}`）。|
| `GraphView.meta` | `dict` | provider 元数据（`provider`、`scope`、`scope_id`……），加上缓存来源信息（`cached`、`as_of`）——见[缓存](#缓存与陈旧度)。|

**边类型分类法**（`EdgeType`）是一个按族组织的封闭枚举：

| 取值 | 族 | 由谁填充 |
|---|---|---|
| `relates_to` | 主题相关 | memory provider（来自 `related_keys`）|
| `contradiction` | lint 推导 | memory provider（来自 `wiki_lint`）|
| `supersedes` | 生命周期 | **保留**——本次交付中没有任何 provider 会发出它 |

> `GraphView` 强制引用完整性（每条边的端点都是已知节点），但对节点/边的数量和
> 载荷**不设上限**——provider 目前是受信任的本地代码。

## memory provider 投影出什么

源码：`src/museloop/graph/providers/memory.py`。

`MemoryGraphProvider` 把**某一个记忆作用域的 wiki** 投影成一张图，以
`(scope, scope_id)` 为键：

- **节点**——该作用域索引中每个键一个 `kind="topic"` 节点，外加每条 `orphan_page`
  lint 发现一个额外节点（孤儿按定义不在索引里，所以需要一个合成节点来承载这个属性）。
- **边**——
  - 每个主题的 `related_keys` 产生 `relates_to` 边（目标若在本作用域键集之外会被
    丢弃——绝不会有跨作用域的边）；
  - `wiki_lint` 的矛盾发现产生 `contradiction` 边，并在 `attrs` 里携带该发现的
    `summary`。
- **节点属性**——
  - `is_hub: true`——来自 `graph_density` lint 发现（高度连通的主题）；
  - `is_orphan: true`——来自 `orphan_page` lint 发现（无人引用的主题）。
- **受作用域限制**——边绝不跨越 `(scope, scope_id)` 边界。`stale_claim`、
  `poison_frequency` 与 `lint_error` 这些发现会被丢弃。

磁盘上没有 wiki 的作用域（或无法解析的作用域）是**空图，而不是错误**。如果 lint
过程本身失败，provider 会降级为一份无 lint 的图（只有主题 + `relates_to`），并在
`meta` 里记录 `lint_error`，而不是返回 500。

> 图谱可能是**稀疏的**。有主题但没有 `related_keys`、也没有矛盾发现的作用域会产出
> 互不连通的节点；今天的 `global` 往往边很少或者没有边。这是数据问题，不是 bug。

## 缓存与陈旧度

构建记忆图谱会在**请求内**运行 `wiki_lint`（基于 ripgrep 的检测器 + 一项 LLM 矛盾
检查）。对 `scope=global` 做的性能分析测得**典型约 30s、负载下最高约 148s**——主要
开销是基于 ripgrep 的 `stale_claim` 检测器（大约 95 次 `rg` 子进程派生），而不是 LLM
检测器。因为这可能超出前端 120s 的抓取预算，投影现在被**缓存**了
（`src/museloop/graph/cache.py`）。

- **投影出的 `GraphView` 按 `(provider, scope, scope_id)` 缓存**，**TTL 为 300 秒**
（`DEFAULT_TTL_S = 300.0`）。
- 窗口内的第一个（冷）请求要付完整的投影成本；TTL 内的每个请求都**近乎即时**地
  返回缓存视图。同一 key 的并发冷请求会合并到一次构建上（single-flight——不会有
  惊群）。
- `meta.cached`（布尔）与 `meta.as_of`（构建时刻的 ISO-8601 UTC 时间戳）告诉你一个
  响应是否来自缓存，以及底层数据是什么时候投影的。

> **陈旧度警告——请务必读。** 失效**只有 TTL**；目前没有接上写入失效钩子。所以在你
> **存入或遗忘**一条记忆之后，图谱**最多可能陈旧 300s**。Web 界面的 **Refresh**
> 按钮**不会**绕过缓存——在 TTL 内它提供的还是同一份缓存视图。想更早强制一次新投影，
> 就等 TTL 走完。（`cache.py` 里有一个 `invalidate()` 方法，留给将来的写入路径钩子
> 调用，但目前没有任何东西调用它——这是把 Refresh 接到绕过缓存的一个已登记后续项。）

> **大作用域的首次冷加载仍可能超时。** 如果冷投影超过 UI 的 120s 预算，抓取会中止
>——但得益于 single-flight，服务器会继续构建并缓存结果，所以**稍后再点一次
> Refresh** 就能近乎即时地拿到它。

## API

两条路由，都在 `src/museloop/api/main.py` 里。两条都把 provider 名字当作路径段，
并把全部查询参数转发给 provider 作为过滤条件。对于**脚本化 / 无 UI** 的用途，它们
仍然是对的工具。

### `GET /graph/{provider}`——投影并返回线路形态

| 参数 | 位置 | 说明 |
|---|---|---|
| `provider` | 路径 | `memory` 或 `stub`。未注册 → **404**。|
| `scope` | 查询 | `global`（默认）或 `project`。`session` / `agent` → **400**（私密，拒绝）。|
| `scope_id` | 查询 | `project` 必填（规范项目 id）。`global` 则省略。|

返回 `GraphView` 的线路形态：`{"nodes": [...], "edges": [...], "meta": {...}}`。

```bash
# Global scope (no scope_id)
curl -s "http://127.0.0.1:9889/graph/memory?scope=global" | jq

# A specific project scope
curl -s "http://127.0.0.1:9889/graph/memory?scope=project&scope_id=github-com-musey168-museloop" | jq
```

#### 找到你的 `scope_id`

`scope_id` 是由 `resolve_project_id`（`services/memory_service.py`）解析出的**规范
项目 id**：从 git remote 推导、去掉鉴权信息的身份标识——例如
`github-com-musey168-museloop`——对于没有 remote 的仓库则回退到
`sha256(realpath(cwd))[:12]`。实际上你机器上的 scope_id 就是记忆根目录下的
**目录名**：

```bash
ls ~/.aws/museloop/memory/
# → global  github-com-musey168-museloop  <12-hex-hash>  …
```

`global` **没有** `scope_id`。`project` 作用域使用规范 id / 目录名。`session` 与
`agent` 是私密层级，**根本不**通过这个 API 暴露（见[安全访问](#安全访问)）。

### `POST /graph/{provider}/export`——先投影，再通过 sink 写出

请求体（`GraphExportRequest`）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `sink` | `str` | `okf`、`obsidian` 或 `graphml`。未注册 → **404**。|
| `dest` | `str` | 目标路径，**相对于** `MUSELOOP_GRAPH_EXPORT_ROOT`（对 `okf`/`obsidian` 是目录，对 `graphml` 是文件名）。路径穿越/逃逸 → **400**。|
| `options` | `dict` | 不透明，按 sink 转发；该路由从不检查它。|

查询参数（`scope`、`scope_id`）仍与 `GET` 一样转发给 provider。响应：
`{"written_files": [...], "sink": "...", "dest": "..."}`。

```bash
# Export the global memory graph as an Obsidian vault named "global-vault"
curl -s -X POST \
  "http://127.0.0.1:9889/graph/memory/export?scope=global" \
  -H 'Content-Type: application/json' \
  -d '{"sink":"obsidian","dest":"global-vault","options":{}}' | jq

# Export a project scope to a single GraphML file
curl -s -X POST \
  "http://127.0.0.1:9889/graph/memory/export?scope=project&scope_id=github-com-musey168-museloop" \
  -H 'Content-Type: application/json' \
  -d '{"sink":"graphml","dest":"museloop.graphml","options":{}}' | jq
```

内置的 sink：

| Sink | `dest` 是 | 输出 |
|---|---|---|
| `okf` | 一个目录 | Markdown 打包：每个节点一个 `.md` + 一份生成的 `index.md` + 一份 `manifest.md` 来源说明。|
| `obsidian` | 一个目录 | Obsidian vault：每个节点一份 wiki 链接笔记（每条出边一个 `[[target]]`；矛盾边带后缀）。不写 `.obsidian/` 配置。|
| `graphml` | 一个文件名 | 单个 `.graphml` XML 文件（仅用标准库，键序确定）。|

## 安全访问

图谱携带**记忆内容的摘要**（尤其是矛盾边的摘要），所以访问是受门控的。下面的行为
是代码里强制的，不是说辞。

- **读取按作用域门控（D5）。** `GET /graph/{provider}` 要求 `museloop:read` /
  `museloop:write` / `museloop:admin` 中任意一个（读是底线），与 `/events` 一致。这
  **取代**了早先「按设计不设门控」（FR-12）的措辞——未认证的调用方不得读取图谱。
- **私密层级一律拒绝。** 即使是已认证的 `museloop:read` 调用方，`scope=session` 或
  `scope=agent` 也会被以 **400** 拒绝（大小写不敏感检查）。图谱 API 从不暴露私密
  层级——与 `/memory/export` 一致。
- **导出是写作用域。** `POST /graph/{provider}/export` 要求 `museloop:write` /
  `museloop:admin`。
- **密钥门控在任何写入之前运行。** 序列化后的视图在调用 sink **之前**会被
  `secret_gate` 扫描。一旦命中，导出以 **422** 被拒绝，sink 的 `export()` 绝不会被
  调用，且**什么都不会被写入**。422 的详情只点名命中的**模式**，绝不给命中字节。
- **导出被限制在一个根目录之下。** `dest` 通过 `safe_join_under_base`（逐段校验 +
  realpath 包含关系）被限制在 `MUSELOOP_GRAPH_EXPORT_ROOT`（默认
  `<MUSELOOP_HOME_DIR>/graph-exports`，即 `~/.aws/museloop/graph-exports`）**之下**。
  绝对路径的 `dest` **只有**在它本身已经解析到根目录之下时才被接受；`..` 穿越、
  绝对路径逃逸与符号链接逃逸都会被以 **400** 拒绝。不存在任意的服务端写入；
  **每个 sink 在首次写入前各自负责约束**。
- **默认关闭鉴权：信任 localhost。** 没有配置 IdP 时（`AUTH0_DOMAIN` /
  `MUSELOOP_AUTH_JWKS_URI` 未设置），每个请求都被授予完整作用域集合，什么都不强制
——这是 museloop 的未认证、**仅限 localhost** 的信任模型。处在这种状态时，请把
  服务器放在受信的回环主机上。要强制作用域，请配置 IdP（`AUTH0_DOMAIN` /
  `MUSELOOP_AUTH_JWKS_URI`，外加 `MUSELOOP_AUTH_AUDIENCE` / `MUSELOOP_AUTH_ISSUER`）；
  完整的鉴权层见 [`mcp-apps.md`](mcp-apps.md#安全)。

## 查看方式 A——Web 界面 Memory 标签页（推荐）

**这是查看图谱的主要方式。** `web/` 单页应用有一个 **Memory** 标签页（大脑图标），
带一个 **List ⇄ Graph** 切换开关。切到 **Graph**，museloop 就用 Sigma.js 渲染你真实的
记忆图谱——不需要 MCP 宿主，不需要导出步骤，也不需要单独的页面。

Graph 视图给你什么（`web/src/components/MemoryGraphView.tsx`、
`web/src/components/MemoryPanel.tsx`）：

- **Sigma 渲染**，视觉常量与 MCP 渲染器（`GraphView.tsx`）一致：**hub** 节点更大，
  **orphan** 节点是暗灰色，**contradiction** 边是红色，普通主题/边是蓝/石板色。
- **节点拖拽**——抓住节点拖动来重新摆放。拖拽**不会**触发点击读取（处理器会区分
  指针移动与点击）。
- **点击节点 → 读取该条记忆**——点击（不拖动）会打开一个侧栏，以**纯文本**显示该
  主题的内容（记忆正文是智能体的不受信任输出，所以绝不按 HTML/markdown 渲染）。
- **导出到 Obsidian** 按钮——通过 `POST /graph/memory/export` 把当前加载的作用域
  导出为名为 `<scope>-vault` 的 Obsidian vault，并弹出 `MUSELOOP_GRAPH_EXPORT_ROOT`
  下的结果路径。加载了至少 1 个节点的图之后该按钮才可用。
- **共享的作用域选择器**——作用域下拉框与 List 视图共用。选 **global**（不发送
  `scope_id`）或 **project**（会出现一个 `scope_id` 文本输入框；能确定时它会从列出的
  记忆里预填）。**All scopes / session / agent** 这些层级没法投影成单张图，所以会
  显示一个友好的「请选 global 或 project」提示，而不是发一个注定失败的请求。

### 运行配方（开发）

Web 应用与 API 是**同源**的（`api.ts` 用的是 `BASE = ''`）。开发时，Vite 开发服务器
把 `/graph`、`/memory`、`/sessions`、`/terminals`、`/agents`、`/settings`、`/flows`
和 `/health` 代理到 `:9889` 上的 `museloop-server`（`web/vite.config.ts`）。所以
**这条路径不需要任何 CORS 配置**——**不要**为 Web 界面设置 `MUSELOOP_CORS_ORIGINS`。

```bash
# Terminal 1 — from the worktree root, start the API server (default :9889).
uv run museloop-server

# Terminal 2 — start the web dev server (proxies to :9889).
cd web
npm install
npm run dev
# → open http://localhost:5173
```

然后在浏览器里：**Memory** 标签页 → **Graph** 开关 → 选 **global**（或 **project**
加一个 `scope_id`）。首次（冷）加载会慢——服务器要跑 `wiki_lint`；见
[缓存与陈旧度](#缓存与陈旧度)。300s TTL 内的后续查看近乎即时。

> **如果 `/graph` 返回 404**，说明正在运行的服务器是旧的，或者不是这个 worktree 的
> 代码。先停掉任何占用 `:9889` 的其他服务器，然后从 worktree 根目录跑 `uv sync`
> 再跑 `uv run museloop-server`。确认 OpenAPI schema 里列出了这条路由：
> `curl -s http://127.0.0.1:9889/openapi.json | jq '.paths | keys'`
> 应当包含 `/graph/{provider}`。

### 运行配方（生产）

把 SPA 构建进包里，让 `museloop-server` 直接提供它——依然是同源，没有代理：

```bash
cd web
npm run build          # emits static files into src/museloop/web_ui/
```

此后 `museloop-server` 会在 `http://localhost:9889` 提供打包好的 UI。打开它，
进入 Memory 标签页，像开发时一样使用 Graph 开关。

## 查看方式 B——文件导出（Obsidian / GraphML）

如果你更想在专门的图谱工具里看图谱，把它导出并打开文件即可。不需要构建 Web，
不需要 MCP 宿主。

**Obsidian**——导出 `obsidian` sink，然后把那个目录作为 vault 打开：

```bash
curl -s -X POST "http://127.0.0.1:9889/graph/memory/export?scope=global" \
  -H 'Content-Type: application/json' \
  -d '{"sink":"obsidian","dest":"global-vault","options":{}}' | jq -r '.written_files[0]'
# → ~/.aws/museloop/graph-exports/global-vault/<topic>.md
```

然后在 Obsidian 里：**Open folder as vault** → 指向
`~/.aws/museloop/graph-exports/global-vault` → 打开 **Graph 视图**。每个节点是一份
笔记；每条 `relates_to` / `contradiction` 边是一个 `[[wikilink]]`。（这正是 Web 界面的
**Export to Obsidian** 按钮产出的东西。）

**GraphML**——导出 `graphml` sink，在 **Gephi**、**yEd**、**Cytoscape** 里打开那个
`.graphml`，或者用 **networkx** 加载它：

```bash
curl -s -X POST "http://127.0.0.1:9889/graph/memory/export?scope=global" \
  -H 'Content-Type: application/json' \
  -d '{"sink":"graphml","dest":"global.graphml","options":{}}' | jq -r '.written_files[0]'
# → ~/.aws/museloop/graph-exports/global.graphml
```

```python
import networkx as nx
g = nx.read_graphml("~/.aws/museloop/graph-exports/global.graphml")
print(g.number_of_nodes(), g.number_of_edges())
```

所有产物都落在 `MUSELOOP_GRAPH_EXPORT_ROOT` **之下**；响应里的 `written_files`
给出确切路径。

## 查看方式 C——内置 Sigma 渲染器（`ui://museloop/graph`）

museloop 随附一个 Sigma.js 渲染器，作为一个 **MCP App**（SEP-1865）发布。它每 30s
轮询 `render_graph_view`，并在一个 graphology 图上挂载 Sigma 画布。节点样式与契约
一致：hub 更大，orphan 是灰色，矛盾边是红色。

**这需要一个真正的 MCP-Apps UI 宿主**——它不会作为独立页面运行。实现了 SEP-1865 UI
能力的宿主包括 Claude Desktop consumer 应用、Cursor、VS Code Insiders 和 Goose
（见[客户端支持矩阵](https://modelcontextprotocol.io/extensions/client-matrix)）。

步骤：

```bash
# 1. Build the view bundles (emits graph.html into apps_static/)
cd museloop_mcp_apps && npm ci && npm run build:all

# 2. Enable the surface and run both servers
export MUSELOOP_MCP_APPS_ENABLED=true
uv run museloop-server        # FastAPI + /events on :9889
uv run museloop-mcp-server    # registers render_graph_view + ui://museloop/graph
```

然后在一个已连接到 `museloop-mcp-server` 的、具备 MCP-Apps 能力的宿主里，用
**Agent 模式聊天**要求渲染图谱——宿主会渲染 `ui://museloop/graph` 视图。完整的启用
与操作流程见 [`mcp-apps.md`](mcp-apps.md#启用)。

> **注意——不是每个宿主都会渲染画布。** 企业/托管宿主以及某些第三方构建（例如
> Claude 那种「cowork」式的部署）可能**没有**实现 MCP-Apps UI 能力。那种情况下你拿到
> 的是工具的 JSON 输出（或一个 mermaid 回退），**而不是** Sigma 画布。这是宿主的
> 限制，不是 museloop 的 bug——改用方式 A 或 B。

> **节点点击由宿主中介。** 点击节点会调用 `onOpenTopic`，在这个构建里它调用
> `app.silentlyNoteToModel(...)`——它是*告诉模型*有个节点被打开了。它**不是**一个
> 独立的「打开这条记忆」动作；如果没有宿主驱动模型，点击不会产生任何可见效果。
>（Web 界面的 Graph 视图，即方式 A，才给你真正的点击读取侧栏。）

## 如何选择路径

| 我想要……| 用什么 |
|---|---|
| 只是查看/探索图谱，点节点读一条记忆 | **Web 界面 Memory 标签页**（方式 A）——推荐的默认选择 |
| 给 Gephi / yEd / networkx 用的可移植产物 | **GraphML** 导出（方式 B）|
| 在 Obsidian 自己的图谱视图里看图谱 | **Obsidian** 导出（方式 B）|
| 对图谱数据做脚本 | 通过 `curl` 调 `GET /graph/memory`（API）|
| 图谱渲染在**我的智能体宿主内部** | 内置的 **Sigma 渲染器**（方式 C）——需要具备 UI 能力的宿主 |

## issue #348 的交付与扩展点

> **状态：** issue #348 已实现的图谱范围通过多个已合并的 PR 交付：#402（`84d79ff`，
> 契约与注册表）、#416（`98443e3`，provider）、#424（`67f8e4b`，API 与三个文件 sink）
> 以及 #442（`d7c1cd0`，Sigma 渲染器、Web 视图与缓存）。下面的想法是可能的扩展；
> 凡 issue #348 仍列出未勾选后续项的地方，都明确标注了出来。

本文开头的主张——**museloop 输出一份标准的带类型 `GraphView`；它不拥有引擎**——
正是让扩展变得便宜的原因。记忆是*第一个* provider，而不是唯一计划中的 provider。
任何未来把自己的子系统投影成同样 `{nodes, edges, meta}` 形态的 provider，都会免费
继承渲染器和**每一个** sink（Obsidian / OKF / GraphML，以及任何未来的 sink）——不需要
新的引擎工作。当前行为的权威来源是[另见](#另见)里列出的源码路径。任何未来的
provider 或 sink 都应该在各自独立的 issue 里跟踪，而不是从这份历史路线图里推断。

### 1. 新的 museloop 子系统 provider

这个 epic 预期还有三个 provider，每个都是一个新的 `GraphProvider`，把不同的 museloop
子系统投影成同一份 `GraphView`：

- 一个**编排 provider**——由 SSE 事件流喂入的实时机群拓扑；epic 指出它会**取代**
  目前在 `ext_apps` 里打桩的拓扑占位实现；
- 一个**workflow DAG provider**——一次运行的任务图，作为节点与边；
- 一个**审计 / 血缘 provider**——某条知识从哪来、推导出了什么。

每一个都会在 Web 界面、Sigma 渲染器和每个文件导出里点亮，且不需要改动引擎。epic
把一处设计张力作为**开放问题**提出，这里值得重申：**快照 vs. 实时。** memory provider
投影的是一份*有界的快照*（`meta` 里带 `live: false` 和一个 `as_of` 时间戳——见
[缓存与陈旧度](#缓存与陈旧度)），而编排 provider 会投影一条*实时事件流*
（一个滚动 SSE 环形缓冲）。这份契约的设计意图是两者都能服务而不必重新设计；把这点
论证清楚是未来的工作，不是已交付的保证。

### 2. 更宽泛的知识库 provider

除了 museloop 自身的子系统，同一条接缝也能投影**非记忆的知识**——项目文档、
决策/ADR，或一个外部知识库——作为又一个发出同样 `GraphView` 形态的 provider。让
异质来源*收敛*而不是各自发明语义，靠的是**已经写进契约里的带类型 `EdgeType`
分类法**（见[`GraphView` 契约](#graphview-契约)）。这是有意为之：epic 的
维护者字段备注主张**把生命周期边与主题边分开**（`relates_to` 帮助导航，但一条
`supersedes` 式的边会改变旧知识是否仍然管用），并且主张**在节点元数据里携带来源
与权威性**——这是已被接受的指导、一个提案、一次会话观察，还是已被取代的历史？
已交付的契约已经为这些留好了空间：`Node.status`（`active` / `proposal` /
`observation` / `superseded`）与生命周期边族今天就存在，正是为了让未来的 provider
收敛到一套共享词汇，而不是各自漂移。

### 3. 服务端的、可查询的知识存储

今天的 sink 都**只能导出**——它们把一份 `GraphView` 序列化到文件或渲染出来，到此
为止。epic 勾勒了**第二层 sink**：一个*可查询的*存储，图谱可以加载进去然后被
**遍历**——那种扁平 SQLite 做不到的跨作用域、多跳遍历与图谱分析。issue #348 在其
架构与 sink 对比中把 **AWS Neptune** 列为这一层的典范，并且仍把一个未勾选的
**AWS Neptune sink（导出 + 查询；基础设施）**后续项列在那里。它没有由 PR #402、
#416、#424 或 #442 交付。它那点区别性能力取决于 issue 的第一个**开放问题——
跨作用域的边。** 今天的记忆边从不跨越 `(scope, scope_id)` 边界（见
[memory provider 投影出什么](#memory-provider-投影出什么)），所以全局知识库
视图目前是按作用域碎片化的。可查询的存储只有在跨作用域边存在之后才*有用*——而那个
设计还没定下来。所以这一层明确是**未来的 / 可选的适配器，而不是核心**：它是最重的
一层（基础设施、IAM、批量导入），被一个开放问题挡在后面，而且如果真的交付，也只会
作为可选的 event 插件，绝不会成为基础引擎的一部分。

> **跟踪规则：** 本节保留的是可能的扩展方向，不是权威的待办清单。当前行为请看源码，
> 已接受的未来工作请看专门的 issue。

## 另见

- [`mcp-apps.md`](mcp-apps.md)——MCP Apps 表面、启用 `MUSELOOP_MCP_APPS_ENABLED`、
  鉴权层，以及哪些宿主会渲染 MCP UI。
- [`web/README.md`](../../web/README.md)——Web 界面的架构、规范的开发与生产运行说明，
  以及 Vite 代理配置。
- **事实来源：**
  - 契约：`src/museloop/graph/models.py`
  - provider：`src/museloop/graph/providers/`
  - 缓存：`src/museloop/graph/cache.py`
  - sink：`src/museloop/graph/sinks/`
  - API 路由：`src/museloop/api/main.py`（`/graph/{provider}`）
  - Web 界面 Graph 视图：`web/src/components/MemoryGraphView.tsx`、
    `web/src/components/MemoryPanel.tsx`
  - MCP 渲染器：`museloop_mcp_apps/src/graph/GraphView.tsx`、
    `mcp_server/app_tools.py`（`render_graph_view`）、`ext_apps/apps.py`
（`ui://museloop/graph`）
