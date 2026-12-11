---
sidebar_position: 1
---

# CLI 命令

museloop 全部命令行命令的完整参考。

## 全局选项

```bash
museloop [command] --help    # 查看任意命令的帮助
museloop --version           # 显示版本
```

## 入口程序

| 命令 | 说明 |
|--------|-------------|
| `museloop` | 主 CLI |
| `museloop-server` | API server（默认端口 9889） |
| `museloop-mcp-server` | MCP server |
| `museloop-ops-mcp-server` | 运维 MCP server |

## 命令总览

| 命令 | 说明 |
|--------|-------------|
| `museloop launch` | 用智能体配置档启动一个会话 |
| `museloop session` | 管理会话（list、status、send） |
| `museloop shutdown` | 关闭会话 |
| `museloop agent` | 在命令行里调度其它智能体（assign、handoff、send-message、status、result、cancel） |
| `museloop profile` | 管理智能体配置档（list、show、find、validate、remove、templates、create） |
| `museloop install` | 安装智能体配置档 |
| `museloop schedule` | 管理定时流程（add、list、remove、disable、enable、run） |
| `museloop workflow` | 编写与查看工作流规格 |
| `museloop config` | 配置管理 |
| `museloop env` | 环境变量管理 |
| `museloop skills` | 技能管理 |
| `museloop memory` | 记忆管理 |
| `museloop terminal` | 终端管理 |
| `museloop init` | 初始化 museloop 的数据库 |
| `museloop info` | 显示当前会话信息 |
| `museloop mcp-server` | 在当前进程里启动 MCP server |
| `museloop update` | 把 museloop 更新到最新版本 |
| `museloop decisions` | 管理启动决策（status、set、tier、off、enable、list、match 等） |
| `museloop fleet` | 查看并拆除远端集群里的工作节点（status、shutdown） |
| `museloop worker` | 与远端集群里的单个工作节点对话（list、status、send、sessions、attach、logs、release） |
| `museloop remote` | 注册并检查远程 museloop 机器（add、check、list、remove） |
| `museloop tui` | 【已移除】本项目只提供 Web 界面 |
| `museloop flow` | 【已弃用】`museloop schedule` 的别名 |

上表里的命令都作用于本机 —— 本机的 `museloop-server`、配置或会话。例外是
`museloop fleet` 和 `museloop worker`：它们通过集群的 worker broker 访问远端集群，
只由环境变量配置，不会回退到本机的 server。

---

## museloop launch

用智能体配置档启动一个会话。启动智能体工作主要用它。

```bash
museloop launch [MESSAGE] --agents PROFILE [OPTIONS]
```

### 选项

| 选项 | 说明 |
|--------|-------------|
| `--agents TEXT` | 要启动的智能体配置档 **（必填）** |
| `--session-name TEXT` | 会话名称（默认：自动生成） |
| `--headless` | 以分离模式启动（不占用交互终端） |
| `--provider TEXT` | 要使用的 provider（默认：配置档指定的 provider 或 `kiro_cli`） |
| `--engine [v2\|v3\|kas]` | Kiro 引擎（仅 `kiro_cli`；默认：配置档指定的引擎，否则 `v2`；`kas` 是 `v3` 的别名）。v3 处于预览阶段 |
| `--allowed-tools TEXT` | 覆盖 `allowedTools`（可重复） |
| `--async` | 发出消息后立即返回 |
| `--auto-approve` | 跳过确认提示 |
| `--yolo` | **[危险]** 工具访问不受限 |
| `--working-directory TEXT` | 工作目录（默认：当前目录） |
| `--memory` | 同时启动一个记忆管理（memory_manager）终端 |
| `--env KEY=VALUE` | 转发环境变量给会话（可重复） |
| `--resume-session-id SESSION_ID` | 在启动的主持智能体里恢复之前的 Claude Code 对话（仅 `claude_code`） |

### 示例

