# AG-UI 事件流

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 通过 Server-Sent Events 在 `POST` 与 `GET /agui/v1/stream` 上，把规范化后的
机群事件暴露为一次 [AG-UI](https://github.com/ag-ui-protocol/ag-ui) 1.0 run。任何 AG-UI
客户端（CopilotKit 应用、[AG-UI Dojo](https://docs.ag-ui.com/quickstart/applications)、
`@ag-ui/client`，或原生 `EventSource`）都能直接消费它，无需任何 museloop 专有的线路
代码；要渲染 museloop 自己的组件，只需要一个处理 `museloop.*` `CUSTOM` 名称的处理器。
生产端点 `POST /agui/v1/emit_ui` 让智能体可以在同一条流上编写允许名单内的
**生成式 UI**。

该表面**默认关闭**，且只含元数据（消息正文永不上线）。

## 启用 AG-UI 表面

除非启用该表面，否则 `/agui/v1/stream` 与 `/agui/v1/emit_ui` 返回 `404`：

```sh
export MUSELOOP_AGUI_ENABLED=true      # dedicated AG-UI flag
# (or MUSELOOP_MCP_APPS_ENABLED=true, which also enables it — both surfaces read the
#  same in-process event source with the same privacy boundary)
```

两个开关都不设置时，这些端点不存在，服务器与不含该功能的构建逐字节相同。

## 事件流

环境流（ambient stream）是一次 [AG-UI 1.0](https://docs.ag-ui.com/) run，它讲述
**机群**：一个 `museloop-server` 能看到的会话与终端。*runner* 是终端执行所在的位置。
没有 runner 的终端是本地的（`runner_id` 为 `null`），被放到远程 runner 上的终端携带该
runner 的 id，因此机群是本地与远程终端的合集；runner 本身没有自己的流。每一帧都是
一行 `data:`，其 JSON 携带 `type`，正如 AG-UI SSE 绑定所要求的；没有 `event:` 行。
`@ag-ui/client` 的 `HttpAgent` 这类标准客户端无需任何 museloop 代码即可读取它，
固定版本的上游 `verifyEvents` 也接受它（见[验证](#验证)）。

一段短 run，取自一致性测试（`metadata` 已裁剪）：

```text
data: {"type":"RUN_STARTED","threadId":"museloop-fleet-f1e2…","runId":"c790…","protocolVersion":"1.0",…}

data: {"type":"STATE_SNAPSHOT","snapshot":{"sessions":[],"terminals":[],…}}

id: evt-01
data: {"type":"SUBAGENT_STARTED","timestamp":1793786400000,"subagentRunId":"session:b8522a5d4d3df4e1","name":"museloop-fleet-demo",…}

id: evt-02
data: {"type":"SUBAGENT_STARTED","subagentRunId":"terminal:aaaa1111","name":"supervisor","parentSubagentRunId":"session:b8522a5d4d3df4e1",…}

id: evt-04
data: {"type":"TOOL_CALL_START","subagentRunId":"terminal:aaaa1111","toolCallId":"evt-04","toolCallName":"handoff",…}

…

data: {"type":"RUN_FINISHED","threadId":"museloop-fleet-f1e2…","runId":"c790…","outcome":{"type":"cancelled"},…}
```

有两个进入方式：

- **`POST /agui/v1/stream`**（AG-UI 绑定）。请求体是一个 `RunAgentInput`；
  `RUN_STARTED` 与 `RUN_FINISHED` 回显它的 `threadId` 与 `runId`。museloop 的选项
  放在 `forwardedProps.museloop` 里：`since`（ISO-8601）与 `maxSeconds`（1 到 3600）。
  不是合法 `RunAgentInput` 的请求体返回 `422`。不符合下面 GET 规则的 `threadId`
  （字母、数字与 `._:-`，最多 128 字符）返回 `400`，与 GET 一致。主版本不同的
  `protocolVersion` 返回 `400`；次版本更新，或 museloop 无法解析的值，会带服务端
  警告继续提供。只解析已发布的 `MAJOR.MINOR` 形式，所以 `"2"`、`"2.0.0"` 和
  `"draft"` 都是带警告提供而非拒绝。非空的 `resume` 返回 `400`：环境 run 不产生任何
  interrupt，没有可恢复的内容；应答走 run 平面（`POST /agui/v1/run`，见下文），那里
  才拥有 interrupt。输入中的 `state` 会被接受；由于流的 `STATE_DELTA` 补丁作用于
  museloop 的机群快照而不是调用方的状态，先于第一个 `STATE_SNAPSHOT` 的 delta 会被丢弃。
- **`GET /agui/v1/stream`**（给无法 POST 的 `EventSource` 用的便利接口）。
  查询参数：`threadId`（字母、数字与 `._:-`，最多 128 字符；默认
  `museloop-fleet-<uuid>`，对服务器进程固定不变）、`since`、`maxSeconds`，
  以及 `access_token`（见鉴权）。每次连接都是一次新的 run，带新的 `runId`。

### 机群快照

第一个 `STATE_SNAPSHOT` 用于初始化机群，之后的 `STATE_DELTA` 补丁保持其最新。它的键：

| 键 | 内容 |
|---|---|
| `sessions` | 每个会话的 `{id, name, status}`。任何变化都整体替换 |
| `terminals` | 每个终端的 `{id, session_name, provider, agent_profile, window, status, last_active, runner_id}`。`status` 是状态监视器最后应用到该终端的状态，尚未观测到时为 `null`（它可能与 `GET /terminals/{id}` 不同；见下文「状态」）。任何变化都整体替换 |
| `counts` | `{sessions, terminals}`。按键打补丁 |
| `scopes` | 调用方持有的作用域 |
| `profiles` | profile 目录，见下文。只出现在环境流上 |
| `host` | 主机资源，见下文。只出现在环境流、只针对本地主机、只含数值。整体替换 |

**状态。** 终端行本来没有状态列；快照加上的是状态监视器最后应用到每个终端的读数。
读取它不需要重新探测任何东西、不抓取窗格、也不写入，因此每个终端只有一次字典查找
的开销。这也意味着它**不是** `GET /terminals/{id}` 所报告内容的副本：该路由会运行
`get_status`，它会从输出缓冲区里重新探测缓存的 `processing`（像 kiro-cli 这样的 TUI
在空闲后仍可能继续输出转义序列，于是去抖动永远不触发，缓存值就一直是 `processing`），
并能通过抓取窗格救回卡死的状态。在这里做同样的事会写入状态行、发布事件并 fork 一个
进程，所以这里不做：一个没有其他方轮询的终端，在进入空闲之后仍可能显示 `processing`，
直到它的状态被下一次轮询。和那条路由一样，它把持久的延迟初始化失败显示为 `error`，
把首条消息尚未投递的终端显示为 `unknown` 而不是 `idle`。环境流在机群记录到达
（一次启动、一次杀死、一条消息）时重建快照，也在终端状态变化时重建：它监听进程内的
状态主题，状态监视器只在该主题上有变化时发布，并把变化合并为每条流每 2 秒一次刷新，
始终投递最后一次。因此单独一次状态变化会在大约 2 秒内产生一个 `STATE_DELTA`。这不新增
发布者、不新增线程、不新增定时器（流自身的等待会因此醒来），并且只在流打开期间存在，
所以未设置 `MUSELOOP_AGUI_ENABLED` 时零成本。已废弃的 legacy framing 仍然只在机群
记录到达时刷新。

开销是**按流计算**的：每条打开的流自己重建快照，就在事件循环里内联完成，这是一次
`list_sessions`（一个 tmux 子进程）加上大约 `1 + 2 * S` 次数据库读取（`S` 为会话数），
每条流至多每 2 秒一次，且只在状态变化期间发生。空闲的机群不做任何事。打开的流很多时，
一次状态变化的突发会把这份开销乘以流的数量。让所有流共享一两秒的快照缓存，或把构建
挪到线程里，都能消除这一点；这是「笔记本规则」（#519）下可能的后续工作，不属于本次改动。
单纯基于时间的缓存不足以解决：它可能返回正好在触发刷新的那次变化之前取的快照，因此
需要在状态与机群事件上失效，并且需要把作用域集合与目录开关纳入缓存键。
在事件收件箱后端（herdr）上监视器不保存读数，所以 `status` 保持 `null`。

`runner_id` 是终端所在远程 runner 的标签，本地终端则为 `null`。它是线路上唯一的
runner 字段，而且是元数据：这个快照里没有终端输出、路径或参数。帧通过 id 指名终端，
因此消费方要关联快照才能知道它属于哪个 runner；会话时间线条目、handoff interrupt
和 `SUBAGENT_*` 帧都不重复它。（MCP Apps 的 `DashboardSnapshot`、run 平面的快照和
已废弃的[旧版框架](#旧版框架)保持各自 schema，但它们的终端行同样携带
`runner_id`，以及在有观测值时一个实时的非 `null` 的 `status`。）

由于 `terminals` 在任何变化时都整体替换，一次状态变化会重发整个数组（每个终端一行），
而 `host` 大约每 30 秒机群活动变化一次。这是设计使然：每次刷新（一条机群记录，或至多
每 2 秒一次的状态变化）都会重建快照，只要有任何一行变了就发送整个 `terminals` 数组。

**Profile 目录。** `profiles` 是一份只读的 `{name, source, role, loadable}` 列表，
每个已安装的 agent profile 一条，好让仪表盘能说出某个终端背后是哪个 profile。
`source` 是像 `built-in` 这样的标签，绝不是路径。profile 的描述、提示词、工具和
MCP server 不在线路上。它用与 `GET /agents/profiles` 相同的作用域读取，最多每 30 秒
扫描一次而非每个事件都扫，并且不按租户或属主隔离作用域（那是 #778）。没有任何 AG-UI
路由会写入 profile。

**主机资源。** `host` 是运行 `museloop-server` 的机器的零条或一条记录的列表：
`{runner_id: null, sampled_at, cpu_percent, load_per_core, memory_used_percent,
memory_pressure}`。每个数字都是普通数字（`cpu_percent` 与 `memory_used_percent` 是整数，
`load_per_core` 有一位小数），`memory_pressure` 是 `normal`、`warn` 或 `critical`。
里面没有进程名、参数、路径、主机名或用户，也没有逐终端的数值。服务器读不到的值会被
省略，绝不当作 0 发送；`host: []` 与缺少该键都表示「未上报」。只探测本地主机，所以
远程 runner 没有条目。`load_per_core` 用本进程可用的核数去除全机 1 分钟负载均值，
因此在由 cgroup CPU *quota*（而非 cpuset）限制的容器里，它会误报容器自身的负载。

- 它只随环境流一起提供，与 `profiles` 共用同一个开关，所以已废弃的 legacy framing、
  run 平面与 MCP Apps 都不会携带它。
- 它用与快照其余部分相同的作用域读取，没有写入路径，也不新增路由。
- 最多每 30 秒采样一次，且在事件循环之外：流提供缓存的样本，遇到过期样本就启动一次
  后台刷新，因此在刚过 30 秒时取的快照显示的是上一次的样本（`sampled_at` 说明采样时间），
  下一次才显示新样本。流在机群变化时重算快照，所以空闲机群保留其最后一次样本；每次
  刷新都会改变 `sampled_at`，这意味着机群活动期间每 30 秒一次整键 `/host` 替换，
  而不是每个事件一次。按设计它很便宜（#519 的笔记本规则）：没有自己的定时器，
  每 30 秒活动一次探测。
- CPU 需要相隔 30 到 60 秒的两次样本。启动后的第一个样本没有 `cpu_percent`，
  距上一次超过 60 秒的样本也没有，所以在一段安静期之后第一次读数显示一个短横线，
  第二次才显示数值。
- `memory_used_percent` 是 `psutil` 基于 available 的数值，即
  `100 * (total - available) / total`。它不是活动监视器或 `top` 里的「已用」，
  所以只能粗略比较。
- `memory_pressure` 是启发式值，跨平台不可比。在 Linux 上它是内核针对内存的 PSI
  `some avg10` 数值（低于 10 为 `normal`，低于 40 为 `warn`，否则为 `critical`），
  PSI 不可用时省略。在 macOS 上它是内核自身的压力等级。其他平台不报告。
  容器的 CPU 或内存限制（cgroup quota）看不到：这些数字是主机的。

### 事件映射

| museloop 记录 | AG-UI 事件 |
|---|---|
| 会话启动 | 该会话的 `SUBAGENT_STARTED` |
| 终端启动 | 该终端的 `SUBAGENT_STARTED`，`parentSubagentRunId` = 它所属的会话 |
| handoff / assign / `a2a_delegation` | 归属到发送方终端的 `TOOL_CALL_START`（见下文）；接收方完成或调用关闭时发 `TOOL_CALL_END`。没有 `TOOL_CALL_RESULT`：museloop 看不到结果 |
| `send_message`（或没有编排类型） | `CUSTOM` `museloop.message_dispatched`（发送方、接收方；绝不含正文） |
| 终端被杀死 | 该终端所有未结束调用的 `TOOL_CALL_END`，然后是带 `metadata.museloop.endReason: "killed"` 的 `SUBAGENT_FINISHED` |
| 会话被杀死 | 其每个终端的上一行，然后是该会话的 `SUBAGENT_FINISHED` |
| 带终端的错误 | 该终端的 `SUBAGENT_ERROR` |
| 不带终端的错误 | `CUSTOM` `museloop.error`；run 继续 |
| 文件修改 | 针对机群 `STATE_SNAPSHOT` 的 `STATE_DELTA`（RFC 6902） |
| 智能体编写的 UI | `CUSTOM` `museloop.generative_ui`（见[生成式 UI](#生成式-ui)） |
| 其他一切 | 带 `source: "museloop"` 的 `RAW` |

对于 run 尚未宣告过的一次调用（它的启动早于重放窗口）的关闭，会先合成
`SUBAGENT_STARTED`，父在子之前，于是每个 `SUBAGENT_*` 与工具调用事件都指向一次
run 已经打开的调用。工具调用同理：当一个 `completion` 或 `error`（重放的或实时的）
在某个 run 上关闭一个终端，而该 run 从未见过这个终端收到或发出的调用时，run 会先
宣告该调用（`TOOL_CALL_START` 用该调用自己的 `toolCallId`，`metadata.museloop` 取自
该调用的记录，因此其 `eventId` 就是调用记录的），然后结束它（`TOOL_CALL_END`，
`closedBy: completion`）。一条给 worker 第二次调用的调用记录，会以同样方式宣告第一次
调用，并以 `closedBy: superseded` 结束它。跨重连一直持有某个调用的客户端已经见过那个
`TOOL_CALL_START`；它按 `eventId`、`type` 与 `toolCallId` 去重（见
[顺序与去重](#顺序与去重)），并保留 `TOOL_CALL_END`。已被更早记录结束
的调用不会再次宣告，但会话被杀死之后重放不保留的情况除外。run 在事件日志里查找这些
调用，所以如果某条调用记录已离开缓冲区（`EventLog.history()` 中为 500 条记录、
24 小时 TTL），它的 `TOOL_CALL_END` 无法恢复，客户端会一直持有该调用。字段使用 schema
里的名字（`subagentRunId`、`toolCallId`、`threadId`），`timestamp` 是整数纪元毫秒。
museloop 记录自己的字段（`eventId`、`terminalId`、`sessionName`、`traceparent`）放在
`metadata.museloop` 下，与 run 平面用的是同一个嵌套对象和同样的键名。
AG-UI 合并 `metadata` 时不递归（"The merge MUST NOT recurse"），因此后一个事件的
`museloop` 对象会整体替换前一个的；需要保留某一项 museloop 字段的客户端应当逐个事件
自行读取它的 `metadata.museloop`。

**归属 id。** 终端的 `subagentRunId` 是 `terminal:<terminal id>`，与该终端发起的
run 平面 interrupt 所携带的值相同。会话的是 `session:` 加上会话 incarnation id 的
SHA-256 前 16 位十六进制字符：同一个 incarnation 在每次连接和重放中给出同一个 id，
同名会话重启后得到新的一个，而内部 incarnation id 不会暴露。这个 id 在记录被记入时
计算并随记录保存，因此被重放的记录保留它所属 incarnation 的 id。这些 id 是不透明的；
客户端不得解析它们。

**谁拥有事件。** 当事件指名的终端流没见过时，流会检查 museloop 是否还持有该终端。
只有当该终端在 run 上处于打开状态，或 museloop 知道它且它的调用在本次 run 上尚未
结束（那样会先宣告它）时，事件才会被打上该终端的 `subagentRunId`。不是终端的发送方，
比如 MCP Apps operator 工具发出的 `operator`，或 `museloop-mcp-server` 在没有
`MUSELOOP_TERMINAL_ID` 时发出的 `supervisor`，或 museloop 不认识的 id（例如 `emit_ui`
的 `terminal_id`），或已经结束的终端，都永远不会成为 subagent，也永远不会复用已结束的
id：事件会打上该记录所属的、仍打开的会话调用，或者根本不打标。原始发送方保留在
`metadata.museloop.sender`。终端自己的 kill 或 error 记录是例外：museloop 写这条记录
就是为了说这个终端，所以它仍会在关闭或报告错误前宣告这个没见过的终端（对 kill 来说
这项检查本来也不可能成功，因为 museloop 已经删掉了那一行）。在重放中，此后被删除的
终端无法与一个标签区分开，所以它更早的事件仍留在会话上，而它的 kill 记录仍会以这个
通用名称宣告并关闭它。

有一种情况并不精确。incarnation 查询失败时记入的记录没有存储 id，于是流会从会话
*当前* 的 incarnation 推导一个，或在该 incarnation 已在 run 上结束后从启动记录的
event id 推导一个。两者在多次重连间都稳定。但如果这类记录记入之后会话被重启，
重放可能把旧记录归到新的 incarnation 上。（缓冲区在进程内，所以升级前的记录不会
进入重放。）

**被杀的调用在标准客户端看来是成功。** AG-UI 1.0 对 subagent 只定义了成功与挂起
两种结果，而没有结果意味着成功。museloop 把被杀的终端或会话发成不带结果的
`SUBAGENT_FINISHED`，而不是 `SUBAGENT_ERROR`，因为停止不是失败。
懂 museloop 的客户端读取 `metadata.museloop.endReason: "killed"`。

### run 如何结束

机群没有天然的终点，所以 run 在连接结束时结束：

| 原因 | 末尾事件 |
|---|---|
| 达到 `maxSeconds` | 收尾事件，然后 `RUN_FINISHED` `{type: "cancelled"}`，`metadata.museloop.endReason: "max_seconds"` |
| `museloop-server` 停止（SIGINT/SIGTERM） | 收尾事件，然后被取消的 `RUN_FINISHED`，`endReason: "server_stop"` |
| 事件源结束 | 收尾事件，然后被取消的 `RUN_FINISHED`，`endReason: "source_ended"` |
| 订阅者队列溢出 | `RUN_ERROR` `code: "museloop.stream_overflow"`；重连以重放 |
| 内部故障 | `RUN_ERROR` `code: "museloop.stream_error"` |
| 客户端断开 | 不再有任何事件：run 被截断 |

「收尾事件」指每个未结束的工具调用发一个 `TOOL_CALL_END`，每次未结束的调用发一个
`SUBAGENT_FINISHED`（带上那个 `endReason`），子节点在父节点之前。空闲的流每
`MUSELOOP_AGUI_HEARTBEAT_SECONDS`（默认 15）秒发一条 `: keep-alive` 注释。

## 消费方式

```sh
curl -N http://localhost:9889/agui/v1/stream
```

```js
const es = new EventSource("http://localhost:9889/agui/v1/stream");
es.onmessage = (ev) => {
  const event = JSON.parse(ev.data);
  // event.type is RUN_STARTED, STATE_SNAPSHOT, SUBAGENT_STARTED, CUSTOM, ...
};
```

对于跨源的浏览器客户端，通过 `MUSELOOP_CORS_ORIGINS`（逗号分隔；追加到 localhost
默认列表之后）把该源加入 CORS：

```sh
export MUSELOOP_AGUI_ENABLED=true
export MUSELOOP_CORS_ORIGINS="https://dashboard.example.com"
uv run museloop-server
```

## 鉴权（museloop 启用了 Auth0 时）

如果 museloop 设置了 `AUTH0_DOMAIN`，`/agui/v1/stream` 需要一个 `museloop:read` JWT。
原生 `EventSource` 无法发送 `Authorization:` 头，所以令牌通过
`?access_token=<JWT>` 查询参数传递。`POST /agui/v1/stream` 没有这个限制：它用
`Authorization: Bearer <JWT>` 头鉴权，持有 `museloop:read`、`museloop:write`、
`museloop:admin` 中任意一个即可（`require_any_scope`）：

```
https://dashboard.example.com/?access_token=eyJhbGc...
```

**这些令牌要保持短有效期。** 查询串里的凭据会出现在 `Authorization` 头永远不会
出现的地方（浏览器历史、代理日志、`Referer` 头），并且在 `exp` 之前一直可重放。
museloop 会从自己的访问日志里抹掉 `access_token`（并预防性地抹掉 `ticket`）的值，
但这覆盖不到中间环节——所以要签发短 TTL 的令牌（几分钟，而不是几小时）。短有效期的
一次性 ticket 握手（`POST /agui/v1/ticket` 带 header 鉴权 → `?ticket=`）是后续工作。

## 重放

重放是 **museloop 的扩展**，不是 AG-UI 的续传：每次连接都是一次新的 run，游标只决定
这次新 run 在 `RUN_STARTED` 与 `STATE_SNAPSHOT` 之间先讲述哪些缓冲的 museloop 记录。
museloop 不声明 AG-UI 的 `transport.resumable` 能力。

### 游标

1. **`since`**（GET 上是 `?since=`，POST 上是 `forwardedProps.museloop.since`）：一个
   ISO-8601 下界。格式错误的值在流开始前返回 `400`。
2. **`Last-Event-ID`**，浏览器 `EventSource` 重连时自己会重发它。museloop 记录的
   帧带一个 `id:` 行：在它的最后一帧上是记录自身的 id，在它之前合成的帧上是
   `<record id>.<n>`。指名某条记录的游标会重放它之后的记录；指名某个合成帧的游标会
   整条重放那条记录；未知游标（已被逐出或过期出缓冲区）会重放整个缓冲区。仅在 `since`
   缺席时使用。
3. **都没有**：不重放。

缓冲区是进程内的环形缓冲（`event_log_service`，500 条记录）。

### 顺序与去重

实时订阅在读取重放**之前**注册，所以在交接期间发布的记录会同时出现在两边；它被讲述
一次，来自重放。`STATE_SNAPSHOT` 跟在重放之后，每个 `STATE_DELTA` 跟在快照之后。
由于重连是一次新的 run，跨 run 保留状态的客户端应当按 `metadata.museloop.eventId`
配合事件 `type` 及其 `subagentRunId`/`toolCallId`/`name` 去重，因为一条记录可能变成
多个事件。

**溢出是缺口的信号，不是静默丢弃。** 每个订阅者有一个有界队列，所以慢客户端永远不会
对编排核心形成反压。队列填满时，run 以 `RUN_ERROR` `museloop.stream_overflow` 结束；
客户端带着自己的游标重连，漏掉的记录会被重放。（MCP Apps 的 `/events` 流保持其
慢客户端即丢弃的行为，并通过 `museloop_fetch_history` 回填。）

## 旧版框架

`GET /agui/v1/stream` 上的 `?framing=museloop-legacy` 提供 1.0 之前的线路，未做改动，
只是其机群快照里的终端行多了 `runner_id` 和一个实时的 `status`（并且它从不携带
profile 目录或主机条目）：具名的 `event:` 行、snake_case 数据、每个会话与终端各有一个
`RUN_STARTED`/`STEP_*`、用 `TEXT_MESSAGE_CONTENT` 表示 `send_message`，且没有 run
生命周期。它**已废弃**：响应带 `Deprecation: @1793750400`（2026-11-04）和一个指向
本页的 `Link` 头，服务器每次连接只记一条警告。`AguiStreamReader`
（`services/agui/stream_reader.py`）请求的正是它，因为它解析的就是那条线路。未知
`framing` 值返回 `400`。新客户端应使用默认形式。

## 验证

[`examples/ag-ui/ag-ui-stock-client-live/verify-ambient.mjs`](../examples/ag-ui/ag-ui-stock-client-live/verify-ambient.mjs)
对一致性测试（`test/api/test_agui_stream_conformance.py`）在设置了
`MUSELOOP_AGUI_CAPTURE_DIR` 时捕获的每一条流，以及针对 `POST /agui/v1/stream` 的
一次实时 `HttpAgent` run，运行固定版本的 `@ag-ui/client` 的 `verifyEvents`。
AC3 CI 作业两者都跑。

## 生成式 UI

机群中的任何智能体——无论 provider 是谁——都可以编写一份 UI 意图，而懂 museloop 的
`museloop.generative_ui` 事件的客户端无论它由哪个 provider 写出，都会用同样的方式
渲染它。让这套东西能在*不受信任*的智能体上落地，靠的是安全模型：智能体只能发出
**封闭的、具名组件的允许名单，配 JSON props**——没有 HTML、没有脚本、没有 `eval`、
没有 iframe。不在名单上的组件**一律拒绝，绝不渲染**：调用方拿到 400，运维人员则在
流上看到一条只含元数据的拒绝记录（见下文）。

**线路路径。** 智能体调用 `emit_ui` MCP 工具（或 `POST /agui/v1/emit_ui`）→ 意图
以 `ui` 块（`{component, props}`）随一个 museloop 事件上线 → AG-UI 适配器把它映射
为具名 `museloop.generative_ui` 的 `CUSTOM` 事件 → `GET /agui/v1/stream` 发出它 →
处理该名称的客户端渲染它。

AG-UI 1.0 没有定义生成式 UI 的事件类型，而生产者「MUST NOT emit an event type the
protocol does not describe」（`CUSTOM` 与 `RAW` 正是为此存在）。因此这一帧是规范
里的 `CustomEvent`。标准 AG-UI 客户端会收到它并且可以忽略；除非它处理
`museloop.generative_ui`，否则什么都不渲染。两个平面使用相同的名称和相同的值：

```text
data: {"type": "CUSTOM", "name": "museloop.generative_ui",
       "value": {"component": "progress", "props": {"label": "demo", "value": 0.5},
                 "event_id": "...", "terminal_id": "...", "session_name": "...",
                 "timestamp": "...", "traceparent": null},
       "metadata": {"museloop": {"eventId": "...", "terminalId": "...", "sessionName": "..."}}}
```

`value` 对象在默认流、legacy framing 和 run 平面上是同一个。

**服务端校验**（`services/agui_stream.py`）：封闭的允许名单
`GENERATIVE_UI_COMPONENTS = {approval_card, choice_prompt, diff_summary,
progress, metric, agent_card}`；未知组件被拒绝（映射为 `RAW` 并带
`rejected_component`）；props 必须可 JSON 序列化且有大小上限（8 KB），超限则安全降级。
`POST /agui/v1/emit_ui` 对不在名单上的组件以及超限或不可序列化的 props 返回 `400`；
超限或不可序列化的意图哪儿也到不了。

**不在名单上的调用绝不渲染：会发出一条不带 props 的拒绝记录，让运维人员看到**
（#1158）。除 `400` 之外，服务器还会发布一条按固定 schema 构造的记录
（`services/agui/refusal.py`）；请求里的任何东西都不会被复制进去，只有清理过的名称
例外，props 根本不会被读取。在流上它就是上面那个 `RAW` 帧：

```text
data: {"type": "RAW", "source": "museloop", "subagentRunId": "terminal:<id>",
       "event": {"museloop_kind": "generative_ui", "rejected_component": "iframe.<8 hex>",
                 "more_refused": 3, "event_id": "...", "terminal_id": "...",
                 "session_name": "...", "timestamp": "...", "kind": "other"},
       "metadata": {"museloop": {"eventId": "...", "terminalId": "...", "sessionName": "..."}}}
```

- **名称**会把 `[A-Za-z0-9_.-]` 之外的每个字符替换成 `_`，截断到 24 个字符，
  并且总是以 `.` 加上所请求名称的 SHA-256 的 8 位十六进制结尾。它最多 33 字节
  （24 字符 + `.` + 8 位十六进制），并且永远不可能等于某个允许名单上的名称，所以流
  绝不会把它渲染成名单内的组件。这个名称是调用方文本，未做脱敏：可见部分就是调用方
  发来的内容（清除了不安全字符并截短），所以一个误把消息文本放进 `component` 的
  智能体会把它最多 24 个字符暴露给每一个 `museloop:read` 流的读者和 24 小时事件日志。
  哈希的作用是让名称彼此区分，并不隐藏前缀。
- **归属**来自 museloop 而非请求体：只有 museloop 有其行时才有终端，其会话从该行
  得出，subagent 从终端得出。任何其他终端 id、请求体里的 `session_name` 以及任何
  其他键都被忽略，记录不归属任何人。（有权限的调用方仍然可以指名另一个 museloop
  知道的终端，与在名单内的路径一样。）
- **作用域。** 没有 `museloop:write`（启用鉴权时），作用域检查先作答，返回 `401`
  或 `403`，不发布任何东西。`400` 是给已通过鉴权的调用方的答复。
- **洪泛控制。** 10 秒内重复同一（终端，名称）对的调用会被折叠进 `more_refused`。
  每个终端每 10 秒最多发布 5 条记录，服务器整体最多 20 条；其余的同样被折叠。
  `more_refused` 是由该终端的下一条发布记录携带的计数，所以它只在该桶的下一次拒绝
  时才被报告：一次停止的洪泛会把它的尾巴留在未报告状态，而被限流器逐出的桶
  （它最多跟踪 256 个终端）会丢掉自己的计数。
- **事件日志。** 拒绝记录最多占事件日志 500 条环形缓冲的十分之一，这正是真实事件的
  `since` 或 `Last-Event-ID` 重放所能回溯到的范围；超出这个份额的拒绝会被折叠而非
  记录。只有仍在 24 小时窗口内的拒绝行才计数，也就是 `history()` 返回的那些行，
  所以过期的洪泛不会一直占着份额。份额填满时，服务器记一条警告（每次填满一条），
  并把后续拒绝折叠成计数。被折叠的拒绝不会发布，所以运维人员看不到它的记录；
  服务器日志里的那条警告是唯一的痕迹。
- **投递。** 该记录在事件日志里，所以它的 SSE id 是 `Last-Event-ID` 重连可以据以
  续接的。它通过 `SseBus.publish_lossy` 发布，会跳过队列已半满或更满的订阅者。
  于是当真实事件遇到满队列时，队列中最新的一条拒绝记录会被丢弃给它腾位，所以拒绝
  记录永远不会造成真实事件本身不会造成的溢出（`RUN_ERROR museloop.stream_overflow`）。
  被跳过或丢弃的记录对该客户端而言是丢失了；它仍留在日志里，供之后 `since` 重放。

### 安全模型

| 威胁 | 缓解措施 | 由谁验证 |
|---|---|---|
| 智能体发出任意 HTML/脚本 | 线路上没有 HTML——只有具名组件 + JSON props | `TestGenerativeUI` |
| 智能体指名不在名单上的组件（例如 `iframe`） | 服务端拒绝（→ RAW / 400） | `test_off_list_component_is_refused` |
| 清理后变成名单内名称的不在名单名称（`metric!`） | 哈希总是会追加 | `test_a_name_that_cleans_to_an_allowed_name_is_still_a_refusal` |
| 不在名单上的调用洪泛 | 去重、限速并折叠；有损发布，且排队中的拒绝记录给真实事件让路 | `test_a_10k_off_list_flood_loses_no_real_event_and_ends_no_stream` |
| 智能体用巨大载荷洪泛总线 | props 上限 8 KB → `{_truncated: true}` | `test_oversized_props_are_truncated` |
| 不可序列化的 props | 降级为 `{}` | `test_non_serializable_props_degrade_to_empty` |
| 消息正文泄漏 | 正文从不进入 props 路径（只含元数据的契约） | 隐私测试 |

合规的客户端应当镜像这份允许名单作为纵深防御，并且只从 JSON props 渲染每个组件
（不用 `dangerouslySetInnerHTML`，不用 `eval`），对任何未知内容回退到惰性占位符。

### 实时验证

[`examples/ag-ui/ag-ui-dashboard/`](../examples/ag-ui/ag-ui-dashboard) 是一个无需凭据、
可直接运行的演示：`run.sh` 启动一个启用了该表面的 `museloop-server`，`showcase.sh`
通过 `emit_ui` 驱动全部六个允许名单组件加一次不在名单上的拒绝，并以 `CUSTOM`
`museloop.generative_ui` 帧确实到达实时 SSE 流为准（所以它同时充当部署冒烟测试）。
用随附的 [`agui-author`](../skills/agui-author/SKILL.md) skill 教会智能体这些组件词汇。

一个渲染这条流的**标准浏览器客户端**——无依赖的
[`examples/ag-ui/ag-ui-eventsource-viewer/`](../examples/ag-ui/ag-ui-eventsource-viewer)——
是适配器层的证明。它的演示 GIF **由构建生成**（shift-left）：录制器驱动六个组件
加一次不在名单上的拒绝，断言每个都渲染成功后才导出 GIF，因此当「流→组件」契约漂移时
CI 会失败。

![AG-UI EventSource 浏览器实时渲染六个生成式 UI 组件](media/ag-ui-eventsource-viewer-demo.gif)

## 双平面模型

museloop 通过两个互补的平面暴露它的 AG-UI 表面，两者在线路方言、消费方形态和预期用途
上都不同：

### 环境方言（GET /agui/v1/stream）

**环境平面**是 `GET`/`POST /agui/v1/stream`：每次连接一次符合规范的 AG-UI 1.0 run，
把机群讲述为 subagent 调用、工具调用与状态补丁（见[事件流](#事件流)）。任何
兼容 `EventSource` 的客户端，或标准的 `HttpAgent`，连接后从 `STATE_SNAPSHOT` 初始化，
然后把实时事件折叠进自己的投影。

这个平面面向长生命周期的仪表盘消费方和 L2 构造库。客户端只是观察者，不发起任何东西。
重放是 museloop 的扩展，通过 `Last-Event-ID`（浏览器自动）或 `since`（显式）触发；
见[重放](#重放)。标题保留了旧名字以兼容既有链接；除非请求 `?framing=museloop-legacy`，
线路已不再是 museloop 方言。

### 标准 run 平面（POST /agui/v1/run）

**run 平面**是 `POST /agui/v1/run` 端点。它讲标准
[ag-ui-protocol](https://github.com/ag-ui-protocol/ag-ui) 线路方言：只有 `data:` 的
camelCase JSON 帧，带一个 `type` 字段，由官方 `EventEncoder` 产生。这正是 CopilotKit、
AG-UI Dojo 以及其他标准 AG-UI 客户端所期待的。

客户端 POST 一个 `RunAgentInput`（必需：`threadId`、`runId` 与 `messages`，其中空数组
合法；可选：`resume[]`），收到一条生命周期合法的流：`RUN_STARTED`，然后
`STATE_SNAPSHOT`，然后 `RUN_FINISHED`。`RUN_STARTED` 携带 `threadId`、`runId` 和
`protocolVersion: "1.0"`，这是 AG-UI 1.0 要求生产者声明的字段。该值来自已安装的
`ag-ui-protocol` SDK，所以 `[agui]` extra 需要 `ag-ui-protocol>=1.0.0`。响应体在
`RUN_FINISHED`（或 `RUN_ERROR`）之后立即结束，因为标准 AG-UI 客户端只有在响应体结束
时才认为一次 run 完成。如果存在未决的审批 interrupt，结果为
`{type: "interrupt", interrupts: [...]}`，客户端要带着 `resume[]` 数组重新 POST 以解决
它们。每个条目形如
`{interruptId, status: "resolved" | "cancelled", payload: {approved: bool, editedArgs?: string}}`；
`status` 必填，`cancelled` 视为拒绝，不是合法 `RunAgentInput` 的请求体在流开始前就被
HTTP 422 拒绝。

每个 interrupt 的 `responseSchema` 是为该 interrupt 单独构造的。它总是列出 `approved`
（布尔）并带有 `"required": ["approved"]`。只有当该 interrupt 提供 `edit` 选项时它才
列出 `editedArgs`；它的存在就是「客户端可以显示编辑界面」的信号。对 museloop 来说，
`editedArgs` 是**一个字符串：编辑后的回答文本**，它会被输入到智能体的提示词里，用来
替代是/否回答。它不是被替换的工具参数。一个指名 museloop 没有发起（也不再保留）的
interrupt 的 resume 条目，或者回答一个已过期 interrupt 的条目，会被跳过并附一条服务端
警告，run 继续——这是 AG-UI 1.0 对生产者的要求；仍然待决的内容会再次报告。run 还会在
它的 `RUN_FINISHED` 的 `result` 里列出每个这类条目：
`{"skippedResume": [{"interruptId": "<id>", "reason": "unknown" | "expired"}]}`。
`reason` 为 `unknown` 表示这个 id museloop 从未发起或不再保留（被逐出的 interrupt 与
从未发起的无法区分），为 `expired` 表示这是对一个已过期 interrupt 的回答。这个列表
只携带 id 和原因，绝不含提示词文本，且在 `success` 与 `interrupt` 两种结果下都携带。
没有跳过任何条目时，`RUN_FINISHED` 没有 `result` 键。`skippedResume` 只出现在
`RUN_FINISHED` 上；以 `RUN_ERROR` 退出的 run 不带这个列表。放弃一个已过期的 interrupt
（`status: "cancelled"`）以及重发一个已解决 interrupt 的回答，会被静默跳过且不列入
列表。非空的 `resume[]` 在服务器没有审批桥接时（AG-UI 表面在其启动时是关闭的）返回
HTTP 404，与 `POST /agui/v1/interrupts/{id}/resume` 一致。一旦 `resume[]` 被投递且没有
任何内容待决，结果就是 `{type: "success"}`。这意味着每个指名待决 interrupt 的条目都
被投递了；被跳过的条目会被记录并列在 `result.skippedResume` 里。它不意味着智能体已经
完成。如果智能体再次提问，下一次 run 会返回新的 interrupt。`messages[]` 不会被读取。
实时的机群活动（`STATE_DELTA`、`SUBAGENT_*`、`TOOL_CALL_START/END`、`CUSTOM`）在
环境平面上，即 `GET /agui/v1/stream`。直接调用 `run_plane_stream` 的嵌入方仍然可以
注入一个事件源，把这些活动投影到一次 run 内部。

只有 `RUN_STARTED` 与 `RUN_FINISHED` 携带 `threadId` 与 `runId`，正如 AG-UI 1.0
schema 所述。`STATE_SNAPSHOT`、`STATE_DELTA`、`STEP_*`、`TOOL_CALL_*`、`CUSTOM`
与 `RUN_ERROR` 只携带各自的字段。来自 museloop 终端的 `STEP_STARTED`/`STEP_FINISHED`
在 `metadata` 中指明它，形如 `{"museloop": {"terminalId": "<id>"}}`，用的是环境流那套
嵌套 `museloop` 对象，而不是 `stepId` 字段（schema 没有定义该字段）。

终端发起的 interrupt 携带 `subagentRunId`，与环境流给该终端的 `SUBAGENT_STARTED`
用的是同一个 `terminal:<id>`，这样客户端就能把提示与它已在展示的那次调用关联起来。
当 interrupt 没有终端时，该字段缺席（绝不是 null）。run 平面本身不发任何
`SUBAGENT_*` 事件，也不给 `RUN_*` 放 `subagentRunId`。

run 平面在 `Interrupt.expiresAt` 被设置时会透传它：一个 ISO 8601 时间点，过了它这个
interrupt 就不再能被回答。目前 museloop 里没有任何东西会设置它。interrupt 在其终端
离开等待状态时过期，且事先没有已知截止时间，所以当前每个 provider 上该字段都缺席。

**回答多个 interrupt。** AG-UI 1.0 规定 resume 列表必须覆盖它所延续的那次 run 的
每个 interrupt。当一次 run 以多个 interrupt 结束时，客户端发送一个 `RunAgentInput`，
其 `resume` 每个 interrupt 一条。每个条目要么被回答（`status: "resolved"`），要么被放弃
（`status: "cancelled"`）。在 museloop 上，放弃一个提示会向 CLI 投递一个拒绝，所以被放弃
的条目不是空操作。museloop Dojo 页面会一直留着一张已决卡片，直到该 run 的每个
interrupt 都有了答案，然后在那个 run 的 `threadId` 上一起发送。只收集答案的 run 会
开启一个新线程，所以它永远不会越过一个没回答的 interrupt。它还在每个 `RunAgentInput`
上声明 `protocolVersion: "1.0"`。

run 平面需要 `[agui]` 可选 extra（`ag-ui-protocol` 包）。没有它，该端点返回 HTTP 501。

### 能力声明

`GET /agui/v1/capabilities` 返回 run 平面的 AG-UI 1.0 能力：按 1.0 schema 形状的
一个 `AgentCapabilities` 对象。AG-UI 把获取方式留给实现，所以 museloop 把它放在
`POST /agui/v1/run` 旁边提供。和其他 AG-UI 路由一样，未设置 `MUSELOOP_AGUI_ENABLED`
时它返回 404，启用鉴权时它需要 `museloop:read`。

```json
{
  "identity": {"name": "museloop", "version": "<installed version>"},
  "transport": {"streaming": true},
  "tools": {"clientProvided": false},
  "state": {"snapshots": true},
  "humanInTheLoop": {"supported": true, "approvals": true, "interrupts": true}
}
```

声明只列出 run 平面所做的事。被省略的字段是「未声明」，而不是「不支持」：

- `humanInTheLoop.approveWithEdits` 被省略。AG-UI 为那些 `editedArgs` 用来替换工具
  参数的工具调用 interrupt 定义了它。museloop 的 interrupt 不是工具调用，它的
  `editedArgs` 是回答文本，而且编辑选项按 provider 提供。请读取每个 interrupt 的
  `responseSchema`：只有列出 `editedArgs` 的地方才接受编辑。
- `transport.resumable` 从不声明，因为 HTTP + SSE 绑定没有流续传。环境流的
  `since` / `Last-Event-ID` 重放是 museloop 自己的扩展（见[重放](#重放)）。
- `tools.clientProvided` 为 `false`，因为 run 平面不读取 `RunAgentInput.tools`。

声明只是信息性的。run 自身的事件才是权威。

### 如何选择平面

| 用例 | 平面 | 原因 |
|---|---|---|
| 长生命周期的监管仪表盘 | 环境平面 | EventSource 自动重连、可重放、无请求体 |
| CopilotKit / AG-UI Dojo 集成 | run 平面 | 标准线路方言，interrupt/resume 生命周期 |
| L2 构造组合（Python） | 环境平面 | AguiStreamReader + 折叠构造 |
| 验证连通性的裸 HTTP 客户端 | run 平面 | 单次 POST，帧输出可验证 |
| CI 冒烟测试 | 两者皆可 | 前置条件不满足时两者都以非零码退出 |

---

## L2 构造库

`services/agui/` 包提供基于折叠的构造，可以组合在环境流之上。每个构造消费 AG-UI 帧
（通过 `handle_frame`），并推导出 `projection()` 视图，全程不做 I/O。

### 基础构件

| 类 | 作用 |
|---|---|
| `AguiConstruct` | 抽象基类：`handle_frame`、`projection`、`emit`（带校验） |
| `UiEmitter` / `RecordingUiEmitter` / `InProcessUiEmitter` / `HttpUiEmitter` | Emitter 家族（协议 + 实现） |
| `AguiStreamReader` | 基于 `requests` 的 SSE 读取器，产出 `(event_id, agui_type, data)` 元组；它请求[旧版框架](#旧版框架)，下面的构造折叠的正是那些帧 |
| `ToolCallLifecycleTracker` | 把 TOOL_CALL 的开启与终端完成关联起来 |
| `apply_json_patch_strict` | 纯 RFC-6902 子集（add/remove/replace），绝不改动输入 |

### 基于折叠的构造

#### SupervisorDashboardStream

折叠 `STATE_SNAPSHOT` 与 `STATE_DELTA` 帧，维护一份机群拓扑的本地副本。推导出：

- `hierarchy()`：以会话名为键的字典，含终端列表与计数，以及每个会话中出现的
  `runner_ids`
- `hierarchy_by_runner()`：同样的内容，以 `(runner_id, session_name)` 为键，因此两个
  runner 都拥有名为 `main` 的会话时仍然分得开
- `by_runner()`：按 `runner_id` 分组的终端，本地（`null`）在前，然后按 id 排序：
  每组为 `{runner_id, label, terminal_count, waiting, by_status}`。之所以是列表，
  是因为 JSON 不能用 `null` 作对象的键。终端都没有 runner 的机群恰好就是一个
  `local` 组
- `supervisor_snapshot()`：活跃会话、provider 分布、等待中的终端、`by_runner`、
  汇总计数

**折叠的帧：** STATE_SNAPSHOT、STATE_DELTA、STEP_STARTED/FINISHED、
RUN_STARTED/FINISHED、TOOL_CALL_START/END/RESULT（汇总计数）。

**Seen-Set 去重：** 已处理过的带 id 的帧会被跳过；状态帧（event_id=None）总是被折叠。

#### MultiAgentSessionTimeline

把委派与消息跟踪为一条有序时间线：

- `TOOL_CALL_START` 开启一条委派条目（以 tool_call_id 为键）
- `TOOL_CALL_END`/`TOOL_CALL_RESULT` 关闭对应的条目
- `TEXT_MESSAGE_CONTENT` 追加消息条目（只有元数据，无正文）

**投影：** `entries()` 返回按 `(started_at, id)` 排序的 `TimelineEntry` 列表。

**保留上限：** 可配置（默认 1000），优先逐出最旧的。

#### CrossProviderStateSync

通过折叠快照/delta 维护一份共享状态视图：

- `shared_state()`：当前状态（首次快照之前为 None）
- `providers_seen()`：来自终端的去重 provider 排序列表
- `converges_with(authoritative)`：与一个参考值做深比较

用于验证客户端侧的投影已与服务端权威状态收敛。

#### AgentHandoffWithApproval

人在环中的审批生命周期：

- `on_provider_waiting(terminal_id, provider, raw_prompt)`：通过 `classify_reason`
  分类提示，并创建一条 `Interrupt` 记录
- `resume(interrupt_id, decision, edited_text)`：带锁保护、恰好一次地解决，
  并按 provider 翻译回答
- `expire(terminal_id)`：状态切换时零按键过期
- `pending()`：未解决 interrupt 的列表

**Interrupt 选项**由分类出的原因决定（permission_request 得到 approve/deny/edit；
trust_prompt 得到 approve/deny）。`claude-code:permission_request` 只有
approve/deny：Claude Code 的权限对话框是一个没有文本框的选择器，所以输入的编辑
文本无法到达智能体。对它做 `edit` 决定会被拒绝（REST 路由上 422，run 平面上
`RUN_ERROR`），在任何内容被输入之前就拒绝，而且该 interrupt 保持待决。如果同一个
interrupt 的 approve 或 deny 投递已在进行中，后来的 `edit` 会改为加入它，并返回那个
决定的结果，其中会指明实际投递的决定；编辑不会有任何内容被输入。

### 子类扩展点

所有构造都通过 `projection()`（可 JSON 序列化的字典）暴露自己的状态。子类可以：

1. 覆写 `handle_frame` 以折叠额外的帧类型
2. 调用 `self.emit(component, props)` 编写生成式 UI 意图（按允许名单与 8 KB 大小上限
   校验）
3. 调用 `self.assert_no_body(data)` 强制「只含元数据」的契约
4. 访问 `self._emitter` 以满足自定义传输需求

### 组合范式

```python
from museloop.services.agui import (
    AguiStreamReader,
    RecordingUiEmitter,
    SupervisorDashboardStream,
)

reader = AguiStreamReader("http://localhost:9889")
emitter = RecordingUiEmitter()
dashboard = SupervisorDashboardStream(emitter)

for event_id, agui_type, data in reader.frames():
    dashboard.handle_frame(agui_type, data, event_id)

print(dashboard.hierarchy())
print(dashboard.supervisor_snapshot())
```

### 可运行示例

每个构造在 `examples/` 下都有一个可运行示例：

- [`agui-supervisor-dashboard/`](../examples/ag-ui/ag-ui-supervisor-dashboard/) - SupervisorDashboardStream 的组合
- [`agui-session-timeline/`](../examples/ag-ui/ag-ui-session-timeline/) - MultiAgentSessionTimeline 的委派跟踪
- [`agui-handoff-approval/`](../examples/ag-ui/ag-ui-handoff-approval/) - 人在环中的审批（CI + 实时流程）
- [`agui-cross-provider-sync/`](../examples/ag-ui/ag-ui-cross-provider-sync/) - CrossProviderStateSync 的收敛
- [`agui-stock-client-live/`](../examples/ag-ui/ag-ui-stock-client-live/) - 标准 AG-UI run 平面（POST /agui/v1/run）

### 每个特性的 shift-left 视频证据

每个新的 L2 构造都随附一段**带门禁的**演示录制——这是工作证明，不是装饰。
[`examples/ag-ui/ag-ui-construct-demos/tools/`](../examples/ag-ui/ag-ui-construct-demos/tools/)
里的录制器运行该构造自己的断言示例（就是上面的 `run.sh`，处于离线/合成模式——没有
真实 provider、没有网络、没有密钥），并且**只有**在示例以 `0` 退出并打印出 `PASS`
标记时才产出 GIF。如果构造回归，示例会以非零码退出，录制器失败，CI 变红
（见 `AG-UI construct demos (shift-left recordings)` 作业）——因此坏掉的构造不可能
产出绿色的录制。在本地重新生成：

```sh
cd examples/ag-ui/ag-ui-construct-demos/tools
npm ci && npm run playwright:install && npm run record   # ONLY=<slug> for one
```

GIF 提交在 [`docs/media/`](media/) 下，并在每次运行时重新生成并作为 CI 构件上传
（`agui-construct-demos`）。

**SupervisorDashboardStream**——把 `STATE_SNAPSHOT`/`STATE_DELTA` 折叠成实时机群视图
（活跃会话、provider 分布、等待中的终端，以及按 runner 分组的终端）：

![SupervisorDashboardStream 示例断言其折叠逻辑](media/ag-ui-supervisor-dashboard-demo.gif)

**MultiAgentSessionTimeline**——从工具调用帧重建委派与消息时间线，并在
`TOOL_CALL_END`/`RESULT` 时关闭条目：

![MultiAgentSessionTimeline 示例断言委派跟踪](media/ag-ui-session-timeline-demo.gif)

**AgentHandoffWithApproval**——人在环中的生命周期：分类提示、发起 interrupt、
恰好一次地恢复（幂等），并在状态切换时过期：

![AgentHandoffWithApproval 示例断言审批生命周期](media/ag-ui-handoff-approval-demo.gif)

**CrossProviderStateSync**——在 `claude_code`、`kiro_cli` 与 `codex` 之间收敛的共享状态，
在 delta 前后都用 `converges_with()` 验证：

![CrossProviderStateSync 示例断言收敛](media/ag-ui-cross-provider-sync-demo.gif)

---

## 隐私边界

`/agui/v1/stream` 会抹除消息正文（与 SSE 总线和宿主内 MCP Apps iframe 是同一份契约）。
一次消息投递是 `CUSTOM` `museloop.message_dispatched`（legacy framing 下是
`TEXT_MESSAGE_CONTENT`），它携带发送方、接收方和编排类型，但绝不含消息文本。

## 排障

**连接报错**——检查是否设置了 `MUSELOOP_AGUI_ENABLED`（否则端点返回 404），对于跨源
浏览器客户端还要检查是否通过 `MUSELOOP_CORS_ORIGINS` 允许了该源（需精确的协议 +
主机 + 端口），然后重启 museloop。

**启用鉴权后连接返回 401**——令牌缺失或已过期。取一个新的 `museloop:read` 令牌，
通过 `?access_token=` 传入。

**代理空闲超时后事件停止**——带退避重连。原生 `EventSource` 通过 `Last-Event-ID`
自动恢复；其他客户端通过 `since` 恢复。重连是一次新的 run，漏掉的记录会被重放进
其中。

**`verifyEvents` 报告 "First event must be 'RUN_STARTED'"**——客户端正在读 legacy
framing。去掉 `?framing=museloop-legacy`。

**run 以被取消的 `RUN_FINISHED` 结束**——连接达到了它的 `maxSeconds`，或者服务器正在
停止。`metadata.museloop.endReason` 会说明是哪种。`EventSource` 会自己重连。
