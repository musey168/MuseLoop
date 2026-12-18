# 日志规范

## 1. 目的

一条日志必须能回答三个问题：**发生了什么、影响谁、从哪查**。答不上来的日志不写。

一次用户操作（新建 session、给 terminal 发输入、读终端画面）产生的所有日志，
必须能用一个请求 ID 一次 grep 出来，看到完整链路。

## 2. 位置与格式

| 项 | 值 |
| --- | --- |
| 路径 | `~/Library/Logs/MuseLoop/museloop.log` |
| 格式 | JSON Lines，一行一条 JSON，字段按字典序输出 |
| 滚动 | 单文件上限 5 MB，保留 3 个历史文件（`museloop.log.1` / `.2` / `.3`） |
| 目录覆盖 | 环境变量 `MUSELOOP_LOG_DIR`，用于检查与排障 |

### 字段

| 字段 | 必填 | 含义 |
| --- | --- | --- |
| `ts` | 是 | UTC 时间，ISO8601 毫秒精度，如 `2026-12-17T11:03:58.989Z` |
| `level` | 是 | `debug` / `info` / `warn` / `error` |
| `event` | 是 | 事件名，小写点分，如 `daemon.probe` |
| `msg` | 是 | 一句人话，说清发生了什么 |
| `request_id` | 关键路径必填 | `req_` 加 16 位小写十六进制 |
| `subject` | 关键路径必填 | 影响谁：CAO session 名、terminal id、组件名 |
| `source` | 是 | 打出这条日志的源码位置，`文件名:行号` |
| `location` | 错误日志必填 | 错在哪：哪个接口、哪个文件、哪一步 |
| `usage` | 错误日志必填 | 正确用法：这件事本来该怎么用 |
| `next_step` | 错误日志必填 | 下一步：出了这个错该做什么 |
| `cause` | 错误日志必填 | 底层原因：错误码、系统报错原文 |

`source` 由调用点自动写入（`#fileID` + `#line`），回答「从哪查」，不需要手写。
斜杠不转义，日志正文可以直接 `grep "POST /sessions"` 搜到。

## 3. 级别

| 级别 | 用在哪 |
| --- | --- |
| `debug` | 排查用的细节，默认不采信 |
| `info` | 关键路径的正常步骤 |
| `warn` | 还能继续，但状态不对（比如 daemon 起来了但 status 不是 ok） |
| `error` | 关键路径失败，必须带齐第 5 节的四个字段 |

## 4. 请求 ID

- 一次用户操作 = 一个请求 ID，在操作开始时生成，格式 `req_` + 16 位小写十六进制。
- 同一个操作里的所有日志共用这个 ID。`subject` 在开请求时给一次，链路上每条日志自动带上。
- 查链路：

  ```sh
  grep 'req_4153cf1b591443a1' ~/Library/Logs/MuseLoop/museloop.log
  ```

## 5. 错误日志

关键路径失败时用 `Logger.failure(OperationError)` 写，四个字段缺一不可：

| 字段 | 要求 | 例 |
| --- | --- | --- |
| `location` | 具体到接口或文件 | `CAO daemon 探活 GET http://127.0.0.1:9889/health` |
| `usage` | 说清本来该怎么用 | `cao-server 必须常驻在 127.0.0.1:9889，App 只读探活结果` |
| `next_step` | 给出可执行的下一步 | `先在终端跑 curl -s ... 看有没有响应；没响应就启动 cao-server` |
| `cause` | 底层原因原文 | `连接被拒绝：目标端口没有进程在听（daemon 没起来）` |

写不出 `usage` 或 `next_step`，说明还没搞清楚这个错误，不许只写一句「失败了」。

## 6. 事件命名

格式：小写点分，`<对象>.<动作>`。对象是名词，动作是动词。

已用事件：

| 事件 | 含义 |
| --- | --- |
| `app.launch` | App 启动 |
| `app.self_check` | App 跑自检后退出 |
| `app.window_check` | 窗口自检完成 |
| `daemon.probe` | 探活 CAO daemon |
| `daemon.launch` | 拉起没在运行的 daemon（票 #3） |
| `daemon.restart` | 重启 daemon（票 #3） |
| `daemon.drill` | 故障演练：人为停掉 daemon |
| `session.create` | 新建 CAO session |
| `session.create.accepted` | 已受理新建请求 |
| `cao.request` | 调用了 CAO HTTP 接口 |
| `session.create.done` | CAO session 已建立 |
| `operation.failed` | 关键路径失败（通用） |
| `log.serialize_failed` | 日志本身序列化失败 |

