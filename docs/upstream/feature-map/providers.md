# providers（Provider 概览）

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

provider 是在终端里驱动某个编程 CLI 的代码。它把 CLI 的屏幕内容变成一个 museloop 状态，
而每一次 handoff、assign 和收件箱投递都依赖这个状态正确。多数 provider 的 bug 表现为
「agent 卡住了」或「答复一直没来」，所以本文主要讲清楚哪些信号可以信。

本条目中的代码引用已对照 commit `5a417bb55c4c32a1c7cc0255d20d274252603283` 核对过。

## 现有内容

记忆注入在交互式 v2 启动时使用 provider 的 runtime 起始提示词，带上下文管理器的会话
也包括在内；v1 则为第一个由 museloop 投递的任务保留 curator 选择。在 v2 启动时，provider
插件会移除已有的由 museloop 管理的项目文件块，即便旧式写入仍然开启；被追踪的文件在
`git status` 里可能显示为已修改。

- **`ProviderType`**（`models/provider.py:4-21`）：13 个真实 provider 加 `mock_cli`。
  每个在 `src/museloop/providers/` 下都有一个对应的类。
- **provider 上报的状态**：`IDLE`、`PROCESSING`、`COMPLETED`、
  `WAITING_USER_ANSWER`、`ERROR`。检测器还可以返回 `UNKNOWN`，意思是「没有信号」，
  它永远不会覆盖一个已知状态（`services/status_monitor.py:515-519`）。

| Provider | 二进制 | 文档 |
|---|---|---|
| `claude_code` | `claude` | [claude-code.md](../claude-code.md) |
| `codex` | `codex` | [codex-cli.md](../codex-cli.md) |
| `kiro_cli` | `kiro-cli` | [kiro-cli.md](../kiro-cli.md) |
| `kimi_cli` | `kimi` | [kimi-cli.md](../kimi-cli.md) |
| `qwen_cli` | `qwen` | [qwen-cli.md](../qwen-cli.md) |
| `copilot_cli` | `copilot` | [copilot-cli.md](../copilot-cli.md) |
| `opencode_cli` | `opencode` | [opencode-cli.md](../opencode-cli.md) |
| `hermes` | `hermes` | [hermes.md](../hermes.md) |
| `cursor_cli` | `agent` | [cursor-cli.md](../cursor-cli.md) |
| `antigravity_cli` | `agy` | [antigravity-cli.md](../antigravity-cli.md) |
| `omp` | `omp` | [omp-cli.md](../omp-cli.md) |
| `grok_cli` | `grok` | [grok-cli.md](../grok-cli.md) |
| `mcode` | `mcode` | [minimax-code.md](../minimax-code.md) |
| `mock_cli` | `mock_cli`（测试夹具） | [mock-cli-provider.md](../mock-cli-provider.md) |

二进制名称来自 `GET /agents/providers`（`api/main.py:4192-4218`）。

## 用户如何触达它

- `museloop launch --agents <profile> --provider <name>`。不带 `--provider` 时由 profile 的
  `provider:` 决定。
- `museloop install <profile> --provider <name>` 会把 CLI 自己的 agent 文件写到 CLI 需要它的
  位置（比如 Kiro）。
- 主管通过 worker 的 profile 里的 `provider:` 字段挑选 provider；`handoff` 和 `assign`
  没有 `provider` 参数（`mcp_server/server.py:340-378`、`665-697`）。

## 如何驱动它

server 能看到哪些 provider CLI？

```bash
curl -s http://localhost:9889/agents/providers | python3 -m json.tool
```
```json
[
    {"name": "kiro_cli", "binary": "kiro-cli", "installed": false},
    {"name": "claude_code", "binary": "claude", "installed": false},
    …
]
```

**没有凭据时用 `mock_cli`。** 它的二进制只存在于仓库的测试夹具里，所以你需要一份检出：

```bash
export PATH="$PWD/test/providers/fixtures/bin:$PATH"   # in the repo root, before museloop-server
museloop-server &
museloop launch --agents developer --provider mock_cli --headless "hello map"
```
```
Session created: museloop-<id>
Terminal created: developer-<suffix>
hello map
```

```bash
museloop session status museloop-<id> --json
```
```json
{
  "session": "museloop-<id>",
  "conductor": {
    "id": "<terminal-id>",
    "agent_profile": "developer",
    "provider": "mock_cli",
    "model": null,
    "model_honored": false,
    "status": "completed",
    "last_output": "hello map"
  }
}
```

provider 从屏幕上读到了什么：

```bash
curl -s "http://localhost:9889/terminals/<terminal-id>/output?mode=last"
```
```json
{"output": "hello map", "mode": "last"}
```

`mode=full` 返回原始面板文本（先是 `> MOCK: hello map`，然后是 `❯` 提示符）。
`GET /terminals/<terminal-id>` 会重新检测状态；`GET /sessions/museloop-<id>/terminals`
列出每个终端及其 `provider`、`status` 和 `identity_verified`。

