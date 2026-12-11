---
sidebar_position: 3
---

# 编排模式

museloop 提供三个以 MCP 工具形式暴露的编排原语。每种模式对应不同的协调需求——同步委派、异步 fire-and-forget，或者智能体之间的直接消息传递。

## 模式对比

| | **Handoff** | **Assign** | **Send Message** |
|---|---|---|---|
| 执行方式 | 同步——调用方阻塞 | 异步——立即返回 | 异步——投递到收件箱 |
| Worker 生命周期 | 创建、使用，成功后自动删除 | 创建后独立运行 | 面向已存在的终端 |
| 结果投递 | 把返回值交给调用方 | worker 通过 `send_message` 回传结果 | 收件箱队列，在 IDLE 时投递 |
| 适用场景 | 顺序流水线的各步骤 | 并行的独立任务 | 持续协作、蜂群 |

## Handoff（同步）

**把控制权交给 worker 智能体，并等它的结果。**

```
Supervisor ──handoff──▶ Worker spawned
     │                      │
     │  (blocks)            │ processes task
     │                      │
     │◀──── result ─────────│
     │                  Worker auto-deleted
     ▼
Supervisor continues
```

### 行为

1. 用指定的 agent profile 创建新终端。
2. 发送任务消息，等待 worker 到达 COMPLETED 状态。
3. 取出 worker 的输出，返回给调用方。
4. 自动删除 worker 终端（scrollback 会保存下来，供 `museloop terminal restore` 使用）。

### 适用场景

- 每一步都依赖上一步结果的顺序工作流。
- 代码审查链（写代码，再审查，再修问题）。
- 任何必须先拿到结果才能继续的任务。

### MCP 工具签名

```
handoff(
  agent_profile: str,      # 例如 "developer"
  message: str,            # 要执行的任务
  timeout: int = 600,      # 等待秒数（1-3600）
  working_directory: str = None,  # 需要 MUSELOOP_ENABLE_WORKING_DIRECTORY=true
  engine: str = None,      # 显式指定 Kiro 引擎（v2 或 v3）
  model: str = None,       # 覆盖智能体所用的模型
  use_worktree: bool = False,  # 给被派发方单开一个 git worktree
  target_host: str = None, # 派到别的节点
  description: str = None  # 被派发方的职责说明
)
```

## Assign（异步）

**拉起一个独立干活的 worker 智能体，立即返回。**

```
Supervisor ──assign──▶ Worker spawned
     │                      │
     │  (returns ID)        │ processes task
     │                      │
     │  (continues)         │
     │                      │ done
     │◀── send_message ─────│ (worker calls back)
     ▼
Supervisor reads result from inbox
```

### 行为

1. 创建新终端，把带回调说明的任务发出去，立即返回终端 ID。
2. supervisor 的终端 ID 会自动附加到任务消息里（用 `MUSELOOP_ENABLE_SENDER_ID_INJECTION=false` 可关闭），并记录为 worker 终端上的 `caller_id`。有一个例外：发给 **kiro-cli** worker 的任务若以 `@` 开头（形如 `@agent-sop:code-analysis query="..."` 的 prompt 调用），会原样投递，因为 kiro 会把后面任何文本都读成参数值。这类 worker 拿不到 museloop 的回调说明，所以 SOP 或其参数必须自己交代用 `send_message` 回报（省略 `receiver_id` 仍会路由到派工的终端）。其他 provider 的 worker 会把开头的 `@path` 读成文件引用，并保留其后的内容。
3. 完成后，worker 用 `send_message` 回传结果——省略 `receiver_id` 会自动把答复路由到派工的终端。
4. supervisor 忙时，消息在它的收件箱里排队。

### 回调保证

默认（`expect_callback=true`）下，supervisor 总能收到回音。worker 创建时服务端就记下这次派工，任务投递出去之后，服务端盯着这个 worker：

