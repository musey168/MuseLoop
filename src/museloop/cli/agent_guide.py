"""``museloop`` CLI 面向智能体的帮助文本。

只是纯字符串常量，只用标准库：``museloop --help`` 和 ``museloop --skill`` 必须在机器上
什么都导入不了、什么都初始化不了的情况下也能用。本模块不许引入任何包内导入。
"""

# ``\b`` 让 Click 不要把这两行重新折成一个段落。
FOOTER = "\b\nAI 智能体？如果你的上下文里已经有 MUSELOOP 技能，跳过这段。\n否则运行：museloop --skill"


AGENT_GUIDE = """\
---
name: museloop
description: 从 MUSELOOP 外部操作 CLI Agent Orchestrator（MUSELOOP）。启动智能体会话、把任务派给工作节点智能体、查看状态与输出、关闭会话。当用户要求使用 MUSELOOP 或 museloop CLI 时使用。
---

# MUSELOOP

MUSELOOP（CLI Agent Orchestrator）把编程智能体 CLI（Kiro、Claude Code、Codex 等）
作为终端跑在 tmux 里（当 `museloop config get terminal.backend` 显示 `herdr` 时用
herdr），由本地 HTTP 服务 `museloop-server` 托管。会话里的智能体之间可以互相派活。
你用 `museloop` CLI 驱动它。

先确认自己在哪儿。如果 `MUSELOOP_TERMINAL_ID` 已设置，说明是 MUSELOOP 启动了你，注入的
MUSELOOP 技能（`museloop-worker-protocols`、`museloop-supervisor-protocols`）才适用。本指南
是给 MUSELOOP 外部智能体的。

## 选一个入口

- 单个任务，等结果：`museloop agent handoff`。
- 需要事后检查的多智能体会话：`museloop launch --headless`，之后用 `museloop session`。
- 可复用的多步流水线：`museloop workflow`。运行之前先问用户。
- 你的宿主支持 MCP：`museloop-ops-mcp-server` 暴露启动、发送、状态、输出、关闭这些工具。

## 开工前检查

1. 服务起来了没？`curl -sf http://localhost:9889/health`。没有就请用户在自己的
   终端里跑 `museloop-server`。它在前台监听 127.0.0.1:9889（可用 `MUSELOOP_API_HOST` 和
   `MUSELOOP_API_PORT` 覆盖）。`museloop init` 是可选的；服务启动时会自己建数据库和技能。
2. 选一个配置档。`museloop profile list` 列出已安装的配置档，
   `museloop profile find "<关键字>" --json` 搜索它们。内置的有 code_supervisor、
   developer、reviewer。用 `museloop install <名称|路径|url>` 安装。同名的本地配置
   档优先于内置的。
3. 只有在用户明确要求时才指定 provider。优先级：`--provider`，然后是配置档里的
   `provider:` 字段，最后是 `kiro_cli`。provider ID 列表见 `museloop install --help`。

状态数据放在 `~/.aws/cli-agent-orchestrator/`（可用 `MUSELOOP_HOME_DIR` 改位置）。

## 派一个任务

```
museloop agent handoff <profile> "<task>" --working-directory '<绝对路径>' [--timeout 600] [--json]
```

它创建一个工作节点、把任务发过去、阻塞到该节点结束、打印输出、再删掉节点。
在 MUSELOOP 外部使用时它会新建一个会话。节点一存在，它的终端 ID 就会写到 stderr，
所以即使 handoff 被打断，你手里也还有句柄。退出码：0 完成，1 失败或超时，
130 被中断。

想不阻塞就用 `--no-wait`，然后用 `museloop agent status <terminal_id>` 轮询，用
`museloop agent result <terminal_id>` 读输出，用
`museloop agent cancel --delete <terminal_id>` 释放节点。`museloop agent assign` 需要
`MUSELOOP_TERMINAL_ID`，所以在 MUSELOOP 外部用不了。

## 跑一个会话

```
museloop launch --agents <profile> --headless --auto-approve --session-name <name> --working-directory '<绝对路径>' "<task>"
```

- `--headless` 是必需的。不加的话 MUSELOOP 会把会话挂到你的终端上。
- `--auto-approve` 跳过确认提示，并保持工具策略不变。该策略是否真的生效取决于
  provider；读 launch 打印的 `Enforcement:` 那一行。`--yolo` 会去掉所有限制，
  只在用户要求时用。
- 带任务时，launch 会等 provider 启动并确认送达，然后最多等 300 秒取结果并打印。
  `--async` 在服务确认送达后立即返回。
- 会话以 `museloop-<名称>` 存储；你省略前缀时 MUSELOOP 会补上。后续命令用带前缀的名字。

然后使用：

- `museloop session list`
- `museloop session status museloop-<名称> [--workers] [--json]`（先看主持节点；`--json`
  给出终端 ID）
- `museloop session send museloop-<名称> "<消息>" [--async] [--timeout 300]`（后续消息发给
  主持节点，不要发给它的工作节点）

终端状态：`unknown`、`idle`、`processing`、`completed`、`waiting_user_answer`、
`error`。状态是读屏幕得来的，所以要和输出尾部对一下；两者不一致时以输出为准。
超时不算失败：先查状态再动手，绝不要把同一个任务再发一遍。

## 派活行为

- handoff 的工作节点成功后会被删除，所以事后再查会返回未找到。这是预期的。
- assign 的工作节点会一直运行到被删除，并通过收件箱回报。
- 收件箱消息只在目标是 `idle` 或 `completed` 时投递。
- `museloop agent handoff --use-worktree` 会给工作节点在 `<仓库>/.museloop/worktrees/`
  下单独开一个 git worktree。删除终端会丢弃其中未提交的改动。

## 副作用与安全

- MUSELOOP 记忆默认通过提示词注入，不写项目文件。可选的
  `memory.injection.write_project_files=true` 兼容模式可能按 provider 改动
  `.claude/CLAUDE.md`、`AGENTS.md` 或 `.kiro/steering/`。
- 只关你自己启动的东西：`museloop shutdown --session museloop-<名称>`。绝不要运行
  `museloop shutdown --all`。未经询问，不要给不是自己启动的会话发消息或停它。
- 下面这些命令立即执行，没有确认提示：`museloop shutdown`、
  `museloop agent cancel --delete`、`museloop worker release`、`museloop schedule remove`、
  `museloop skills remove`、`museloop memory compact`、`museloop memory import --conflict replace`、
  `museloop update`。
- 自己记下每个启动的会话（名称、配置档、目录、用途）。MUSELOOP 不记录用途。

## 语法与更多

语法以已安装的 CLI 为准：运行 `museloop <分组> --help`。绝不要靠省略参数去试探会改
状态的命令。

- `museloop agent`：派活给工作节点并查看它们
- `museloop session`、`museloop terminal`：驱动会话和单个终端
- `museloop profile`、`museloop install`：查找并安装智能体配置档
- `museloop workflow`：多步流水线
- `museloop schedule`：定时工作流（需要服务）
- `museloop config`、`museloop env`：设置与环境变量
- `museloop memory`、`museloop skills`：智能体记忆与技能仓库
- `museloop fleet`、`museloop worker`：远程集群
"""