用真实 provider 时，把同样的三步换成 `--provider <name>`，挑上面显示 `installed: true`
的那个。不使用 mock 的 provider 测试是受限的：`MUSELOOP_RUN_LIVE_PROVIDER_TESTS=1` 配合
`live_provider` 标记，或者 `pytest -m e2e`（见各 provider 文档的端到端章节）。单元测试
会回放 `test/providers/fixtures/*_output.txt` 中抓取到的屏幕内容。

## 哪些地方通常会骗人（所有 provider）

- **`installed: true` 只表示 server 的 `PATH` 上有个同名二进制。** 它对登录、版本以及
  CLI 能否启动都只字未提（`api/main.py:4214-4217`）。`cursor_cli` 找的是名为 `agent` 的
  二进制，所以 `PATH` 上任何 `agent` 都算数（`api/main.py:4208`）。`mock_cli` 根本不会
  被列出来。
- **`GET /sessions/{name}/terminals` 显示的是监控器最后一次应用的状态。** 它不会重新
  检测，所以一个没人轮询的终端在闲下来之后仍可能显示 `processing`
  （[api.md](../api.md)，第 226 行）。`GET /terminals/{id}` 会重新检测。
- **`mode=full` 不是完整历史。** 它是滚动缓冲区，默认 32 KB
  （[api.md](../api.md)，第 276-280 行）。存活终端的完整日志是 museloop home 下的
  `logs/terminal/<terminal-id>.log`。终端被删除之后，它保存的屏幕内容在
  `logs/terminal/<terminal-id>.scrollback`
  （`services/terminal_service.py:6931-6932`）。
- **收件箱每个空闲周期只投递一条待发消息。** 给忙碌的 worker 连发多条更正时，它们会
  一条一条被处理，每条都在完整的一轮之后，而一条「停下」只有等 worker 动手之后才会
  生效。发一条合并后的消息（`services/inbox_service.py:244-248`）。
