# 机群协调器 —— 跨节点的 museloop

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

每台机器跑一个 museloop 节点，在一处协调整个机群。
本指南解释架构、执行流程以及运维方式。
可运行的代码在 [`examples/fleet/`](../examples/fleet/) 里；本文档讲的是「为什么」和「怎么做」。
它是 issue
[#349](https://github.com/musey168/museloop/issues/349) 的参考文档。

> **机群示例的一部分。** 本指南记录了 [`examples/fleet/`](../examples/fleet/)
> —— 协调器基础部分（在 **#365** 中合入）及其 Web 面板
> （`examples/fleet/panel/`，**#366**）。请与该目录自带的
> [`README.md`](../examples/fleet/README.md) 和
> [`panel/README.md`](../examples/fleet/panel/README.md) 一起阅读。

> **这里的「机群」指多个 _museloop 节点_（机器）。** museloop 的
> [MCP Apps](mcp-apps.md) 也用「机群」指 **一个** `museloop-server` 上的
> 那批智能体（它的 Fleet UI），而 `museloop fleet` 用它指 Kubernetes worker
> 集群。本指南讲的是**跨机器**协调，既不改变也不依赖那个单节点 Fleet UI。

- [它是什么](#它是什么)
- [架构](#架构)
- [执行流程](#执行流程)
  - [1. 节点引导](#1-节点引导)
  - [2. Web 面板扇出](#2-web-面板扇出)
  - [3. 实时控制台屏幕镜像](#3-实时控制台屏幕镜像)
  - [4. AI 指挥者](#4-ai-指挥者)
- [节点注册表](#节点注册表)
- [传输与安全](#传输与安全)
- [运维](#运维)

## 它是什么

museloop 已经能在**一台**机器上协调多个智能体（一个主管把任务委派给
tmux 隔离的 worker）。这一层协调的是多个 **museloop 节点**：每台机器跑自己的
`museloop-server`，协调器观察并指挥它们全部——节点健康、已安装的 provider、
活跃会话以及任务委派——你不需要 SSH 进每一台主机。

节点本地行为没有任何改变。协调器只是各节点既有 HTTP API 的一个薄的、**无状态
客户端**；没有新数据库，协调器上不保存任何智能体状态，节点运行自己智能体的方式也
没有变化。

## 架构

两个协调器表面、一份共享的节点注册表、一套共享的逐节点 API：

- **Web 面板**（`examples/fleet/panel/`）—— 一个 FastAPI 应用，向每个节点的
  `museloop-server` REST API 扇出请求，并为浏览器提供 SPA（一面实时智能体屏幕墙
  加一个专注的控制台）。
- **AI 指挥者**（`examples/fleet/bin/fleet-conductor`）—— 一个 Claude Code 智能体，
  每个节点接一个 `museloop-ops-mcp` server，于是一个 AI 就能用自然语言驱动整个机群。

两者读取同一份 `fleet.json`（节点注册表），并与每个节点上同一套
`museloop-server` HTTP API 通信。两者都是无状态的：随时可以重启。

```mermaid
flowchart TB
    subgraph coord["Coordinator"]
        direction TB
        UI["Browser — Fleet Console SPA"]
        Panel["fleet-panel<br/>FastAPI · stateless fan-out"]
        Cond["fleet-conductor<br/>AI agent · one MCP server per node"]
        Reg[("fleet.json<br/>node registry")]
    end

    UI -->|"HTTP :9888"| Panel
    Panel -. reads .-> Reg
    Cond -. reads .-> Reg
    Panel -->|"REST fan-out"| NET
    Cond -->|"museloop-ops-mcp"| NET

    NET{{"Private network<br/>Tailscale · WireGuard · VPN · SSH · LAN"}}

    NET --> NA
    NET --> NB
    NET --> NC

    subgraph fleet["Fleet nodes — each runs museloop-server + tmux + agents"]
        direction TB
        NA["node-a<br/>museloop-server :9889"]
        NB["node-b<br/>museloop-server :9889"]
        NC["node-c<br/>museloop-server :9889"]
    end
```

## 执行流程

### 1. 节点引导

`deploy/bootstrap.sh` 用一条命令把一台全新机器变成机群节点。它与传输方式无关：
先从 `MUSELOOP_BIND_HOST` 取绑定地址，其次取存在的 Tailscale IP，再次取默认路由
IP——并把 `museloop-server` 绑定在那里。在有公网连接的主机（云 VM / VPS）上，
最后这个兜底可能解析出**公网** IP，那就等于暴露了一个无鉴权的节点；在那里运行
bootstrap 之前请把 `MUSELOOP_BIND_HOST` 设成内网 / VPN 地址。参见[传输与
安全](#传输与安全)。

```mermaid
sequenceDiagram
    actor Op as Operator
    participant Node as New node
    participant museloop as museloop-server (:9889)
    participant Reg as fleet.json (coordinator)

    Op->>Node: bash bootstrap.sh
    Node->>Node: pick bind address (MUSELOOP_BIND_HOST / Tailscale / default route)
    Node->>Node: install uv, tmux, museloop, agent profiles
    Node->>museloop: start persistent service, bind host:9889
    museloop-->>Node: GET /health → ok
    Node-->>Op: reachable at http://host:9889
    Op->>Reg: add { "name": ..., "host": ... }
```

### 2. Web 面板扇出

面板是一个**无状态代理**。`GET /api/fleet` 并发扇出到每个节点，并且**按节点隔离
故障**——掉线或缓慢的节点会被标记为 `offline`，绝不会让整个机群返回 500。控制类动作
（launch、message、shutdown）直接透传到目标节点的 `museloop-server`。

```mermaid
sequenceDiagram
    participant B as Browser (SPA)
    participant P as Panel (FastAPI)
    participant N1 as node-a museloop-server
    participant N2 as node-b museloop-server

    B->>P: GET /api/fleet
    par fan-out, isolated per node
        P->>N1: GET /health, /sessions
        N1-->>P: ok + sessions
    and
        P->>N2: GET /health, /sessions
        N2-->>P: timeout → marked offline
    end
    P-->>B: aggregated fleet (per-node online/offline + sessions)

    B->>P: POST /api/machines/node-a/launch
    P->>N1: POST /sessions (+ deliver task)
    N1-->>P: session + terminal id
    P-->>B: launched
```

### 3. 实时控制台屏幕镜像

点一下某个瓦片，控制台就会镜像该智能体的 CLI，就像瞄一眼 `tmux attach` 那样。
浏览器只轮询可见的瓦片，节奏与它们的状态绑定，全部经由无状态面板代理——没有 SSE
多路复用器。

目前它读取每个终端既有的 **`GET /terminals/{id}/output?mode=full`** 尾部输出
（里面可能带着 CLI 自己的 ANSI 转义序列，所以渲染器仍会显示颜色和加载动画）。
museloop 当前的服务器没有专门的渲染屏端点，因此面板被设计成**优先**使用
`GET /terminals/{id}/screen` 原语——**如果未来的服务器提供了**——否则回退到
`/output` 尾部——所以在今天的节点上不会有任何瓦片是空白的。`/screen` 是可选的
未来服务器扩展，不是本示例的要求。

```mermaid
stateDiagram-v2
    [*] --> Idle: tile appears
    Idle --> Working: agent active
    Working --> Idle: agent quiet
    Idle --> Focused: tile opened
    Working --> Focused: tile opened
    Focused --> Working: tile closed
    Idle --> Offline: node unreachable
    Working --> Offline: node unreachable
    Offline --> Idle: node recovers

    note right of Focused: poll ~0.8 s
    note right of Working: poll ~1 s
    note right of Idle: poll ~3 s
    note right of Offline: polling stops
```

屏幕轮询本身是一个带优雅降级的两跳代理。在今天的服务器上 `/screen` 探测会 404，
面板改为提供 `/output` 尾部输出；`/screen` 分支只为将来新增该端点的服务器而存在：

```mermaid
sequenceDiagram
    participant B as Browser (visible tile)
    participant P as Panel proxy
    participant N as node museloop-server

    B->>P: GET /api/machines/{node}/terminals/{id}/screen
    P->>N: GET /terminals/{id}/screen?ansi=1  (optional/future endpoint)
    alt future server exposes /screen
        N-->>P: { screen: <ANSI frame>, ansi: true }
    else today's server (404)
        P->>N: GET /terminals/{id}/output?mode=full
        N-->>P: text tail (may include ANSI)
    end
    P-->>B: frame (from /screen, or the /output tail)
```

### 4. AI 指挥者

指挥者是一个每个节点配一个 MCP 管理表面的 AI 智能体。
`render-mcp-config.py` 把 `fleet.json` 转成 `conductor/.mcp.json`，其中名为 `node-b`
的节点会变成 MCP server `museloop-node-b`。然后你用日常语言让指挥者观察或行动——
它就会调用正确节点的工具。

```mermaid
sequenceDiagram
    actor H as Human
    participant C as Conductor (AI agent)
    participant M as museloop-node-b (MCP server)
    participant S as node-b museloop-server

    H->>C: "Launch a developer on node-b to do X"
    C->>M: launch_session(profile, provider, task, cwd)
    M->>S: POST /sessions
    S-->>M: session + terminal id
    M-->>C: launched
    C-->>H: "Running on node-b (session ...)"

    H->>C: "Status across the fleet"
    C->>M: list_sessions (repeated per museloop-* server)
    M-->>C: sessions per node
    C-->>H: per-node summary (unreachable nodes noted, not fatal)
```

## 节点注册表

`fleet.json` 是两个表面的唯一事实来源。把 `fleet.example.json` 复制成 `fleet.json`
（已被 git 忽略），并列出你的节点：

```json
{
  "port": 9889,
  "machines": [
    { "name": "node-a", "host": "100.64.0.11", "label": "coordinator",  "role": "central" },
    { "name": "node-b", "host": "100.64.0.12", "label": "worker-linux",  "role": "agent" },
    { "name": "node-c", "host": "100.64.0.13", "label": "worker-macos",  "role": "agent" }
  ]
}
```

- **`host`** 是协调器能访问到该节点的任意地址——Tailscale 或 WireGuard IP、VPN 或
  内网 IP，或者一个 DNS 名。（示例值是保留的 `100.64.0.0/10` CGNAT 段里的占位符，
  请换成你自己的。）
- **`port`** 默认为 `9889`（museloop 的服务器端口），可以按节点覆盖。
- **`name`** 是你在 `fleet`、面板和指挥者里称呼该节点的方式。
- **`label`** / **`role`** 可选，供面板显示用。

## 传输与安全

> **⚠️ 节点的 `museloop-server` 是一个无鉴权的命令执行面。**
> 任何能访问 `host:port` 的人都能在该节点上启动并驱动智能体——那等于完整的命令执行。
> 内网是*唯一*保护它的东西。
> 把每个节点——以及面板——都留在内网 / VPN 上，**绝不要把节点的端口或面板暴露到
> 公网**。

- **任何内网都行。** 协调器只需要能在 `host:port` 访问每个节点。Tailscale、
  WireGuard、VPN、SSH 隧道或可信内网都可以——传输方式由你决定，不是本示例的要求。
- **网络就是信任边界。** 每个节点的 `museloop-server` 都绑定到它的内网地址，而且在本
  示例中节点上**没有逐请求的 API 鉴权**（见上面的提示框）。只把节点绑定到内网地址。
- **bootstrap 可能绑定到公网地址——请设置 `MUSELOOP_BIND_HOST`。** `bootstrap.sh` 的
  绑定地址选择顺序是 `MUSELOOP_BIND_HOST` → Tailscale IP → 默认路由 IP。在默认路由
  走*公网*网卡的云主机 / VPS 上（且 Tailscale 没起），最后这个兜底会把无鉴权的
  `museloop-server` 绑定到公网 IP。在给任何有公网连接的主机做 bootstrap 之前，把
  `MUSELOOP_BIND_HOST` 设成内网 / VPN 地址（或确认 Tailscale 已启动）。
- **面板提供可选的鉴权；节点没有。** Web 面板默认同样无鉴权，所以只要你把它绑定到
  loopback 之外，就要设置 **`MUSELOOP_PANEL_TOKEN`**——之后每个请求都需要这个共享
  密钥（HTTP Basic 密码或 `Bearer`）。它保护的是面板自己的端口；不会给它扇出到的
  节点加上鉴权，那些节点仍然依赖内网。参见
  [`panel/README.md`](../examples/fleet/panel/README.md#security)。
- **`MUSELOOP_ALLOWED_HOSTS` 不是鉴权。** 它是由 `TrustedHostMiddleware` 强制执行的
  `Host` 头允许名单（防 DNS rebinding 的缓解措施），既不是网络 / 端口暴露控制，也不是
  对等端鉴权。若要在节点前做真正的鉴权，请用 museloop 的 OAuth 层
  （`AUTH0_DOMAIN` / `MUSELOOP_AUTH_JWKS_URI`）。
- **最小权限。** 用只拥有你打算给予的智能体权限的用户来运行 `museloop-server`。
  原始 PTY attach WebSocket 按 museloop 的设计只允许 loopback 访问；协调器用的是
  更高层的 REST 表面（message 加一组固定的控制键），而不是任意按键注入。

## 运维

完整安装在 [`examples/fleet/README.md`](../examples/fleet/README.md) 里。简而言之：

```bash
# 1. On each machine — become a fleet node:
bash examples/fleet/deploy/bootstrap.sh

# 2. On the coordinator — register nodes:
cd examples/fleet && cp fleet.example.json fleet.json    # then edit

# 3a. Drive with the AI conductor:
python3 bin/render-mcp-config.py && bin/fleet-conductor

# 3b. …or the web panel:
cd panel && uv sync && uv run fleet-panel            # http://127.0.0.1:9888
```

临时从 shell 里操作：

```bash
examples/fleet/bin/fleet list
examples/fleet/bin/fleet exec node-b session list
```
