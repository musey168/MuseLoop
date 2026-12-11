---
sidebar_position: 1
---

# 架构

museloop 实现的是 **supervisor-worker** 多智能体系统：一个 supervisor 智能体把任务派给专门的 worker 智能体，每个 worker 都跑在会话里独立的终端中。终端由 herdr-core 托管。通信走 Model Context Protocol（MCP），运行时由一条事件驱动管线驱动，各环节通过中央 pub/sub 事件总线相连。

## Supervisor-Worker 模式

```
┌─────────────────────────────────────────────────────────┐
│                    Supervisor Agent                       │
│           (orchestration logic, task routing)             │
└────────┬───────────────────┬───────────────────┬─────────┘
         │ handoff/assign    │ send_message      │
         ▼                   ▼                   ▼
┌──────────────┐    ┌──────────────┐    ┌──────────────┐
│   Worker 1   │    │   Worker 2   │    │   Worker N   │
│ (herdr-core) │    │ (herdr-core) │    │ (herdr-core) │
│  claude_code │    │   kiro_cli   │    │    codex     │
└──────────────┘    └──────────────┘    └──────────────┘
```

- **supervisor** 持有编排上下文，把领域工作派出去。
- 每个 **worker** 都是一个完整的 CLI 智能体进程，有自己的终端、认证和工具。
- worker 可以在同一个会话里跑不同 provider（跨 provider 编排）。
- 人随时可以在 Web 界面打开任意会话，观察或介入。

## 事件驱动管线

终端输出流过一条四阶段管线，各阶段由中央事件总线相连。没有哪个服务直接调用另一个服务，总线是唯一的中间机制。

```
┌─────────────┐         ┌───────────────────────────┐         ┌──────────────┐
│ Terminal I/O│─publish─▶│        EVENT BUS          │─subscribe▶│  LogWriter   │
│  (thread)   │ terminal.│  pub/sub with wildcard    │ terminal. │   (async)    │
│             │ {id}.    │  topic matching           │ {id}.     │              │
│ herdr-core ─ │ output   │                           │ output    │ per-terminal │
│terminal.read│         │                           │           │ debug logs   │
└─────────────┘         │                           │           └──────────────┘
                         │                           │
                         │                           │─subscribe─▶┌───────────────┐
                         │                           │  terminal.  │ StatusMonitor │
                         │                           │  {id}.      │   (async)     │
                         │◀──────────────────────────│  output     │               │
                         │  publish: terminal.{id}.  │             │ rolling 8KB   │
                         │  status                   │             │ buffer +      │
                         │                           │             │ pattern detect│
                         │                           │             └───────────────┘
                         │                           │
                         │                           │─subscribe─▶┌──────────────┐
                         │                           │  terminal.  │ InboxService │
                         │                           │  {id}.      │   (async)    │
                         │                           │  status     │              │
                         └───────────────────────────┘             │ delivers     │
                                                                   │ queued msgs  │
                                                                   └──────────────┘
```

### 管线各阶段

| 阶段 | 职责 | 发布 | 订阅 |
|-------|------|-----------|------------|
| **终端输出读取** | 从终端后端取终端输出（herdr-core 后端走 `terminal.read`）。每个终端一个线程，把高频小片段合并成批量事件。 | `terminal.{id}.output` | -- |
| **StatusMonitor** | 状态判定：把输出累积进 8 KB 的滚动缓冲，跑 provider 特定的模式匹配；herdr-core 后端直接用后端原生上报的状态（`working`、`blocked`、`idle`、`done`）。 | `terminal.{id}.status` | `terminal.{id}.output` |
| **LogWriter** | 把终端输出追加到每个终端各自的日志文件，供调试用。写入做批处理，避免突发流量下的 I/O 压力。 | -- | `terminal.{id}.output` |
| **InboxService** | 终端转入 IDLE 或 COMPLETED 时，投递收件箱里排队的消息。herdr-core 后端由 `HerdrAppInboxService` 接手，投递由 herdr-core 的事件流触发。 | -- | `terminal.{id}.status` |

