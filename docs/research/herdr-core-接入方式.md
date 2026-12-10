# herdr-core 接入方式（GitHub Issue #34）

调研对象：本机 `hc` 0.1.23（`/Users/csb/.local/bin/hc`），herdr-core 协议代数 1。
调研日期：2026-12-10。所有结论均来自本机实测命令输出，或 herdr-core 官方仓库一手源码。

## 结论先行

**推荐接法：museloop 用 Unix domain socket 直连 herdr-core 的 JSON-RPC 2.0 接口，用 framed 模式的 `terminal.attach` 拿实时输出流。**

理由：

1. CLI 层拿不到实时增量输出。`hc read` 只是整屏快照，`hc events` 只是状态变化事件，两者都不含程序输出字节。
2. herdr-core 有稳定的程序化接口：`~/.local/state/herdr-core/default/default.sock`，协议是 JSON-RPC 2.0，一行一条消息，任何语言都能连。
3. `terminal.attach` 在 framed 模式下返回一条带 channel 的原始字节流：首帧是首屏绘制，后续帧是程序的实时输出增量。程序退出时 core 发 CLOSE 帧，带上退出码——这同时解决了「增量流」和「输出结束判断」两个需求。

拿得到：终端实时输出字节流、首屏、程序退出码/退出原因、终端状态与轮次、事件流、写入输入。
拿不到：结构化的「模型输出文本」（拿到的是终端字节流，需自己过 ANSI 或用 VT 解析）、跨机器的状态聚合（`machine.*` 只给连接与远端终端，聚合要自己做）。

---

## 一、`hc` 的子命令与全局参数

来源：`hc --help`（实测输出）

### 全局选项

```
Options: --json (default when piped; run and read print text), -V --version,
         --licenses (what hc includes, and their licenses).
Settings: ~/.config/herdr-core/config.toml.
```

关键点：`--json` 在**管道输出时默认开启**；`run` 和 `read` 例外，它们默认打印文本。

### 子命令分组（实测）

| 分组 | 子命令 | 用途 |
|---|---|---|
| Terminals | `run` | 起程序并等待；`--bg` 不等待 |
| | `ls` / `get` | 列出会话 / 看单个终端 |
| | `attach` | 把终端接到当前终端（人工接管，ctrl+\ 分离） |
| | `read` | 打印屏幕与历史 |
| | `kill` / `rm` | 结束程序 / 移除已结束的终端 |
| | `label` | 设置标签 |
| | `keep` | 丢失后原地恢复 |
| Talk to programs | `send` | 粘贴文本并回车 |
| | `keys` | 按键（enter、esc、up、ctrl+c…） |
| | `interrupt` | 按停止键并报告结果 |
| | `wait` | 等待停止工作（`--output X` / `--children`） |
| | `put` | 把文件送到终端旁边 |
| No terminal | `exec` | 无终端跑命令，返回精确输出与退出码 |
| | `file read\|write\|edit` | 读写文件 |
| More | `templates` | 列出模板 |
| | `events` | 实时跟随变化 |
| | `server start\|stop\|status\|restart` | 核心服务生命周期 |
| | `update` | 更新 |
| | `machine add\|ls\|login\|update\|rename\|rm` | 其他机器（ssh） |
| | `connect` | 用 stdin/stdout 讲协议 |
| | `schema` | 输出完整 API 的 JSON Schema |

### `hc run` 参数（实测 `hc run --help`）

```
--json                 JSON output even in a terminal
--name <NAME>          Name, unique among live terminals: 1-32 of a-z 0-9 - _
--cwd <CWD>            Working directory
--on <MACHINE>         Run it on another machine
--label <K=V>          Labels, key=value (repeatable)
--parent <PARENT>      Parent terminal
--no-parent            No parent, even when started from a terminal
--no-notify            Don't type notes about it into its parent
--outlive-parent       Keep it running when its parent's program ends
--rm                   Remove it right after it exits
--keep                 Recover a lost terminal in place
--bg                   Start it and come back at once
--timeout <TIMEOUT>    Seconds before a wait checks in (default 180)
```

