# museloop 插件钩子事件

本参考文档说明 museloop 目前会发出的每一种事件类型，以及送到每个钩子处理函数的 dataclass。
`@hook` 装饰器和事件 dataclass 都从 `museloop.plugins` 导入。

## 通用约定

所有事件都继承自 `MuseloopEvent`：

| 字段 | 类型 | 说明 |
|---|---|---|
| `event_type` | `str` | 事件标识符，例如 `"post_send_message"`。与传给 `@hook(...)` 的字符串一致。 |
| `timestamp` | `datetime` | 带时区的 UTC 时间，事件构造时写入。 |
| `session_id` | `str \| None` | 事件来自已知 museloop 会话时填入；否则为 `None`。 |

所有具体事件都用 `post_` 前缀，表示它们在底层操作**成功之后**才触发。目前没有 `pre_*`
钩子 —— v1 里插件没法否决或改写操作。

派发是即发即忘的：钩子里抛出的异常会被注册表捕获并记成警告，绝不会回传给 museloop。
跨钩子、跨插件都不保证顺序。

## 事件目录

### `post_send_message`

在消息成功投递到 agent 收件箱之后触发。三条编排路径都会发 —— 直接 `send_message`、
同步 `handoff`、异步 `assign`。多步编排（`handoff`、`assign`）每次投递发一个
`PostSendMessageEvent`。

```python
@dataclass
class PostSendMessageEvent(MuseloopEvent):
    event_type: str = "post_send_message"
    sender: str = ""              # terminal_id of the sending agent
    receiver: str = ""            # terminal_id of the receiving agent
    message: str = ""             # raw message content delivered to the inbox
    orchestration_type: str = ""  # "send_message" | "handoff" | "assign"
```

用途：把 agent 之间的消息转发到聊天应用、审计日志、会话回放。

### `post_create_session`

在 museloop 会话成功创建之后触发。

```python
@dataclass
class PostCreateSessionEvent(MuseloopEvent):
    event_type: str = "post_create_session"
    session_name: str = ""
```

继承自 `MuseloopEvent` 的 `session_id` 会填新建会话的 id。

用途：仪表盘跟踪会话、新工作流启动时告警。

### `post_kill_session`

在 museloop 会话成功关闭之后触发。

```python
@dataclass
class PostKillSessionEvent(MuseloopEvent):
    event_type: str = "post_kill_session"
    session_name: str = ""
```

继承来的 `session_id` 标识被关闭的会话。

用途：清理与会话绑定的外部资源、工作流结束通知。

### `post_create_terminal`

在 museloop 终端（会话里的单个 agent 窗口）成功创建之后触发。

```python
@dataclass
class PostCreateTerminalEvent(MuseloopEvent):
    event_type: str = "post_create_terminal"
    terminal_id: str = ""
    agent_name: str | None = None  # Agent profile name, if one was supplied
    provider: str = ""             # e.g. "claude_code", "kiro_cli", "codex", "antigravity_cli"
```

用途：按 agent 观测、provider 专有初始化、对外维护运行中 agent 的清单。

### `post_kill_terminal`

在 museloop 终端成功关闭之后触发。

```python
@dataclass
class PostKillTerminalEvent(MuseloopEvent):
    event_type: str = "post_kill_terminal"
    terminal_id: str = ""
    agent_name: str | None = None
```

用途：按 agent 清理、终端异常退出时告警（配合你自己的状态跟踪）。

## 速查表

| 事件类型字符串 | Dataclass | 额外字段（`MuseloopEvent` 之外） |
|---|---|---|
| `post_send_message` | `PostSendMessageEvent` | `sender`、`receiver`、`message`、`orchestration_type` |
| `post_create_session` | `PostCreateSessionEvent` | `session_name` |
| `post_kill_session` | `PostKillSessionEvent` | `session_name` |
| `post_create_terminal` | `PostCreateTerminalEvent` | `terminal_id`、`agent_name`、`provider` |
| `post_kill_terminal` | `PostKillTerminalEvent` | `terminal_id`、`agent_name` |

## 尚未支持

下面这些在 v1 里明确不在范围内（背景见 `docs/feat-plugin-hooks-design.md` §2）。今天不要写
依赖它们的插件。

- **`pre_*` 钩子** —— 没有前置事件变体；插件不能否决或改写操作。
- **按钩子过滤 / 优先级** —— 某事件类型的所有钩子都会收到所有事件；执行顺序不固定。
- **同步钩子** —— 所有钩子都必须是 `async def`。
- **provider、流程、错误或 MCP 工具调用事件** —— 目前不发。
- **注入式插件配置** —— 插件在 `setup()` 里读自己的环境变量 / 配置文件。
