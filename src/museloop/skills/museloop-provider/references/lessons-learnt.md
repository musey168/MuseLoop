# provider 开发踩过的坑

这是搭建和维护 7 个 museloop provider 时交学费换来的经验。实现新 provider 之前先读一遍。

**必读：** 通读 `docs/tool-restrictions.md`，了解完整的工具限制架构（两层体系、解析优先级、
按 provider 的执行方式、跨 provider 继承、已知限制）。那份文档是 role、allowedTools 和
enforcement 端到端怎么配合的权威说明。

## 1. 缓冲区陈旧导致误匹配（关键）

**问题：** 拿处理中模式（比如 `✽ Cooking…` 这样的转圈字符）去匹配整个 tmux 历史缓冲区。agent
都结束了，旧的转圈行还留在缓冲区里。由于 `get_status()` 里通常先检查 PROCESSING 再检查
COMPLETED，终端会永远卡在返回 PROCESSING。

**修法：** 三选一：
- 先检查 COMPLETED 再检查 PROCESSING——如果缓冲区底部同时有空闲提示和回复标记，说明 agent 已经
  干完了，不管历史上有多少转圈
- 只拿最后 N 行去匹配处理中模式（用 `tail_lines` 参数）
- 用闭锁机制：一旦检测到回复标记，就不再退回 PROCESSING

**例子：** Claude Code 的 `PROCESSING_PATTERN = r"[✶✢✽✻✳].*…"` 拿整个 200 行缓冲区去匹配，导致
一个 e2e 测试（`test_reviewer_cannot_write`）在 180 秒后超时，测试时好时坏。

## 2. 粘贴后要按两次回车

**问题：** 经过 tmux 的括号粘贴（`paste-buffer -p`）之后，有些 TUI 会进入多行模式。第一次回车
只是加一个换行，第二次回车才在空行上触发提交。

**修法：** 在你的 provider 里覆盖 `paste_enter_count` 属性：
```python
@property
def paste_enter_count(self) -> int:
    return 2  # Default. Override to 1 if single Enter submits.
```

## 3. TUI 改版会打断识别

**问题：** CLI 工具经常改 TUI。Kiro CLI 从 `[agent] >` 改成 `agent · model · ◔ N%`，空闲提示变成
`ask a question, or describe a task`。原来的正则就匹配不上了。

**修法：**
- 为多种提示格式做识别（旧的和新的都要）
- 用兜底模式：先查主模式，再回退到备选
- CLI 支持的话，考虑加一个 `--legacy-ui` 参数
- Kiro CLI 的例子：
```python
has_idle_prompt = re.search(self._idle_prompt_pattern, clean_output)
has_new_tui_idle = re.search(NEW_TUI_IDLE_PATTERN, clean_output)
if not has_idle_prompt and not has_new_tui_idle:
    return TerminalStatus.PROCESSING
```

## 4. load_agent_profile() 里的异常包装

**问题：** `load_agent_profile()` 把 `FileNotFoundError` 包成了 `RuntimeError`。像
`resolve_provider()` 这样的调用方只捕获 `FileNotFoundError`，于是纯 JSON 的 agent profile
（AIM 安装的）导致 assign() 失败。

**修法：** 直接重新抛出 `FileNotFoundError`，不要包装：
```python
except FileNotFoundError:
    raise  # Let callers handle this specifically
except Exception as e:
    raise RuntimeError(f"Failed to load profile: {e}")
```

## 5. ANSI 码到处都是

**问题：** 终端输出里满是 ANSI 转义序列（颜色、光标移动、格式）。不先剥掉，模式匹配必然失败。

**修法：** 任何模式匹配之前都先剥掉 ANSI 码：
```python
ANSI_CODE_PATTERN = r"\x1b\[[0-9;]*m"
clean_output = re.sub(ANSI_CODE_PATTERN, "", output)
```

## 6. TOOL_MAPPING 只用于翻译

**问题：** 给那些直接接受 museloop 说法的 provider（比如 Kiro CLI）也加 `TOOL_MAPPING` 条目。
这既没必要，还会让启动提示显示出误导性的 `Blocked: (none)`。

**修法：** 只为那些原生工具名与 museloop 说法不同的 provider 加 `TOOL_MAPPING` 条目：
- **需要 TOOL_MAPPING：** Claude Code（`execute_bash` → `Bash`）、Copilot CLI（`execute_bash` → `shell`）
- **不需要 TOOL_MAPPING：** Kiro CLI（agent JSON 里接受 `allowedTools`）、Kimi CLI、Codex（系统提示强制）

## 7. 确认提示会挡住自动化