实测输出（`hc run --bg --name probe --label herdr.space=test --label museloop=1 "..."`）：

```json
{"address":"t9z","agent":"sh","cwd":"/tmp/hcprobe","name":"probe","parent":"t9t","state":"live","turn":0}
```

### 标签/空间归属

`--label K=V` 可重复，用于把终端挂到自己的命名空间。实测两个标签可同时生效并可组合过滤：

```sh
$ hc ls --label museloop=probe --label herdr.space=spTEST --json
{"terminals":["t10b"], ...}     # 两个标签都要带上才匹配
```

herdr 桌面端自己也用这套标签：`herdr.space`、`herdr.tab`、`herdr.seen`（实测 `hc get t9t --json`）。
注意 `herdr.space` 的值在桌面端是 `sp` 开头的 UUID（`sp6a4e943cfff8c417660a55834cf5c531`），自己用可以填自己的 ID；herdr-core 不解释标签语义（schema 描述：`free-form key=value, never interpreted`）。

标签可事后改：`hc label <t> k=v`（`key=` 表示删除）。实测有效。

---

## 二、有没有 HTTP / RPC / socket 接口

**没有 HTTP、没有 WebSocket、没有 REST。有本地 RPC：Unix domain socket 上的 JSON-RPC 2.0。**

### 端点

来源：`docs/security.md`（上游 master）与本机实测

| 项 | 默认值 |
|---|---|
| Unix 状态目录 | `~/.local/state/herdr-core/<session>/` |
| 客户端 socket | `<session>.sock`，即 `~/.local/state/herdr-core/default/default.sock` |
| Windows | 命名管道 |
| 覆盖方式 | `HC_SOCKET` 环境变量、`HC_SESSION` 选会话 |

本机实测 socket 存在且可连：

```sh
$ ls -la ~/.local/state/herdr-core/default/*.sock
-rwxr-xr-x  default.holder.99cd1fc4.sock
-rwxr-xr-x  default.sock
```

`hc --skill` 里说「Use `hc connect` to carry the protocol over stdin and stdout」，上游 README 同样确认。`hc connect` 会把同一个协议搬到 stdin/stdout，所以 `ssh box hc connect` 就是一条远程通道。

### 协议形态（实测）

连接后默认是 **plain mode**：JSON-RPC 2.0，一行一条消息。

```
→ {"jsonrpc":"2.0","id":1,"method":"hello","params":{"generation":1}}
← {"id":1,"jsonrpc":"2.0","result":{"core":{"id":"91600cc8...","name":"cdemacbook-air"},
   "features":["framed","attach","events","status","shell","resize_notifications",
               "automatic_input","restart_environment","put_chunks"],
   "framed":false,"generation":1,"methods":[...],"version":"0.1.23"}}
```

`hello` 返回 `features` 列表，客户端可据此协商能力（`framed`、`attach`、`automatic_input` 等）。

### 完整 API 方法清单（`hc schema --json`，37 个）

```
hello, server.status, server.stop, server.restart,
terminal.run, templates.list, terminal.list, terminal.get, terminal.kill, terminal.rm,
terminal.keep, terminal.label, terminal.read, terminal.attach, terminal.send, terminal.wait,
terminal.keys, terminal.interrupt, terminal.put, terminal.put_begin, terminal.put_chunk,
terminal.put_finish, terminal.put_abort,
machine.exec, file.read, file.write, file.edit,
doc.get, doc.set, events.subscribe,
machine.add, machine.list, machine.connect, machine.rename, machine.rm, rpc.discover
```

`hc schema --json` 返回完整 OpenRPC 文档（152 KB），可直接当接口契约用。

### 机器可读输出格式

- **CLI**：`--json` 开启；管道输出时默认就是 JSON（`run` / `read` / `exec` / `file read` 除外）。
- **RPC**：全部是 JSON-RPC 2.0，天然机器可读。
- **无 `--jsonl` 之类选项**；`hc events` 本身就是一行一条 JSON（实测）。

