# 事件插件

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

> **与 [Agent Plugin](agent-plugins.md) 不是一回事。** museloop 有两套彼此无关的插件系统。**事件插件**——即本页——是运行在 `museloop-server` 进程内的 Python 包，用于响应 museloop 的生命周期事件。**Agent plugin** 则是符合开放的 [Agent Plugins 1.0.0](https://agent-plugins.org/specification) 规范的技能与 MCP server 可移植包，通过 `museloop plugin add` 安装。格式不同、受众不同、代码不同。在 museloop 的全部文档中，「event plugin」与「agent plugin」始终写全称；单独出现的「plugin」只出现在标题已经限定了范围的文档里，本页就是这种情况。

museloop 支持事件插件，用于响应服务端事件——会话与 terminal 的生命周期变化，以及 agent 之间的消息投递。插件运行在 `museloop-server` 进程内，每当这些事件之一发生，就会收到通知。

目前的典型用途：

- 把 agent 之间的消息转发到外部聊天工具（Discord、Slack）
- 审计日志
- 可观测性与指标导出

**重要：** 目前的插件**只做观察**。它们收到事件时，对应动作*已经*发生，无法阻止、修改或拒绝 museloop 的操作。计划中的补充内容见[后续改进](#后续改进)。

想直接试用，可以参考现成的示例插件：[`examples/plugins/`](../examples/plugins)。

## 快速上手：你的第一个插件事件

本演练带你从全新克隆一路走到看见插件事件端到端触发。它使用仓库自带的 Discord 示例插件，但步骤适用于任何插件。

1. **安装 museloop 及其前置依赖**——按根目录的[前置条件](../README.md#prerequisites)和[用 uv-tool 安装](../README.md#install-museloop)操作，或者使用开发指南里的[源码检出环境搭建](../DEVELOPMENT.md#getting-started)。
2. **把 Discord 插件装到同一个环境里**：
   ```bash
   uv pip install -e examples/plugins/museloop-discord
   ```
3. **配置插件**——在仓库根目录（也就是你运行 `museloop-server` 的地方）创建一个 `.env` 文件：
   ```dotenv
   MUSELOOP_DISCORD_WEBHOOK_URL=https://discord.com/api/webhooks/<id>/<token>
   ```
4. **启动服务**——插件在启动时会被自动发现：
   ```bash
   museloop-server
   ```
   确认服务日志里出现 `Loaded museloop plugin: discord`。
5. **安装 agent 并启动会话**——按[首次启动主管](../README.md#first-supervisor-launch)的第 1 步和第 3 步安装 agent profile 并启动主管 terminal。
6. **在主管 terminal 里触发一次 handoff 或 assign**——观察 Discord 频道里转发过来的 agent 间消息。

更详细的安装选项、配置和排障方法，请继续往下读。

## 安装插件

插件是随 `museloop.plugins` 入口点分发的标准 Python 包。安装插件意味着把该包装进 `museloop-server` 所运行的同一个 Python 环境，完成配置，然后重启服务。本节始终以 [`examples/plugins/museloop-discord`](../examples/plugins/museloop-discord) 这个 Discord 示例插件为例。

### 1. 安装插件包

把插件装进提供 `museloop-server` 的同一个环境。对于已发布的插件：

```bash
uv pip install <plugin-package>
```

对于本地 Discord 示例：

```bash
uv pip install -e examples/plugins/museloop-discord
```

插件在服务启动时通过 `museloop.plugins` 这个 Python 入口点分组被发现——没有单独的「注册」步骤。

### 2. 配置插件

每个插件都有自己的配置。多数插件读取环境变量，很多还支持从启动 `museloop-server` 的目录（或其上级目录）加载 `.env` 文件——`python-dotenv` 会从当前工作目录逐级向上查找。

例如 Discord 插件需要一个 webhook URL：

```bash
# .env
MUSELOOP_DISCORD_WEBHOOK_URL=https://discord.com/api/webhooks/<id>/<token>
```

配置项名称请查看插件自己的 README。

### 3. 重启 `museloop-server`

插件只在服务启动时加载一次。安装或重新配置插件后，需要重启 `museloop-server` 才能让改动生效。目前没有热重载机制。

### 4. 验证插件已加载

`museloop-server` 启动时，每个插件都会打印一行初始化日志。确认你安装的插件出现在其中，同时留意有没有 `WARNING` 条目——配置有误的插件会被跳过并给出警告，而不是让服务崩溃。

## 排障

**插件装好了却什么都没发生。**
最常见的原因是插件被装到了与 `museloop-server` 不同的 Python 环境里。检查 `which museloop-server`，然后把插件装进同一个环境。

**插件启动时打印 `WARNING`。**
通常是缺少或格式错误的配置值（例如某个环境变量没设置）。museloop 会跳过该插件并继续运行。修好配置后重启即可。

**事件似乎没有触发。**
确认插件订阅了哪些事件（见[事件](#事件)），以及你执行的操作是否真的会发出这些事件之一。例如 `post_send_message` 在消息投递给 agent 时触发，而不是在 agent 输出或状态变化时触发。

**改完配置后插件像是没生效。**
插件只在启动时加载。任何安装或配置改动之后，都要重启 `museloop-server`。

## 事件

插件安装后可以响应以下事件。所有事件都在相关操作成功完成*之后*分发。

### `post_send_message`

在消息投送到 agent 收件箱之后触发。三种编排模式——`send_message`、`handoff`、`assign`——都会发出该事件。多步骤编排（例如 `assign`）在其生命周期中可能发出多个事件。

| 字段                | 说明                                                  |
|----------------------|-------------------------------------------------------|
| `sender`             | 发送方的 terminal ID                                  |
| `receiver`           | 接收方的 terminal ID                                  |
| `message`            | 投递的消息正文                                        |
| `orchestration_type` | `send_message`、`handoff`、`assign` 三者之一          |
| `session_id`         | 接收方所属的会话                                      |
| `timestamp`          | 事件的 UTC 时间戳                                      |

典型用法：把每条 agent 间消息转发到 Discord 或 Slack 频道。

### `post_create_session`

在新会话创建之后触发。

| 字段          | 说明                              |
|----------------|-----------------------------------|
| `session_name` | 便于阅读的会话名                  |
| `session_id`   | 会话的唯一标识                    |
| `timestamp`    | 事件的 UTC 时间戳                 |

典型用法：向外部系统推送「会话已启动」通知。

### `post_kill_session`

在会话及其所有 terminal 关闭之后触发。

| 字段          | 说明                              |
|----------------|-----------------------------------|
| `session_name` | 便于阅读的会话名                  |
| `session_id`   | 会话的唯一标识                    |
| `timestamp`    | 事件的 UTC 时间戳                 |

典型用法：清理与该会话绑定的外部记录，或推送完成摘要。

### `post_create_terminal`

在会话内新建 terminal 之后触发。

| 字段         | 说明                                      |
|---------------|-------------------------------------------|
| `terminal_id` | terminal 的唯一标识                       |
| `agent_name`  | 该 terminal 中运行的 agent profile 名称  |
| `provider`    | CLI provider（例如 `claude_code`、`kiro_cli`）|
| `session_id`  | 该 terminal 所属的会话                    |
| `timestamp`   | 事件的 UTC 时间戳                         |

典型用法：维护一份活跃 agent 的外部清单。

### `post_kill_terminal`

在 terminal 关闭之后触发。

| 字段         | 说明                                      |
|---------------|-------------------------------------------|
| `terminal_id` | terminal 的唯一标识                       |
| `agent_name`  | 此前运行的 agent profile 名称             |
| `session_id`  | 该 terminal 所属的会话                    |
| `timestamp`   | 事件的 UTC 时间戳                         |

典型用法：把该 terminal 从外部清单或看板上移除。

## MCP 工具接口

除了事件钩子，插件还可以添加 MCP 工具。重写 `MuseloopPlugin.on_mcp_server(mcp)`；它在 MCP server 启动时被调用一次，参数是 FastMCP 实例，在上面用 `@mcp.tool()`（或资源）注册的任何内容都会成为该 server 接口的一部分。这个钩子对**两个** museloop MCP server 都会运行：会话内 agent 使用的 `museloop-mcp-server`，以及外部协调方用于管理整个集群的 `museloop-ops-mcp-server`，因此插件的工具能同时触达需要它们的两侧。注册是尽力而为且按插件隔离的：某个插件的钩子里抛出异常只会被记录下来，绝不会阻止服务或其他插件启动。内置的 `mcp_apps` 插件正是用这个钩子实现 MCP Apps 接口的。

## 编写插件

本文档聚焦于安装和使用插件。想了解完整的插件编写指南——搭建插件包骨架、继承 `MuseloopPlugin`、接上 `@hook` 方法以及测试——请看 [`museloop-event-plugin` 技能](../skills/museloop-event-plugin/SKILL.md)。

## 后续改进

下面这些项目**目前都还不可用**——它们描述的是插件系统预期的发展方向。

- **`pre_*` 事件**——在操作*发生之前*观察它（例如 `pre_send_message`、`pre_create_terminal`），让插件不仅看到结果，也能看到意图。
- **事件拒绝 / 否决**——允许插件通过 `pre_*` 的返回值否决一个正在执行的操作。
- **事件改写**——允许插件在执行途中重写事件载荷（例如在投递前脱敏消息内容）。
- **事件插件管理 CLI**——一组命令，用于列出、查看、启用、禁用和重载已安装的事件插件，无需手动碰 `pip` 或重启服务。**动词已经确定。** 这一项最初承诺的是 `museloop plugin …`，但该名词现在指代 [agent plugin](agent-plugins.md)，而这类用户来自其他客户端，概念上早就叫「插件」了。决策 **M1** 记录为方案 A（由 issue 作者于 2026-09-18 在 [#573 设计](issues/573-agent-plugins/design.md)中签署），把 `museloop plugin` 划给了 agent plugin，因此这个接口若要落地，将是 `museloop event-plugin …`。这里显式点出这个被撤回的承诺，而不是悄悄改写它。
- **热重载**——不重启 `museloop-server` 就能加载插件的安装、升级或配置变更。
- **更好的发现与安装体验**——提供精选的事件插件索引、安装包装命令，或一个不必与服务器共用 Python 环境的独立目录。在 **M1** 之下，该命令同样会归到 `museloop event-plugin …` 之下。
- **一等公民的按插件配置**——由 museloop 提供的配置通道，让插件不必再各自实现环境变量/`.env` 加载逻辑。
- **更丰富的事件目录**——增加 provider 状态变化、流程步骤流转、收件箱读取等事件。
