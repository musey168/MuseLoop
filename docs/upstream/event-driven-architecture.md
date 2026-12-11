# 事件驱动架构

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

## 概述

museloop 采用事件驱动架构处理终端输出、检测状态以及投递收件箱消息。终端输出流经一条由组件构成的流水线，这些组件通过一个进程内发布/订阅事件总线相连。

## 架构

```
┌───────────────────┐  publish    ┌──────────────────────────┐  subscribe  ┌─────────────┐
│ FifoReader        │────────────▶│        EVENT BUS         │────────────▶│ LogWriter   │
│ (thread)          │  terminal.  │                          │  terminal.  │ (async)     │
│                   │  {id}.      │  pub/sub with wildcard   │  {id}.      │             │
│ tmux pipe-pane    │  output     │  topic matching          │  output     │ writes to   │
│  ▼ Named FIFO     │             │                          │             │ log files   │
│  ▼ os.read()      │             │                          │             └─────────────┘
└───────────────────┘             │                          │
                                  │                          │  subscribe  ┌───────────────┐
                                  │                          │────────────▶│ StatusMonitor │
                                  │                          │  terminal.  │ (async)       │
                                  │                          │  {id}.      │               │
                                  │                          │  output     │ rolling buffer│
                                  │                          │             │ + detection   │
                                  │                          │◀────────────│               │
                                  │                          │  publish    └───────────────┘
                                  │                          │  terminal.
                                  │                          │  {id}.
                                  │                          │  status
                                  │                          │
                                  │                          │  subscribe  ┌─────────────┐
                                  │                          │────────────▶│InboxService │
                                  │                          │  terminal.  │ (async)     │
                                  │                          │  {id}.      │             │
                                  │                          │  status     │ delivers    │
                                  └──────────────────────────┘             │ messages    │
                                                                           └─────────────┘
```

```mermaid
graph LR
    subgraph FifoReader ["FifoReader (thread)"]
        FR1[tmux pipe-pane]
        FR2[Named FIFO]
        FR3[os.read]
        FR1 --> FR2 --> FR3
    end

    EB["EVENT BUS — pub/sub with wildcard topic matching"]

    subgraph LogWriter ["LogWriter (async)"]
        LW[writes to log files]
    end

    subgraph StatusMonitor ["StatusMonitor (async)"]
        SM[rolling buffer + detection]
    end

    subgraph InboxService ["InboxService (async)"]
        IS[delivers messages]
    end

    FifoReader -- "terminal.{id}.output" --> EB
    EB -- "terminal.{id}.output" --> LogWriter
    EB -- "terminal.{id}.output" --> StatusMonitor
    StatusMonitor -- "terminal.{id}.status" --> EB
    EB -- "terminal.{id}.status" --> InboxService
```

所有服务间通信都通过事件总线流转。在处理事件时，任何服务都不直接调用另一个服务——总线是唯一的代理机制。

## 事件总线（`services/event_bus.py`）

事件总线是连接所有发布者与消费者的**核心代理机制**。它实现了一个进程内发布/订阅路由器，具备通配符主题匹配、线程安全发布，以及通过 `asyncio.Queue` 进行的异步消费。

流水线中的每个组件都只通过事件总线通信——发布者从不直接调用消费者。这让组件彼此解耦，允许在不修改发布者的情况下新增消费者，并确保数据在系统中清晰流动。

**主题（Topics）：**

| 主题 | 发布者 | 消费者 |
|-------|----------|-----------|
| `terminal.{id}.output` | FifoReader | StatusMonitor, LogWriter |
| `terminal.{id}.status` | StatusMonitor | InboxService |

**订阅模式：**

- 精确匹配：`terminal.abc12345.output`
- 通配符：`terminal.*.output`（匹配任意终端 ID）

**线程安全：** 发布者可以从任意线程调用 `bus.publish()`。事件总线使用 `loop.call_soon_threadsafe()` 将事件派发到启动时通过 `bus.set_loop()` 注册的 asyncio 事件循环中。

## 组件角色

每个服务都有一个明确定义的角色：**发布者**、**消费者**或**两者兼具**：

| 组件 | 角色 | 订阅 | 发布 |
|-----------|------|---------------|--------------|
| **FifoReader** | 仅发布者 | —（从 OS FIFO 读取） | `terminal.{id}.output` |
| **StatusMonitor** | 发布者 + 消费者 | `terminal.*.output` | `terminal.{id}.status` |
| **LogWriter** | 仅消费者 | `terminal.*.output` | — |
| **InboxService** | 仅消费者 | `terminal.*.status` | —（通过 `send_input` 投递） |

- **纯发布者**（FifoReader）是向总线注入事件的数据源。
- **纯消费者**（LogWriter、InboxService）对事件做出反应并执行副作用（写日志、投递消息）。
- **发布者 + 消费者**（StatusMonitor）转换事件：它消费原始输出、推导状态，并为下游消费者发布状态变更事件。

> **警告：线程与事件循环纪律。** 发布者和消费者实现必须在管理线程时格外小心。FifoReader 运行在一个专用的 OS 线程中（在 FIFO 上阻塞式 `os.read`），并通过 `call_soon_threadsafe` 将事件发布到 asyncio 循环。所有消费者（`StatusMonitor`、`LogWriter`、`InboxService`）都作为 asyncio 任务运行在主事件循环上。消费者的 `run()` 方法必须**始终让出控制权给事件循环**（通过 `await queue.get()`），并避免执行会阻塞其他消费者处理事件的长时同步操作。如果某个消费者需要执行阻塞式 I/O，应通过 `asyncio.to_thread()` 将其卸载到线程池。