---

## 三、能不能拿到「本会话新增输出」（增量流）

**能，但只有走 `terminal.attach` 的 framed 流才有。**

### 先说 CLI 层拿不到

`hc read` 是整屏快照。实测运行中的终端：

```sh
$ hc read probe9 --json
{"complete":true,"how":"screen","text":"H1\nH2\nH3"}
```

`hc events` 跟的是**事实变化**，不含输出字节。实测事件流（JSONL）：

```json
{"channel":null,"seq":326500,"terminals":[{...}]}
{"jsonrpc":"2.0","method":"event","params":{"data":{...},"seq":326501,"terminal":"t100","type":"foreground"}}
{"jsonrpc":"2.0","method":"event","params":{"data":{...},"seq":326505,"terminal":"t100","type":"labels"}}
{"jsonrpc":"2.0","method":"event","params":{"data":{"exit_code":0,"finished_ms":...,"reason":"exited","signal":null},"seq":326583,"terminal":"t100","type":"finished"}}
```

事件类型全集（上游 `schema/README.md`）：
`created`、`lost`、`restarted`、`keep`、`finished`、`removed`、`status`、`turn`、`title`、`labels`、`size`、`foreground`；外加每 15 秒的 `heartbeat` 和落后时的 `missed`。

**没有任何一个是「输出内容」。**

### `terminal.attach` 才有真正的字节流

framed 模式（`hello` 带 `{"framed": true}`）下，每帧格式为 `[channel u32 LE][kind u8][len u32 LE][payload]`，payload 上限 16 MiB。

来源：上游 `crates/herdr-core/src/wire.rs`

```rust
pub const HEADER: usize = 9;
pub const MAX_PAYLOAD: usize = 16 << 20;
pub const DATA: u8 = 0;
pub const CREDIT: u8 = 1;
pub const CLOSE: u8 = 2;
pub const RESIZE: u8 = 3;
pub const FOCUS: u8 = 4;
pub const FACTS: u8 = 5;
pub const AUTOMATIC_INPUT: u8 = 6;
pub const SIZE_CONTROL: u8 = 7;
```

实测（Python 直连 socket，attach 一个跑 `echo INCR$i` 的终端）：

```
CHANNEL: 1 | auto_input: True
[ 0.00] ch=1 DATA len=377  b'\x18\x1b[!p\x1b[?2026l\x1b[?9l\x1b[?1000l...'
[ 0.75] ch=1 DATA len=7    b'INCR3\r\n'
```

首帧是首屏绘制（含完整 ANSI 转义序列和已输出的内容），后续帧是**新增输出增量**。实测首屏确实包含此前已打印的内容：

```
[ 0.00] FIRST-PAINT/DATA len=385 contains_marker=True
       raw=b'...\x1b[H\x1b[2J\x1b[3g...\x1b[HEARLY_CONTENT_MARKER\x1b[2;1H\x1b[0m\x1b[?9001l'
```

**结论：这就是要的 tail。** 增量字节，不需要轮询快照做 diff。

### 流控（必须实现，否则会卡）

上游 `schema/README.md`：「a stream starts with 256 KiB of credit. The viewer sends CREDIT for the bytes it has written out. A viewer that falls more than 4 MiB behind gets a fresh repaint instead of the backlog.」

即：每收到一帧 DATA 就要回一个 CREDIT 帧（`[channel][1][4][u32 LE 已消费的字节数]`），否则 core 会停下来等。

### 注意：普通 `hc run` 不流式

上游 README 写「`hc run cargo test` # stream output and wait for it」，但实测输出是**一次性在最后打印**：

```
[ 4.04] 'EARLY\n'
[ 4.04] 'LATE\n'
[ 4.04] EXIT 0
```