```bash
# 用配置档和一条初始消息启动
museloop launch "Fix the failing tests in src/" --agents code-reviewer

# 以无头（分离）模式启动
museloop launch "Run the full test suite" --agents test-runner --headless

# 指定会话名
museloop launch "Deploy to staging" --agents deployer --session-name staging-deploy

# 指定 provider
museloop launch "Refactor the auth module" --agents refactorer --provider claude_code

# 转发环境变量
museloop launch "Build the project" --agents builder --env AWS_REGION=us-west-2 --env STAGE=beta

# 异步启动，发完就走
museloop launch "Generate weekly report" --agents reporter --async

# 带记忆管理终端启动
museloop launch "Research this codebase" --agents explorer --memory
```

---

## museloop session

管理活跃的 museloop 会话。

:::note[会话名带 `museloop-` 前缀]
`museloop launch --session-name my-session` 创建的会话名是 `museloop-my-session`。
下面的子命令要传带前缀的完整名字；`museloop session list` 会列出确切值。
:::

### museloop session list

列出所有活跃会话。

```bash
museloop session list [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--json` | 以 JSON 输出 |

### museloop session status

显示某个会话的状态。

```bash
museloop session status SESSION_NAME [--terminal ID] [--workers] [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--terminal ID` | 显示会话里某个终端的状态 |
| `--workers` | 一并显示非主持节点的终端 |
| `--json` | 以 JSON 输出 |

### museloop session send

给运行中的会话发消息。

```bash
museloop session send SESSION_NAME MESSAGE [--terminal ID] [--async] [--timeout N]
```

| 选项 | 说明 |
|--------|-------------|
| `--terminal ID` | 发给会话里指定的终端 |
| `--async` | 发出去就立即返回，不等回复 |
| `--timeout N` | 等待回复的秒数（默认 300） |

### 示例

```bash
# 列出所有会话
museloop session list

# 以 JSON 列出
museloop session list --json

# 查看会话状态
museloop session status museloop-my-session

# 连同工作节点一起查看
museloop session status museloop-my-session --workers

# 给会话发一条后续消息
museloop session send museloop-my-session "Now run the integration tests"

# 发给某个指定终端
museloop session send museloop-my-session "Check the logs" --terminal a1b2c3d4

# 异步发送
museloop session send museloop-my-session "Generate the report" --async

# 自定义等待时间
museloop session send museloop-my-session "Run benchmarks" --timeout 300
```

---

## museloop shutdown

关闭一个或全部会话。

```bash
museloop shutdown --all
museloop shutdown --session NAME
```

| 选项 | 说明 |
|--------|-------------|
| `--all` | 关闭所有活跃会话 |
| `--session NAME` | 按名字关闭指定会话 |

### 示例

```bash
# 关闭全部会话
museloop shutdown --all

# 关闭指定会话
museloop shutdown --session museloop-staging-deploy
```

---

## museloop agent

在命令行里调度其它智能体。这是 museloop-mcp-server 编排工具
（`assign`、`handoff`、`send_message`、`delete_terminal`）的命令行等价物，
外加查看工作节点的 status 与 result —— 终端的 MCP 连接不可用时用它。

调用方自己的终端由 `MUSELOOP_TERMINAL_ID` 环境变量推断，和 MCP 工具一样。
`handoff` 在 museloop 终端外也能用；`assign` 必须在 museloop 终端内运行。

这些子命令都需要 museloop-server 正在运行。

### museloop agent handoff

把一个任务交给工作节点并等它完成。

```bash
museloop agent handoff AGENT_PROFILE [MESSAGE] [OPTIONS]
```

| 选项 | 说明 |
|--------|-------------|
| `--message-file FILENAME` | 从这个 UTF-8 文件读消息（`-` 读标准输入），与 `MESSAGE` 互斥 |
| `--timeout INTEGER` | 最多等多少秒让工作节点完成（默认 600，范围 1–3600） |
| `--working-directory TEXT` | 工作节点的工作目录（默认取调用方的当前目录） |
| `--engine TEXT` | 显式指定工作节点用的 Kiro 引擎（`v2` 或 `v3`；`kas` 是 `v3` 的别名） |
| `--model TEXT` | 给工作节点指定模型（不是每个 provider 都采用） |
| `--use-worktree` | 给工作节点单独开一个 git worktree，而不是共用调用方的检出 |
| `--no-wait` | 工作节点一创建就返回，不等它结束 |
| `--json` | 以 JSON 输出结果 |
| `--description TEXT` | 可选的职责说明（最多 64 个 Unicode 码点） |