**问题：** `museloop launch` 的确认提示（`Proceed? [Y/n]`）会挡住自动化流程、脚本和 agent 之间的
启动。`--yolo` 能跳过它，但同时也会去掉所有限制。

**修法：** 用 `--auto-approve` 参数跳过提示，同时保留限制的执行。写新 provider 时，确保你的 e2e
测试能配合现有的启动流程跑通（这些测试走 API 不走 CLI，所以一般不受影响——但心里要有数）。

## 8. 测试里的 tmux 会话清理

**问题：** 会创建多个终端的 e2e 测试（send_message 需要 2 个，监督者测试需要 2-3 个）可能留下
残留的 tmux 会话。后面的测试会发现终端处于 `error` 状态。

**修法：** 永远在 `finally` 块里清理。测试出现 `status: error` 导致的抖动，多半是上一轮测试留下
的会话。

## 9. provider 特有的 MCP 配置

**问题：** Claude Code 不会自动把父 shell 的环境变量传给 MCP 子进程。

**修法：** 构造 MCP 配置时，显式把 `MUSELOOP_TERMINAL_ID` 注入 env：
```python
env = mcp_config[server_name].get("env", {})
if "MUSELOOP_TERMINAL_ID" not in env:
    env["MUSELOOP_TERMINAL_ID"] = self.terminal_id
    mcp_config[server_name]["env"] = env
```

## 10. 嵌套会话检测

**问题：** museloop-server 跑在 Claude Code 会话里时，`CLAUDE*` 环境变量会泄漏到新起的 tmux
窗格。Claude Code 检测到这些变量就拒绝启动（"nested session"）。

**修法：** 启动前清掉 `CLAUDE*` 环境变量（认证相关的除外，比如 `CLAUDE_CODE_USE_BEDROCK`）：
```python
unset_cmd = (
    "unset $(env | sed -n 's/^\\(CLAUDE[A-Z_]*\\)=.*/\\1/p'"
    " | grep -v -E 'CLAUDE_CODE_USE_(BEDROCK|VERTEX|FOUNDRY)'"
    ") 2>/dev/null"
)
```

## 11. role → allowedTools 的解析链

**问题：** 新 provider 会漏掉工具限制的接线，因为这条解析路径不明显。agent profile 里的 `role`
字段不只是一个标签——它决定了默认的 `allowedTools` 组合，进而决定哪些原生工具会被拦下。

**解析链：**
1. profile 里显式写的 `allowedTools`，或 `--allowed-tools` CLI 参数（优先级最高）。即使 `role`
   什么都没指认，显式列表也被照办。
2. `settings.json` 里的自定义 role（用户定义的组合）。settings 里的 role 与内置同名时以内置的为准
   被替换，museloop 会打一条点名该 role 的警告。
3. `constants.py` 里按 role 给的默认值（`supervisor` → `["@museloop-mcp-server", "fs_read", "fs_list"]`、`developer` → `["@builtin", "fs_*", "execute_bash", "web_fetch", "@museloop-mcp-server"]`、`reviewer` → `["@builtin", "fs_read", "fs_list", "@museloop-mcp-server"]`、`workflow_scout` → `["@builtin", "fs_read", "execute_bash", "@museloop-mcp-server"]`）
4. `role` 和 `allowedTools` 都没写时用 developer 默认值。无法识别的 `role` 会抛 `ValueError`，
   而不是放行到无限制的 `["*"]`。
5. 列表由 museloop 决定时，追加 MCP server 名，形式为 `@server_name`。显式的 `allowedTools`
   列表保持原样。

**修法：** 写你的 provider 的 `_build_command()` 时，永远要检查 `self._allowed_tools` 并施加限制。
你的 provider 拿到这个列表时解析已经完成了——你只需要通过 CLI 参数、agent JSON 或系统提示把它
执行下去。

## 12. 子级 allowedTools=["*"] 必须覆盖父级限制

**问题：** 当监督者（限制为 `@museloop-mcp-server,fs_read,fs_list`）把工作 assign 给开发者
（无限制 `["*"]`）时，开发者却继承了监督者的限制。原因是 `_resolve_child_allowed_tools()` 把
`["*"]` 和 `None`（没有意见）当成了同一回事。

**修法：** 显式的 `["*"]` 表示"我不受限制"，绝不能被父级限制覆盖。`mcp_server/server.py` 里的
解析逻辑是：
- 父级无限制或为 None → 用子级的工具
- 子级为 None（没有意见）→ 继承父级限制
- 子级为 `["*"]`（显式无限制）→ 照办，返回 None（无限制）
- 两边都有显式列表 → 子级用自己的

