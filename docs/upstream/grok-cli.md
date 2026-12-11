# Grok Build CLI provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 概览

`grok_cli` provider 把官方 [xAI Grok Build CLI](https://docs.x.ai/build) 作为一个长驻的、
支持多轮对话的智能体运行在 tmux 窗口中。本 provider 不支持社区的 Grok 命令行客户端，
也不支持直接调用 xAI API 的封装。

museloop 会以内联渲染方式启动 Grok 的交互式 TUI，把选定的智能体 profile 与 museloop
skill 目录以规则的形式加入，并通过 MCP 暴露 museloop 的编排工具。Grok 自带的 subagent
系统会被禁用，因此在 museloop 会话中，`assign` 与 `handoff` 是仅有的智能体委派途径。

该集成在 Grok Build `1.0.0` 与 `grok-4.5` 模型上开发并测试。更新版本的 Grok 可能会
更改 TUI 标记或原生工具名；遇到状态判定或响应提取回归时，请附带 `grok --version`
的输出一起上报。

## 前置条件

- tmux 3.3 或更高版本
- `PATH` 上有官方 `grok` 可执行文件
- 已认证的 Grok 账号，或一个 xAI API key

用 xAI 的安装脚本安装 CLI：

```bash
curl -fsSL https://x.ai/cli/install.sh | bash
grok --version
```

通过 museloop 启动之前，先在普通终端里认证一次：

```bash
grok login
grok models
```

如果是没有浏览器的远程机器，使用 `grok login --device-auth`。Grok 也接受来自
`XAI_API_KEY` 的 API key：

```bash
export XAI_API_KEY="xai-..."
grok models
```

不要把 API key 写进智能体 profile，也不要把它提交到仓库里。

## 快速开始

启动 `museloop-server`，然后为 Grok 安装并拉起一个 profile：

```bash
museloop install developer --provider grok_cli
museloop launch --agents developer --provider grok_cli
```

profile 指令使用普通 Markdown 格式。正文会通过 `--rules` 与运行时的 museloop skill
目录一起追加到 Grok 的原生系统提示之后。这样既保留了 Grok 的编程助手行为，又落实
了 profile 的角色与协议。文本写入终端私有 `GROK_HOME` 下的 `rules.md`，启动命令用
`"$(cat…)"` 引用它，因此再长的 profile 或 skill 目录也不会拉长输入到窗格里的那行
命令（tty 会截断超过 4096 字节的行），而权限标志始终位于该行最前面。

在 profile 的 frontmatter 中设置默认模型：

```yaml
---
name: grok_developer
description: Developer backed by Grok Build
provider: grok_cli
model: grok-4.5
role: developer
---

Implement the requested change and verify it.
```

启动时显式覆盖的参数优先：

```bash
museloop launch --agents grok_developer --provider grok_cli --model grok-4.5
```

用 `grok models` 查看当前认证账号可用的模型 ID。

## 运行时行为

命令形态如下：

```text
env GROK_SUBAGENTS=0 GROK_WORKFLOWS=0 GROK_GOAL=0 \
  grok --no-alt-screen --no-subagents \
  [--model MODEL] \
  [--permission-mode dontAsk --allow RULE ... --deny RULE ... | --always-approve] \
  [--rules "$(cat GROK_HOME/rules.md)"]
```

- `--no-alt-screen` 让渲染出的对话对 museloop 保持可观测。
- 使用 `allowedTools: ["*"]` 时，`--always-approve` 让不受限的会话保持无人值守。对于
  受限 profile，museloop 改用 Grok 默认拒绝的 `--permission-mode dontAsk`，显式授予
  映射后的原生工具与已知 MCP 服务器，并追加原生 `--deny` 规则作为纵深防御。
- 在某些权限模式下，Grok 可能仍保留内建的只读行为。这是 museloop `allowedTools` 词汇
  之外的 provider 限制：显式为空的 museloop 白名单会发出 `--deny *`，而受限 profile 则
  只显式授予下表列出的原生/MCP 家族。Grok CLI 升级后需重新核对这一行为。
- `--no-subagents`、`GROK_SUBAGENTS=0`、`GROK_WORKFLOWS=0` 与 `GROK_GOAL=0` 防止
  Grok 原生的 worker、工作流和 `/goal` 绕过 museloop 的角色、权限、回调或终端统计。
  这套组合已在 Grok Build 1.0.0 上验证；升级 Grok 后需重新核对，因为这些控制项并非
  全都能在 `grok --help` 中看到。
- 单个回车即可提交带方括号粘贴的输入。`/quit` 退出会话。
- 用量上限选择框（画在选择框内部的 `You hit your weekly limit.`，带 `Upgrade tier` /
  `Buy more credits` / `Try Again` 选项以及 `Tab:next answer` 页脚）会被判定为 ERROR，
  而不是让终端停留在触发上限那一轮的陈旧 PROCESSING 标记上。随后一个处于等待中的
  `handoff` 会在选择框一出现就失败，并给出通用的「worker errored」/终端 ERROR 消息；
  选择框自身的文本不会传给调用方。其他同形状的选择框（`Tab:next answer`、
  `Enter:submit`）读作 WAITING_USER_ANSWER。两种判定都要求该选择框是屏幕上最新的
  内容：状态是从只追加的原始缓冲区读取的，因此若选择框被后续帧擦除，或转录文本引用
  了一个选择框，就会输给更新的处理帧，该轮次会继续被视为在运行。
- 陈旧的原始 FIFO `Waiting for response…` 标记可能比它所属的轮次活得更久（#813）。对
  卡在 PROCESSING 的安静终端，museloop 会重新检查渲染后的窗格，只有在两次读取结果
  一致、且 PROCESSING 是在最后一次派发之后由 provider 证据重新确立时，才认可就绪判定。
  一次完整的重新投递（针对被丢弃的粘贴）算作同一逻辑轮次的另一次投递尝试，而不是
  新轮次，因此一次确实成功的重发，即便它是 museloop 发出的第二次粘贴，仍可正常完成。
  Grok Build 1.0.41 可能会在完成标记旁绘制右边缘滚动条，并横跨空白行。渲染层恢复
  只在输入框宽度与重复空白行一致时才移除该滚动条及其单元格内边距；响应提取使用显示
  单元格宽度，以保留 Unicode 文本。当逐单元格重绘漏掉查询标记时，被派发文本的精确
  回显加上繁忙界面元素可以确立当前查询。已完成的窗格仍须显示同一条可区分的查询；
  时钟后缀不能确立新查询或新轮次。
- 完成归属需要可独立归因的当前轮次信号；繁忙帧不算。只有在其查询不同于前一查询、
  且与可归因的当前处理证据匹配时，派发重置之后的完成才归属到当前轮次。在同一缓冲区
  代内，流位置前进可以确立更晚的完成。Grok 可能在一次 FIFO 突发中同时发出繁忙帧与
  完成帧，因此既不能要求必须有繁忙帧——但繁忙帧也不能替代归属判定。被丢弃的粘贴
  若在派发边界之后重放了旧的繁忙帧与旧的完成帧，产生的字节与一次真正逐字节相同的
  重复完全一致，而滚动的流坐标空间会在该重置处重新开始，因此无论是代的变化还是
  spinner 都无法证明是哪一轮绘制的它们。
- 完成指纹忽略空白，因此原始的光标定位输出与渲染后的窗格（包括缩进与换行变化）会
  识别为同一次完成。仅有空白变化不能证明另有一轮运行。
- 该规则的安全取舍是明确的：即便答案或耗时发生变化，被派发边界重置隔开的重复查询
  仍保持 PROCESSING。原始流保留了渲染窗格会抹掉的瞬时繁忙界面元素，因此指纹变化也
  不能证明出现了新轮次。与前缀相关的查询片段同样有歧义：更短的可见行可能是软换行
  后的前一条查询。这类查询，以及没有可归因处理证据的未匹配查询，都保持 PROCESSING。
  museloop 在这里宁可「失败即关闭」，交由丢弃粘贴的重新投递与超时路径去裁决，
  绝不报告一个可能根本没运行过的轮次。第一轮不受此限（它没有前驱），它本身就是
  #813 的恢复场景；一次只把旧屏幕带回来却没有新代的重放，仍读作 PROCESSING。

### 原生工作流显式启用

museloop 管理的终端默认禁用 Grok 原生的 worker，即使使用 `allowedTools: ["*"]` 也是如此。
工具权限并不等于同意绕过 museloop 的编排统计。若要刻意让某个 Grok profile 使用原生
subagent、工作流与 `/goal`，请设置带类型的 profile 字段：

```yaml
---
name: grok_experimental
provider: grok_cli
grokNativeWorkflows: true
---
```

开启该选项后，museloop 会以 `GROK_SUBAGENTS=1`、`GROK_WORKFLOWS=1`、`GROK_GOAL=1`
启动 Grok，并省略 `--no-subagents`。museloop 的 MCP 工具对顶层 Grok 会话仍然可用，
但任何 Grok 原生的 worker 都不在 museloop 的 profile 选择、回调路由与终端统计范围之内。
在需要那些 museloop 管控的地方，不要启用此设置。

Grok 工作期间，空的 `❯` 输入框可能仍然可见。因此 museloop 把当前的
`Waiting for response…` 与 `Esc:cancel` 标记置于更高优先级。已经稳定下来的轮次有
`Worked for ...` 边界，museloop 也用它来在多轮会话中只提取最新的响应。

## MCP 隔离

museloop 为每个终端创建一个私有的 Grok home，并以 `GROK_HOME` 指向它来启动 Grok。
终端根目录权限为 `0700`；museloop 以原子方式写入生成的配置，权限 `0600`。它不运行
`grok mcp add`，也不修改用户的 `~/.grok/config.toml`。

这份隔离配置包含 profile 的 MCP 服务器，以及已安装的[智能体插件](agent-plugins.md)
所声明的任何服务器——在启动时合并，并且每次创建终端都重新计算而不落盘，因此路径不会
过期。Grok 把可流式 HTTP 传输命名为 `http`，因此 museloop 把 `streamable-http` 服务器
写成 `type = "http"`；`sse` 保持为 `sse`。museloop 会把终端专属的
`MUSELOOP_TERMINAL_ID` 注入到 stdio MCP 服务器的环境中，好让 `museloop-mcp-server`
正确路由 `assign`、`handoff` 与 `send_message`。
已有的登录状态会被复用，但凭据内容不会被复制到 museloop 日志或仓库中。终端清理
时，生成的状态会被移除。

新建的隔离 home 可能显示 Grok 的 `Help improve Grok` 遥测选择。该横幅不阻塞任何操作，
museloop 的状态与响应提取逻辑会忽略它。

museloop 绝不会自动接受 Grok 的目录信任界面。接受它会在终端用户的权限下启用项目
本地的 MCP、LSP 与 hook 配置；选择「否」则会退出 Grok。若检测到该界面，museloop 会
以一个可操作的错误终止启动。在启动 museloop 终端之前，请先审查并移除 `.mcp.json`
或 `.grok/` 这类项目本地配置；或者在你确实想信任它时，单独使用 Grok。

### 智能体插件的 MCP 工作目录

它的 MCP 配置格式没有工作目录键（已对照厂商自己的 MCP 文档核实，2026-09-16），因此
museloop 通过 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"'` 启动服务器，以携带智能体
插件声明的 `cwd`。`exec` 会替换掉 shell，环境变量照常传递，参数边界也得以保留，因为
每个参数仍是独立的 argv 元素。在没有 `/bin/sh` 的主机上，这类服务器会以
`mcp.cwd_unsupported` 跳过，而不是在错误目录里启动。完整各 provider 对照表见
[Agent 插件](agent-plugins.md)。

## 工具限制

Grok 是强制执行的 provider。museloop 把缺失的能力翻译成原生的 Grok 拒绝规则：

| museloop 能力 | 缺失时被拒绝的 Grok 工具 |
|---|---|
| `execute_bash` | `Bash` |
| `fs_read` | `Read`, `NotebookRead` |
| `fs_write` | `Edit`, `Write`, `NotebookEdit` |
| `fs_list` | `Grep`, `Glob` |
| `web_fetch` | `WebFetch`, `WebSearch`，并禁用网页搜索 |

`allowedTools: ["*"]` 不会新增任何限制性拒绝规则。它也不会启用 Grok 原生委派：除非
profile 显式设置 `grokNativeWorkflows: true`，museloop 始终禁用 subagent、工作流与
`/goal`，因此默认情况下 `assign` 与 `handoff` 仍是可追责的编排机制。对于受限角色，
museloop 使用 `--permission-mode dontAsk`，并为映射后的原生工具与已配置的 MCP 服务器
名发出显式的 `--allow` 规则；同时保留显式的原生拒绝规则作为纵深防御。任意 `@server`
字符串绝不会变成 Grok MCP 权限模式：服务器名必须是字面量且对 Grok 安全的标识符，
并且要么是 `museloop-mcp-server`，要么在该 profile 的 `mcpServers` 块中配置过。

在受限 profile 中，`@museloop-mcp-server` 会把 Grok 已配置的 museloop MCP 服务器
作为一条「全有或全无」的服务器级规则授予。museloop 尚无法表达针对单个 MCP 工具
（例如在没有 `assign` 的情况下单独限制 `send_message`）的规则，参见
[工具限制](tool-restrictions.md)。

## assign 与 handoff 示例

运行完整编排示例之前，先为本 provider 安装全部 profile：

```bash
museloop install examples/assign/data_analyst.md --provider grok_cli
museloop install examples/assign/report_generator.md --provider grok_cli
museloop install examples/assign/analysis_supervisor.md --provider grok_cli
museloop launch --agents analysis_supervisor --provider grok_cli --auto-approve
```

`--auto-approve` 只跳过 museloop 的启动确认，仍保留基于角色的工具限制。验证主管的
安全性时不要改用 `--yolo`。

## 已知限制

- 本 provider 面向 Grok Build 的交互式 TUI，目前要求使用 tmux 后端。无头 `-p` 与 ACP
  模式都不是 museloop 的传输方式。
- TUI 解析是针对 Grok Build 1.0.0 校准的；用量上限选择框的样本采自 1.0.13。未来的
  布局变化可能需要更新状态与提取样本。
- museloop 复用已有的 Grok 认证。请先完成交互式登录；museloop 不会驱动账号或
  设备码登录界面。
- 不支持逐工具的 MCP 管控。`@museloop-mcp-server` 无法有选择地隐藏 `assign`、
  `handoff` 或 `send_message`。
- 在私有 `0700` home 中由 Grok 创建的非机密文件可以使用各自的权限模式；`0600`
  保证只适用于 museloop 自己生成的配置文件。

## 故障排查

### 登录或模型错误

在 museloop 之外运行 `grok login` 与 `grok models`。在无头主机上，使用
`grok login --device-auth` 或设置 `XAI_API_KEY`。如果某个 profile 选中了不可用的
模型，请换成 `grok models` 打印出来的 ID。

### MCP 工具缺失或超时

确认 `museloop-mcp-server` 与 `museloop-server` 安装在同一环境中。检查 Grok 终端有
没有 MCP 启动错误，然后重建终端，让 museloop 重新生成隔离配置与终端 ID。

### 终端一直处于处理中

接入 tmux 会话，检查 Grok 是否仍显示 `Waiting for response…` 或 `Esc:cancel`。如果
Grok 明显已经结束但 museloop 没有报告完成，请在缺陷报告里附上脱敏后的窗格抓取内容
与 `grok --version`。

### 出现权限或遥测提示

遥测横幅不阻塞操作。真正的权限选择框应当报告为等待用户输入；请在 tmux 里作答。
受限的工具调用应被自动拒绝，而不是弹出提示。

### 渲染错乱

使用 tmux 3.3 或更高版本，以及常规的彩色终端，例如 `TERM=xterm-256color` 或
`TERM=tmux-256color`。确认 `grok --no-alt-screen` 在独立的 tmux 窗格中能正常工作。

## 验证

```bash
# Provider unit tests
uv run pytest test/providers/test_grok_cli_unit.py -v -o "addopts="

# All Grok lifecycle, permissions, skills, and orchestration e2e tests
uv run pytest -m e2e test/e2e/ -k Grok -v -o "addopts="

# Maintainer-required three-analyst workflow
uv run pytest -m e2e \
  test/e2e/test_supervisor_orchestration.py \
  -k GrokCliSupervisorOrchestration -v -o "addopts="
```