退出码：`0` 已完成（或带 `--no-wait` 时已创建），`1` 失败、出错或超时，
`130` 被中断（工作节点可能还在运行）。

### museloop agent assign

把任务派给一个新的工作节点终端，不阻塞。等价于 MCP 的 `assign` 工具，
必须在 museloop 终端内运行（已设置 `MUSELOOP_TERMINAL_ID`）。

```bash
museloop agent assign AGENT_PROFILE [MESSAGE] [OPTIONS]
```

| 选项 | 说明 |
|--------|-------------|
| `--message-file FILENAME` | 从这个 UTF-8 文件读消息（`-` 读标准输入），与 `MESSAGE` 互斥 |
| `--working-directory TEXT` | 工作节点的工作目录（默认取调用方的当前目录） |
| `--engine TEXT` | 显式指定工作节点用的 Kiro 引擎 |
| `--model TEXT` | 给工作节点指定模型 |
| `--use-worktree` | 给工作节点单独开一个 git worktree |
| `--json` | 以 JSON 输出结果 |
| `--description TEXT` | 可选的职责说明 |

### museloop agent send-message

往另一个终端的收件箱发消息。等价于 MCP 的 `send_message` 工具。

```bash
museloop agent send-message [MESSAGE] [--to TERMINAL_ID] [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--message-file FILENAME` | 从这个 UTF-8 文件读消息（`-` 读标准输入），与 `MESSAGE` 互斥 |
| `--to TEXT` | 目标终端 ID。省略就是回给派活或交付给本终端的那个终端 |
| `--json` | 以 JSON 输出结果 |

### museloop agent status

显示某个工作节点终端的当前状态。状态取值：unknown、idle、processing、completed、
waiting_user_answer、error。

```bash
museloop agent status TERMINAL_ID [--json]
```

### museloop agent result

显示某个工作节点终端的最后一次回复。

```bash
museloop agent result TERMINAL_ID [--json]
```

### museloop agent cancel

中止工作节点终端当前这一轮。默认发一个中断（C-c），终端存活下来还能再被派活；
`--delete` 则彻底释放终端，等同于 `delete_terminal` MCP 工具。

```bash
museloop agent cancel TERMINAL_ID [--delete] [--json]
```

### 示例

```bash
# 派一个任务并等结果
museloop agent handoff developer "给 parse_args 补一个单元测试" --timeout 900

# 派完就走，之后轮询
museloop agent handoff reviewer --message-file task.md --json
museloop agent status a1b2c3d4
museloop agent result a1b2c3d4

# 把结果回给主持智能体
git diff | museloop agent send-message --message-file - --to c0ffee01

# 用完释放工作节点
museloop agent cancel a1b2c3d4 --delete
```

---

## museloop profile

管理智能体配置档。配置档定义智能体的行为、工具和配置。

### museloop profile list

列出所有可用的配置档。

```bash
museloop profile list
```

### museloop profile show

查看一个配置档的详情。`NAME_OR_PATH` 可以是配置档名称，也可以是 `.md` 文件路径。

```bash
museloop profile show NAME_OR_PATH
```

### museloop profile validate

按 museloop 的结构定义校验一个配置档。检查必填字段、已弃用字段
（`autoApproveTools`）、未知的前置元数据键、非法的 `role` 取值，
以及无法识别的 `allowedTools` 词表。

```bash
museloop profile validate NAME_OR_PATH
```

### museloop profile remove

从本地库删除一个配置档。只删 `~/.museloop/agent-store/` 里的，
不影响内置或 provider 托管的配置档。

```bash
museloop profile remove NAME [-y]
```

| 选项 | 说明 |
|--------|-------------|
| `-y`, `--yes` | 跳过确认提示 |

### museloop profile find

按关键字查找配置档，会搜索名称、描述、标签和能力。

```bash
museloop profile find QUERY [--limit N] [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--limit N` | 最多返回多少条结果（默认 10） |
| `--json` | 以 JSON 输出 |