写 handoff/assign 逻辑时，永远不要在传给 `_resolve_child_allowed_tools()` 之前把 `["*"]` 压成
`None`。

## 13. 三种限制落地方式——搞清楚你的 provider 该用哪种

**问题：** 给你的 provider 用错了限制落地方式。接受 museloop 说法并写进 agent JSON 的 provider
不需要 TOOL_MAPPING，而没有原生限制机制的 provider 只能用软性强制（系统提示）。

**下发（三种机制）和执行（三个层级）是两个不同的问题：**
- **CLI 参数**（Claude Code `--disallowedTools`、Copilot CLI `--deny-tool`、Grok
  `--allow`/`--deny`）：把 provider 加到 `tool_mapping.py` 的 `TOOL_MAPPING` 里，把 museloop 的
  说法翻译成原生工具名。`get_disallowed_tools()` 算出该拦哪些原生工具。执行层级：`native`。
- **Agent 文件**（Kiro CLI、OpenCode CLI）：museloop 在安装时把策略写进 agent 文件；不需要
  `TOOL_MAPPING` 条目。执行层级取决于 CLI：OpenCode 会应用自己的权限块（`native`，安装时）；Kiro
  以 `--trust-all-tools` 启动并配 `tools: ["*"]`，它的 `allowedTools` 只是压掉审批提示（`none`）。
- **系统提示**（Kimi CLI、Codex）：没有原生限制机制。museloop 把 `constants.py` 里的
  `SECURITY_PROMPT` 前置到系统提示。执行层级：`prompt`（只是建议——CLI 仍然可以用任何工具）。

加 provider 时，把层级记在 `PROVIDER_ENFORCEMENT`（`utils/enforcement.py`）里；启动闸门、服务端
警告和文档表格都读它。

**局限：** 软性强制不是安全边界。如果某个 provider 不支持原生工具拦截，就在它的文档"已知限制"
一节里写清楚。

## 14. 启动 CLI 之前先预热 shell

**问题：** `wait_for_shell()` 检测的是稳定的 shell 提示，但 shell 初始化脚本（.zshrc、brew
shellenv、nvm）可能还在后台跑。这时候立刻启动 CLI，会让它悄悄退出或卡住（例如 TUI 类 CLI 无声
退出）。

**修法：** `wait_for_shell()` 之后，用一个唯一标记做一次 echo 往返，确认 shell 完全就绪：
```python
marker = f"MUSELOOP_SHELL_READY_{self.terminal_id}"
tmux_client.send_keys(session, window, f"echo {marker}")
# Poll until marker appears in output
```
这会多花大约 2 秒，但能避免启动失败无声无息。

## 15. TERM 环境变量兼容性

**问题：** 有些 CLI（例如 Kimi CLI v1.20.0+）在 `TERM=tmux-256color`（tmux 默认值）下会悄悄
退出。没有报错，只是立刻退出——终端就永远卡在 PROCESSING。

**修法：** 如果你的 CLI 在 tmux 里悄悄失败，试着改掉 TERM 变量：
```python
command = f"TERM=xterm-256color {base_command}"
```
tmux 内外都测一遍你的 provider，才能发现这类问题。

## 16. Alt-screen 与 scrollback——一个根本性的设计选择

**问题：** CLI 只有两种工作模式：alt-screen（全屏 TUI，例如 Kimi）或 scrollback（输出进普通
终端缓冲区，例如带 `--no-alt-screen` 的 Codex）。两者的识别逻辑差别很大。

**关键差异：**
- **Alt-screen：** 空闲提示固定在靠底部的位置。用 `tail_lines` 检查底部 N 行（一般 50 行）。
  模式匹配锚定在屏幕底部，不是输出末尾。
- **Scrollback：** 完整历史在多次交互之间保留。之前的空闲提示还留在缓冲区里。必须用"近期"启发
  式（例如空闲检查只看最后 5 行）或闭锁标记，把当前状态和历史区分开。

**修法：** 尽早决定你的 CLI 用哪种模式。如果是 scrollback，你需要更防御性的模式匹配，很可能还要
一个按你的 TUI 输出密度调过的 `TAIL_LINES` 常量。

## 17. 启动提示的稳定化循环

**问题：** 很多 CLI 首次启动会连着弹提示：工作区信任 → 权限绕过 → 接受条款 → 选择模型。只检查
一次会漏掉后面的提示。

