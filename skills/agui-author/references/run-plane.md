# AG-UI 运行面参考

运行面（`POST /agui/v1/run`）提供了一套标准的 AG-UI 线格式，用来把一个 museloop 会话的
驱动与观察合并成单条 SSE 流。

## 端点

```
POST /agui/v1/run
Content-Type: application/json

{
  "threadId": "<thread id>",
  "runId": "<run id>",
  "messages": [],
  "resume": [{"interruptId": "...", "status": "resolved", "payload": {"approved": true}}]
}
```

`threadId`、`runId` 和 `messages` 是必填的（`messages` 传空数组也合法，它不会被读取）。
`resume[]` 可选。每一项需要 `interruptId`、`status`（`resolved` 或 `cancelled`，其中
`cancelled` 表示驳回）和形如 `{"approved": true|false}` 的 `payload`，在打断提供编辑选项时还要
带上 `"editedArgs": "..."`（编辑后的回答文本）。请求体不是合法的 `RunAgentInput` 时，
在流开始之前就返回 HTTP 422。

**前置条件：** `MUSELOOP_AGUI_ENABLED=true`

## 能力

`GET /agui/v1/capabilities` 返回运行面的 AG-UI 1.0 `AgentCapabilities` 对象，客户端可以在
发起运行之前先查清楚运行面支持什么。和其它 AG-UI 路由一样，未设置 `MUSELOOP_AGUI_ENABLED`
时返回 404，开启鉴权时还需要 `museloop:read` 权限。字段没写出来表示"未声明"，而不是
"不支持"。完整对象见 `docs/agui.md`（Capabilities 一节）。

## 生命周期帧

每次运行都会结束，响应体在最后一帧之后立刻关闭（标准的 AG-UI 客户端只在响应体结束时才认为
一次运行完成）：

| 情形 | 帧 |
|---|---|
| 有待处理的打断 | `RUN_STARTED`、`STATE_SNAPSHOT`、`RUN_FINISHED`（`outcome: interrupt`） |
| 没有待处理项 | `RUN_STARTED`、`STATE_SNAPSHOT`、`RUN_FINISHED`（`outcome: success`） |
| `resume[]` 已投递，没有剩余待处理项 | `RUN_STARTED`、`STATE_SNAPSHOT`、`RUN_FINISHED`（`outcome: success`） |
| `resume[]` 已投递，其他打断仍待处理 | `RUN_STARTED`、`STATE_SNAPSHOT`、`RUN_FINISHED`（`outcome: interrupt`，含剩余那些） |
| `resume[]` 指向未知或已过期的打断 | 该项被跳过，服务端给一条警告，并列在 `RUN_FINISHED.result.skippedResume` 里；运行按上表某一行结束 |
| 恢复失败（请求体不对、投递失败） | `RUN_STARTED`、`RUN_ERROR` |
| 发了 `resume[]`，但服务端没有审批桥 | HTTP 404 "Approval bridge not initialized"，不产生流 |

`resume[]` 之后的 `success` 表示每个指向待处理打断的条目都已投递；被跳过的条目会被记录并
列在 `result.skippedResume` 里。它不表示 agent 已经干完活。如果 agent 再次提问，下一次运行
会把那个提问作为打断返回。实时集群活动属于常驻流 `GET /agui/v1/stream`。

### 帧类型

| 帧 | 何时出现 |
|-------|------|
| `RUN_STARTED` | 流打开，分配 run ID |
| `STATE_SNAPSHOT` | 初始集群状态（总是在 RUN_STARTED 之后） |
| `STATE_DELTA` | 集群状态增量更新 |
| `TOOL_CALL_START` | 某个编排工具被调用 |
| `TOOL_CALL_END` | 工具执行完毕（只有 `toolCallId`） |
| `TOOL_CALL_RESULT` | 工具输出 |
| `CUSTOM`（`name: "museloop.generative_ui"`） | 你的 `emit_ui` 意图，`value` = `{component, props, ...}` |
| `RUN_FINISHED` | 运行结束：`outcome.type` 是 `success`，或者 `interrupt`（待处理的审批提示列在 `outcome.interrupts` 里，见「打断」） |
| `RUN_ERROR` | 错误（投递失败、超时等） |

### 心跳

在投影实时事件期间，运行面按可配置的间隔（默认 15 秒，环境变量
`MUSELOOP_AGUI_HEARTBEAT_SECONDS`）发出 `:keep-alive` SSE 注释，防止代理超时。实时投影只对
向 `run_plane_stream` 注入事件源的嵌入方可用；`POST /agui/v1/run` 没有。

## 打断

终端进入 `WAITING_USER_ANSWER` 时，museloop 会记录一次打断。下一次运行以 `RUN_FINISHED`
结束，其 `outcome.interrupts` 列出它。打断不是独立事件，也没有 `type` 字段（1.0 schema
关闭了 `Interrupt`，多一个键就非法）。下面是一条真实的运行面帧，由一个 `kiro_cli` 终端
抛出打断：