### museloop profile templates

列出可用于生成新配置档的模板。

```bash
museloop profile templates
```

### museloop profile create

用模板生成一个新配置档。用 `config.json` 里的值渲染 Jinja2 模板，
产出可直接安装的 `.md` 配置档。

```bash
museloop profile create --template NAME --config FILE [--output-dir DIR]
```

| 选项 | 说明 |
|--------|-------------|
| `--template`, `-t` | 模板名称（例如 `aws/stepfunction`）**（必填）**。跑 `museloop profile templates` 看列表 |
| `--config`, `-c` | 含用户取值的 `config.json` 路径 **（必填）** |
| `--output-dir`, `-o` | 生成的配置档输出目录（默认：当前目录） |

### 示例

```bash
# 列出所有配置档
museloop profile list

# 查看某个配置档
museloop profile show code-reviewer

# 校验一个配置档文件
museloop profile validate ./my-profile.md

# 列出模板
museloop profile templates

# 从模板生成配置档
museloop profile create --template aws/sqs-monitor --config ./my-config.json

# 生成到指定目录
museloop profile create -t aws/stepfunction -c config.json -o ./agents

# 删除配置档
museloop profile remove old-profile

# 删除时不确认
museloop profile remove old-profile -y
```

---

## museloop install

安装一个智能体配置档。`AGENT_SOURCE` 必填，可以是内置配置档名称、
本地 `.md` 路径，或是白名单主机（默认 `github.com`、`raw.githubusercontent.com`）上的 URL。

```bash
museloop install AGENT_SOURCE [--provider PROVIDER] [--env KEY=VALUE] [--engine v2|v3|kas]
```

| 选项 | 说明 |
|--------|-------------|
| `--provider PROVIDER` | 要安装给哪个 provider。优先级：本参数优先，其次是配置档前置元数据里的 `provider:` 键，最后是默认值（`kiro_cli`） |
| `--env KEY=VALUE` | 把值替换进配置档里的 `${VAR}` 占位符（可重复）。值存在 `~/.museloop/.env` |
| `--engine [v2\|v3\|kas]` | 所安装的智能体文件面向的 Kiro 引擎（仅 `kiro_cli`；`kas` 是 `v3` 的别名）。`v3` 写一个两个引擎都能加载的通用文件，`v2` 只写 v2 格式。默认：取配置档自己的引擎，否则按已安装文件的格式 |

```bash
# 安装内置配置档
museloop install code_supervisor

# 从本地文件安装
museloop install ./my-agent.md

# 安装给指定 provider
museloop install developer --provider claude_code

# 安装面向 v3 引擎的 Kiro 智能体（预览）
museloop install reviewer --provider kiro_cli --engine v3
```

---

## museloop schedule

管理定时流程。流程是一组按排期自动运行的智能体操作。

### museloop schedule add

从文件添加一个定时流程。

```bash
museloop schedule add FILE_PATH
```

### museloop schedule list

列出所有定时流程。

```bash
museloop schedule list
```

### museloop schedule remove

删除一个定时流程。

```bash
museloop schedule remove NAME
```

### museloop schedule disable

停用一个定时流程（配置保留，不再执行）。

```bash
museloop schedule disable NAME
```

### museloop schedule enable

重新启用一个已停用的定时流程。

```bash
museloop schedule enable NAME
```

### museloop schedule run

手动触发一个定时流程。

```bash
museloop schedule run NAME
```

### 示例

```bash
# 添加一个定时流程
museloop schedule add ./flows/nightly-tests.md

# 列出所有定时流程
museloop schedule list

# 手动运行
museloop schedule run nightly-tests

# 暂时停用
museloop schedule disable nightly-tests

# 重新启用
museloop schedule enable nightly-tests

# 彻底删除
museloop schedule remove nightly-tests
```

---

## museloop config

管理 museloop 的统一配置（`settings.json`）。

```bash
museloop config get terminal.backend
museloop config set terminal.backend herdr-app
museloop config list
museloop config path
```

---

## museloop init

初始化 museloop 的数据库。

```bash
museloop init
```