**修法：** 用轮询循环处理启动提示，不要一次性检查：
```python
def _handle_startup_prompts(self, timeout: float = 20.0):
    deadline = time.time() + timeout
    while time.time() < deadline:
        output = tmux_client.get_history(...)
        if self._detect_trust_prompt(output):
            self._dismiss_trust_prompt()
        elif self._detect_bypass_prompt(output):
            self._dismiss_bypass_prompt()
        elif self._detect_idle_prompt(output):
            return  # All prompts cleared
        time.sleep(0.5)
```
用全新安装（没有缓存配置）测一遍，把所有提示都逼出来。

## 18. 陈旧权限提示的识别

**问题：** 用户回答之后，`Allow this action? [y/n/t]:` 这样的权限提示还留在缓冲区里。`get_status()`
看到提示文本就返回 WAITING_USER_ANSWER，哪怕 agent 早就继续往下走了。

**修法：** 数最后一个权限提示之后的空闲提示行数。提示是活跃的：它后面 0–1 行空闲提示。提示已
陈旧：后面有 2 行以上空闲提示（说明用户回答了，agent 也继续了）：
```python
last_perm_idx = max(i for i, line in enumerate(lines) if re.search(PERM_PATTERN, line))
idle_lines_after = sum(1 for line in lines[last_perm_idx:] if re.search(IDLE_PATTERN, line))
if idle_lines_after >= 2:
    # Stale — don't return WAITING_USER_ANSWER
```

## 19. 按目录的单实例锁

**问题：** 有些 CLI（例如 Kimi CLI v1.20.0+）强制一个工作目录只能有一个进程。并行操作（通过 assign
起 3 个数据分析师）在这些实例共用同一个目录时会失败。

**修法：** 每个 provider 实例建一个独立的临时目录：
```python
import tempfile
self._work_dir = tempfile.mkdtemp(prefix=f"museloop_{provider_name}_")
command = f"cd {self._work_dir} && {base_command}"
```
在 `cleanup()` 里清理这个临时目录。

## 20. E2E 验证：11 个测试全过才算成功（最低成功标准）

**问题：** 单元测试和基本的 e2e 测试都过了，但 provider 在真实编排场景里还是不行。常见失败形态：
监督者收不到 worker 回调，于是自己把活干了；handoff 超时，于是监督者退回到把所有事都 inline
做完；工具限制没被执行，于是 reviewer 写了它不该写的文件。这些问题只有跑完整 e2e 套件才会暴露
——11 个测试全过，是宣布 provider 可用之前的**最低成功标准**。

**每个 provider 的 11 个核心 e2e 测试：**

### Handoff 测试（2 个）—— `test/e2e/test_handoff.py`

| 测试 | 验证什么 | 为什么重要 |
|------|-------------------|----------------|
| `test_handoff_simple_function` | 创建终端 → 发任务（"写一个 Python 问候函数"）→ 等待 COMPLETED → 提取包含该函数的输出 | 验证完整生命周期：初始化、空闲识别、消息发送、处理中识别、完成识别、消息提取。这个不过，其它都别想。 |
| `test_handoff_second_task` | 往同一个终端发第二个独立任务 → 验证它输出正确且没有第一个任务的状态残留 | 验证 provider 在任务之间正确重置。如果 COMPLETED 识别是闭锁的，或者没处理陈旧缓冲区，第二个任务会返回第一个任务的输出。 |

### Assign 测试（3 个）—— `test/e2e/test_assign.py`

| 测试 | 验证什么 | 为什么重要 |
|------|-------------------|----------------|
| `test_assign_data_analyst` | 带 `data_analyst` profile 的 worker 终端分析数据集 [1,2,3,4,5]，产出统计输出（均值、中位数、标准差） | 验证带系统提示的 agent profile 能正确加载，provider 能处理领域性任务。如果 `load_agent_profile()` 失败或系统提示注入坏了，worker 产出的就是泛泛而谈而不是统计结果。 |
| `test_assign_report_generator` | 带 `report_generator` profile 的 worker 终端生成结构化报告模板，包含若干章节（Executive Summary、Analysis、Conclusions） | 验证不同的 agent profile 会产出结构不同的输出。能抓到 profile 被悄悄忽略或搞混的情况。 |
| `test_assign_with_callback` | 完整往返：创建监督者终端 → 创建 worker 终端 → worker 完成任务 → worker 用 `send_message()` 回调监督者 → 验证监督者收件箱收到结果 | **最关键的 assign 测试。** 验证完整的 assign 流程，包括 MCP 工具使用（`send_message`）、收件箱投递和跨终端通信。这个不过，监督者永远收不到 worker 的结果，只会自己把活都干了。 |

### Send Message 测试（1 个）—— `test/e2e/test_send_message.py`

