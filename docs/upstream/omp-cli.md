# Oh My Pi provider

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 通过公开的 provider 名称 `omp` 支持 [Oh My Pi (OMP)](https://github.com/can1357/oh-my-pi)。
该集成会启动用户平常使用的交互式 OMP，然后只追加 museloop 的角色上下文与 profile MCP 服务器。

## 前置条件

- `PATH` 上有 OMP 17.2.10 或 18.x（`omp --version`）；18.x 已在 18.20.0 与 18.20.2 上验证
- 已认证的 OMP 模型账号；通过 museloop 启动之前，先直接运行 `omp` 并走完它平常的
  认证流程
- tmux，museloop 的终端后端需要它

museloop 不会安装 OMP，也不会修改它的认证、审批模式、工具策略、模型目录、规则、
skills 或项目配置。

## 快速开始

```bash
museloop install developer --provider omp
uv run museloop-server
museloop launch --agents developer --provider omp
```

`--auto-approve` 只会跳过 museloop 的工作区确认，不会改变 OMP 的审批策略。
可以为单次启动指定模型：

```bash
museloop launch --agents developer --provider omp --model openai/gpt-5.6
```

显式的 `--model` 值优先于 profile 的 `model`；否则使用 profile 的值。两者都没有时，
由 OMP 按其平常的原生配置自行选择。

## 保留原生配置

启动命令有意省略了那些会替换或收窄原生行为的 OMP 标志：`--profile`、`--tools`、
`--no-tools`、`--no-skills`、`--no-rules`、`--no-extensions`、`--auto-approve`
以及 `--approval-mode`。

它只追加一个 `--config $MUSELOOP_HOME_DIR/tmp/omp/<terminal-id>/museloop-input.yml`
覆盖层（权限 `0600`）。OMP 在全局设置与项目设置之后才读取 `--config`，因此它们仍然
生效；该覆盖层只设置 `paste.largeMenuThreshold: 0`。从 OMP 18.3.1 起，粘贴 100 行
或更多内容本会弹出「Pasted N lines」菜单，而 museloop 为提交任务而发送的回车会选中
菜单第一项，让任务留在输入框里。改用覆盖层后，大段粘贴仍会折叠成附件标签并正常提交。

OMP 继续照常发现它的项目级与用户级配置，包括 `.omp/` 与 `~/.omp/agent/` 根目录。
museloop 在 `$MUSELOOP_HOME_DIR/tmp/omp/<terminal-id>/context.md` 下写入每终端一份的
上下文文件（权限 `0600`），并通过 `--append-system-prompt` 传入；它从不使用
`--system-prompt`。因此 OMP 的默认工作流、原生工具、规则与 skills 都得以保留。

## MCP 服务器与终端标识

若已安装的 museloop profile 中带有 `mcpServers`，museloop 会在同一个每终端目录下创建
一个私有扩展根目录：

- `index.js` 包含精简的 OMP 扩展入口点。
- `.mcp.json` 只包含该 profile 的 MCP 服务器。
- OMP 收到 `--extension <directory>`。

OMP 的扩展包发现机制会以优先级 90 加载同级的 `.mcp.json`；正常的用户级/项目级 OMP
配置仍是优先级 100。因此原生定义保持生效，并在同名冲突时胜出。museloop 不写入工作
树，也不写入 `~/.omp`。

对于 stdio MCP 服务器，museloop 会解析运行时命令，并且仅在该服务器没有自行设置时才
添加 `MUSELOOP_TERMINAL_ID`。HTTP/SSE 条目原样保留。所有生成的目录权限为 `0700`，
生成的文件权限为 `0600`，终端清理只删除它自己那个目录。

已安装的[智能体插件](agent-plugins.md)所声明的 MCP 服务器，会在启动时与 profile 自身
的服务器一起合并进这份 `.mcp.json`；每次创建终端都重新计算而不落盘，因此路径不会过期。
profile 已声明的服务器优先；三种传输方式都会保留。

### 智能体插件的 MCP 工作目录

它的 MCP 配置格式没有工作目录键（已对照厂商自己的 MCP 文档核实，2026-09-16），因此
museloop 通过 `/bin/sh -c 'cd -- "$1" && shift && exec "$@"'` 启动服务器，以携带智能体
插件声明的 `cwd`。`exec` 会替换掉 shell，环境变量照常传递，参数边界也得以保留，因为
每个参数仍是独立的 argv 元素。在没有 `/bin/sh` 的主机上，这类服务器会以
`mcp.cwd_unsupported` 跳过，而不是在错误目录里启动。完整的各 provider 对照表见
[Agent Plugins](agent-plugins.md)。

## 工具限制与审批

OMP 的 `--tools` 只能过滤内置工具，无法完全限制被发现的自定义工具、扩展工具或 MCP
工具。因此对 `omp` 而言，museloop 的限制是**建议性的**，而非强制执行。受限的 profile
会收到 museloop 的安全提示与确切的 museloop 工具清单，而 OMP 自身配置的工具集合、
`tools.approvalMode` 以及逐工具策略仍然是权威的。

OMP 的 `Allow tool: <name>` 对话框会呈现为 `WAITING_USER_ANSWER`。该对话框处于活动
状态期间，museloop 会暂停编排式收件箱投递。请在 OMP 终端中用其平常的同意/拒绝控件
作答。

## 状态与输出

在 OMP 18.x 上，museloop 会先读取 OSC 7501 Program Status 上报
（`ESC ] 7501 ; state=…ST`）。当 stdout 是 TTY 时，OMP 每次状态变化都会写一条，因此
这些上报能到达 tmux 管道。museloop 在去除转义序列之前，从每个原始输出块中读取它们，
并保留跨多次读取被拆分的序列。最新一条上报的效力高于下面的屏幕标记，但被绘制出来的
`Allow tool:` 对话框仍然读作 `WAITING_USER_ANSWER`：

| OSC 7501 `state` | museloop 状态 |
| --- | --- |
| `working` | `PROCESSING` |
| `blocked` | `WAITING_USER_ANSWER` |
| `idle` / `done` | `IDLE` / `COMPLETED` |
| `error` | `ERROR` |
| `clear` 或未知状态 | 不作判定；由屏幕内容决定 |

museloop 派发任务之后，「就绪」判定只有在该轮次曾被观察到处于运行中（一条 `working`
上报或一个 spinner 状态行）之后，才算作该轮次的完成。OMP 在接受粘贴时会再次上报
`idle`，此前屏幕的尾部仍可能看起来是就绪的，而更早轮次的 `done` 或 `error` 对新一轮
不作判定。

OMP 从 18.8.7 开始写这些上报，前提是 `terminal.programStatus` 处于开启状态（默认开启；
museloop 保留用户设置）。没有这些上报时，museloop 依据下面的屏幕标记判断。此时 spinner
状态行会一直保持活动，直到后面出现 `π` 行或状态行，因为 OMP 18 在一轮执行期间也会
绘制 `╰─` 边框（band 边框与工具框底边）。spinner 必须是盲文帧，如 `unicode` 与 `nerd`
符号预设那样；`ascii` 预设的 `- \ | /` 帧不会被读作轮次活动，因此使用该预设时需保持
`terminal.programStatus` 开启，或改用自定义 spinner 主题。

屏幕标记，来自 OMP 17.2.10 与 18.x 的实测样本：

| museloop 状态 | OMP 17.2.10 | OMP 18.x |
| --- | --- | --- |
| `PROCESSING` | `Working…⟨esc⟩` 或一个运行中的工具指示器 | `⎋ Working…` / `⎋ <tool intent>` 行，或一个 spinner 状态行（`╭── ⠹ 3s >…`，或带 band 输入框时的 ` ⠹ 3s >…`）|
| `WAITING_USER_ANSWER` | `Allow tool: <name>` | `Allow tool: <name>` |
| `ERROR` | 活动的 OMP 运行时/provider 错误边框 | 同左 |
| `IDLE` / `COMPLETED` | 就绪边框；museloop 用派发历史区分首次就绪状态与已完成的轮次 | 带 `╰─…─╯`（盒式）或裸 `╰─`（band 式）就绪边框的 `π >` 状态行 |

之后出现的 OMP 就绪状态行（`in:…out:…t:…tok/s:…`）会让更早的等待、错误或
处理中标记失效。响应提取会取就绪边框之前最后一个渲染出的助手块，并且只移除 OMP 的
边框、工具卡片、advisor 界面元素以及页脚/状态行。`Error:`、`working`、`cancel` 这类
散文内容会被保留。

## Supervisor 与 worker 工作流

安装三个 profile，启动 museloop，然后拉起主管：

```bash
museloop install examples/assign/data_analyst.md --provider omp
museloop install examples/assign/report_generator.md --provider omp
museloop install examples/assign/analysis_supervisor.md --provider omp
uv run museloop-server
museloop launch --agents analysis_supervisor --provider omp --auto-approve
```

让主管分析三个不同的数据集并生成一份报告。预期流程是并行调用 `assign` 把任务分给
数据分析师；每位分析师用 `send_message` 回传结果；随后主管串行 `handoff` 给
`report_generator`；最后汇总所有 worker 的产出。主管应当把分析与报告起草都委派出去，
而不是自己动手。museloop 的 MCP 扩展提供这些编排工具；OMP 原生的 `task` 工具不是
museloop 的工作流机制。

## 故障排查

**`Oh My Pi not found`**——安装 OMP，使得 `omp` 能在 tmux 继承到的 shell 中解析到，
然后用 `omp --version` 验证。

**启动时弹出了 OMP 审批对话框**——回答该 OMP 对话框，或使用由运维方控制的测试配置。
museloop 有意不传任何绕过审批的标志。

**没有 museloop MCP 工具**——带上其 `mcpServers` 重新安装 profile，然后在终端清理之前
检查生成的每终端扩展根目录。不要手工往 `.omp` 或 `~/.omp/agent/` 里加 museloop 条目。

**状态一直停留在处理中**——查看实时终端里是否有活动的 `Working…` / 工具边框或审批
对话框。在 OMP 18.x 上由 OSC 7501 上报决定；若终端显示就绪边框却读作处理中，通常是
漏掉了最后一次上报。抓取的样本与正则针对的是 OMP 17.2.10 与 18.20.0
（`test/providers/fixtures/OMP_FIXTURES.md`）；为新的 OMP 版本改动标记之前，先重新抓取
终端样本。

**已派发的任务以附件标签的形式留在输入框里**——OMP 的大段粘贴菜单截住了 museloop
发送的回车。检查启动命令是否带了 `--config…/museloop-input.yml` 覆盖层。