源码印证：`crates/herdr-core/src/cli/run.rs` 的 `ran()` 函数取 `r["output"]`（一段字符串）一次性 `println!`，并没有边跑边读流。所以 **README 这句措辞与实际行为不符，不要依赖 `hc run` 的前台输出做实时回显。**

### 「跟随 / tail」的其他可能

- `hc events` 跟的是事实变化，不是输出。
- `hc attach` 是**人工接管**（把终端画面接到当前终端上），是交互式的，不适合程序化消费。
- 未查到 CLI 有 `tail` / `follow` 之类参数。

---

## 四、能不能判断「输出已经结束」

**能，有四个互相独立的判据。**

### 1. attach 流的 CLOSE 帧（最直接）

上游文档：「When the program ends, the core sends CLOSE with `{"reason":"exited","exit_code":0,"signal":null}`」。实测：

```
[ 2.25] ch=1 DATA len=5  b'BYE\r\n'
[ 2.27] ch=1 CLOSE len=75 b'{"exit_code":0,"finished_ms":1796880968281,"reason":"exited","signal":null}'
```

`reason` 取值（上游 `schema/README.md`）：`exited`、`killed`、`server_stop`、`host_shutdown`、`holder_lost`、`stopped_by_restart`。

### 2. `terminal.get` 的状态字段

实测已结束的终端：

```json
{"state":"finished","status":null,"exit_code":0,"finished_ms":1796880859786,"reason":"exited","reported":false}
```

### 3. `hc wait <t>`

实测：

```sh
$ hc wait probe2 --json
{"children":[],"ended":true,"exit_code":0,"reason":"exit","signal":null,"status":null,"terminal":"t100","turn":0}
```

`reason` 的取值区分了几种结束方式：

- `exit`：程序退出，带 `exit_code`。
- `output`：`--output X` 匹配到了新输出（实测 `{"ended":true,"reason":"output",...}`）。
- `status`：程序从 working 变成 idle/done/blocked/error（Agent 场景的主力）。
- `timeout`：默认 180 秒的检查点，**不是失败**，要再等一次。
- `message`：有人往你的终端发了消息。

补充实测：`--output` 只匹配 **wait 开始之后** 打印的输出。程序先打印、等 3 秒后再打印标记，`hc wait --output LATE_MARK` 在约 2.97 秒时返回 `reason: "output"`；而先打印、等 20 秒后才打印的标记，`--output` 匹配不到，最后是程序退出才返回 `reason: "exit"`。

### 4. 事件流的 `finished` 事件

见第三节的实测事件流，`type: "finished"` 带 `{reason, exit_code, signal, finished_ms}`。

### 关于「输出结束」与「Agent 这一轮结束」

这两个不是一回事：

- **程序结束** → `state: "finished"`，有退出码。
- **Agent 一轮干完** → 程序还在跑，靠 OSC 7501 状态上报变成 `idle` / `done`。

实测正在工作的 Codex 终端：

```json
$ hc get t9y --json
{"status": {"app":"codex","state":"working"}, "turn":1, "reported":true}
$ hc wait t9t --timeout 3 --json
{"ended":true,"exit_code":null,"reason":"status","status":"idle","terminal":"t9t","turn":32}
```

上游明确警告：「Do not guess status from screen text.」状态以 OSC 7501 上报为准。
状态取值：`idle`、`working`、`done`、`blocked`、`error`；普通程序不上报状态，`status` 为 `null`。

---

## 五、写入输入的确切方式

### 方式 A：CLI `hc send`（推荐给「发一条消息」）

来源：`hc send --help`

```
hc send [OPTIONS] <TERMINAL> <TEXT>
--force              Type even if the program is blocked
--json               JSON output even in a terminal
--if <STATUS>        Only type if the status is exactly this [idle, working]
--wait               Then wait for the turn this send started
--timeout <TIMEOUT>  With wait: seconds before it checks in (default 180)
```

实测（给一个 `read -r x` 的终端发文本）：

