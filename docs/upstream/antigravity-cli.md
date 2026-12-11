# Antigravity CLI provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

## 概述

Antigravity CLI provider 使 museloop 能够与 [Antigravity CLI](https://antigravity.google)（`agy`）配合工作，后者是 Google 的终端原生 AI 编程 agent，也是在 Google 为 `gemini` 二进制停用免费的 Gemini Code Assist “Login with Google” 路径（2026-06-18）之后 Gemini CLI 的继任者。`agy` 作为一个交互式全屏 TUI 运行，在 tmux 中保留滚动历史。

## 前置条件

- **Antigravity CLI**：通过 `curl -fsSL https://antigravity.google/cli/install.sh | bash` 安装
- **身份验证**：运行一次 `agy` 并完成 Google 登录 + 一次性引导（配色方案 + 条款/数据使用）。provider 期望一个完全完成引导的 CLI，这样在 museloop 启动的会话中不会出现任何设置界面。
- **tmux 3.2+**

验证安装：

```bash
agy --version
agy models   # confirms auth + lists model strings
```

## 后端支持

该 provider 目前需要 **tmux** 后端（`museloop-server --terminal tmux`，即默认）。它启用了基于屏幕的状态检测（`supports_screen_detection = True`），由 tmux 提供的 FIFO / pyte 管线驱动。

**herdr** 后端**尚不支持**：对于它没有原生状态集成的 provider，herdr 使用事件 inbox 并跳过 FIFO 管线，因此 `agy` 的状态永远无法被观测到，终端会超时。面向非原生 provider 的通用 herdr FIFO 支持被列为后续工作；在那之前，请在 tmux 后端上运行 antigravity_cli。

## 快速开始

```bash
# Launch with museloop
museloop launch --agents reviewer_gemini --provider antigravity_cli
```

在 agent profile 中设置模型（`model:` 字段）。模型名称是 `agy models` 打印的人类可读字符串，例如 `"Gemini 3.1 Pro (High)"`、`"Gemini 3.5 Flash (High)"`、`"Claude Sonnet 4.6 (Thinking)"`。

## 启动命令

```
agy --dangerously-skip-permissions [--model "<model>"] [-i "<system prompt>"]
```

- `--dangerously-skip-permissions` 会自动批准工具调用，使编排（handoff / assign）流程不会因逐工具审批提示而阻塞。
- `--model` 选择模型（profile 的 `model:` 优先于构造函数覆盖）。
- `-i`（`--prompt-interactive`）把 agent profile 的系统提示（+ 技能目录，+ 当工具受限时的安全提示）作为第一条消息注入，并带有一个明确的“确认你的角色并等待”防护，使 agent 在启动时采用其角色而不进行探索。

## 状态检测

该 provider 从 tmux 输出缓冲区（锚定于页脚、渲染稳定）对 `agy` 状态进行分类：

| 状态 | 模式 | 描述 |
|--------|---------|-------------|
| **PROCESSING** | 页脚 `esc to cancel`（或一行盲文 spinner，例如 `⣽ Working...`） | 响应流式输出中或工具执行中 |
| **IDLE** | 页脚 `? for shortcuts`，尚未投递任何一轮 | 可接受首次输入 |
| **COMPLETED** | 页脚 `? for shortcuts`，已投递 ≥1 轮 | 一轮已结束 |
| **WAITING_USER_ANSWER** | 审批 / 选择器提示（`[y/n]`、`↑/↓ navigate` 等） | 因等待用户输入而阻塞 |
| **ERROR** | `Error:`、`panic:`、`Traceback` 模式 | 检测到错误 |

IDLE 和 COMPLETED 的 TUI 页脚完全相同，因此两者通过一个内部轮次计数器（`mark_input_received`）来区分，正如 Cursor CLI provider 所做的那样。这样在初始化之后便能保留“在投递任务前先等待 IDLE”的约定。

当 `MUSELOOP_PYTE_STATUS` 开启（默认）时，这些模式针对 pyte 渲染后的屏幕运行，而非原始流。`agy` 会在原地重绘其页脚，因此原始流在一轮结束后会保留一个过时的 `esc to cancel`；只有渲染后的屏幕才显示哪个页脚是活的。`agy` 1.5.0 用一个滚动区域来定位该页脚，并用 `CSI ; r` 重置它。museloop 的 pyte 屏幕把该重置视为全屏重置，正如 xterm 和 tmux 那样；单靠 pyte 0.8.2 会保留旧的区域，导致就绪页脚被画高四行，并在 `processing` 或 `waiting_user_answer` 处卡住初始化。`agy` 还会在换行后（在 1.5.0 和 1.5.8 的录像中可见）用 HPA（`CSI n` 后跟一个反引号）把光标移到某一列。pyte 0.8.2 把 HPA 绑定到错误的终止字节，因此原生合成器会忽略这些移动，文本换行，合成结果向下偏离真实 pane 若干行；就绪页脚随后落在与 `agy` 重绘的不同的行上，而过时的 `esc to cancel` 行只在合成结果中残留在其下方，于是空闲位置被读作 `processing`。museloop 的合成器把 HPA 映射为移到某一列的光标移动，正如 tmux 那样。

### TUI 结构

```
─────────────────────────────   (full-width U+2500 rule)
> <user question>
  <assistant response>            (2-space indented)
─────────────────────────────   (input box top rule)
>                                 (idle input prompt)
─────────────────────────────   (input box bottom rule)
? for shortcuts            <model>
```

响应提取返回最后一行回显的 `> <query>` 与下一个全宽分隔符之间的文本，并过滤掉 TUI 外壳元素：横幅、分隔符、页脚、提示、spinner、工具调用行（`●  …`），以及折叠思考头部（`▸ Thought for …`）连同紧随其后的那一行自动生成的标题。

## MCP Servers

`agy` 从 `~/.gemini/config/mcp_config.json`（顶层 `mcpServers` 键）读取 MCP servers。没有针对单次调用的 MCP 配置标志，自定义 agent 的 `mcpServers` 也不是可行的替代方案，而为每个 worker 单独设置 `HOME` 则需要各自登录，因此每个 museloop worker 共享那一个文件——并且每个 `agy` 进程都会启动其中列出的**每一个** server。

因此 provider 写入的条目不携带终端身份：

- `museloop-mcp-server` 从 `agy` 进程自身获取 `MUSELOOP_TERMINAL_ID`。后端在终端的 pane 环境里设置它，而 `agy` 把它的环境传给其 stdio MCP servers（某个条目的 `env` 会合并叠加在其上）。每个 worker 的 `agy` 运行该 server 自己的副本，每个副本报告自己的终端。profile 的 server `env` 中的 `MUSELOOP_TERMINAL_ID` 会被丢弃并给出警告。
- 声明相同 server 配置的 worker 共享一个条目，键为 `<server>-<8-hex digest of its config>`。同名 server 的不同配置会获得自己的键。该键在终端与重启之间保持不变，因此 `agy` 展示给模型的工具名也保持不变。
- 每个条目在 `museloopTerminalIds` 下列出使用它的终端。`cleanup()` 移除它自己的终端，条目在最后一个用户移除后也一并移除。注册还会释放不再存活的终端。你添加到条目中的字段（`disabled`、`disabledTools` 等）会被保留，你自己的条目绝不会被改动。

在 #940 之前，provider 为每个终端写入一个条目（`<server>-<terminal_id>`），并把 `MUSELOOP_TERMINAL_ID` 钉在其 `env` 中。当一个 worker 在另一个 worker 存活期间启动时，它也会启动那个 worker 的条目，因此它的 `send_message`、`handoff` 和 `assign` 调用可能以另一个终端的 id 到达 supervisor。注册会移除那种旧形态的条目。已经在运行的 `agy` 会保留它启动的 servers，因为 `agy` 在启动时读取该文件。

### Agent-plugin MCP 工作目录

其 MCP 配置格式记录了一个工作目录键，因此 museloop 把 agent plugin 声明的 `cwd` 直接写入那里。
参见 [Agent Plugins](agent-plugins.md) 了解各 provider 的完整对照表。

## 工具限制

`agy` 属于 `SOFT_ENFORCEMENT_PROVIDERS`：工具限制是建议性的。当某个 profile 不被允许使用所有工具时（例如只读 reviewer），安全提示会被追加到注入的系统提示中。没有原生硬性阻止标志。

## 退出

`agy` 通过 `/quit` 斜杠命令退出（也可连按两次 Ctrl-D）。
