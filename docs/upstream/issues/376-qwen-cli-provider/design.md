> 来自 PR #412（Qwen 0.19.x）的历史设计。当前实现
> 也能识别 Qwen 0.28 的最终回答，采用异步启动轮询，保留
> MCP 字段，在没有就绪输入框时跳过审批检测，并让显式指定的
> 启动模型优先。参见[当前的 provider 指南](../../qwen-cli.md)。

# Qwen Code（`qwen_cli`）Provider —— 设计

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#376](https://github.com/musey168/museloop/issues/376) — *[Feat] Qwen Code（qwen）provider 适配器*
**日期：** 2026-07-09
**状态：** 已批准（设计），实现进行中

## 1. 摘要

把 [Qwen Code](https://github.com/QwenLM/qwen-code)（`qwen`）接入为 museloop 的
一等 provider。`qwen` 是一个交互式、全屏的 Ink TUI 编程助手——它是
Google `gemini-cli` 的一个 fork。该适配器在 tmux 窗口里启动 `qwen`，从终端输出中
判定它的状态，抽取最后一次回复，然后收尾清理。它与 museloop 现有的
assign/handoff/send_message 编排接得一模一样，和其它现有 provider 没有区别。

鉴权是**用户自管**的：`qwen` 从环境中读取兼容 OpenAI 的凭据
（`OPENAI_API_KEY`、`OPENAI_BASE_URL`、`OPENAI_MODEL`、
兼容 DashScope 的 endpoint）或走 `qwen-oauth`。provider 从不碰凭据。

## 2. 为什么以 `antigravity_cli` 为模板

`qwen` 和 Google 的 `agy`（Antigravity CLI，`antigravity_cli.py`）**都是
从 gemini-cli 派生的 Ink TUI**。两者共享同样的状态界面形状和同一类
bug，所以这个姊妹 provider 比 issue 里点名的 Kimi/Cursor provider 更贴近模板：

- **状态锚定在页脚。** 空闲时页脚显示 `? for shortcuts`；忙碌时
  spinner 那一行含有 `esc to cancel`。与 `agy` 完全一致。
- **页脚原地重绘 → 陈旧缓冲区闩死。** 一轮对话结束后，pipe-pane 的原始字节流
  会永远留着旧的 `esc to cancel`。`antigravity_cli`
  用 `supports_screen_detection = True` + 由 pyte 渲染的
  `get_status_from_screen()` 解决了这个问题。`qwen` 需要同样的修复。
- **`mcpServers` 形状的 MCP 配置**和 `--model` 开关可以直接映射。

启动对话框的处理借鉴 `kimi_cli` 的轮询循环形状
（`_handle_startup_dialog`）。

> 注意：`skills/museloop-provider/references/provider-template.md` 这个模板
> 反映的是**旧版** provider 契约（`get_status(tail_lines)` +
> `tmux_client.get_history`）。当前 `base.py` 的契约是
> `async initialize()` + `get_status(self, buffer)`（原始 pipe-pane 流，
> 并且先调用 `_resolve_native_status()`）。本设计遵循真实的、
> 当前的 provider，而不是这个过时模板。

## 3. `qwen` v0.19.5 的相关事实（已对着装好的二进制验证）

| 关注点 | 事实 |
|---|---|
| 自动批准 | `--approval-mode yolo`（页脚：`YOLO mode (shift + tab to cycle)`）。等价于 `-y/--yolo`。 |
| 模型 | `-m, --model <name>`。 |
| 系统提示词 | `--append-system-prompt "<text>"` 追加到 qwen 内置的 agent 提示词上（交互模式下可用）。`--system-prompt` 会完全覆盖。 |
| MCP | `--mcp-config <path-or-inline-json>` 接受指向 `{"mcpServers": {...}}` 的**文件路径**。每个 server 的 `env` 会被尊重。也会读取 `~/.qwen/settings.json` / `.qwen/settings.json`。 |
| 上下文文件 | `QWEN.md`（对应 `GEMINI.md`）。 |
| 鉴权（OpenAI 兼容） | 环境变量 `OPENAI_API_KEY` + `OPENAI_BASE_URL` + `OPENAI_MODEL`（别名 `QWEN_MODEL`）；三者齐备 ⇒ 自动选择 `openai` 鉴权，跳过鉴权对话框。`qwen-oauth` 只能走浏览器（不支持 headless）。 |
| 空闲信号 | 页脚 `? for shortcuts`；输入框占位提示 `Type your message or @path/to/file`；没有 `esc to cancel`。 |
| 忙碌信号 | 含 `esc to cancel` 的 spinner 行（带已用秒数计时器）。 |
| 回复边界 | 用户行以 `>` 前缀；助手/工具行以 `●` 前缀；错误以 `✕ [API Error: …]` 前缀。 |
| 退出 | `/quit`。 |

## 4. 设计决策（与维护者对齐）

1. **PR 范围：完整包**——provider + 全部接线 + 单元测试与 fixture +
   e2e 测试类 + 文档，与 issue #376 的验收标准对齐。
2. **MCP 走每实例一份的 `--mcp-config` 临时文件**——每个终端写出
   自己的 `{"mcpServers": {...}}` JSON（把 `MUSELOOP_TERMINAL_ID` 注入每个
   server 的 `env`），并让 `--mcp-config` 指向它。没有共享文件改写，所以
   不存在并发/清理隐患（避开 lessons-learnt 的第 19 条）。临时文件记录在
   `_tmp_paths` 中，并在 `cleanup()` 里删除。
3. **系统提示词走 `--append-system-prompt`**——依次拼装
   `profile.system_prompt` → `_apply_skill_prompt()` →（受限时）
   `SECURITY_PROMPT` + 允许工具清单，然后追加到 qwen 内置的
   agent 提示词之上。保留 qwen 原生的编程/工具脚手架。
4. **软性工具约束**——和姊妹的 gemini-fork provider（以及
   Kimi/Codex）一样，限制只是系统提示词里的建议性文字。`qwen_cli`
   加入 `SOFT_ENFORCEMENT_PROVIDERS`。这一点作为已知限制写进文档。
   `tool_mapping.py` 里另加一条（gemini 风格的原生名称）条目，
   仅用于启动确认摘要。

## 5. Provider 实现（`src/museloop/providers/qwen_cli.py`）

### 模块级模式（照着 qwen 的页脚 TUI 校准）

- ANSI 转义剥离——用 `utils/text.py` 里的 `strip_terminal_escapes`。
- `PROCESSING_FOOTER_PATTERN = r"esc to cancel"`——忙碌 spinner 行。
- `IDLE_FOOTER_PATTERN = r"\?\s*for shortcuts"`（另有供文件监视器
  用的 `_LOG` 变体）。
- `QUERY_PROMPT_PATTERN = r"^\s*>\s+\S"`——用户轮次行（抽取边界）。
- `RESPONSE_BULLET_PATTERN = r"^\s*●\s"`——助手/工具行。
- `SEPARATOR_PATTERN`——围住输入框的全宽 `─` 分隔线。
- `WAITING_USER_ANSWER_PATTERN`——信任/确认对话框（防御性；yolo
  会压掉大部分）。
- `ERROR_PATTERN = r"✕\s*\[API Error"`——暴露出来的轮次错误。
- `FOOTER_TAIL_WINDOW = 2048`。

### 类 `QwenCliProvider(BaseProvider)`

- `__init__(terminal_id, session_name, window_name, agent_profile=None,
  allowed_tools=None, model=None, skill_prompt=None)`；调用
  `super().__init__(terminal_id, session_name, window_name, allowed_tools,
  skill_prompt)`。字段：`_agent_profile`、`_model`、`_initialized=False`、
  `_turns=0`、`_tmp_paths: list[Path]`。
- `paste_enter_count = 1`（Ink 单回车提交；需要实机验证）。
- `_build_qwen_command()`：
  - `shutil.which("qwen")` 守卫 → 缺失时抛 `ProviderError`。
  - `qwen --approval-mode yolo`。
  - `--model` 取自 `profile.model`（优先）或 `self._model`。
  - `--append-system-prompt "<拼装后的文本>"`（仅当拼装文本非空）。
  - `profile.mcpServers` 存在时用 `--mcp-config <临时文件>`；把
    `MUSELOOP_TERMINAL_ID` 注入每个 server 的 `env`；把路径记进 `_tmp_paths`。
- `initialize()`（异步）：`wait_for_shell` → `status_monitor.notify_input_sent`
  → `send_keys(command)` → `_handle_startup_dialog()`（轮询关掉首次运行的
  主题/信任弹窗；页脚就绪后提前返回）→
  `wait_until_status({IDLE, COMPLETED}, timeout≈180s)`。
- `get_status(buffer)`：先 `_resolve_native_status()`；为空 → `UNKNOWN`；
  `strip_terminal_escapes`；`tail = clean[-FOOTER_TAIL_WINDOW:]`。优先级：
  WAITING_USER_ANSWER → PROCESSING（tail 里有 `esc to cancel`）→ COMPLETED/IDLE
  （有 `? for shortcuts` 且没有 `esc to cancel`；由 `_turns` 区分 COMPLETED 与 IDLE）→
  ERROR（`✕ [API Error`）→ UNKNOWN。
- `supports_screen_detection = True` + `get_status_from_screen(screen_lines)`
  在 pyte 渲染出的画面上镜像同样的优先级（陈旧页脚的修复方式）。
- `extract_last_message_from_script(script_output)`：最后一条 `> <query>` 行与
  下一个分隔线/页脚之间的文本，过滤掉界面杂项，剥掉转义序列。
- `exit_cli() -> "/quit"`。
- `cleanup()`：`_initialized=False`；删除 `_tmp_paths` 里的每一项（吞掉错误）。
- `mark_input_received()`：先 `super().mark_input_received()`，再 `_turns += 1`。

## 6. 接线（6 个文件）

| 文件 | 改动 |
|---|---|
| `models/provider.py` | `QWEN_CLI = "qwen_cli"` |
| `providers/manager.py` | `elif provider_type == ProviderType.QWEN_CLI.value:` → `QwenCliProvider(..., model=model, skill_prompt=skill_prompt)` |
| `providers/__init__` / manager 里的 import | import `QwenCliProvider` |
| `cli/commands/launch.py` | 给 `PROVIDERS_REQUIRING_WORKSPACE_ACCESS` 加上 `"qwen_cli"` |
| `services/terminal_service.py` | 把 `ProviderType.QWEN_CLI.value` 加进 `RUNTIME_SKILL_PROMPT_PROVIDERS` 和 `SOFT_ENFORCEMENT_PROVIDERS` |
| `utils/tool_mapping.py` | 加一段 `"qwen_cli"`（gemini 风格的原生工具名，仅用于展示） |

`model` 已经自动打通：`terminal_service.py` 会把
`model=profile.model` 传进 `create_provider`。

## 7. 测试

### 单元测试——`test/providers/test_qwen_cli_unit.py`（不需要网络）
- 初始化：成功、shell 超时、CLI 超时、启动对话框被关掉。
- 状态：IDLE、PROCESSING、COMPLETED、WAITING_USER_ANSWER、ERROR、空；
  **COMPLETED 优先于 PROCESSING** 的陈旧缓冲区场景；`get_status_from_screen` 路径。
- 抽取：成功、无标记、空、多轮（取最后一轮）、剥离 ANSI。
- 正则模式对 fixture 文本做匹配。
- 命令拼装：`--approval-mode yolo`、`--model`、`--append-system-prompt`
  的拼装、`--mcp-config` 文件写入并注入 `MUSELOOP_TERMINAL_ID`、
  受限时追加软性的 `SECURITY_PROMPT`、二进制缺失 → `ProviderError`。
- 边界：`exit_cli`、`cleanup` 删除 `_tmp_paths`、`paste_enter_count`。

### Fixture——`test/providers/fixtures/qwen_cli_*.txt`
`idle`、`processing`、`completed`、`response`、`waiting`。抓自 tmux 里
真实的 `qwen` TUI（`tmux capture-pane -e -p`）。

### E2E——在 5 个 e2e 文件里加 `TestQwenCli*` 类，外加 `test/e2e/conftest.py` 里的
`require_qwen_cli` fixture（照着 Kimi/Cursor 的类做）：handoff
(2)、assign (3)、send_message (1)、allowed_tools (3，其中受限不能 bash
那条因软性约束标为 `xfail`）、supervisor_orchestration (2)。

### 验证注意事项（网络）
给定的测试 endpoint 是阿里云 MaaS 的一个地域
（`cn-beijing.maas.aliyuncs.com`），在 CI/构建环境里**不可达**
（连接超时）。因此：
- 单元测试以及**空闲 / 启动 / 处理中 / 出错轮次**的 fixture 都是
  本地抓的（即使 API 调用超时，qwen 仍然会渲染 TUI 界面）。
- **成功的 `●` 回复** fixture 和完整的实机 e2e 套件需要一个
  可达的兼容 OpenAI 的 endpoint。按 issue 的说法，作者会在可达的 endpoint 上
  对着真实 `qwen` TUI 输出校准状态检测。该 provider 的状态/抽取逻辑依据的是 TUI
  **界面外观**，不是回复内容，所以本地 fixture 能覆盖 `get_status` 的每个分支。

## 8. 文档
- `docs/qwen-cli.md`（对照 `docs/antigravity-cli.md`）：前置条件、鉴权、
  启动示例、agent-profile 格式、MCP 配置、已知限制（软性
  工具约束；headless 鉴权约束）、故障排查。
- `README.md`：provider 表格加一行，外加四处内联的 provider 枚举
  （第 7 行的引言行、约 166 行的 frontmatter 注释、约 276 行的跨 provider 清单）。
- `CHANGELOG.md`：新增 provider 条目。

## 9. 文件清单
- [ ] `src/museloop/models/provider.py`
- [ ] `src/museloop/providers/qwen_cli.py`
- [ ] `src/museloop/providers/manager.py`
- [ ] `src/museloop/cli/commands/launch.py`
- [ ] `src/museloop/services/terminal_service.py`
- [ ] `src/museloop/utils/tool_mapping.py`
- [ ] `test/providers/test_qwen_cli_unit.py`
- [ ] `test/providers/fixtures/qwen_cli_*.txt`
- [ ] `test/e2e/conftest.py`（以及 5 个 e2e 文件里的 `TestQwenCli*`）
- [ ] `docs/qwen-cli.md`
- [ ] `README.md`、`CHANGELOG.md`