---

## museloop env

管理 museloop 的受管环境变量，值存在 `~/.museloop/.env`。

```bash
museloop env get MY_API_KEY
museloop env list
museloop env set MY_API_KEY sk-abc123
museloop env unset MY_API_KEY
```

---

## museloop mcp-server

在当前进程里启动 MCP server。

```bash
museloop mcp-server
```

---

## museloop info

显示当前 museloop 会话的信息（数据库路径、活跃会话上下文）。版本信息用
`museloop --version`。

```bash
museloop info
```

---

## museloop memory

管理智能体会话的记忆。

```bash
museloop memory list
museloop memory show KEY
museloop memory lint
```

---

## museloop skills

管理已安装的技能。

```bash
museloop skills list
museloop skills add ./my-skill
museloop skills remove my-skill
```

---

## museloop terminal

管理 museloop 终端。

### museloop terminal restore

用快照恢复一个已删除的终端。

```bash
museloop terminal restore TERMINAL_ID
```

---

## museloop workflow

编写与查看工作流规格。子命令有 `create`、`update`、`delete`、`validate`、
`upgrade`、`list`、`get`、`run`、`runs`、`status`、`result`、`events`、
`wait`、`resume`、`cancel`、`step`、`approve`。

```bash
museloop workflow list
museloop workflow validate ./my-flow.py
```

---

## museloop decisions

