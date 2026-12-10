# Codex CLI 可抽取的输出形态（调研）

调研对象：本机 Codex CLI，版本 `codex-cli 0.175.0`，可执行文件 `/Users/csb/.local/bin/codex`
调研日期：2026-12-10
对应票号：[GitHub issue #33](https://github.com/musey168/museloop/issues/33)

## 结论先行

1. **程序化读取不要用交互式 TUI。** TUI 是 ratatui 全屏重绘 + ANSI 控制序列，没有稳定的文本分隔标记。
2. **首选 `codex exec --json`**：stdout 是 JSONL 事件流，含 `thread.started` / `turn.started` /
   `item.*` / `turn.completed` / `turn.failed` / `error`，是唯一有官方文档 + 源码双重佐证的
   稳定机器可读接口。
3. **最终答复有三个稳定落点**：`-o <file>` 写的最后消息文件、`--json` 流里的
   `item.completed` 且 `item.type == "agent_message"`、以及 stdout 的纯文本（非 `--json` 时）。
4. **`codex exec` 的 stdout/stderr 分工已变**（0.175.0 实测）：非 `--json` 时 stdout 只有最终答复
   纯文本，stderr 是人类可读的进度流；**加 `--json` 后 stderr 只剩一行
   `Reading additional input from stdin...`，全部事件走 stdout**。这与官方文档
   "streams progress to stderr" 的表述不完全一致，见 §2.3。
5. **交互式 TUI 若必须用，只有一个事实通用的判据**：`--no-alt-screen` 内联模式下进程退出时
   stdout 末尾打印 `Session ID: <thread_id>`，这是 app-server / rollout / resume 全链路的主键。
   OSC 7501 `state=` 序列**不可靠**（见 §5.2）。
6. **更稳的第三条路是 `codex app-server`**：JSON-RPC 2.0 over stdio，有完整双向事件流
   （`turn/started` / `item/*` / `turn/completed`），且 `codex app-server generate-json-schema`
   能导出与当前版本严格匹配的 JSON Schema。已在 0.175.0 上实测跑通一轮完整对话。

---

## 1. 交互式 TUI 的输出形态

### 1.1 结论

**全屏重绘 + ANSI 控制序列，没有可识别的文本分隔标记。**

### 1.2 实测证据

用 pty 抓取 `codex`（默认全屏模式）与 `codex --no-alt-screen`（内联模式）的原始字节流。

**默认全屏模式**启动序列（`cat -v` 转义后）：

```
^[[?2004h^[[>4;0m^[[>5u^[[?1004h^[[?u^[[8$p^[[?1007$p^[[c^[[6n^[]10;?^[\^[]11;?^[\^[[?2026h^[[?25l^[[?1049h...
```

要点：

| 序列 | 含义 |
|---|---|
| `ESC[?1049h` | 进入**备用屏幕**（alternate screen），退出时 `ESC[?1049l` 切回 |
| `ESC[?25l` / `ESC[?25h` | 隐藏 / 显示光标 |
| `ESC[?2026h` / `ESC[?2026l` | 同步输出（synchronized output），成批刷新 |
| `ESC[<row>;<col>H` + `ESC[K` | **绝对光标定位 + 清除到行尾**，ratatui 的典型重绘手法 |
| `ESC[?2004h` | bracketed paste |
| `ESC[?1000h` / `?1002h` / `?1003h` / `?1006h` | 鼠标追踪开启 |
| `ESC[>4;0m` / `ESC[>5u` | modifyOtherKeys / Kitty keyboard protocol |

典型重绘片段（可见每帧都是「定位 + 擦行」）：

```
^[[1;1H^[[J^[[?25l^[[1;2H^[[0m^[[K^[[2;29H^[[0m^[[K^[[3;13H^[[0m^[[K^[[4;2H^[[0m^[[K...
```

**结论**：全屏模式下终端里看到的一切都是重绘结果，历史内容不留在 scrollback 里，
程序无法从字节流里切出「一段答复」。默认模式**不可用于程序化抽取**。

### 1.3 内联模式（`--no-alt-screen`）

`--no-alt-screen` 让 TUI 走 inline 模式，保留终端 scrollback。实测仍然有 ANSI 控制序列，
但**有可识别的结构化文本**：

- 顶部标题块：`OpenAI Codex (v0.175.0)`、`/private/tmp/codexprobe`、`permissions: YOLO mode`
- 输入提示符：**`›`（U+203A，字节 `e2 80 ba`）**，后跟灰色占位符 `Ask Codex to do anything`
- 底部状态行：`MiniMax-M3.1-Flash · MiniMax Code high · /private/tmp/codexprobe · Ready · <session_id>`
- 状态行中段随回合变化：`Starting` → `Ready`；退出时短暂出现 `Shutting down...`
- 退出时在 stdout 末尾打印一行：`Session ID: 01a25e7a-1b33-7022-928f-1450b939edf4`

状态词来源（源码佐证）：

```
codex-rs/tui/src/chatwidget/statusline_state.rs (rust-v0.175.0)
pub(super) enum StatuslineStateRunState {
    Starting,
    Ready,
    Working,
    Waiting,
    Thinking,
}
```

`Ready` 的判定逻辑（同文件 `status_line_run_state`）：

```rust
pub(super) fn status_line_run_state(&self) -> StatuslineStateRunState {
    if self.mcp_startup_status.is_some() {
        return StatuslineStateRunState::Starting;
    }
    if !self.bottom_pane.is_task_running() {
        return StatuslineStateRunState::Ready;
    }
    match self.status_state.terminal_title_status_kind {
        TerminalTitleStatus::Working => StatuslineStateRunState::Working,
        TerminalTitleStatus::WaitingForBackgroundTerminal => StatuslineStateRunState::Waiting,
        TerminalTitleStatus::Thinking => StatuslineStateRunState::Thinking,
    }
}
```

### 1.4 OSC 序列

实测抓到的所有 OSC 序列（内联模式）：

```
ESC]10;?ESC\      前景色查询
ESC]11;?ESC\      背景色查询
ESC]0;codexprobe  终端标题
ESC]7501;state=idle:app=codex
ESC]7501;state=clear
```

`ESC]0;` 是终端标题，里面嵌了活动指示字符 `⠋` / `⠙` / `⠹`（braille spinner）。
`ESC]7501;` 是终端程序状态协议，详见 §5.2。

---

## 2. 非交互 / 结构化输出模式

### 2.1 `codex exec`（非交互主入口）

命令与关键参数（实测 `codex exec --help`）：

| 参数 | 说明 |
|---|---|
| `--json` | `Print events to stdout as JSONL` |
| `-o, --output-last-message <FILE>` | `Specifies file where the last message from the agent should be written` |
| `--output-schema <FILE>` | `Path to a JSON Schema file describing the model's final response shape` |
| `--color <COLOR>` | `always` / `never` / `auto`（默认 auto） |
| `--skip-git-repo-check` | 允许在非 Git 仓库里跑 |
| `--ephemeral` | 不落盘 session 文件 |
| `--trust` / `--ignore-user-config` / `--ignore-rules` / `--strict-config` | 权限与配置控制 |
| `-C, --cd <DIR>` / `--worktree` / `--add-dir` | 工作目录与沙箱边界 |
| `-m, --model` / `--oss` / `--local-provider` | 模型路由 |
| `--sandbox` / `-a, --ask-for-approval` / `--dangerously-bypass-approvals-and-sandbox` | 沙箱与审批策略 |

子命令：`codex exec resume`（`--last` / `--all` / `<SESSION_ID>`）、`codex exec fork <SESSION_ID>`、
`codex exec review`。

### 2.2 `--json` 事件流（推荐）

**实测**（`codex exec --skip-git-repo-check --json '回答"ok"即可'`，stdout 逐行）：

```jsonl
{"type":"thread.started","thread_id":"01a25e71-84f8-7a53-a98c-a78521190325"}
{"type":"turn.started"}
{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"ok"}}
{"type":"turn.completed","usage":{"input_tokens":19040,"cached_input_tokens":4608,"cache_write_input_tokens":0,"output_tokens":3,"reasoning_output_tokens":0}}
```

**实测**（带工具调用的回合）：

```jsonl
{"type":"thread.started","thread_id":"01a25e71-9b79-7a30-ad33-edac523f5215"}
{"type":"turn.started"}
{"type":"item.completed","item":{"id":"item_0","type":"reasoning","text":"User asks to run ls -la and briefly explain. ..."}}
{"type":"item.started","item":{"id":"item_1","type":"command_execution","command":"/bin/zsh -lc 'rtk ls -la'","aggregated_output":"","exit_code":null,"status":"in_progress"}}
{"type":"item.completed","item":{"id":"item_1","type":"command_execution","command":"/bin/zsh -lc 'rtk ls -la'","aggregated_output":"644  exit.txt  7B\n...","exit_code":0,"status":"completed"}}
{"type":"item.completed","item":{"id":"item_3","type":"agent_message","text":"..."}}
{"type":"turn.completed","usage":{"input_tokens":38487,"cached_input_tokens":23552,"cache_write_input_tokens":0,"output_tokens":344,"reasoning_output_tokens":96}}
```

**顶层事件类型**（源码 `codex-rs/exec/src/exec_events.rs`，tag `rust-v0.175.0`）：

```rust
#[serde(tag = "type")]
pub enum ThreadEvent {
    #[serde(rename = "thread.started")]  ThreadStartedEvent,
    #[serde(rename = "turn.started")]    TurnStartedEvent,
    #[serde(rename = "turn.completed")] TurnCompletedEvent,
    #[serde(rename = "turn.failed")]    TurnFailedEvent,
    #[serde(rename = "item.started")]   ItemStartedEvent,
    #[serde(rename = "item.updated")]   ItemUpdatedEvent,
    #[serde(rename = "item.completed")] ItemCompletedEvent,
    #[serde(rename = "error")]          ThreadErrorEvent,
}
```

**item 类型**（同文件 `ThreadItemDetails`，`rename_all = "snake_case"`）：

```rust
pub enum ThreadItemDetails {
    AgentMessage(AgentMessageItem),         // type: "agent_message"，字段 text（0.175.0 无 phase）
    Reasoning(ReasoningItem),               // type: "reasoning"，字段 text
    CommandExecution(CommandExecutionItem), // type: "command_execution"
    FileChange(FileChangeItem),             // type: "file_change"
    McpToolCall(McpToolCallItem),           // type: "mcp_tool_call"
    CollabToolCall(CollabToolCallItem),     // type: "collab_tool_call"
    WebSearch(WebSearchItem),               // type: "web_search"
    TodoList(TodoListItem),                 // type: "todo_list"
    Error(ErrorItem),                       // type: "error"，字段 message
}
```

**失败形态**（源码 `event_processor_with_jsonl_output.rs`，tag `rust-v0.175.0`）：
`TurnStatus::Failed` → `turn.failed`（含 `error.message`）；
`TurnStatus::Interrupted` → **不发** `turn.failed`/`turn.completed`，直接 shutdown（源码里
`self.final_message = None; self.emit_final_message_on_shutdown = false;`）。
这是重要细节：**被中断的回合在 JSONL 里没有终止事件**，只能靠进程退出码判断。

### 2.3 stdout / stderr 分工（实测，与官方文档有出入）

**非 `--json`**（`codex exec --skip-git-repo-check '回答"ok"即可'`）：

- **stdout**：只有最终答复纯文本，实测就是 `ok\n`
- **stderr**：人类可读进度流，包含：

```
Reading additional input from stdin...
OpenAI Codex v0.175.0
--------
workdir: /private/tmp/codexprobe
model: minimax-code/MiniMax-M3.1-Flash
provider: magpie
approval: never
sandbox: danger-full-access
reasoning effort: high
reasoning summaries: none
session id: 01a25e71-695e-7292-a7e0-d366aea155d9
--------
user
回答"ok"即可
hook: SessionStart
...
exec
/bin/zsh -lc '...' in /private/tmp/codexprobe
exited 0 in 12ms:
...
codex
ok
hook: Stop
hook: Stop Completed
tokens used
18,915
```

**加 `--json`**：

- **stdout**：全部 JSONL 事件
- **stderr**：只剩一行 `Reading additional input from stdin...`

官方文档 `https://learn.chatgpt.com/docs/non-interactive-mode` 写的是
"Codex streams progress to stderr and prints only the final agent message to stdout"，
这句话描述的是**默认（无 `--json`）模式**。加 `--json` 后进度改走 stdout 事件流，
stderr 只剩 stdin 提示。文档没有明说这一点，属于**实测确认、文档未覆盖**的差异，
写集成代码时不要假设「stderr 永远是进度流」。

### 2.4 `--output-schema`（结构化最终答复）

**实测**（schema 要求 `project_name` + `languages` 数组）：

stdout 与 `-o` 文件内容：

```json
{
  "project_name": "Codex CLI",
  "languages": ["Rust", "Shell"]
}
```

（上面的围栏是模型输出里带的 markdown 代码块。）

注意 0.175.0 实测输出**带 markdown ```json 围栏**，且模型可能追加说明文字
（实测追加了「未核实项：…」一行）。**不是严格 JSON**，需要自己剥围栏 + 提取。

### 2.5 `codex review`（非交互代码评审）

`codex review --help` 实测：**没有 `--json`、没有 `-o`**。只有
`--uncommitted` / `--base <BRANCH>` / `--commit <SHA>` / `--title <TITLE>` / `--trust` 等。

实测 `codex review --uncommitted` 超过 90 秒未返回（本次未取到最终输出，不下结论）。
**结论：`codex review` 目前不适合做程序化抽取。**

### 2.6 `codex app-server`（JSON-RPC 2.0 事件流）

**实测跑通完整一轮对话**（stdio transport，`codex app-server`）：

请求侧（写到 stdin，每行一个 JSON，**注意没有 `jsonrpc:"2.0"` 头**）：

```json
{"method":"initialize","id":0,"params":{"clientInfo":{"name":"probe","title":"probe","version":"0.1.0"}}}
{"method":"initialized","params":{}}
{"method":"thread/start","id":1,"params":{}}
{"method":"turn/start","id":2,"params":{"threadId":"<id>","input":[{"type":"text","text":"回答ok即可"}]}}
```

响应侧（stdout，JSONL）：

```json
{"id":0,"result":{"userAgent":"probe/0.175.0 (Mac OS 26.2.0; arm64) ghostty/1.3.2-dev (probe; 0.1.0)","codexHome":"/Users/csb/.codex","platformFamily":"unix","platformOs":"macos"}}
{"id":1,"result":{"thread":{"id":"01a25e79-0398-7411-a482-d8a0ec0e31ea","environments":[...],"modelProvider":"magpie","model":"minimax-code/MiniMax-M3.1-Flash","reasoningEffort":"high"}}}
{"method":"thread/started","params":{"thread":{...}}}
{"method":"turn/started","params":{"threadId":"...","turn":{"id":"...","status":"inProgress"}}}
{"method":"item/started","params":{"item":{"type":"userMessage","id":"...","content":[{"type":"text","text":"回答ok即可"}]},"threadId":"...","turnId":"..."}}
{"method":"item/started","params":{"item":{"type":"agentMessage","id":"msg_...","text":"","phase":null},"threadId":"...","turnId":"..."}}
{"method":"item/agentMessage/delta","params":{"threadId":"...","turnId":"...","itemId":"msg_...","delta":"ok"}}
{"method":"item/completed","params":{"item":{"type":"agentMessage","id":"msg_...","text":"ok","phase":"final_answer"},"threadId":"...","turnId":"..."}}
{"method":"thread/tokenUsage/updated","params":{"threadId":"...","turnId":"...","tokenUsage":{"total":{...},"last":{...},"modelContextWindow":950000}}}
{"method":"thread/status/changed","params":{"threadId":"...","status":{"type":"idle"}}}
{"method":"turn/completed","params":{"threadId":"...","turn":{"id":"...","items":[{"type":"agentMessage","text":"ok","phase":"final_answer"}],"itemsView":"summary","status":"completed","error":null,"durationMs":3768}}}
```

**终止判据（事实通用）**：`turn/completed` 通知里 `params.turn.status` 取值
`completed` / `interrupted` / `failed`，且 `params.turn.items` 数组里
`type == "agentMessage"` 且 `phase == "final_answer"` 的项的 `text` 即最终答复。

**Schema 导出**（实测可用）：

```bash
codex app-server generate-json-schema --out ./schemas --experimental
```

产出 `codex_app_server_protocol.schemas.json` / `.v2.schemas.json` 以及每个类型一个文件，
共 47 个文件（含 `ServerNotification.json`、`ClientRequest.json`）。
官方文档明说：「Each output is specific to the Codex version you ran, so the generated
artifacts match that version exactly」——即**每个版本导出一次、随版本更新**，
不要把 schema 硬编码进代码。

### 2.7 `codex exec resume`（续跑）

**实测**：`codex exec resume --skip-git-repo-check --json <SESSION_ID> "那个数字是多少"` 可用，
输出仍是同一套 JSONL 事件流。注意 **resume 必须显式带 `--skip-git-repo-check`**，
否则报 `Not inside a trusted directory and --skip-git-repo-check was not specified.`（退出码 1）。

### 2.8 磁盘 session 文件（rollout JSONL）

`~/.codex/sessions/YYYY/MM/DD/rollout-<ISO时间>-<session_id>.jsonl`。
实测 0.175.0 共 407 个文件（截至调研时）。

行结构：`{"timestamp":..., "ordinal":N, "type":..., "payload":{...}}`

| `type` | 关键 payload 字段 |
|---|---|
| `session_meta` | `id`, `session_id`, `cwd`, `originator`, `cli_version`, `source`, `thread_source`, `model_provider` |
| `event_msg` | 内层 `type`：`task_started` / `task_complete` / `item_completed` / `token_count` / `thread_settings_applied` |
| `response_item` | 内层 `type`：`message` / `function_call` / `reasoning` 等 |
| `turn_context` | `turn_id`, `cwd`, `approval_policy`, `model` 等 |
| `token_usage_record` | `usage`, `turn_token_usage`, `thread_token_usage` |
| `world_state` | `full`, `state` |

**实测**：最终答复有两处冗余副本。

```json
{"type":"event_msg","payload":{"type":"task_complete","root_turn_id":"...","turn_id":"...","last_agent_message":"ok","started_at":1796880827,"completed_at":1796880830,"duration_ms":2342,"time_to_first_token_ms":1976}}
```

```json
{"type":"response_item","payload":{"type":"message","status":"completed","id":"msg_...","role":"assistant","content":[{"type":"output_text","text":"ok"}],"phase":"final_answer"}}
```

`originator` 区分来源：`codex_exec`（非交互）/ `codex-tui`（交互式）/ 子代理。

**注意**：rollout 是 Codex 内部持久化格式，官方没有稳定性承诺，
且 `--ephemeral` 会直接不落盘。**不建议作为 museloop 的主数据源**，
可以作为「事后取证」的补充。

### 2.9 `codex exec` 人类可读模式的 stderr 里有 `tokens used` 与 `session id`

非 `--json` 模式下 stderr 尾部固定有：

```
tokens used
18,915
```

且头部 banner 里有 `session id: 01a25e71-...`。
这是给人看的格式，**不建议解析**；要用就用 `--json` 的 `thread.started.thread_id`。

---

## 3. 退出时能否拿到最终答复完整文本

### 3.1 结论表

| 形态 | 最终答复位置 | 是否完整 | 证据 |
|---|---|---|---|
| `codex exec`（无 `--json`） | **stdout** | 是，纯文本 | 实测 stdout == `ok` |
| `codex exec --json` | **stdout**（JSONL 流里的 `item.completed` / `type=="agent_message"`） | 是 | 实测 |
| `codex exec -o <file>` | **文件** | 是 | 实测 `-o last.txt` 内容与 stdout 一致 |
| `codex exec --output-schema -o <file>` | **文件** | 是，但**带 markdown 围栏 + 可能追加说明文字** | 实测 |
| `codex app-server` | **stdout 的 JSON-RPC 流**（`turn/completed` → `items[].text`） | 是 | 实测 |
| `codex exec` stderr | 否（含 reasoning 全文、工具输出，但最终答复与 stdout 重复） | — | 实测 |
| rollout JSONL | 是（`task_complete.last_agent_message` / `response_item` 的 `output_text`） | 是 | 实测 |
| 交互式 TUI | **不可靠**（全屏重绘）；内联模式可从退出行 `Session ID:` 拿到 thread id，再查 rollout | 否 | 实测 |

### 3.2 `-o` 文件的写入时机（源码）

`codex-rs/exec/src/event_processor_with_jsonl_output.rs`（tag `rust-v0.175.0`）：

```rust
ServerNotification::TurnCompleted(notification) => {
    match notification.turn.status {
        TurnStatus::Completed => {
            ...
            self.emit_final_message_on_shutdown = true;
            events.push(ThreadEvent::TurnCompleted(...));
            CodexStatus::InitiateShutdown
        }
        TurnStatus::Failed => {
            self.final_message = None;
            self.emit_final_message_on_shutdown = false;   // ← 失败时不写文件
            ...
        }
        TurnStatus::Interrupted => {
            self.final_message = None;
            self.emit_final_message_on_shutdown = false;   // ← 中断时不写文件
        }
        ...
    }
}
```

```rust
fn print_final_output(&mut self, output: Option<BoundOutput>) -> anyhow::Result<()> {
    if self.emit_final_message_on_shutdown
        && let (Some(path), Some(file)) = (self.last_message_path.as_deref(), output)
    {
        self.output.handle_last_message(self.final_message.as_deref(), path, file)?;
    }
    Ok(())
}
```

```rust
fn handle_last_message(&mut self, last_agent_message: Option<&str>, path: &Path, file: BoundOutput) {
    let message = last_agent_message.unwrap_or_default();
    ...
    if last_agent_message.is_none() {
        self.stderr(format_args!("Warning: no last agent message; wrote empty content to {}", ...));
    }
}
```

**重要推论**：

- `-o` 文件**只在 `TurnStatus::Completed` 时写**；失败 / 中断不写。
- 若模型压根没产出 agent message，会写**空文件**并在 stderr 打印
  `Warning: no last agent message; wrote empty content to <path>`。
- 所以 museloop 判定「拿到答复」时，**必须同时检查退出码 + 文件非空**，
  不能只看文件存在。

### 3.3 退出码（实测）

| 场景 | 退出码 | stdout | stderr |
|---|---|---|---|
| 正常完成 | `0` | 最终答复 | 进度流 |
| `--oss` 但没配 provider | `1` | 空 | `Error: No default OSS provider configured. Use --local-provider=provider or set oss_provider to one of: lmstudio, ollama in config.toml` |
| `-C /nonexistent-dir-xyz` | `1` | 空 | `Error: No such file or directory (os error 2)` |
| `codex resume` 不在受信任目录 | `1` | 空 | `Not inside a trusted directory and --skip-git-repo-check was not specified.` |
| 模型元数据缺失（降级不报错） | `0` | 答复 | JSONL 里有一条 `item.completed` `type=="error"` |

模型降级那条实测样例：

```json
{"type":"item.completed","item":{"id":"item_0","type":"error","message":"Model metadata for `nonexistent/model-xyz` not found. Defaulting to fallback metadata; this can degrade performance and cause issues."}}
```

**注意**：进程退出码 `0` **不代表成功**——降级场景仍是 0。
必须同时检查 JSONL 里有没有 `type=="error"` 的 item。

---

## 4. 输入框 / 提示符形态与「AI 已答完」判据

### 4.1 输入框形态

**实测**（内联模式，字节级）：

```
ESC[15;1H SPACE ESC[1m › ESC[22m ESC[2m Ask Codex to do anything ESC[0m
```

其中 `›` 的 UTF-8 字节是 `e2 80 ba`（U+203A SINGLE RIGHT-POINTING ANGLE QUOTATION MARK）。

- 提示符字符：**`›`（U+203A）**
- 占位提示文本：**`Ask Codex to do anything`**（灰色 dim 样式）
- 底部另有 `← for agents`（字节 `e2 86 90`）与 `? for shortcuts`

源码佐证（`codex-rs/tui/src/bottom_pane/chat_composer.rs`）：

```rust
"›"
"›".bold()
"›".dim()
...
"Ask Codex to do anything".to_string(),
```

### 4.2 「AI 已答完，可以继续输入了」的判据

按可靠性排序：

| # | 判据 | 适用形态 | 可靠性 | 证据 |
|---|---|---|---|---|
| 1 | 收到 `turn/completed` 事件（status=completed） | app-server | **高**（结构化事件） | 实测 |
| 2 | 收到 `turn.completed` JSONL 行 | `codex exec --json` | **高**（结构化事件） | 实测 + 源码 |
| 3 | 进程退出且退出码 0 + stdout 非空 | `codex exec` | **高** | 实测 |
| 4 | 收到 `thread/status/changed` 且 `status.type == "idle"` | app-server | **高** | 实测 |
| 5 | 状态行出现 `Ready` | TUI 内联模式 | **中**（文本可被改、可被模型输出污染、且 `Ready` 也出现在启动态） | 实测 + 源码 |
| 6 | 状态行出现 `Session ID: <id>` | TUI 内联模式退出时 | **高**（结构化、唯一） | 实测 + 源码 |
| 7 | OSC 7501 `state=done` | TUI | **低**（见 §5.2，实际不出现） | 实测 |

### 4.3 「Ready」的陷阱

`Ready` 不等于「AI 答完了」。源码判定：

```rust
if self.mcp_startup_status.is_some() {
    return StatuslineStateRunState::Starting;
}
if !self.bottom_pane.is_task_running() {
    return StatuslineStateRunState::Ready;
}
```

即 `Ready` = 「当前没有任务在跑」，**包括还没发过 prompt 的空闲态**。
实测启动后第一次渲染底部就是 `Ready`，发 prompt 后变 `Starting`，
答完再回 `Ready`——**同一个词对应两种状态，无法区分**。

---

## 5. 事实通用的「本轮输出结束」判据

### 5.1 推荐组合

**对 `codex exec --json`（museloop 首选）**：

```
结束判据 = 收到 {"type":"turn.completed"} 且进程退出码 == 0
最终答复 = 该轮最后一个 {"type":"item.completed","item":{"type":"agent_message","text":...}}
```

补充：`turn.failed` 表示失败；**被中断的回合两者都不发**，只能靠进程退出码 +
stdout 流结束来判断（这本身也是个「回合结束」信号）。

**对 `codex app-server`**：

```
结束判据 = 收到 {"method":"turn/completed","params":{"turn":{"status":"completed"|"interrupted"|"failed"}}}
最终答复 = params.turn.items[] 中 type=="agentMessage" 且 phase=="final_answer" 的 .text
```

这两个判据都由**显式的类型字段**驱动，不是靠文本匹配，跨版本稳定。

### 5.2 OSC 7501 不可靠（重要）

源码 `codex-rs/tui/src/terminal_program_status.rs`（tag `rust-v0.175.0`）定义了完整状态机：

```rust
pub(crate) enum ProgramStatus {
    Idle, Working, Blocked(ProgramStatusKind), Done, Error,
}

fn protocol_state(self) -> &'static str {
    match self {
        Self::Idle => "idle",
        Self::Working => "working",
        Self::Blocked(_) => "blocked",
        Self::Done => "done",
        Self::Error => "error",
    }
}
```

**但实测 0.175.0 只发出两个值**：`state=idle:app=codex`（启动时）和 `state=clear`（退出时）。
**`state=working` / `state=done` 从未出现**。

原因在 `terminal_capabilities.rs`（tag `rust-v0.175.0`）：

```rust
let osc_7501 = stdout_is_terminal
    && match terminal.backend {
        Some(TerminalBackend::Vte { version }) => {
            version.is_none_or(|version| version >= MIN_VTE_VERSION_WITH_SAFE_OSC)
        }
        None => true,
    };
```

即：**stdout 不是终端**（管道、herdr 采集、CI）时 OSC 7501 **完全不发**；
且状态更新走 `pre_draw_tick()`，只在重绘时刷新——
**「本轮结束」这种非重绘时刻的状态切换可能丢失**。

**结论：不要用 OSC 7501 做程序化判据。**

### 5.3 唯一事实通用的 TUI 判据

内联模式（`--no-alt-screen`）进程退出时，stdout 末尾固定输出：

```
Session ID: 01a25e7a-1b33-7022-928f-1450b939edf4
```

源码 `codex-rs/tui/src/app/exit_summary.rs`（tag `rust-v0.175.0`）：

```rust
} else if let Some(thread_id) = self.thread_id {
    lines.push(format!("Session ID: {thread_id}"));
}
```

这是**结构化、带唯一主键**的，比 `Ready` 强得多。
拿到它之后可以用 `codex exec resume <SESSION_ID>` 续跑，
或读 rollout JSONL 取最终答复。

---

## 6. 给 museloop 的落地建议

### 6.1 推荐架构

```
museloop worker
  └─ codex exec --json --skip-git-repo-check -C <workdir> <prompt>
       ├─ stdout  → JSONL 事件流（解析 turn.completed / item.completed）
       ├─ -o file → 最终答复全文
       └─ exit code
```

理由：

1. stdout 是纯 JSONL，无 ANSI，无屏幕尺寸依赖，可直接 `json.loads` 逐行。
2. 事件类型由源码 `exec_events.rs` 定义，字段名稳定（`type` / `thread_id` / `item` / `usage`）。
3. 不依赖终端能力检测，管道 / herdr / CI 行为一致。
4. 已有官方文档 + 源码双重佐证。

### 6.2 判定「本轮成功」的完整规则

```
成功 = (退出码 == 0)
     AND (JSONL 中存在 type=="turn.completed")
     AND (JSONL 中不存在 type=="error" 的 item)
     AND (存在 type=="agent_message" 的 item.completed)

失败 = 退出码 != 0
     OR 存在 type=="turn.failed"
     OR 存在 type=="error" 的 item
```

对应到用户可见的验收证据：**最终答复文本** + **退出码** + **是否有 error 项**。

### 6.3 不推荐 / 不适用

| 方案 | 判断 |
|---|---|
| 交互式 TUI 全屏模式 + 屏幕抓取 | ❌ 不可能可靠抽取 |
| 交互式 TUI 内联模式 + 抓 `Ready` | ⚠️ 有歧义（空闲态也叫 Ready） |
| 交互式 TUI 内联模式 + 抓退出行 `Session ID:` | ✅ 可作兜底，但要配合 rollout 读取 |
| 解析 `codex exec` stderr 人类格式 | ❌ 无稳定性承诺 |
| 解析 rollout JSONL 作主数据源 | ⚠️ 内部格式，无稳定性承诺；`--ephemeral` 时不存在 |
| `codex review` | ❌ 0.175.0 无 `--json` / `-o` |
| `codex app-server` | ✅ 能力最强（双向、流式 delta、Schema 可导出），实现成本高于 `codex exec --json` |

### 6.4 建议的版本防护

`codex app-server generate-json-schema --out ./schemas` 会输出**与当前版本严格匹配**的
JSON Schema（官方文档原话）。若将来走 app-server 路线，应在升级 Codex 后重新导出并跑
一次 schema 差异检查，避免字段改名导致静默解析失败。

---

## 7. 来源清单

### 7.1 一手官方文档

| 页面 | URL | 本次用到的内容 |
|---|---|---|
| Non-interactive mode | https://learn.chatgpt.com/docs/non-interactive-mode | `codex exec` 用法、`--json` JSONL 事件类型清单、`--output-schema`、`-o`、stdin 管道、`--skip-git-repo-check` |
| Developer commands（CLI 参考） | https://learn.chatgpt.com/docs/developer-commands?surface=cli | `codex exec` 选项表、`codex exec resume/fork`、`codex`（交互式）、`/export` `/status` `/copy` `/raw` `/tui` 等斜杠命令 |
| Codex App Server | https://learn.chatgpt.com/docs/app-server | JSON-RPC 协议、传输方式、`turn/started`/`turn/completed`/`item/*` 事件语义、`generate-json-schema` 说明 |
| Codex SDK | https://learn.chatgpt.com/docs/codex-sdk | TS / Python SDK 的 `finalResponse` 概念（作为 `codex exec -o` 的官方等价物） |
| Codex CLI | https://learn.chatgpt.com/docs/codex/cli | CLI 文档索引与 `codex exec` 定位 |
| llms.txt 索引 | https://learn.chatgpt.com/llms.txt | 文档目录结构 |

> 注：`developers.openai.com/codex/*` 与 `learn.chatgpt.com/docs/*` 是同一套文档的两个入口，
> `.md` 后缀可直接拿 Markdown 源。例：
> `https://developers.openai.com/codex/noninteractive.md`。

### 7.2 上游源码（openai/codex，Apache-2.0）

为避免版本漂移，关键结论同时核对了 `main` 与 tag `rust-v0.175.0`（对应本机 0.175.0）：

| 文件 | 佐证内容 |
|---|---|
| `codex-rs/exec/src/exec_events.rs` | `ThreadEvent` / `ThreadItemDetails` 的 serde tag 定义，事件名与 item 类型名 |
| `codex-rs/exec/src/event_processor_with_jsonl_output.rs` | `turn.completed` / `turn.failed` / 中断的处理分支，`final_message` 与 `-o` 的写入条件 |
| `codex-rs/exec/src/event_processor.rs` | `handle_last_message`：无 agent message 时写空文件并告警 |
| `codex-rs/tui/src/terminal_program_status.rs` | OSC 7501 状态机与 `protocol_state()` |
| `codex-rs/tui/src/terminal_capabilities.rs` | OSC 7501 的启用条件（`stdout_is_terminal`） |
| `codex-rs/tui/src/chatwidget/status_surfaces.rs` | `desired_program_status()`：`Working` / `Blocked` / `Done` / `Error` 的判定 |
| `codex-rs/tui/src/chatwidget/statusline_state.rs` | `StatuslineStateRunState` 枚举（`Starting`/`Ready`/`Working`/`Waiting`/`Thinking`）与判定逻辑 |
| `codex-rs/tui/src/chatwidget/input_flow.rs` | `is_user_turn_pending_or_running()` |
| `codex-rs/tui/src/bottom_pane/chat_composer.rs` | 提示符 `›` 与占位符 `Ask Codex to do anything` |
| `codex-rs/tui/src/app/exit_summary.rs` | 退出时 `Session ID: {thread_id}` |
| `codex-rs/tui/src/chatwidget/tests/program_status.rs` | 官方测试断言的状态序列（Idle → Working → Blocked(Permission) → Working → Done → Error） |

版本差异记录：`rust-v0.175.0` 的 `AgentMessageItem` **没有** `phase` 字段；
`main` 分支已加 `phase: Option<MessagePhase>`。本机 0.175.0 实测 `--json` 输出中
`agent_message` item 确实**不含** `phase`，与 tag 源码一致。
→ museloop 解析时**不要依赖 `item.phase`**（app-server 侧才有）。

### 7.3 本机实测命令清单

```bash
codex --version
codex --help
codex exec --help
codex review --help
codex app-server --help
codex app-server generate-json-schema --out ./appschema --experimental
codex exec --skip-git-repo-check '回答"ok"即可'
codex exec --skip-git-repo-check --json '回答"ok"即可'
codex exec --skip-git-repo-check --json -o last.txt '请运行命令 ls -la 并简短说明'
codex exec --skip-git-repo-check --output-schema ./schema.json -o proj.json '...'
codex exec --skip-git-repo-check --json -m nonexistent/model-xyz 'hi'
codex exec --skip-git-repo-check --oss 'hi'
codex exec --skip-git-repo-check --json -C /nonexistent-dir-xyz 'hi'
codex exec resume --skip-git-repo-check --json <SESSION_ID> '...'
# pty 抓取 TUI 原始字节流：默认全屏 + --no-alt-screen 两种
# app-server stdio JSON-RPC 往返一轮完整对话
```

### 7.4 未查到 / 未确认项

- `codex review --uncommitted` 在本机 > 90 秒未返回，**未取到输出形态**；已确认 0.175.0
  **无** `--json` / `-o` 选项。
- `codex exec` 被中断（Ctrl-C）时的**退出码**未实测确认。
- `codex exec-server`（EXPERIMENTAL）未实测，仅确认 `--help` 存在。
- `codex agents`、`codex remote-control`、`codex plugin` 的输出形态未调研（与本票问题无关）。
- 官方文档未说明「`--json` 模式下 stderr 只剩 stdin 提示」这一差异（本文档为实测结论）。
- 官方文档未说明 rollout JSONL 的字段稳定性（本文档按「内部格式、无保证」处理）。

