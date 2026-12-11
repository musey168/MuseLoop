# Cursor CLI provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概览

Cursor CLI provider 让 museloop 能与 **[Cursor CLI](https://cursor.com/cli)**（主命令：`agent`，
历史别名：`cursor-agent`）一起工作——它是 Anysphere 的终端原生 AI 编程助手。用它可以在
museloop 已支持的其他 provider（Claude Code、Kiro CLI 等）之外，同时驱动 Cursor。

该 provider 实现了 [BaseProvider](https://github.com/musey168/museloop) 接口，因此继承了
handoff、assign 和 send_message 编排流程的支持。

## 快速开始

### 前置条件

1. **Cursor 订阅或 API key**——`agent login` 需要它。
2. **Cursor CLI**——把 `agent`（或旧的 `cursor-agent`）二进制装到 `$PATH` 上。
3. **tmux**——终端管理需要它。

```bash
# Install Cursor CLI (see https://cursor.com/cli for the current method)
curl https://cursor.com/install -fsS | bash

# Authenticate
agent login
```

### 把 Cursor CLI Provider 与 museloop 一起用

```bash
# Start the museloop server
museloop-server

# Launch a Cursor-backed session
museloop launch --agents developer --provider cursor_cli
```

通过 HTTP API：

```bash
curl -X POST "http://localhost:9889/sessions?provider=cursor_cli&agent_profile=developer"
```

## 功能

### 状态检测

Cursor CLI provider 通过分析输出模式来检测终端状态。Cursor CLI v2026.06.15 在交互模式下
跑完整的 Ink/TUI，所以检测同时覆盖旧的文本模式 REPL 和现代 TUI：

- **IDLE / COMPLETED（v2026+ TUI）**：TUI 已经渲染完毕，并且输入框那一行里没有
  `ctrl+c to stop` 提示。输入框回到了占位符（新启动时是 `Plan, search, build anything`，
  第一轮之后是 `Add a follow-up`）。
- **PROCESSING（v2026+ TUI）**：TUI 已经渲染完毕，**并且**输入框那一行里存在
  `ctrl+c to stop` 提示。智能体在处理一轮时 Cursor 每帧都会渲染它；响应完全送达后它就
  消失。
- **IDLE / COMPLETED（旧文本模式）**：终端单独一行显示 `❯`（或 `>`）REPL 提示符，随时
  可以输入。
- **PROCESSING（旧文本模式）**：紧挨在 `──────────────────────` 分隔线**之前**的那一行上
  出现转轮字符（`⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏✶✢✽✻✳·`）加省略号。
- **WAITING_USER_ANSWER**：TUI 的选择控件（模式选择器、模型选择器）显示 `↑/↓ to
  navigate` 页脚，或者有活跃的 workspace-trust / 工具权限对话框，包括
  `Workspace Trust Required`。
- **UNKNOWN**：没有可识别的状态。

对现代 TUI 帧，活跃选择框与信任/权限对话框的检查排在 PROCESSING 或 IDLE/COMPLETED
**之前**。旧的文本模式转轮检查排在这些对话框检查**之前**。无法识别的输出是 UNKNOWN。

一个可识别的 `Cursor Agent` 版本横幅标志着启动前缀的结束。状态检测会忽略最后一条这类
横幅之前的回滚内容，所以一个已解决的启动信任对话框不会让一个已就绪的会话一直被卡住。
横幅之后的信任或权限对话框仍然需要用户输入；检测到它并不等于接受它。

较新的 workspace-trust 提示通过其完整的对话框结构来识别：`Workspace Trust Required`
标题、目录信任问题，以及 `[a] Trust this workspace` / `[q] Quit` 选项。在普通请求或
回答里引用这个标题或问题，本身并不表示有一个待处理的对话框。被引用的对话框后面跟着
更新的 composer 时，也会被当成转录内容，而不是一个请求批准的信号。

PROCESSING 检查是**结构性的**——对旧的文本模式构建，它从最后一个分隔线往回走、寻找
转轮行，所以上一轮已完成的残留转轮文本不会造成误报（Claude Code provider 用的是同样
的做法）。

对 v2026+ 的 TUI 检测，会查滚动状态缓冲的尾部（最后约 1KB）。这个窗口远低于缓冲上限
（服务器设置 `state_buffer_max`，默认 32KB）。检测**假定** Cursor 会在每一帧 TUI 上
重绘输入框，所以当前的输入框行预期总在这个窗口内；这一点没有对真实的 Cursor CLI
独立验证过，是一个明示的假设，不是保证。如果某个构建曾发出过只更新状态栏或进度行、
却不动输入框行的局部重绘，那么尾部里最新的输入框行仍然是上一帧（工作中那帧）的，
终端会一直停在 PROCESSING，直到有一帧重绘了输入框。

在这个窗口内，`ctrl+c to stop` 的检查是**结构性地锚定到最后一行输入框行**的：一行只有
在占位短语前面紧挨着 Cursor 的输入箭头（`→`）时才被视为输入框行，而不是只要某一行
里出现了占位短语就算——普通的回答文字里也可能包含 "Add a follow-up" 或 "Plan, search,
build anything" 而没有箭头，只匹配短语会让这些文字冒充输入框。搜索范围覆盖尾部**从
最后一次结构匹配的起点一直到缓冲末尾**，而不只是那一行，所以换行到占位符下一行的
指示符（例如在窄窗格里）也仍然能找到。缓冲是每次 TUI 重绘都追加的只追加流，一个
完成的 Cursor 帧只有几百字节，所以做全窗口搜索会在这一轮结束后仍然不断看到上一帧
工作中的指示符，终端就永远离不开 PROCESSING。不渲染占位符的构建没有输入框行可锚定，
于是回退到全窗口搜索。

「TUI 已经渲染完毕」的意思是：尾部里出现了输入框占位符，**或者**缓冲里出现了状态栏
（`Composer …` / `Run Everything`）。单靠状态栏是不够的：它渲染的是当前模型名，而
Cursor **Free** 套餐无法选择具名模型（`Free plans can only use Auto`），所以在这些账号
上状态栏显示的是 `Auto`，匹配不上任何已知模型字符串。占位符与模型和套餐都无关，
所以它是首要信号。

### 消息提取

Cursor CLI 不会发出单一的规范回答标记（不像 Claude Code 的 `⏺`）。provider 先尝试
**在 2026.10.22 测得的彩色面板布局**，再试旧的**分隔线 + 尾部提示符**格式。

对彩色面板布局，提取时会在识别出边界之前保留 ANSI 颜色信息：最近一次提交过的请求有
一个与后面空闲 composer（`→ Add a follow-up` 或 `→ Plan, search, build anything`）
不同的背景色。只返回两者之间的回答区域。请求回显、composer 的留白和紧凑的工具徽标行
都被排除；回答的缩进以及工具徽标之后的可见文字会被保留。composer 处或其下方的
`ctrl+c to stop` 提示会阻止发布一个仍在运行的回答。回答为空，或后面缺少 composer，
同样会报提取错误。

面板颜色只对测得的那个构建/主题有效。当识别不出任何已提交的面板时，提取会尝试既有的
分隔线语法：

1. 找到最后一个位于尾部 `❯` 空闲提示符之前的 `──────────────────────` 分隔线。
2. 找到它之前那个分隔线（或缓冲起点）。
3. 提取两者之间的内容，并剥掉完整的 ECMA-48 转义序列（CSI、OSC、2 字节 ESC）。

如果两种格式都提供不了可靠边界，提取会抛出错误。未知布局或主题不会被猜测：
`allow_raw_transcript_fallback` 是 `False`，所以 museloop 不会把整段原始转录当作回答
返回。这也避免了提取失败时把用户回显的请求当作回答返回。

使用 `get_output` API，它从渲染后的 `capture-pane` 历史中提取，保留 ANSI 颜色。原始的
pipe-pane 流里是重绘而不是可靠的渲染后转录，不是提取的输入。

同步的 `museloop session send` 在获取回答失败时会报告失败并以 **1** 退出，而不是悄悄
「成功」。等待期间按 Ctrl-C 仍然以 **130** 退出。

### 权限绕过

默认情况下，museloop 用下面这些标志启动 Cursor CLI，以跳过那些本来会阻塞无人值守编排
的交互式对话框：

- `--force`——自动批准每一次工具调用（Bash、文件写入等等）。
- `--approve-mcps`——预先批准通过 `--plugin-dir` 声明的 MCP server。

**不**传 `--trust`，因为 Cursor CLI v2026+ 在交互式 REPL 模式下会拒绝它，报
`Error: --trust can only be used with --print/headless mode`。Cursor 仍可能显示自己的
`Workspace Trust Required` 对话框。museloop 会报告 **WAITING_USER_ANSWER**，并且不会
自动回答那个对话框；运维方必须在终端里处理它。在启动阶段，必须在配置的
`provider_init_timeout` 到期前解决它：初始化会等待 IDLE 或 COMPLETED，超时就失败，
而不是在信任提示那里无限等待。

museloop 在 `museloop launch` 时的确认（"Do you trust all the actions in this folder?"）
授权的是这次启动及其工具批准标志。它并不取代 Cursor 单独的工作区信任决定。上面的标志
减少 handoff/assign 期间的工具/MCP 批准提示；它们并不保证不会出现交互式对话框。

## 配置

### 与智能体 profile 的集成

带智能体 profile 启动时（例如 `--agents code_supervisor`），museloop 会：

1. 从 agent store（`~/.aws/museloop/agent-store`）加载该 profile。
2. 通过在启动时传 `--model <id>` 来遵守 profile 的 `model` 字段（可以用构造参数覆盖）。
3. 对 MCP server：在 `~/.aws/museloop/tmp/<tid>-cursor-plugins/plugin.json` 下写一份合成的
   Cursor 插件清单，并通过 `--plugin-dir` 传入该目录。清单的 `mcpServers` 映射携带
   `MUSELOOP_TERMINAL_ID` 环境变量，好让 MCP 工具在 handoff/assign 操作中识别当前终端。
   还会加上 `--approve-mcps`，这样 REPL 不会卡在逐 server 的批准对话框上。
4. 在 v2026.06.15 上**不**通过 `--system-prompt` 传 profile 正文：后端会拒绝任何携带
   `--system-prompt <file>` 载荷的请求，报 `[invalid_argument] unknown option
   '--system-prompt'`，与文件内容无关（用一个 3 字符的文件也能复现）。museloop 的 role
   上下文仍会通过 `museloop-mcp-server` MCP 工具的 handoff/assign 载荷到达智能体，
   所以智能体拥有正确的能力和正确的收件箱工具；只是 role 正文没有作为系统提示词预先
   加载。保留下来的 `_write_system_prompt_file` 辅助函数已准备好，等 Cursor 发布修复后
   的客户端就能重新启用这条路径。

### 启动命令

provider 通过 `_build_cursor_command()` 构建命令。provider 优先使用无歧义的
`cursor-agent` 别名（只有 Cursor CLI 才会发布它），当只装了主命令 `agent` 时回退到
文档里的 `agent` 名字。选中 `agent` 时，provider 会跑一次 `agent --version` 探测，确认
解析到的二进制确实是 Cursor CLI（有不少无关工具也会在 `$PATH` 上装一个 `agent` 二进制）。

```
cursor-agent --force [--model <id>] [--plugin-dir <path> --approve-mcps]
```

**刻意不**传 `--print` 标志：museloop 驱动的是交互式 REPL，这样收件箱服务才能通过
MCP handoff 流式发送后续提示。打印模式是一次性 CLI 标志，在第一个回答之后就退出，
因此与多轮的 museloop 会话不兼容。

### 模型覆盖

provider 按以下优先级转发模型选择：

1. profile 的 `model` 字段（在智能体 profile 上设置时）。
2. 构造参数提供的 `model` 参数（例如来自 `museloop launch --model gpt-5`）。
3. 不传 `--model` 标志（Cursor 使用用户的默认模型）。

## 工具限制

Cursor CLI v2026 没有暴露 `--disallowedTools`（或等价）标志来做硬性工具强制，而 provider
在更早构建里用的软强制路径（在系统提示词前加 `SECURITY_PROMPT` + 允许名单）在
**v2026 上不可用**，因为 provider 不再传 `--system-prompt`（见上文「与智能体 profile 的
集成」）。在 Cursor v2026 上实现受限工具访问的推荐做法，是选一个支持原生强制机制的
provider：

- **硬强制**：优先 Claude Code、Copilot CLI、Grok Build CLI 或 OpenCode CLI，它们原生
  执行拒绝名单。Kiro CLI 不行：museloop 是用 `--trust-all-tools` 启动它的，所以在那里
  `allowedTools` 只能压掉批准提示。
- **OpenCode**：OpenCode CLI 的 frontmatter 机制让 supervisor 可以限制每个智能体的能力。
- **在 Cursor v2026 上只有建议性**：如果必须用受限工具的 `cursor_cli`，那就配置一个
  专用的免费套餐账号加工作区，并用 Cursor 自己的权限界面来划定智能体能做什么。
  museloop 的 `allowed_tools` 参数目前在 v2026 的 `cursor_cli` 上被忽略，文档也是这么
  写的。

三种强制做法见 `docs/tool-restrictions.md` 与
`skills/museloop-provider/references/lessons-learnt.md` 第 13 条。

## 端到端测试

E2E 测试套件验证完整的编排矩阵（handoff、assign、send_message、allowedTools、
supervisor 编排）在每个受支持 provider 上的表现。Cursor CLI 的 11 个核心 e2e 测试加在
`test/e2e/` 的 `TestCursorCli*` 测试类下，沿用其他 provider 使用的同一套 `_run_*_test()`
辅助函数。

### 前置条件

1. **Cursor CLI**（`agent` 或 `cursor-agent`）已安装并已认证。
2. **museloop 服务器**正在运行（`uv run museloop-server`）。
3. 为 cursor_cli provider 安装好**智能体 profile**（`examples/assign/` 里随附的那些
   profile 与 provider 无关；你可以在安装时把它们 pin 到 `cursor_cli`，也可以用 frontmatter
   `provider: cursor_cli`）：

   ```bash
   museloop install examples/assign/data_analyst.md --provider cursor_cli
   museloop install examples/assign/report_generator.md --provider cursor_cli
   museloop install developer --provider cursor_cli  # 用于 handoff / send_message 测试
   ```

4. **tmux** 在 `$PATH` 上可用。

### 运行 Cursor CLI 的 E2E 测试

pytest 默认的 `addopts` 会排除 `e2e` 标记，所以需要 `-o "addopts="` 覆盖才能启用：

```bash
# Start museloop server
uv run museloop-server

# All Cursor CLI e2e tests
uv run pytest -m e2e test/e2e/ -v -k cursor_cli -o "addopts="

# Individual flow files
uv run pytest -m e2e test/e2e/test_handoff.py -v -k cursor_cli -o "addopts="
uv run pytest -m e2e test/e2e/test_assign.py -v -k cursor_cli -o "addopts="
uv run pytest -m e2e test/e2e/test_send_message.py -v -k cursor_cli -o "addopts="
uv run pytest -m e2e test/e2e/test_allowed_tools.py -v -k cursor_cli -o "addopts="
uv run pytest -m e2e test/e2e/test_supervisor_orchestration.py -v -k cursor_cli -o "addopts="
```

### 11 个核心 E2E 测试

| # | 测试类 | 验证什么 |
|---|------------|-------------------|
| 1 | `TestCursorCliHandoff::test_handoff_simple_function` | worker 创建一个 Python 函数，返回可提取的输出 |
| 2 | `TestCursorCliHandoff::test_handoff_second_task` | 同一个终端处理第二个任务且没有状态泄漏 |
| 3 | `TestCursorCliAssign::test_assign_data_analyst` | `data_analyst` profile 对一个数据集产出统计分析 |
| 4 | `TestCursorCliAssign::test_assign_report_generator` | `report_generator` profile 创建一份结构化报告模板 |
| 5 | `TestCursorCliAssign::test_assign_with_callback` | worker 完成 → 收件箱回调 → supervisor 收到结果 |
| 6 | `TestCursorCliSendMessage::test_send_message_to_inbox` | 一个终端向另一个终端的收件箱发消息；投递已验证 |
| 7 | `TestCursorCliAllowedTools::test_restricted_supervisor_cannot_bash` | **标记为 `xfail`**——Cursor CLI 缺少原生的 `--disallowedTools` 标志；通过 `SECURITY_PROMPT` 的软强制只是建议性的。追踪见上文「工具限制」。 |
| 8 | `TestCursorCliAllowedTools::test_unrestricted_developer_can_bash` | 带 `--yolo`（allowedTools=`["*"]`）的 developer 可以执行 bash |
| 9 | `TestCursorCliAllowedTools::test_allowed_tools_stored_in_metadata` | `allowedTools` 被持久化，并由 `GET /terminals/{id}` 返回 |
| 10 | `TestCursorCliSupervisorOrchestration::test_supervisor_handoff` | supervisor 智能体自主调用 `handoff()` MCP 工具，把任务委派给 `report_generator` |
| 11 | `TestCursorCliSupervisorOrchestration::test_supervisor_assign_three_analysts` | **`examples/assign/` 的权威冒烟测试。** supervisor 并行 assign 3 个数据分析师、顺序 handoff 给报告生成器、收到全部 3 个收件箱回调，并在不亲自做分析工作的情况下完成报告。supervisor 绝不能自己把活干完——测试断言最终输出引用了被委派的结果。 |

### 手工 `examples/assign/` 冒烟测试

想在 pytest 框架之外做一次快速交互式验证：

```bash
museloop install examples/assign/analysis_supervisor.md --provider cursor_cli
museloop install examples/assign/data_analyst.md --provider cursor_cli
museloop install examples/assign/report_generator.md --provider cursor_cli

museloop launch --agents analysis_supervisor --provider cursor_cli
```

然后在 supervisor 终端里粘贴 `examples/assign/README.md` 里的示例任务（3 个数据集，计算
均值/中位数/标准差，生成一份报告）。supervisor 应当：

1. 用 `assign()` 并行派发 3 个数据分析师
2. 用 `handoff()` 从报告生成器那里拿到一份报告模板
3. 结束本轮（不要 sleep/echo 循环——它们会阻塞收件箱投递）
4. 收到全部 3 个收件箱回调，把模板与结果合成最终报告

如果 supervisor 自己把分析工作干完了，那么逐目录锁或状态检测坏了——见
`skills/museloop-provider/references/lessons-learnt.md` 第 19 条（逐目录锁）与第 16 条
（备用屏检测）。

## 排障

### 常见问题

1. **信任对话框卡住**
   - 在 v2026+ 上 provider **不**带 `--trust` 启动（Cursor 在交互式 REPL 模式下拒绝该
     标志）。museloop 的启动确认不会关掉 Cursor 自己的工作区信任对话框。
   - 如果完整的 `Workspace Trust Required` 对话框出现，终端会报告
     **WAITING_USER_ANSWER**。attach 到它的 tmux 会话，在那里做出信任决定；museloop
     不会自动接受。启动阶段的对话框必须在 `provider_init_timeout` 内解决，否则初始化
     失败。
   - 最新一条可识别的 `Cursor Agent` 版本横幅**之上**那个已解决的启动对话框会被状态
     检测忽略；横幅**之后**的当前对话框仍然会阻塞。

2. **MCP 批准对话框卡住**
   - 当 profile 声明了 `mcpServers` 时，provider 会带 `--approve-mcps` 启动，并把 MCP
     server 写进一份 `--plugin-dir` 清单。
   - 如果 MCP server 仍在弹提示，检查 `~/.aws/museloop/tmp/<tid>-cursor-plugins/` 下
     合成的 `plugin.json`。

3. **认证问题**
   ```bash
   agent login
   # 或者设置 CURSOR_API_KEY 环境变量
   ```

4. **状态卡在 UNKNOWN**
   - attach 到 tmux 会话（`tmux attach -t <session-name>`）查看终端输出。
   - 先确认 Cursor CLI 在普通终端里能正常启动：`agent --print "hello"`。
   - 对 v2026+，检测器预期 TUI 已渲染（你应当看到 `→ Add a follow-up` 占位符，或带
     `Composer 2.5 Fast` / `Run Everything` 的状态栏）。旧的文本模式构建通过 `❯` 提示符
     + `─────` 分隔线分类。

5. **`$PATH` 上找不到 `agent`**
   - provider 不会用绝对路径给命令加前缀——把二进制装到你的 shell 能找到的地方。
   - 两个名字都装了时 provider 优先用 `cursor-agent`；只有在缺少旧别名时才用 `agent`，
     即便如此也会探测版本横幅以确认解析到的二进制是 Cursor CLI。
   - 在 Linux 上推荐的安装方式是 `curl https://cursor.com/install -fsS | bash`。

6. **Cursor 后端报 `[invalid_argument] unknown option '--system-prompt'`**
   - 这是已确认的 v2026.06.15 后端 bug。provider 刻意省略 `--system-prompt` 以避开它。
     如果你看到这个错误，很可能是智能体由别的工具启动的（例如直接 `agent --print`）。
     调查见 issue #299。

7. **E2E 测试以 "Cursor CLI (agent / cursor-agent) not installed" 跳过**
   - 安装 Cursor CLI，并确保 `agent`（或旧的 `cursor-agent`）二进制在 `$PATH` 上。
   - `require_cursor` fixture 在二进制缺失时会自动跳过；不是失败，只是没有覆盖。

## 参考

- [Cursor CLI 概览](https://cursor.com/docs/cli/overview)
- [Cursor CLI 参数](https://cursor.com/docs/cli/reference/parameters)
- [Issue #264：把 Cursor CLI 作为 provider 支持](https://github.com/musey168/museloop/issues/264)

### Agent 插件的 MCP 工作目录

它的 MCP 配置格式没有工作目录键（已对照厂商自己的 MCP 文档核实，2026-09-16），所以
museloop 通过 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"'` 启动 server 来携带 agent
插件声明的 `cwd`。`exec` 替换掉 shell，环境变量照常传递，参数边界也得以保留，因为每个
参数仍是独立的 argv 元素。在没有 `/bin/sh` 的主机上，这样的 server 会被以
`mcp.cwd_unsupported` 跳过，而不是在错误的目录里启动。
完整的逐 provider 表格见[智能体插件](agent-plugins.md)。