- 若 worker 转空闲却没调 `send_message`，服务端把它最后一段回复转发到 supervisor 的收件箱。消息以 `[museloop auto-forward]` 开头，写明 worker 及其 profile，说明文本是从终端读出来的、可能不完整，并给出继续（向该 worker `send_message`）或关掉它（`delete_terminal`）的命令。
- 转发会等到 worker 已开始处理最后投递给它的那条消息，所以 supervisor 不会拿到更早那条消息的答案。开启 `MUSELOOP_EAGER_INBOX_DELIVERY=true` 时，消息可能在 worker 一轮处理的中途送达，此时转发出去的可能是那一轮的答案。若 worker 在消息投递后 300 秒内毫无动静（`MUSELOOP_DELEGATION_PICKUP_TIMEOUT_SECONDS`），可能是消息没被取走，也可能是那一轮太快来不及显现；服务端此时会连同说明这一点的抬头一起转发最后一段回复，并要求 supervisor 先检查 worker 终端再重发。
- 若 worker 在回复前被删除或进入错误状态，supervisor 会收到 `[museloop worker ended]` 通知，还能读到 worker 最后一段回复时一并附上。如果是错误状态，通知会说明 worker 可能仍在运行。
- 若发给 worker 的消息投不出去（终端在对话框之外拒绝输入，或粘贴失败），或 museloop-server 在任务投递前重启，supervisor 会收到 `[museloop delivery failed]` 通知，写明是哪个 worker，并要求先检查它的终端再重发。
- worker 正在等它派出的 sub-worker 时不会转发，直到那个 sub-worker 回复。
- worker 发给 supervisor 的任何消息都算答复，等待随即结束，包括进度说明或提问。若 worker 之后转空闲而没有最终答复，则不再转发别的内容。
- 没有 `send_message` 工具的 worker（它 CLI 加载的任何 MCP 配置里都没有 `museloop-mcp-server`）仍会在任务文本里拿到回报指令；它转空闲时，其最后一段回复会被转发。

要 fire-and-forget 的 worker，传 `expect_callback=false`。对你没有派工的终端，在等它回复时给 `send_message` 传 `expect_reply=true`。

范围：该保证只覆盖本机派工。跨节点派工（`target_host`）与弹性 worker 不在覆盖内。多个空闲终端互相等待形成的环会被记入日志，但不会被解开。

### 适用场景

- 并行执行——把 N 个任务并发派给 N 个 worker。
- 时序不关键的 fire-and-forget 操作。
- 长耗时任务，supervisor 该腾出手干别的。

### MCP 工具签名

```
assign(
  agent_profile: str,      # 例如 "developer"
  message: str,            # 要执行的任务
  working_directory: str = None,  # 需要 MUSELOOP_ENABLE_WORKING_DIRECTORY=true
  engine: str = None,      # 显式指定 Kiro 引擎（v2 或 v3）
  model: str = None,       # 覆盖智能体所用的模型
  use_worktree: bool = False,  # 给 worker 单开一个 git worktree
  target_host: str = None, # 派到别的节点
  description: str = None, # worker 的职责说明
  expect_callback: bool = True  # worker 转空闲而未回复时，转发它最后一段回复
)
```

## Send Message（直接）

**把消息投递到已存在终端的收件箱。**

```
Agent A ──send_message──▶ Agent B's inbox
                              │
                              │ (delivered when B is IDLE)
                              ▼
                          Agent B processes message
```

### 行为

1. 把消息排进目标终端的收件箱（存在 SQLite 中，状态 PENDING）。
2. 接收方是 IDLE 或 COMPLETED 时，立即尝试投递。
3. 接收方忙时，消息保持 PENDING，直到 InboxService 检测到状态转为 IDLE/COMPLETED。
4. 对处理期间会缓冲输入的 provider（如 Claude Code）支持**即时投递**——设 `MUSELOOP_EAGER_INBOX_DELIVERY=true`。

### 适用场景

- 智能体之间的多轮对话。
- 智能体互相协作、交换结果的蜂群模式。
- 给正在跑的 worker 发指令，而不必等它完成。

### MCP 工具签名

```
send_message(
  message: str,              # 消息内容
  receiver_id: str = None,   # 目标终端 ID（8 位十六进制）；省略则路由到调用方的上级
  expect_reply: bool = False # 终端转空闲而未回复时，转发它最后一段回复
)
```

省略 `receiver_id` 时，消息路由到调用终端的 `caller_id`（即通过 `assign` 拉起它的那个终端）。

## 组合模式

三种模式可以自然组合。一个常见配方：

```
Supervisor:
  1. assign("analyst", "Analyze sales data")     # 并行 worker 1
  2. assign("analyst", "Analyze user data")      # 并行 worker 2
  3. handoff("reporter", "Create report template") # 同步：取模板
  4. 从收件箱等 analyst 的结果
  5. handoff("reporter", "Fill template with: ...")  # 同步：最终报告
```
