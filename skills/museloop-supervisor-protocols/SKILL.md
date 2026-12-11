---
name: museloop-supervisor-protocols
description: 以监督者身份协调、委派和拆分 museloop worker agent 的工作。需要在 assign（异步、
  发后不管）与 handoff（同步、等结果）之间做选择，把任务分发给多个并行专家，管理基于 IDLE
  状态的收件箱投递，或排查 worker 回调为什么没到时使用。涵盖派发模式、结果收集和多 agent
  编排规划。不适用于 worker 侧的任务执行、创建技能、管理插件或会话生命周期
  （museloop launch/shutdown）。
compatibility: 需要 museloop-server 在 localhost:9889 上运行，并在 agent 上配置好 museloop-mcp-server。
---

# museloop 监督者协议

通过 museloop 监督 worker agent 时使用本技能。

本技能说明监督者应该如何派发工作、如何在 `assign` 和 `handoff` 之间做选择，以及如何在不阻塞
收件箱投递的前提下收回 worker 结果。

## 核心 MCP 工具

监督者通过 `museloop-mcp-server` 编排工作：

- `assign(agent_profile, message)` 用于异步工作，立即返回
- `handoff(agent_profile, message)` 用于同步工作，阻塞直到 worker 完成
- `send_message(message, receiver_id=None)` 用于直接发消息——`receiver_id` 默认是通过
  handoff/assign 创建你的那个终端
- `answer_user_prompt(terminal_id, answer)` 用于回复报告 `waiting_user_answer` 的 Hermes worker

你自己的终端 ID 在环境变量 `MUSELOOP_TERMINAL_ID` 里。museloop 会把它追加到被派发的任务
消息里，也会自动记录在 worker 终端上，所以你很少需要自己处理它。

## 自己干还是委派

委派有固定成本：消息路由、启动 worker、以及 worker 自己的验证。按任务形态来选：

- 改动小且规格完整、你能自己跑检查时，就自己做。例如改一行依赖下限再加一次重新锁定。
- 并行能省下墙钟时间、任务需要专家 profile、或独立复核值得等的时候，交给别人。

你所用 agent profile 的规则优先于这个经验判断：例如 `code_supervisor` 永远委派编码，自己不写
代码。

在 [#1119](https://github.com/musey168/museloop/pull/1119) 上实测过：同一个依赖下限改动，自己做
用了 1 分 18 秒，走编排器转给开发者席位大约 2 分 57 秒。两边产出的锁文件逐字节相同。委派
版本里的代码注释写得更好，这正是独立过一遍带来的价值。

## 坑点

| 错误做法 | 修正 |
|---------|-----|
| `assign` 之后还占着终端——循环轮询，或者跑 `sleep`/`echo` 干等。 | 当你的终端进入 **IDLE** 状态时，收件箱消息才会投递。先把所有任务派完，然后结束这一轮。 |
| 用 `assign`、`handoff` 或 `send_message` 去回复报告 `waiting_user_answer` 的 Hermes worker。 | 用 `answer_user_prompt(terminal_id, answer)`，并给出要提交的确切选项，比如 `1` 或 `o`。 |
| 因为"自己干还是委派"的经验判断允许，就自己做了一个小编码任务——但你所在的 profile 禁止这么做。 | 以 agent profile 的规则为准。例如 `code_supervisor` 永远委派编码。 |
| 把 `send_message` 回调当成工作已经落地的证明，其实 worker 写的是文件。 | 一开始就跟 worker 说清楚要交付什么，并要求在回调消息里给出**绝对路径**。 |
| 以为必须把回调说明手写进每一条被派发的消息里。 | museloop 会自动追加你的终端 ID，并把终端记录为 worker 的调用方。显式回调 ID 只是额外强调；只有当 `MUSELOOP_ENABLE_SENDER_ID_INJECTION=false` 时才必须写。 |

## 在 assign 和 handoff 之间选择

worker 应该独立推进、稍后再汇报时，用 `assign`。这是扇出任务或并行执行的常规模式。

下一步要等 worker 结果才能继续时，用 `handoff`。编排器会等它完成，捕获 worker 输出，直接返回
给监督者。

常见模式：

- 分析、调研，或者能并行的代码改动，用 `assign`。
- 生成报告、阻塞式的评审步骤，或者任何你需要拿到结果才能继续的任务，用 `handoff`。

## 基于 IDLE 状态的投递

被派发的 worker 通常通过 `send_message` 返回结果。这些收件箱消息会在监督者终端进入 IDLE 状态
时自动投递。

这意味着监督者应该：

- 先把所有计划中的 worker 任务都派出去
- 派完就结束这一轮
- 不要为了等待而跑占位用的 shell 命令

等待期间不要用 `sleep`、`echo` 之类命令占着终端。终端一忙，收件箱投递就会延后。

需要多个 worker 结果时，先全部派出去，然后结束这一轮。不要手动循环轮询。

## 回调模式

默认情况下，museloop 会把你的终端 ID 和回调说明自动追加到每一条被派发的消息里，并把你的终端
记录为 worker 的调用方——worker 可以直接用 `send_message` 回复，不需要 `receiver_id`。你不需要
手写回调说明。

你仍然可以在任务消息里写上明确的回调 ID 以示强调：

```text
Analyze dataset A. Send results back to terminal abc123 using send_message.
```

如果你的部署关掉了自动追加（`MUSELOOP_ENABLE_SENDER_ID_INJECTION=false`），就必须用上面这种
显式写法：结构性的调用方记录照常有效，但 worker 收不到消息里的提醒。

## 与监督者直接通信

需要联系已有终端而不是新建 worker 时，用 `send_message`。

例子：

- 把后续指示转达给你已经创建过的 worker。
- 把某个 worker 的结果转发给另一个协调终端。
- 给协作的监督者发一条简短的状态更新。

直接发消息时，要带上足够的上下文，让接收方不重读原始任务就能行动。

## worker 的交互式提问

Hermes worker 可能在审批提示或澄清选项处停下，并报告 `waiting_user_answer`。当 Hermes worker
处于该状态时，不要用 `assign`、`handoff` 或 `send_message` 回复它。用
`answer_user_prompt(terminal_id, answer)`，给出要提交的确切选项或文本，比如 `1`、`o` 或自定义
回答。

其他 provider 可能仍然在终端输出里给出提问，却不报告 `waiting_user_answer`。对这类 provider，
按你正在走的工作流，把提示当作普通终端输出来处理，用 `send_message` 或直接输入回复。

## 实用流程

1. 用 `assign` 派发异步 worker——回调路由是自动的（你的终端 ID 会被追加到消息里，并记录为
   worker 的调用方）。
2. 只有那些必须做完你才能继续的步骤才用 `handoff`。
3. 结束这一轮，好让异步 worker 的消息能被投递。
4. 消息到了之后，综合这些结果并继续走流程。

## 可靠性准则

- 明确告诉 worker 应当返回什么交付物。
- worker 创建文件时，要求它们在回调消息里返回绝对路径。
- 不要假设终端还忙着时结果也能被投递。
- 把编排说明和业务需求分开写，worker 才能把两者都解析干净。