管理启动决策：决定器能不能替被委派的智能体选模型档位、effort 或 CLI。
每个决策点默认关闭。各决策点的作用和决定器收到什么，见上游归档
[启动决策](https://github.com/musey168/museloop/blob/main/docs/upstream/decisions.md)。

| 子命令 | 作用 |
|------------|--------------|
| `status` | 显示当前生效的本地设置、已安装的决定器和近期结果 |
| `set POINT STATE [--decider NAME]` | 把 `model.route`、`effort.route`、`provider.route` 或 `task.features` 设为 `off`、`shadow` 或 `on` |
| `off` | 关掉所有决策点，并等在途的请求结束 |
| `enable NAME` / `disable NAME` / `show NAME` | 运行已安装决定器的授权、撤销或状态命令（授权需要交互式终端） |
| `tier PROVIDER TIER [MODEL] [--unset]` | 把某个 provider 的 `small`、`medium` 或 `large` 档位映射到模型 ID |
| `table POINT OPTION --profile NAME \| --role NAME` | 设置内置 `fixed_table` 决定器的答案 |
| `exclude --add NAME \| --remove NAME` | 把已安装的配置档钉在它现有的模型解析结果上 |
| `tune [--on-timeout-ms N] [--threshold X] [--retention-days N]` | 调整超时、置信度阈值或记录保留期 |
| `list [--point P] [--since T] [--limit N]` | 列出不含内容的决策记录，最新的在前 |
| `purge [--before T \| --all] [--rotate-key]` | 清理记录，可选地轮换哈希密钥 |
| `match show \| check \| explain` | 查看、校验并解释本地模型目录 |

```bash
museloop decisions status
museloop decisions set model.route shadow --decider fixed_table
museloop decisions off
```

---

## museloop update

把 museloop 更新到最新版本。它会判断 museloop 是怎么装的，然后运行对应的 uv 命令。

```bash
museloop update
```

### 按安装方式的不同行为

| 安装来源 | `museloop update` 做什么 |
|----------------|------------------------|
| PyPI（`uv tool install museloop`） | 运行 `uv tool upgrade museloop` |
| 带版本约束的 PyPI（`==2.3.0`、`<3.0`） | 运行 `uv tool install 'museloop[<extras>]@latest' --upgrade --with …`（解绑版本，并把 museloop 的 extras 和每个 `--with` 包传回去）；传不回去时在 uv 运行前停下 |
| Git（`uv tool install git+...`） | 运行 `uv tool upgrade museloop --reinstall` |
| 本地目录 / editable | 打印操作步骤（本地安装无法远程推进） |

更新后要重启正在运行的 `museloop-server` 才会用上新版本。

你用 `--with` 装进 museloop 工具环境的包（比如某个决定器），在不带版本约束的 PyPI
路径和 Git 路径下会被保留 —— 这两条路复用 uv 的安装回执。带版本约束的路径会写一份新回执，
所以 `museloop update` 把 museloop 的 extras 和每个记录下来的包都传回去。
传不回去时它在 uv 运行前以非零码退出，并打印回执路径和一条手工完成的命令：
git、URL、editable 或 marker 条目，已经消失的 wheel 或目录，
或者记录下来的索引设置里带着要保留的包。本地安装只打印说明，不带任何东西。
更新后检查一下你的包。

### 示例

```bash
# 更新 museloop
museloop update

# git 安装时，它会拉取最新提交：
# $ uv tool upgrade museloop --reinstall
```

---

## museloop fleet

查看并拆除 museloop 集群里的工作节点。*fleet* 是一个每个工作节点跑一个智能体的集群，
每个工作节点有自己的 `museloop-server`；这些命令通过 fleet 的 worker broker 以 HTTP
访问它，对 Kubernetes 一无所知。

`museloop fleet` 和 `museloop worker` 读同样两个环境变量，不吃别的配置：

```bash
export MUSELOOP_ELASTIC_BROKER_URL=http://127.0.0.1:9890   # 端口转发就够
export MUSELOOP_ELASTIC_BROKER_TOKEN=...
```

两个都没设时，每个子命令都以 `No fleet configured.` 退出 —— 这两个分组都不会回退到
本机的 `museloop-server`。见
[环境变量](environment-variables.md#远程-fleet仅环境变量-remote-fleets-env-var-only-)。

:::warning[`museloop shutdown` 和 `museloop fleet shutdown` 是两回事]
`museloop shutdown` 关闭**本机**的会话。`museloop fleet shutdown` 释放**远端集群**里的
工作节点，节点里的智能体会话跟着工作节点一起走。
:::

### museloop fleet status

汇总集群状况：broker 在不在，它手上有什么。

```bash
museloop fleet status [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--json` | 以 JSON 输出 |

已结算的计数不等于错误计数。`completed` 和 `released` 是任务的正常终点；
`terminated`、`failed` 和 `expired` 是 broker 会记录原因的三个状态，
`museloop worker list --all` 会打印这些原因。

### museloop fleet shutdown

释放集群里所有存活的工作节点。

```bash
museloop fleet shutdown [--yes] [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--yes`, `-y` | 跳过确认提示 |
| `--json` | 以 JSON 输出（需要 `--yes`） |

这会删掉工作节点和它们的会话，之后没有可恢复的东西。它不碰 supervisor、面板或集群本身 ——
那些由集群自己的清单负责部署和移除，所以这条命令不会让你失去用来建新工作节点的集群。

`--json` 不带确认提示就会破坏自己的输出，所以它要求 `--yes`；两者同时用是唯一的无人值守形式。
两种模式下，只要有工作节点没能释放，退出码就是非零。

### 示例

```bash
# broker 在吗，它手上有什么？
museloop fleet status

# 交互式释放全部
museloop fleet shutdown

# 从脚本里释放全部，有工作节点残留就让这一步失败
museloop fleet shutdown --yes --json
```

---

## museloop worker

查看并与远端 fleet 里的单个工作节点对话。这些是 `museloop session` 的动词，
指向一个工作节点而不是本机的会话，而且不提任何调度器：无论集群把节点跑成
Kubernetes Deployment 还是别的什么，寻址方式都一样。配置用的是
[`museloop fleet`](#museloop-fleet) 那两个环境变量。

### museloop worker list

列出 broker 知道的工作节点。

```bash
museloop worker list [--all] [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--all` | 包含已结算的租约，以及每个结算原因 |
| `--json` | 以 JSON 输出 |

已结算的租约默认隐藏，但它们正是有意思的行：委派声称成功却没产出时，
broker 的账本记着工作节点为什么没了 —— 删掉的 pod 答不了这个问题，
supervisor 自己的记录里也没有。

### museloop worker status

显示工作节点的租约，以及它的智能体正在做什么。

```bash
museloop worker status WORKER_ID [--json]
```

| 选项 | 说明 |
|--------|-------------|
| `--json` | 以 JSON 输出 |

两个来源，缺一不可：租约说明集群是否还认为工作节点活着，终端说明里面的智能体是否在干活。
两者分歧的情形恰好是值得抓的 —— pod 还是 Ready，里面的智能体几分钟前就干完了，只是没说。

### museloop worker send

给工作节点里的智能体发消息并打印它的回复。

```bash
museloop worker send WORKER_ID MESSAGE [--async] [--timeout N]
```

| 选项 | 说明 |
|--------|-------------|
| `--async` | 发出去就立即返回，不等回复 |
| `--timeout N` | 等智能体完成的秒数（默认 300；带 `--async` 时忽略） |

完成判定用的是本地 `museloop session send` 同一套逻辑，只是状态改为通过 broker 读，
所以跑在中途会空闲的 provider 的工作节点不会被误报成卡死。

### museloop worker sessions

列出工作节点内部的会话和终端。

```bash
museloop worker sessions WORKER_ID [--json]
```

### museloop worker attach

与工作节点里的智能体一轮一轮对话，直到你退出。

```bash
museloop worker attach WORKER_ID
```

### museloop worker logs

打印工作节点的容器日志 —— 这是让一个起不来的工作节点能被诊断的最省事办法，
不用把 `kubectl` 交给调用方。

```bash
museloop worker logs WORKER_ID [-n LINES] [-f]
```

| 选项 | 说明 |
|--------|-------------|
| `-n`, `--tail LINES` | 显示多少行（默认 200） |
| `-f`, `--follow` | 持续输出新行 |

### museloop worker release

释放一个工作节点，删掉它和它当时在跑的会话。

```bash
museloop worker release WORKER_ID
```

### 示例

```bash
# 现在有哪些活着的？
museloop worker list

# 那个工作节点为什么消失了？
museloop worker list --all

# 问一个工作节点，等它的回答
museloop worker send a1b2c3d4 "summarise what you changed"

# 发完就走
museloop worker send a1b2c3d4 "keep going" --async

# 盯一个始终没就绪的工作节点
museloop worker logs a1b2c3d4 -f

# 只交还这一个工作节点，不动 fleet 里其它节点
museloop worker release a1b2c3d4
```

---

## museloop remote

注册并检查远程 museloop 机器。这些命令是实验性的：它们不创建云资源、
不在机器上安装 museloop，也不替你配 SSH。

```bash
museloop remote add box \
  --instance-id i-<hex-digits> \
  --region us-east-1 \
  --profile work
museloop remote list
museloop remote check box
museloop remote check box --json
museloop remote remove box
```

`add` 保存一条本地注册；`list` 显示已注册的机器；`remove` 只删除本地注册；
`check` 是只读的前置条件检查，它不执行搭建，也不改动本机或远程机器。

---

## provider

museloop 支持多个智能体 provider。用 `museloop launch` 的 `--provider` 标志指定。

| provider | 说明 |
|----------|-------------|
| `kiro_cli` | Kiro CLI（默认） |
| `claude_code` | Claude Code |
| `codex` | OpenAI Codex |
| `kimi_cli` | Kimi CLI |
| `qwen_cli` | Qwen Code |
| `copilot_cli` | GitHub Copilot CLI |
| `opencode_cli` | OpenCode CLI |
| `hermes` | Hermes |
| `cursor_cli` | Cursor CLI |
| `antigravity_cli` | Antigravity CLI |
| `omp` | Oh My Pi |
| `grok_cli` | Grok Build CLI |
| `mcode` | MiniMax Code |

枚举定义在 `src/museloop/models/provider.py`。`mock_cli` 是测试用的替身，
没有真实 CLI 可执行文件，不在上面这张表里。

### 示例

```bash
# 用 Claude Code 作为 provider 启动
museloop launch "Analyze this codebase" --agents analyst --provider claude_code

# 用 Codex 启动
museloop launch "Write unit tests" --agents test-writer --provider codex
```

---

## 已弃用的命令

| 命令 | 替代 |
|---------|-------------|
| `museloop flow` | 改用 `museloop schedule` |