```sh
$ hc send probe8 "hello world" --json
{"started":null,"status":null,"turn":0}
$ hc read probe8 --json
{"complete":true,"how":"screen","text":"hello world\nGOT=[hello world]"}
```

语义（上游 `schema/README.md` 与 `hc --skill`）：

- 文本是**粘贴后自动回车**（不是逐字敲）。
- 如果终端里有人正在编辑草稿，会最多等 60 秒（`draft_wait` 可配）让对方先发或清掉草稿。
- 空闲时约 3 秒安静后投递。
- `--if idle` / `--if working` 做状态守卫，状态不符则不投。实测对一个普通程序用 `--if idle` 会报 `{"error":{"kind":"status_mismatch",...}}`，因为普通程序状态不是 `idle`。
- 被 blocked 的程序默认拒绝投递，要 `--force`。

### 方式 B：CLI `hc keys`（按键）

```
hc keys [OPTIONS] <TERMINAL> <KEYS>...
Key names: enter, esc, tab, up, ctrl+c, alt+x, f5, a, ...
```

按键在投递前会等约 3 秒安静。按键名会按程序当前的键盘模式编码。

### 方式 C：attach 流上直接写 DATA 帧（给「终端级」输入）

在 attach 的 channel 上发 `kind=DATA`（0）帧，payload 是原始字节，就是按键。

上游测试代码 `crates/herdr-core/tests/common/framed.rs` 里的 viewer 就是这么做的：

```rust
pub fn typed(&mut self, bytes: &[u8]) {
    self.conn.send(self.channel, wire::DATA, bytes);
}
```

注意：**core 不替你编码按键**。如果程序开了 win32-input-mode（`CSI ?9001h`），需要客户端自己按 9001 格式发键事件，否则发普通字节。

### 方式 D：`hc interrupt`（打断当前轮）

```
hc interrupt [OPTIONS] [TERMINAL]   # 按停止键并报告观察到的结果
--timeout <TIMEOUT>  Seconds to watch for an effect (default 10)
```

上游说明：按 esc（若程序上报状态）或 ctrl+c，然后报告结果；**不会升级到 kill**。要真正杀进程用 `hc kill <t>`。

### 方式 E：`hc put <t> <file>`（送文件）

把文件写到终端旁边并打印落地路径，适合传图片给 Agent。

### 汇总对照

| 需求 | 用法 |
|---|---|
| 给 Agent 发一条消息 | `hc send <t> "文本"`（或 `terminal.send` RPC） |
| 按键（esc/ctrl+c/方向键） | `hc keys <t> esc`（或 attach 流 DATA 帧） |
| 打断当前轮 | `hc interrupt <t>` |
| 杀掉程序 | `hc kill <t>` |
| 传文件 | `hc put <t> <file>` |

---

## 六、本机可读的一手来源

### 本机

| 路径 | 内容 |
|---|---|
| `~/.config/herdr-core/config.toml` | 配置（`notes`、`shell`、`draft_wait`、`wait_timeout`） |
| `~/.local/state/herdr-core/default/default.sock` | 客户端 socket |
| `~/.local/state/herdr-core/default/core.log` | 核心日志 |
| `~/.local/state/herdr-core/default/terminals.json` | 终端记录 |
| `~/.local/state/herdr-core/default/t*.snap` | 保存的屏幕 |
| `~/.codex/skills/herdr-core/SKILL.md` | 指引先跑 `hc --skill` |

`hc --skill` 输出的是完整手册（委派、等待、清理、慢命令、状态与恢复等章节），是比 README 更准的一手说明。
`herdr-app --skill` 管的是窗口布局（space/tab/pane），与本票无关——herdr-core 官方明确：「It does not arrange windows」。

### 上游仓库（`github.com/herdrdev/herdr-core`，默认分支 = `master`）