```json
{
  "type": "RUN_FINISHED",
  "threadId": "thread-m13",
  "runId": "run-m13",
  "outcome": {
    "type": "interrupt",
    "interrupts": [
      {
        "subagentRunId": "terminal:aaaa1111",
        "id": "262ec508-7e0e-4c0a-977b-51d9585bc63d",
        "reason": "kiro:permission_request",
        "message": "",
        "responseSchema": {
          "type": "object",
          "properties": {
            "approved": {"type": "boolean", "description": "true=approve, false=deny"},
            "editedArgs": {
              "type": "string",
              "description": "edited answer text, typed into the agent's prompt in place of yes/no"
            }
          },
          "required": ["approved"]
        },
        "metadata": {
          "provider": "kiro_cli",
          "terminalId": "aaaa1111",
          "sessionName": "s-1",
          "options": ["approve", "deny", "edit"]
        }
      }
    ]
  }
}
```

- `reason` 在顶层：归类后的提问，格式为 `<provider>:<kind>`。
- `message` 是 museloop 能提取到的提问文本，可能为空。
- `metadata` 存放 museloop 自己的信息：`provider`、`terminalId`、`sessionName`，以及该提问
  提供的 `options`。
- `subagentRunId` 是 `terminal:<id>`，即常驻流（`GET`/`POST /agui/v1/stream`）给该终端的
  `SUBAGENT_STARTED` 用的 id，客户端可以据此把提问对应到它已经在展示的那次调用。打断没有
  对应终端时这个字段是缺失，绝不会是 null。`RUN_*` 帧从不带它。
- `expiresAt` 只在 museloop 知道截止时间时出现，目前没有。

`responseSchema` 按打断逐个构造。`editedArgs` 只在该打断提供 `edit` 时出现，它是要输入到
agent 提示里的编辑后回答文本，不是替换工具参数。

### 恢复打断

**通过运行面：** 在新的 `POST /agui/v1/run` 请求里带上 `resume`：
```json
{
  "threadId": "t1",
  "runId": "r1",
  "messages": [],
  "resume": [{"interruptId": "abc123", "status": "resolved", "payload": {"approved": true}}]
}
```

**通过 REST：** `POST /agui/v1/interrupts/{id}/resume`
```json
{"decision": "approve"}
{"decision": "deny"}
{"decision": "edit", "edited_text": "modified command"}
```

只有当打断的 `options` 里包含 `edit` 时才会提供 `edit`：`claude-code:permission_request`
只提供批准和驳回，对它做 `edit` 决定会被拒绝（REST 上 422，运行面上 `RUN_ERROR`），而且
发生在任何输入之前，打断保持待处理状态。如果同一个打断的批准或驳回投递已经在路上，后来的
`edit` 会并入那次投递并返回该决定的结果，其中会写明实际投递的决定；`edit` 本身不会被输入。

### 错误处理

- 投递失败 → `RUN_ERROR` 帧（可重试）
- 打断已过期（终端已经往下走了）→ 对它的回答被跳过，服务端给一条警告，对应的
  `status: "cancelled"` 条目也被静默跳过。无论哪种情况，运行都会继续，并以 `RUN_FINISHED`
  结束（`success`，或者还有其他待处理项时是 `interrupt`）。没有 `expired` 这种结果。当一次
  记录存在超过 5 分钟之后又抛出新的打断时，已解决的记录会被淘汰；如果登记表超过上限会更早
  淘汰。此后该 id 就是未知的：条目被跳过并给出警告，运行继续，仍然待处理的内容会再次上报。
- 被跳过的条目也会在带内上报，出现在 `RUN_FINISHED` 上：
  `"result": {"skippedResume": [{"interruptId": "<id>", "reason": "unknown" | "expired"}]}`。
  被淘汰的 id 报成 `unknown`。这里只有 id 和原因，绝不包含提问文本。没有条目被跳过时就没有
  `result` 键。`skippedResume` 只出现在 `RUN_FINISHED` 上；以 `RUN_ERROR` 退出的运行不带这个
  列表。已过期打断对应的 `cancelled` 条目，以及重复发送的已解决打断的回答，都不会列在其中。
- 入口未开启 → HTTP 404（不是 403）

## 重放约定

每次连接 `GET`/`POST /agui/v1/stream` 都是一次新的 AG-UI 运行。游标（museloop 的扩展）
只决定这次运行先叙述缓冲区里的哪些记录，在它的 `STATE_SNAPSHOT` 之前：

- `since`（GET 上的 `?since=`，POST 上的 `forwardedProps.museloop.since`）必须是合法的
  ISO-8601（按时间比较，不是字典序）；格式错误 → HTTP 400
- `Last-Event-ID`（浏览器 `EventSource` 自己会发）重放该 id 之后的记录
- 多帧记录除了最后一帧都会拿到派生 id（`<rid>.<i>`）；用 `<rid>.<i>` 作游标会整条重放该记录
- `?framing=museloop-legacy` 提供已废弃的 1.0 之前的线格式，`AguiStreamReader` 请求的就是它

## 观察流（只读）

```bash
# Watch live events
curl -N 'http://localhost:9889/agui/v1/stream'

# Replay from a timestamp
curl -N 'http://localhost:9889/agui/v1/stream?since=2026-07-21T00:00:00Z'
```

## 相关文档

- `docs/agui.md`——完整的 AG-UI 参考文档
- `examples/ag-ui/ag-ui-stock-client-live/`——标准 `@ag-ui/client` HttpAgent 演示
- `examples/ag-ui/ag-ui-meta-dogfood/`——通过流抓下来的真实集群