## 7. 脱敏

字段名里含 `token`、`secret`、`password`、`authorization`、`api_key`、`cookie` 的，
值一律写成 `***`。往日志里塞凭据前先想一秒。

## 8. 排查手册

```sh
# 某次操作的完整链路
grep 'req_4153cf1b591443a1' ~/Library/Logs/MuseLoop/museloop.log

# 只看失败
grep '"level":"error"' ~/Library/Logs/MuseLoop/museloop.log

# 只看某个对象的事件
grep '"event":"daemon.probe"' ~/Library/Logs/MuseLoop/museloop.log

# 最近的十条
tail -10 ~/Library/Logs/MuseLoop/museloop.log
```

## 9. 代码入口

| 文件 | 职责 |
| --- | --- |
| `app/Sources/MuseLoopKit/Logging/LogLevel.swift` | 级别 |
| `app/Sources/MuseLoopKit/Logging/RequestID.swift` | 请求 ID |
| `app/Sources/MuseLoopKit/Logging/LogEntry.swift` | 一条日志与 JSON 渲染、脱敏 |
| `app/Sources/MuseLoopKit/Logging/LogSink.swift` | 日志去处：文件滚动、内存留存 |
| `app/Sources/MuseLoopKit/Logging/LogStore.swift` | 日志文件位置 |
| `app/Sources/MuseLoopKit/Logging/Logger.swift` | 写日志、开请求、记失败 |
| `app/Sources/MuseLoopKit/Logging/OperationError.swift` | 错误的四件套字段 |
| `app/Sources/MuseLoopKit/Backend/DaemonHealth.swift` | daemon 真实探活与错误说明（HTTP 探活唯一实现，票 #3 的 HTTP 探活也走它） |
| `app/Sources/MuseLoopKit/Daemons/DaemonSupervisor.swift` | daemon 拉起与常驻：探活、LaunchAgent 托管、重启（票 #3） |
| `app/Sources/MuseLoopKit/Logging/CrashGuard.swift` | App 级崩溃兜底：崩溃记录落盘、信号与未捕获异常的处理（票 #52 B7） |
| `app/Sources/MuseLoopKit/StateCue.swift` | 状态语义三通道：图标 + 文案 + 朗读短语（票 #52 B6） |

用法：

```swift
let request = Logger.shared.beginRequest("session.create", "新建 CAO session", fields: ["subject": "session:demo"])
request.log(.info, "cao.request", "已调用 POST /sessions")
request.failure(OperationError(location: ..., usage: ..., nextStep: ..., cause: ...))
```

## 10. 崩溃日志（App 级兜底）

App 崩了不能一声不响。崩溃记录单独落一份文件，位置与格式如下。

| 项 | 值 |
| --- | --- |
| 路径 | `~/Library/Logs/MuseLoop/crash.log` |
| 格式 | JSON Lines，一行一条 JSON，字段顺序固定（见下表） |
| 目录覆盖 | 环境变量 `MUSELOOP_LOG_DIR`，与主日志同一个目录 |
| 触发 | 信号（`SIGILL` / `SIGABRT` / `SIGTRAP` / `SIGSEGV` / `SIGBUS` / `SIGFPE`）与未捕获的 Objective-C 异常 |

字段（顺序固定，解析时别按字典序排）：

| 字段 | 含义 |
| --- | --- |
| `kind` | `caught`（运行中被兜底接住）、`uncaught_signal`（收到信号）、`uncaught_exception`（未捕获异常） |
| `context` | 哪一块崩了 |
| `detail` | 细节：错误原文或信号名 |
| `log_path` | 崩溃日志自己的位置 |
| `next_step` | 下一步：出了这个事该做什么 |
| `summary` | 发生了什么：一句话人话 |
| `ts` | UTC 时间，ISO8601 秒精度 |
| `id` | 记录标识（认领时用） |

认领一条记录时追加一行 `kind=acknowledged`，里面带被认领的 `id`；
下次启动读出最后一条没被认领的崩溃记录，在界面上提示「上次崩了」。

```sh
# 最近一次崩溃
tail -1 ~/Library/Logs/MuseLoop/crash.log

# 所有真崩（信号与异常）
grep '"kind":"uncaught' ~/Library/Logs/MuseLoop/crash.log
```