| 路径 | 内容 |
|---|---|
| `schema/README.md` | **最重要**：连接模式、framed 协议、attach 流、事件通知 |
| `schema/hc.openrpc.json` | 完整 OpenRPC 文档（152 KB） |
| `schema/released.openrpc.json` | 上次发布时的 API，用于检测破坏性变更 |
| `docs/security.md` | 端点路径、信任模型、会话隔离 |
| `docs/commands.md` | 各子命令的完整参数表 |
| `crates/herdr-core/src/wire.rs` | 帧格式常量与编解码 |
| `crates/herdr-core/src/cli/run.rs` | `hc run` 前台输出的真实实现 |
| `crates/herdr-core/tests/common/framed.rs` | 官方的 framed 客户端参考实现 |

注意：仓库默认分支是 `master`，不是 `main`（`main` 上取文件会 404）。

---

## 七、推荐接法（可直接落地）

### 架构

```
museloop (Node/TS 或 Python)
  └─ Unix socket: ~/.local/state/herdr-core/default/default.sock
       JSON-RPC 2.0 → hello {framed:true} → terminal.attach → DATA 帧流
       JSON-RPC 2.0 → terminal.send / terminal.get / terminal.wait
       JSON-RPC 2.0 → events.subscribe (可选)
```

### 建连步骤

1. **连 socket**：`~/.local/state/herdr-core/default/default.sock`。
   优先读环境变量 `HC_TERMINAL_SOCKET` / `HC_SOCKET`；都没有则用上面的默认路径。
   想隔离就设 `HC_SESSION=museloop`，会拿到独立的 core、终端与状态目录（实测 `HC_SESSION=museloop_probe hc ls --json` 返回独立空列表）。
2. **握手**：发 `{"jsonrpc":"2.0","id":1,"method":"hello","params":{"generation":1,"framed":true}}`。
   这一条**必须用普通行**发，不是帧。回复是一行 JSON，读 `result.features` 确认含 `framed` 与 `attach`。
3. **attach**：切到帧模式后，用帧发 `{"jsonrpc":"2.0","id":N,"method":"terminal.attach","params":{"terminal":"t10b","cols":80,"rows":24,"observe":true}}`。
   **帧模式的请求 payload 不要带换行符**（实测：带 `\n` 会导致无响应）。回复 `result.channel` 是流 channel 号。
4. **读流**：循环读 9 字节头 `[channel u32 LE][kind u8][len u32 LE]` + payload。
   `kind=DATA(0)` 且 `channel` 等于 attach channel → 就是输出字节。
   每收一帧必须回 `CREDIT(1)` 帧，payload 为已消费字节数的 u32 LE。
   `kind=CLOSE(2)` → 结束，payload 是 `{"reason":"exited","exit_code":0,"signal":null}`。

### 各需求的对应接口

| museloop 需求 | 接口 |
|---|---|
| 起 Codex 会话 | `terminal.run`（`argv` / `line`、`cwd`、`name`、`labels`、`no_parent`、`outlive_parent`） |
| 实时输出 | `terminal.attach` + DATA 帧 |
| 写入输入 | `terminal.send`（`text`、`if`、`force`、`wait`）或 `terminal.keys` |
| 查询状态 | `terminal.get`（`state`、`status`、`turn`、`exit_code`、`labels`、`foreground`） |
| 等这一轮干完 | `terminal.wait`（`terminal` + `caller` 配对，或 `--children`） |
| 判断程序结束 | attach 的 CLOSE 帧，或 `terminal.get.state == "finished"` |
| 收尾清理 | `terminal.kill` / `terminal.rm` |

### 建议的实现要点