## 组件

### FIFO 读取器（`services/fifo_reader.py`）—— 发布者

为每个终端创建一个命名管道（FIFO），并启动一个守护读取线程。tmux 的 `pipe-pane` 把终端输出写入 FIFO；读取器每次读取 4KB 分块，并发布 `terminal.{id}.output` 事件。

分块在发布前会被**合并（coalesced）**（`_COALESCE_WINDOW = 50ms`）。kiro-cli 等 TUI provider 以约 10 fps 的速度播放一个旋转指示器（spinner），每一帧都是一次独立的 FIFO 写入——若对每次原始读取都发布一个事件，会撑爆共享的 1024 槽异步队列，并在动画噪声中丢弃 worker 的状态转换。把每 50ms 的分块合并成一个事件，可在突发期将发布频率降低约 20 倍，同时仍远低于 StatusMonitor 200ms 的静默去抖阈值，因此状态检测不受影响。每批 64KB 的硬上限可防止在持续高压突发（例如流式 LLM 输出）下无界增长。当写入方空闲时（select 无返回），待处理字节会自动刷新，因此暂停的写入方绝不会滞留数据。

### 状态监视器（`services/status_monitor.py`）—— 发布者 + 消费者

订阅 `terminal.*.output`。为每个终端将输出累积到一个滚动缓冲区（服务器设置 `state_buffer_max`，默认 32KB，见 `docs/configuration.md`），通过已注册的 provider 检测状态（在终端注册 provider 之前返回 `UNKNOWN`），并在状态变化时发布 `terminal.{id}.status`。它也是当前终端状态的唯一权威来源。

渲染屏幕检测（`MUSELOOP_PYTE_STATUS`，对通过 `supports_screen_detection` 选择加入的 provider 默认开启）在两个边沿运行：上升沿，即输出在静默期后恢复时；以及静默，即 `PYTE_QUIESCENCE_DELAY_S`（0.2 秒）内没有分块到达时。检测绝不在突发中途运行，这正是避免半绘制帧导致状态抖动的原因。然而，每秒重绘旋转指示器的 TUI 永远不会进入静默，因此在仅边沿检测下，一个 Codex worker 在整个回合中都读到 IDLE：上升沿的那一帧仍显示上一个就绪状态，之后在回合结束前不再运行任何检测。于是，当一个终端正在突发且尚未被判定为 PROCESSING 时，监视器会以最多每 `PYTE_MIDBURST_PROBE_S`（1.0 秒，环境变量 `MUSELOOP_PYTE_MIDBURST_PROBE_S`）一次的频率探测合成屏幕，并且**只**采纳来自该帧的 PROCESSING 判定；就绪状态仍等待静默，sticky-latch 规则保持不变。

该探测调用 `probe_processing_from_screen()`，一个无副作用的谓词，且只对通过 `supports_midburst_processing_probe` 选择加入的 provider（目前是 Codex）调用。它刻意不调用完整检测器：丢弃一个非 PROCESSING 的判定并不会撤销某些检测器在得出该判定过程中所提交的回合记账，而半绘制帧恰恰是这些记账出错的地方。未选择加入的 provider 保持仅边沿检测。

`get_status()` 中每次轮询的 PROCESSING 复检有一个配套的选项加入 `status_recheck_uses_screen`（目前是 Codex 和 Claude Code）：该 provider 从合成屏幕而非原始滚动缓冲区重新读取，且该判定会被复用直到有新输出到达（`_redetect`）。其他所有 provider 保持原始复检。

两个语义不同的缓冲区重置原语：

- **`reset_buffer(terminal_id)`** —— 清空滚动字节缓冲区，并且一并抹除 `_last_status` 与 `_allow_processing_revert` 武装位。用于在同一 `terminal_id` 上重启另一种 CLI 模式的 provider（例如 Kiro 的 TUI → `--legacy-ui` 回退），此时过往状态被刻意遗忘。
- **`clear_rolling_buffer(terminal_id)`** —— 只清空字节缓冲区，保留 `_last_status` 与武装位。用于 `terminal_service.send_input` 丢弃任务前的陈旧空闲占位符（kiro-cli 2.11 的 TUI 始终在原始缓冲区中保留 `"ask a question or describe a task"`），而不会抹掉 `notify_input_sent` 刚设置的 sticky-latch 武装位。若没有这一区分，清空缓冲区会悄悄消耗掉该武装位，随后的 IDLE→PROCESSING 转换就会被 latch 阻挡。

### 日志写入器（`services/log_writer.py`）—— 消费者

订阅 `terminal.*.output`。将分块追加到每终端日志文件（`~/.museloop/logs/terminal/{id}.log`），用于调试。

### 收件箱服务（`services/inbox_service.py`）—— 消费者

订阅 `terminal.*.status`。在 IDLE 或 COMPLETED 时，通过 `send_input` 将最旧的待处理收件箱消息投递给终端，并更新数据库中的消息状态。

## 启动与关闭

在服务器启动期间（`api/main.py` 的 lifespan）：

1. 向事件总线注册 asyncio 事件循环：`bus.set_loop(loop)`
2. 启动消费者任务：`StatusMonitor.run()`、`LogWriter.run()`、`InboxService.run()`

在关闭期间：

1. 取消所有消费者任务
2. `asyncio.gather()` 配合 `return_exceptions=True` 等待干净退出

FIFO 读取器由 `terminal_service` 在创建/删除操作期间按终端启动/停止。