| 测试 | 验证什么 | 为什么重要 |
|------|-------------------|----------------|
| `test_send_message_to_inbox` | 创建两个终端 → 从终端 A 发一条消息到终端 B 的收件箱 → 验证终端 B 收到并处理了这条消息 | 验证收件箱投递机制：消息排队、空闲识别（消息只在接收方处于 IDLE 时投递）、provider 处理注入消息的能力。空闲识别坏了，消息会永远排队，永远投不出去。 |

### Allowed Tools 测试（3 个）—— `test/e2e/test_allowed_tools.py`

| 测试 | 验证什么 | 为什么重要 |
|------|-------------------|----------------|
| `test_restricted_supervisor_cannot_bash` | supervisor 角色（限制为 `@museloop-mcp-server, fs_read, fs_list`）尝试跑一条 bash 命令 → 验证被拦下 | 验证工具限制确实被 provider 的原生机制（CLI 参数、agent JSON、策略引擎或系统提示）执行了。如果 provider 悄悄忽略了 `allowed_tools`，监督者就能执行任意代码——这是安全边界被突破。对软性强制的 provider（Codex、Kimi）标记 `xfail`。 |
| `test_unrestricted_developer_can_bash` | developer 角色（无限制 `["*"]`）跑一条 bash 命令 → 验证成功 | 验证无限制访问可用，provider 没有过度限制。能抓到限制逻辑差一位或一刀切全拦的情况。 |
| `test_allowed_tools_stored_in_metadata` | 带着显式 `allowed_tools` 启动 → 验证它们被写进数据库，并由 `GET /terminals/{id}` 返回 | 验证从 CLI 参数 → API → 数据库 → 响应的整条链路。metadata 没存下来的话，Web 界面显示不出限制，排查也无从下手。 |

### Supervisor Orchestration 测试（2 个）—— `test/e2e/test_supervisor_orchestration.py`

| 测试 | 验证什么 | 为什么重要 |
|------|-------------------|----------------|
| `test_supervisor_handoff` | 监督者终端用 `handoff()` MCP 工具把任务委派给一个 `report_generator` worker → 验证监督者收到了 worker 的输出并把它写进最终回复 | **测试监督者使用 MCP 工具的能力。** 与 `test_handoff_simple_function`（走 API 发任务）不同，这个测试验证监督者 agent 会自主调用 handoff MCP 工具。如果 MCP 配置注入（`MUSELOOP_TERMINAL_ID`）坏了，监督者找不到 MCP server，就会退回到直接回答——给出看着像样但其实不对的输出。 |
| `test_supervisor_assign_and_handoff` | 监督者在同一个工作流里同时用 `assign()` 和 `handoff()` 两个 MCP 工具——把活 assign 给 worker，再 handoff 给另一个 → 验证监督者最终输出里包含了委派得到的结果 | **终极集成测试。** 同时覆盖 assign（非阻塞）+ handoff（阻塞）+ 并发负载下的状态识别。如果监督者收不到 assign 回调（`send_message` 投递坏了），它会自己去做分析工作而不是等 worker。这个测试的判据是：输出里引用的是委派结果，而不是自己生成的分析。 |

### 跑完整套件

```bash
# All 11 tests for your provider (replace NewCli with your test class prefix)
uv run pytest test/e2e/ -v -k "NewCli" -o "addopts="

# Or run by category
uv run pytest test/e2e/test_handoff.py -v -k "NewCli" -o "addopts="
uv run pytest test/e2e/test_assign.py -v -k "NewCli" -o "addopts="
uv run pytest test/e2e/test_send_message.py -v -k "NewCli" -o "addopts="
uv run pytest test/e2e/test_allowed_tools.py -v -k "NewCli" -o "addopts="
uv run pytest test/e2e/test_supervisor_orchestration.py -v -k "NewCli" -o "addopts="
```

**11 个测试必须全过。** 任何 provider 只要有一个测试没过，就说明有缺口，上线后一定会冒出来
——要么监督者抢了 worker 的活，要么消息投不出去，要么工具限制没被执行，要么 handoff 悄悄超时。
手工走一遍 `examples/assign/` 流程（监督者 → 3 个数据分析师 + 1 个报告生成器）是不错的冒烟测试，
但它替代不了自动化套件：

```bash
museloop install examples/assign/data_analyst.md
museloop install examples/assign/report_generator.md
museloop install examples/assign/analysis_supervisor.md
museloop launch --agents analysis_supervisor --provider new_cli --auto-approve
```
用 `--provider` 指定你的新 provider（不指定则默认是 `kiro_cli`）。用 `--auto-approve` 跳过确认提示
但保留工具限制的执行，调试初期想要完全不受限则用 `--yolo`。