- **CLI 只用于调试和低频操作**（`hc ls`、`hc get`、`hc read`），高频路径走 socket。否则每次 `hc` 调用都要起进程并重连。
- **`hc read` 的 `how` 字段要判断**：返回 `screen` / `history` / `stitched`；`complete: false` 且 `why` 为 `working`/`blocked`/`error` 时，说明全屏程序没滚动，只拿到了屏幕。别把它当完整输出。
- **`caller` 参数要显式传**：`terminal.send` 和 `terminal.wait` 用 `caller` 关联「哪一次 send 引起的等待」。上游说明：没有 `caller` 时，`terminal.wait` 等的是「终端不再 working」；带上 `caller` 才能等「这次 send 开启的那一轮」。museloop 里应该把自己的终端 ID 传给 core（`terminal.run` 的 `caller` 参数）。
- **`terminal.attach` 的 `observe: true`**：只看不打字、不改尺寸，避免和用户抢终端控制权。要能接管（发键、改尺寸）时用 `observe: false`。
- **首帧是完整首屏**，包含 ANSI 转义序列。要纯文本得自己用 VT 解析器渲染（官方测试用 `ghostty_vt`）；或者对不需要看全屏的场合改用 `terminal.read`。
- **丢终端要能重连**：attach 流在终端丢失（holder 崩溃、core 重启）时也会 CLOSE。官方测试里就是「等 `restarted` 事件后重新 attach」。

### 这条接法拿得到 / 拿不到

**拿得到：**

- 终端实时输出字节流（真增量，不是快照轮询）
- 首屏内容与可选历史
- 程序退出码、退出原因、结束时刻
- Agent 状态（idle/working/done/blocked/error）、轮次号、turn 结束时的词
- 终端元数据：cwd、labels、pid、foreground 进程、尺寸、title
- 输入投递与按键控制
- 其他机器上的终端（`machine/t7` 地址形式），但需自己聚合

**拿不到：**

- 结构化的模型输出（拿的是终端字节流，需自己解析 ANSI 或用 VT 库还原文本）
- 跨机器的状态聚合视图（`machine.list` 只给连接状态和远端终端列表，聚合逻辑要自己写）
- 事件流的跨进程续传（`seq` 随 core 进程重启归零，重连后要重新取快照）
- 终端历史的部分内容：程序处于 working/blocked/error 时 `read` 只给屏幕，不滚动历史（上游 `hc --skill` 明确说明）

---

## 八、需要注意的坑

1. **framed 模式的请求不能带换行**。实测带 `\n` 发 attach 请求会「无响应」，因为换行被当成 payload 的一部分了。
2. **必须实现 CREDIT 回流**。不回馈 CREDIT，attach 流在 256 KiB 后就会停住。
3. **`hc run` 前台不流式**（见第三节），别被 README 的措辞误导。
4. **状态不要从屏幕文本猜**。上游明确要求以 OSC 7501 上报为准。
5. **socket 权限即信任边界**：同账号下任何程序都能连，连上就能跑命令、读写文件、控制终端（上游 `docs/security.md`）。museloop 不要把 socket 暴露出去。
6. **`hc send` 的 60 秒草稿等待**：终端里有人正在打字时，send 会挂起最多 60 秒。museloop 自动化场景应避免和用户共用同一个终端，或用 `--force`。
7. **不要 `hc server stop` / restart**：会影响用户的所有终端。
8. **Codex 必须带 `--no-daemon`**（上游 `hc --skill` 明确：「Codex must run with `--no-daemon` (including templates), or its commands execute outside hc.」）。

---

## 附：本次调研用过的实测命令

```sh
hc --help; hc --version; hc --skill
hc <cmd> --help            # run read events send wait get label ls connect schema keys interrupt
hc schema --json           # 完整 OpenRPC，37 个方法
hc server status --json
hc ls --json; hc ls --all --json; hc ls --label K=V --json
hc get <t> --json; hc read <t> --json; hc read <t> --lines 50 --json
hc run --bg --name probe --label K=V "<cmd>"
hc wait <t> --json; hc wait <t> --output TEXT --json
hc send <t> "text" --json; hc send --if idle <t> "text" --json
hc events --terminal <t> --json      # JSONL 事件流
hc kill <t>; hc rm <t>
```

所有临时会话（`probe`…`probe10`、`pconn`、`pfinal`、`pwait`…`pwait3`、`pif`）在调研结束时已全部 `kill` + `rm`，`hc ls --all --json | grep -c probe` 返回 0。