- **安装版 museloop 里 `mock_cli` 不在 `PATH` 上。** 在仓库检出之外，
  `museloop launch --provider mock_cli` 会失败，除非你把 `test/providers/fixtures/bin`
  加进去（[mock-cli-provider.md](../mock-cli-provider.md#design)）。它也不写任何 MCP
  配置，所以没法用来测 MCP 投递。mock-cli-provider.md 开头的清单列了 9 个 provider；
  实际有 13 个。

## claude_code

- **答复一直没来：在面板里找 `Not sent — no agent named '<id>' is reachable`。**
  agent 是用 Claude Code 自己的 `SendMessage` 回复的，不是 museloop 的 `send_message`，
  于是回复无处可去。museloop 现在会从每个授权不是 `"*"` 的 agent 身上移除 `SendMessage`
  以及另外 13 个 Claude Code 协同工具
  （`utils/tool_mapping.py:170-186`；
  [tool-restrictions.md](../tool-restrictions.md#claude-code-built-ins-museloop-always-removes)）。
  授权是 `"*"` 的 agent，或者运行在比该改动更早的 museloop 上的 agent，仍然会有它。用
  `GET /terminals/<terminal-id>/output?mode=full` 读面板。
- **临时 Claude Code helper 会被砍得更狠。** 无论授权是什么，`Agent`、`Task`、`Monitor`、
  `Skill`、`AskUserQuestion`、`EnterPlanMode` 和 `ExitPlanMode` 都会被移除
  （`utils/tool_mapping.py:208-218`）。某个 helper「用不了 skills」是预期之中的：
  museloop skills 仍然可以通过 `load_skill` MCP 工具访问。
- **未知的 `--disallowedTools` 名字不是可靠的拒绝。** 代码里有记录显示
  `TeamCreate` 和 `TeamDelete` 被 Claude Code 2.1.318 忽略了
  （`utils/tool_mapping.py:165-167`）；请在你自己的构建上确认实际生效的拒绝列表。
- **`WAITING_USER_ANSWER` 表示有个对话框开着，收件箱会扣住消息直到它关闭。**
  往 Claude Code 的选项组件里粘贴内容就等于回答了该对话框，所以即便开启了急切投递
  （`MUSELOOP_EAGER_INBOX_DELIVERY=true`）也会跳过这个状态
  （`services/inbox_service.py:370-384`；[claude-code.md](../claude-code.md#eager-inbox-delivery)）。
- **「超时」的慢启动可能其实还在跑。** museloop 会自动应答绕过（bypass）和目录信任
  对话框，并拒绝 Bedrock 模型升级的推销
  （`providers/claude_code.py:947-965`）。它不认识的对话框要等满
  `provider_init_timeout`（60 秒）。等待结束时已经在干活的主管仍然可以算作已启动
  （[claude-code.md](../claude-code.md#how-museloop-knows-claude-code-has-started)）。

## codex

- **Codex 0.174.0 在任务完成后可能看起来像卡住了。** 这个版本会在空闲输入区
  （composer）周围画出水平边框。较旧的 museloop 版本可能把这些边框误当成对话文本，
  从而漏掉完成页脚。museloop 现在能识别已知空闲占位符周围相匹配的边框，并把它们从
  响应提取中排除。未知占位符和格式错误的边框不会被当作带边框的空闲 composer。检测规则
  与限制见 [codex-cli.md](../codex-cli.md#implementation-notes)。

- **发完消息后紧接着出现 `UNKNOWN` 是正常的。** 当 Codex 显示了用户消息但下面还没有
  任何内容时，museloop 分不清这是重绘还是这一轮还没画出第一行，于是返回 `UNKNOWN`，
  状态保持不变（`providers/codex.py:2861-2871`；`services/status_monitor.py:515-519`）。
  当 museloop 无法确认这一轮已经完成时，缺失的状态栏同样会导致 `UNKNOWN`。等到下一次
  轮询再判断是否卡住。
- **你的 Codex 沙箱设置对默认的 museloop worker 不生效。** museloop 会传 `--yolo`
  （`--dangerously-bypass-approvals-and-sandbox`），所以 `~/.codex/config.toml` 里的
  `[sandbox_*]` 表（包括网络设置）都是无效的。`codexProfile` 会去掉 `--yolo`，但
  `allowedTools: ["*"]` 又会把它加回来
  （`providers/codex.py:1718-1771`；[codex-cli.md](../codex-cli.md#launch-flags)）。
- **启动命令会显示 museloop 请求的推理强度。** museloop 把 `model_reasoning_effort` 作为
  `-c` 覆盖项传出去（`providers/codex.py:1988-1992`）。
- **带新目录信任对话框的 Codex 版本会卡住启动。** museloop 认识该对话框的三个版本，
  最新的是 Codex 0.156（`providers/codex.py:251-263`）。如果新版本显示的文本不同，
  启动会等满 `provider_init_timeout`。

## kiro_cli

- **Kiro 终端可能显示着状态却拒绝输入。** museloop 只有在身份检查通过之后才会往
  `kiro_cli` 终端里打字（`identity_verified: true`）。在那之前，不管 `status` 是什么都
  拒绝输入：还在启动时是暂时的，启动失败时是永久的
  （`services/terminal_service.py:4083-4128`；
  `providers/kiro_cli.py:588`、`821`、`888`）。在 `GET /sessions/{name}/terminals` 上检查
  `identity_verified`。其他 provider 显示 `null`。
- **Kiro v3 只在列出的 kiro-cli 版本上运行。** 已实测 2.35.1。列出的 2.36.0 到 3.1.0
  之间的版本尚未验证，除非操作员用 `kiro.v3_allow_unverified_versions` 显式选择加入，否则
  一律拒绝。其他任何版本都会以 `kiro_v3_unsupported_version` 拒绝，v2 不受影响
  （`providers/kiro_v3_schema.py:393-404`；
  [kiro-cli.md](../kiro-cli.md#supported-kiro-cli-versions)）。机器上装了更新的 kiro-cli 是
  最常见的原因。
- **v3 拒绝非默认的 Kiro home。** `KIRO_HOME` 不是 `~/.kiro` 会以
  `kiro_v3_home_unsupported` 失败（`services/kiro_v3_launch.py:190-200`），
  `MUSELOOP_AGENTS_DIR` 会以 `kiro_v3_agents_dir_unsupported` 失败。因此使用 scratch
  Kiro home 的测试无法启动 v3。拒绝表见
  [kiro-cli.md](../kiro-cli.md#when-a-v3-launch-is-refused)。
- **museloop 在 v3 上从不回答 Kiro 的审批提示。** 终端会一直读作
  `WAITING_USER_ANSWER`，直到你或主管来回答
  （[kiro-cli.md](../kiro-cli.md#faq)）。
- **在负载较高的机器上，v3 启动可能比客户端等待的时间还长。** 当
  `provider_init_timeout` 超过大约 90 秒时，`museloop launch` 会报告失败，而 server 那边
  仍在继续启动 agent（[kiro-cli.md](../kiro-cli.md#known-limitations)）。

## 其他 provider

暂时没有深入条目。目前已核实的事实：

- `hermes`：museloop 不为它写 MCP 配置。请自己在 Hermes profile 里配置 museloop MCP
  server（[hermes.md](../hermes.md#mcp-configuration)）。
- `opencode_cli`：收件箱投递靠轮询，日志记作 `trigger: opencode-poll`
  （`services/inbox_service.py:1016-1027`）。
- `cursor_cli`：二进制叫 `agent`（见上）。

`kimi_cli`、`qwen_cli`、`copilot_cli`、`antigravity_cli`、`omp`、`grok_cli` 和 `mcode`
的条目：待补。先从各 provider 的文档页看起。
