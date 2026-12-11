# mock_cli provider —— 无需凭证的编排测试

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 为什么需要它

其他 museloop provider（`claude_code`、`kiro_cli`、`codex`、`kimi_cli`、`copilot_cli`、`opencode_cli`、`hermes`、`cursor_cli`、`antigravity_cli`）都封装了需要真实身份验证（Anthropic API keys、Google OAuth、AWS SSO 等）的真实编程 CLI 二进制。那套认证模型对生产是对的，但在 CI 中阻碍了两类工作：

1. **分叉 CI 无法访问机密。** 在分叉中运行的 GitHub Actions 无法读取 `secrets.ANTHROPIC_API_KEY` 或等价物。任何要命中真实 CLI 的测试都需要凭证外加 tmux，因此它被标记为 `integration`/`e2e`，并被排除在默认 CI 运行之外（`pyproject.toml` 的 `addopts = -m 'not e2e'`；`.github/workflows/ci.yml` 中按路径选择的 provider 任务只运行单元测试）。从分叉发起 PR 的贡献者，其编排层改动得不到任何端到端信号。
2. **真实 CLI 慢、不确定且昂贵。** 即便有凭证，在 CI 中运行真实模型也要烧真金白银、逐次运行有波动，并且每个终端生命周期要增加 10–60 秒。编排逻辑——handoff、inbox watchdog、多 provider 会话——并不需要真实模型；它只需要*某种*在终端状态契约上表现得像 CLI agent 的东西。

`mock_cli` 弥补了这个空白。它是一个很小的 bash 二进制外加一个轻量 provider，二者合起来让 museloop 能通过完整生命周期（initialize → IDLE → 接收输入 → PROCESSING → COMPLETED → 响应，外加 ERROR 注入）驱动一个确定性的“agent”。无认证、无网络、无抖动、零成本。

## 设计

两个组件：

**1. `test/providers/fixtures/bin/mock_cli`** —— 一个约 110 行的 bash REPL。

- 打印一个横幅（`MockCli ready.`），打印提示符字符 `❯ `，读取 stdin。
- 对每一行输入：休眠 `--delay-ms`（默认 50ms），回显 `> MOCK: <input>`，重新打印提示符。
- 用于故障模式注入的魔法字符串：
  - `/exit` 或 `/quit` → 以 `goodbye` 干净退出
  - `__mock_error__` → 输出 `ERROR: mock failure injected`（把状态驱动到 ERROR）
  - `__mock_sleep_<N>` → 休眠 N 秒（让测试演练长时间的 PROCESSING 路径）
  - `__mock_approval__ <text>` → 把 `APPROVAL_REQUIRED: <text>` 作为最后一行打印，其后不带提示符，并阻塞直到出现一个非空的回答行（空行会被跳过，因为 museloop 的括号粘贴可能先送一个空行过来）。只接受 `y` 和 `n`：该二进制会打印 `> MOCK: answered <y|n>`，对其他任何输入打印 `> MOCK: unexpected answer <x>`，然后是提示符。当设置 `MUSELOOP_MOCK_CLI_SCRIPTED_PROMPTS=1` 时，provider 会在提示符打开期间上报 `WAITING_USER_ANSWER`，于是 museloop 的审批桥会为它抛出一个 `approval_card` interrupt。这正是无密钥的 museloop Dojo 轨迹检查（`examples/ag-ui/museloop-dojo/tools/record_trace.py --mock`）所回答的。
- 在 pytest 之外不在 PATH 上。`test/conftest.py` 在模块加载时把 fixture bin 目录前置到 `PATH`，使 `shlex.join(["mock_cli", ...])` 能够解析。

**2. `src/museloop/providers/mock_cli.py`** —— 一个约 95 行的 provider。

- 继承 `BaseProvider`。
- `initialize()` 等待 shell → 通过 `tmux_client.send_keys` 生成 `mock_cli --delay-ms N` → 等待 IDLE/COMPLETED。
- `get_status()` 去除 ANSI 后进行模式匹配：
  - 出现 `ERROR: mock failure injected` → ERROR
  - 看不到 `❯ ` → PROCESSING
  - 存在 `> MOCK:` + `❯ ` → COMPLETED
  - 仅 `❯ ` → IDLE
- `extract_last_message_from_script()` 返回最后一行 `> MOCK: <text>` 的载荷。
- 像其他任何 provider 一样注册在 `ProviderType.MOCK_CLI = "mock_cli"` 和 `ProviderManager.create_provider()` 中。

就这样。没有模型 API、没有 settings.json 的折腾、没有认证流程、没有生产中的 PATH 查找。

## 这解锁了什么

以前需要真实 provider 的编排层测试，现在可以在无需机密的分叉 CI 中运行：

- **Handoff 生命周期** —— spawn → send → 等待 COMPLETED → extract → exit，全程经过 `terminal_service`。
- **Assign + callback** —— spawn → 发送带回调指令的消息 → 立即返回 → 通过 inbox 演练 `send_message` 冲刷。
- **Inbox watchdog** —— 向忙碌的接收方发送 → 断言 PENDING → mock 的 IDLE 转换 → 断言冲刷。
- **多 provider 会话** —— 生成两个 `mock_cli` worker + 一个 `mock_cli` supervisor → 断言跨会话的消息路由。
- **工作流调度** —— 由 APScheduler 驱动的 cron 工作流可以命中 mock 终端，而不烧真实模型调用。

## 边界

- **生产代码永远不会看到 `mock_cli`。** 该二进制在 pytest 之外不安装到 PATH。provider 虽被注册但不激活，除非有人显式传入 `--provider mock_cli`。
- **它不验证 provider 的正确性。** 真实 CLI 会随版本变化；真正为真实 provider 捕获正则漂移的是 `test/providers/fixtures/*_output.txt` 中的已捕获 fixture 重放测试。`mock_cli` 验证的是*编排器*的行为，而非 provider 的行为。
- **它仍然使用真实 tmux 和真实子进程。** 这是有意的——只 mock `tmux_client.get_history` 的单元测试已经存在；`mock_cli` 以零认证成本启用了上一层（演练真实 tmux + 真实子进程 + inbox/watchdog 接线的测试）。
- **它没有 MCP 路径。** `mock_cli` 不写任何 MCP 配置，因此已安装的 [agent plugins](agent-plugins.md) 所声明的 MCP servers 不会投递给它，并且 `museloop install --provider mock_cli` 会逐个报告它们（`mcp.provider_unsupported`）。agent-plugin 的*技能*会照常投递，这正是编排层测试所需要的。

## CI 策略小结

| 层级 | 需要认证 | 在分叉 PR 中运行 | 工具 |
|---|---|---|---|
| 单元 | 无 | ✅ | 对 `tmux_client` 的 `unittest.mock` + 已捕获的 fixture `.txt` 文件 |
| **编排（本 PR 启用）** | **无** | **✅** | **`--provider mock_cli` + 真实 tmux + 真实子进程** |
| 集成 | 真实 CLI | ❌（仅 main） | 受门控的工作流任务 + `pytest.mark.integration` |
| E2E | 完整栈 | ❌（手动） | 默认 `addopts = -m 'not e2e'` 跳过；`pytest -m e2e` 选择启用 |
