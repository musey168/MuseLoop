# 控制面

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 有四个入站管理表面和一个出站扩展表面。选哪个取决于是谁发起这个动作、
那个调用方能用哪种传输方式——而对其中某一个，还取决于被管理的会话到底是不是在本机上。

## 各表面一览

| 表面 | 方向 | 调用方 | 传输方式 | 最适合 |
|---|---|---|---|---|
| [Web 界面](web-ui.md) | 入站 | 人力运维 | HTTP 与 WebSocket | 浏览器里的交互式管理 |
| `museloop session` 与 [会话管理 skill](../skills/museloop-session-management/SKILL.md) | 入站 | 人、脚本、CI 作业，或能执行 shell 的智能体 | shell 到 HTTP | 可移植的自动化与一次性命令 |
| `museloop-ops-mcp` | 入站 | 外部具备 MCP 能力的智能体 | MCP stdio 到 HTTP | 带类型的机群管理工具 |
| `museloop fleet` 与 `museloop worker` | 入站 | 人或脚本，从集群外部发起 | shell 到 HTTP，经由 worker broker | 管理跑在别处的智能体 |
| [Event 插件](plugins.md) | 出站 | `museloop-server` | Python 钩子到外部目的地 | 通知、审计记录与可观测性 |

这些表面是从会话之外管理 museloop 的。独立的 `museloop-mcp-server` 是一个正交的、
会话内的表面，museloop 智能体通过它与 `handoff`、`assign`、`send_message` 之类的工具
协作。见[核心 MCP 工具](../skills/museloop-supervisor-protocols/SKILL.md#core-mcp-tools)
以及[在 assign 与 handoff 之间如何选择](../skills/museloop-supervisor-protocols/SKILL.md#choosing-between-assign-and-handoff)
的指南。

## 入站与出站流量

Web 界面、shell CLI 与 `museloop-ops-mcp` 把管理请求送进 museloop。Event 插件从
museloop 接收事件并向外发送。所以一个双向集成既需要一条入站命令路径，也需要出站的
event 插件。

所有入站表面最终都走 HTTP API。路由族见 [API 概览](api.md)，单个 HTTP 操作见自动
生成的 OpenAPI。除了其中一个之外，对每个表面来说那个 API 都是**本机**上的
`museloop-server`；而 `museloop fleet` 与 `museloop worker` 则是通过一个 broker，
为每个智能体访问*远程* `museloop-server` 上的同一批路由。

## Web 界面

浏览器仪表盘与 `museloop-server` 打包在一起，是交互式查看会话与终端最简单的表面。
它的搭建、远程访问与前端开发细节都在 [Web 界面指南](web-ui.md)里。
若想改为从 Kiro Crew 仪表盘查看和操控会话，请用 [Kiro Crew 指南](kiro-crew.md)里
介绍的 museloop Shelf 应用。

## Shell 命令行

脚本、CI、cron，或任何能执行 shell 命令的调用方，用 `museloop session` 命令。
`museloop launch` 创建会话，`museloop shutdown` 移除会话。
`museloop --skill` 打印面向智能体的操作指南（预检、启动、会话命令、状态、委派与安全），
`museloop <group> --help` 给出确切语法。
[会话管理 skill](../skills/museloop-session-management/SKILL.md)补充了 profile 发现与
worker 通信。

会话内委派方面，`museloop agent assign --description "Review tests"` 与
`museloop agent handoff --description "Review tests"` 可以给新 worker 的职责加个标签。
会话内的 MCP 工具 `assign`、`handoff` 与 `assign_elastic` 接受同样的可选 `description`
参数。它在创建时设置，会被规范化，并截断到 64 个 Unicode 码位；之后的任务与终端复用
都不会覆盖它。运维方可以在 Home 或 Agents 里编辑它。关于规范化、省略与 `null` 的区别、
编辑与幂等性，见[description 的规范契约](api.md#terminal-描述)。

`museloop agent assign`、`museloop agent handoff` 与 `museloop agent send-message`
把任务文本作为位置参数传入，或者在文本长到 shell 参数放不下时，从
`--message-file PATH` 传入（`-` 表示读 stdin）。文件按 UTF-8 读取，并恰好丢掉一个
结尾换行，所以编辑器写出的文件发送的文本与加了引号的参数一致。两种形式互斥，且必须
提供其中之一：

```bash
museloop agent handoff reviewer --message-file review-task.md --json
git diff | museloop agent send-message --message-file - --to "$SUPERVISOR_TERMINAL_ID"
```

## 远程机群

`museloop fleet` 与 `museloop worker` 管理不在本机上的智能体。这里其他每个表面都指向
身边的 `museloop-server`；这两个指向的是一个集群，其中每个智能体都在自己的 pod 里
拥有自己的 `museloop-server`。

有一处区别值得说清楚，因为两个命令只差一个词，而谁也干不了对方的活。
`museloop shutdown` 移除本机上的会话。`museloop fleet shutdown` 释放集群里的 worker，
其中的会话随 worker 一起消失。

在 museloop 文档里，「fleet」指三件不同的东西：由 `examples/fleet` 协调的机器
（`fleet.json`、`museloop-ops-mcp`）、`museloop fleet` 通过 worker broker 管理的
Kubernetes worker 集群，以及一个 `museloop-server` 能看到的会话与终端（AG-UI 里的
「fleet snapshot」）。本节指的只是第二件。

全部配置就是两个环境变量：

```bash
export MUSELOOP_ELASTIC_BROKER_URL=http://127.0.0.1:9890   # a port-forward is enough
export MUSELOOP_ELASTIC_BROKER_TOKEN=...
museloop fleet status
```

`museloop fleet status` 汇总机群状态，`museloop fleet shutdown` 清空它。
`museloop worker list` 列出 worker，而逐 worker 的动词——`status`、`send`、
`sessions`、`attach`、`logs`、`release`——就是把 `museloop session` 的那些动词指向
其中某一个。注意 `list` 读的是 broker 的租约记录，所以它也能回答一个已被删除的 pod
无法回答的问题：worker 为什么会消失。

集群那一侧是一个参考实现，而不是 museloop 的一部分：这些命令讲四条 HTTP 路由，
完全不懂 Kubernetes，所以任何提供这些路由的调度器都可以被它们驱动。见
[`examples/museloop-clusters/kubernetes/eks/`](../examples/museloop-clusters/kubernetes/eks/)
了解 broker、清单与契约本身。

## `museloop-ops-mcp` 服务器

`museloop-ops-mcp` 把 profile 安装、会话启动、会话查看这类运维操作暴露为带类型的
MCP 工具。当一个 museloop 之外的主智能体本来就会说 MCP、并且能从工具发现与结构化
参数中受益时，就用它。该 server 把操作转发给一个正在运行的 `museloop-server`；它
不取代会话内的 `museloop-mcp-server`。

先启动 `museloop-server`，再启动 MCP server。默认两者都用 `http://localhost:9889`；
当 museloop 使用自定义端点时，在 MCP server 的环境里设置 `MUSELOOP_API_HOST` 与
`MUSELOOP_API_PORT` 以保持一致。

对 Claude Code，把这个 stdio server 加进 `.mcp.json`：

```json
{
  "mcpServers": {
    "museloop-ops-mcp": {
      "command": "uvx",
      "args": [
        "--from",
        "git+https://github.com/musey168/museloop.git@main",
        "museloop-ops-mcp-server"
      ]
    }
  }
}
```

这是运维方的搭建方式：客户端跑在 museloop 之外，server 看不到
`MUSELOOP_TERMINAL_ID`，因此不需要任何授权。一个**确实**看到
`MUSELOOP_TERMINAL_ID` 的 `museloop-ops-mcp-server` 进程（即在 museloop 终端里启动的
那个）会受该终端允许名单的门控，并且需要 `@museloop-ops-mcp-server`；见
[工具限制](tool-restrictions.md#museloop-ops-mcp-server-单独门控运维控制面)。

对其他 MCP 客户端，配置等价的 stdio 命令：

```bash
uvx --from git+https://github.com/musey168/museloop.git@main museloop-ops-mcp-server
```

当前的工具按用途分组：

- Profile：`list_profiles`、`get_profile_details`、`install_profile`
- 启动与消息：`launch_session`、`send_session_message`
- 终端查看：`read_session_output`、`get_terminal_status`、`get_terminal_output`
- 会话生命周期：`list_sessions`、`get_session_info`、`shutdown_session`

已安装的[插件](plugins.md#mcp-工具接口)可以通过 `on_mcp_server` 在这个 server 上
注册额外的工具，那是与 `museloop-mcp-server` 同样遵守的钩子。

`launch_session` 会连同 `session_name` 与 `terminal_id` 一起返回解析出的 `provider`，
这样调用方可以在派活之前确认 worker 落在它要求的 provider 上。museloop 存储会话名时
会加 `museloop-` 前缀（`launch_session(session_name="acc-1")` 会创建
`museloop-acc-1`）；那些接受会话名的工具既接受存储后的名字，也接受你启动时传的裸名。

对客户端而言，MCP 工具发现是权威的。当 server 表面变化时，
[`ops_mcp_server/server.py`](../src/museloop/ops_mcp_server/server.py)里的声明就是
事实来源。

想跑一遍完整生命周期的可运行演示——发现、启动、轮询就绪、跟进、读输出、关停——见
[`examples/ops-mcp/`](../examples/ops-mcp/)。那里还记录了这条外部平面与会话内编排
之间的边界，以及 `launch_session` 因为在 provider 就绪之前就返回、所以必须轮询就绪
这件事。

按调用方选表面：

| 调用方 | 首选表面 |
|---|---|
| 浏览器里的人 | Web 界面 |
| Kiro Crew 仪表盘或 Kiro Crew 聊天里的人 | [museloop Shelf](kiro-crew.md) |
| Shell 脚本、CI 步骤或 cron 作业 | `museloop session` |
| 外部具备 MCP 能力的智能体 | `museloop-ops-mcp` |
| 能执行 shell 但不能用 MCP 的智能体 | 通过 skill 用 `museloop session` |
| 管理跑在集群里的智能体的运维方 | `museloop fleet` 与 `museloop worker` |
| 自定义应用 | [HTTP API](api.md) |

## 出站 event 插件

Event 插件是由 `museloop-server` 加载的 Python 扩展。它们订阅生命周期与消息事件，
并能把这些事件转发给聊天系统、日志、指标或其他目的地。它们是事件消费方，不是入站
管理协议。它们与[智能体插件](agent-plugins.md)无关，后者是技能与 MCP server 的可移植
打包。

安装、支持的事件、排障与编写方法由[event 插件指南](plugins.md)负责。
[`museloop-event-plugin` skill](../skills/museloop-event-plugin/SKILL.md)提供引导式的
脚手架。

## 相关阅读

- [Web 界面](web-ui.md)
- [Kiro Crew 与 museloop Shelf](kiro-crew.md)
- [HTTP API 与 PTY WebSocket](api.md)
- [Event 插件指南](plugins.md)
- [会话管理 skill](../skills/museloop-session-management/SKILL.md)
- [会话内 MCP 工具](../skills/museloop-supervisor-protocols/SKILL.md#core-mcp-tools)
- [assign 与 handoff 的选择](../skills/museloop-supervisor-protocols/SKILL.md#choosing-between-assign-and-handoff)