### 中央事件总线

事件总线（`services/event_bus.py`）提供：

- **通配符主题匹配** —— 订阅 `terminal.*.output` 就能收到所有终端的输出。
- **线程安全发布** —— FifoReader 线程通过 `loop.call_soon_threadsafe` 发布。
- **异步消费** —— 消费者 await 有界的 `asyncio.Queue` 实例。
- **背压** —— 每个订阅者有队列上限（可用 `MUSELOOP_EVENT_BUS_MAX_QUEUE_SIZE` 配置，默认 1024），溢出时丢弃并记日志。

## 控制面

museloop 提供五个互相独立的界面，用来控制编排运行时：

| 控制面 | 接口 | 适用场景 |
|---------------|-----------|----------|
| **CLI** | `museloop session`、`museloop launch`、`museloop shutdown` | 脚本、CI 管线、快速 shell 操作 |
| **Web UI** | 浏览器访问 `localhost:9889` | 可视监控、交互式管理 |
| **museloop-ops-mcp** | 外部智能体调用 MCP 工具 | 智能体驱动智能体管理（主智能体拉起并监控 museloop 会话） |
| **Fleet CLI** | `museloop fleet`、`museloop worker` | 管理跑在别处的智能体，每个 worker 配一个 `museloop-server` |
| **Plugins** | `museloop-server` 内的 Python observer 扩展 | 出站事件推送（Discord、Slack、webhook、审计日志） |

前三项和插件都围绕着本机上的 `museloop-server`。
Fleet CLI 是例外：它通过集群的 worker broker 打到*远端*
`museloop-server` 上同样的路由族，所以这张表下面讲的东西都不在它的路径上。
命令见 [CLI 命令](../reference/cli-commands.md#museloop-fleet)，各控制面的对比见
[控制面](https://github.com/musey168/museloop/blob/main/docs/upstream/control-planes.md)。

## 组件栈

```
┌──────────────────────────────────────────────────────────────────┐
│                        Control Planes                              │
│   CLI Commands  │  Web UI (:9889)  │  museloop-ops-mcp  │  Plugins    │
└────────────────────────────┬─────────────────────────────────────┘
                             │
                      ┌──────▼──────┐
                      │   FastAPI   │
                      │  HTTP API   │
                      │  (:9889)    │
                      └──────┬──────┘
                             │
                      ┌──────▼──────────────────┐
                      │     Services Layer       │
                      │  session_service         │
                      │  terminal_service        │
                      │  inbox_service           │
                      │  flow_service            │
                      │  memory_service          │
                      │  event_bus               │
                      └──────┬──────────────────┘
                             │
               ┌─────────────┴─────────────┐
               │                           │
        ┌──────▼──────┐             ┌──────▼──────┐
        │   Clients   │             │  Providers  │
        │  hc_rpc.py  │             │  kiro_cli   │
        │  database   │             │  claude_code│
        └──────┬──────┘             │  codex      │
               │                    │  + 10 more  │
        ┌──────┴──────┐             └─────────────┘
        │herdr-core / │
        │   SQLite    │
        └─────────────┘
```

## 关键设计原则

- **会话隔离** —— 每个智能体跑在自己的终端里，拥有唯一的 `MUSELOOP_TERMINAL_ID`。上下文干净分离，避免互相污染。
- **不绑定 provider** —— 抽象的 `BaseProvider` 接口意味着任何能在终端里跑的 CLI 工具都能被编排。
- **事件驱动** —— 状态检测和消息投递都是响应式的，由 pub/sub 总线驱动。底下还垫着两个慢速轮询循环作为兜底：一个 OpenCode 收件箱轮询器，以及一个周期性扫描，对宽限期之后仍挂起的消息重试投递。
- **本地优先** —— 完全跑在你自己机器上，不依赖云。服务端默认绑定 `127.0.0.1`。
- **保留 CLI 全部能力** —— 智能体就是真实的 CLI 进程，原生特性都还在（Claude Code 子智能体、Kiro 自定义智能体、provider 认证）。
