---
name: museloop-worker-protocols
description: 遵守 museloop 里被 assign 和被 handoff 任务的 worker 侧回调与完成规则。作为
  museloop worker agent 干活并收尾时使用：判断该调用 send_message（assign）还是直接返回结果
  （handoff）、选回调的 receiver_id、把文件和其它交付物报告给监督者时。不适用于监督者侧的
  派发（用 museloop-supervisor-protocols）或启动会话。
---

# museloop worker 协议

在 museloop 里作为 worker agent 干活时使用本技能。

本技能说明 worker 该如何理解被 assign 和被 handoff 的工作、什么时候该调用 `send_message`，
以及怎样干净地把结果报回去。

## 理解派发模式

worker 通过两种编排模式之一收到任务：

- `handoff`：阻塞式工作，编排器会自动捕获你的最终输出
- `assign`：非阻塞式工作，你必须主动把结果返回给发任务的终端

视 provider 和 museloop 的行为而定，handoff 可能在任务文本里被显式写明。例如，Codex worker
目前会收到 `[museloop Handoff]` 前缀，表示这次 handoff 是阻塞式的。别的 provider 可能只依赖
任务措辞和编排上下文。

## handoff 任务的规则

任务是阻塞式 handoff 时，把活干完，在正常回复里给出结果就行。编排器会自动捕获那个回复。

普通 handoff 收尾不要调用 `send_message`，除非任务明确要求额外的旁路通信。

## assign 任务的规则

任务是通过 `assign` 来的时，干完活把结果发回去：

1. 结果格式清楚、简洁。
2. 调用 `send_message(message=...)`——省略 `receiver_id` 时结果会路由到派发任务的终端
   （已记录的调用方）。这是可靠的默认做法。
3. 如果任务消息里写了别的回调终端（直接写明，或以 `[Assigned by terminal ...]` 这样的追加
   后缀出现），就把那个 ID 作为 `receiver_id` 传进去。

如果任务明确要求回调，写完正常回复就停下来是不行的。发任务的终端靠 `send_message` 才收得到
结果。

你自己的 `MUSELOOP_TERMINAL_ID` 标识的是你的终端，不是回调目标。永远不要把它当作
`receiver_id` 传出去。

## 消息格式

返回的结果要方便监督者合并进更大的工作流：

- 说明结果属于哪个任务或数据集
- 带上对方要的输出或交付物
- 消息要具体到对方不用重读整个任务就能动手

任务要求汇报进度时，进度更新也用 `send_message`。否则优先只在最后回调一次，把完成的交付物
一并给出。

## 文件与汇报纪律

任务要求创建文件时，先写好文件再报告完成。向监督者发回结果时带上文件的绝对路径，监督者才
能毫无歧义地接着往下走。

## 可靠性准则

- 任务里写了明确的回调终端时，先记下它的 ID 再开始干耗时的活；否则依赖默认路由（省略
  `receiver_id`）。
- `send_message` 可用且任务要求回调时，直接调用它，不要只以一段文字收尾。
- 回调消息保持结构化，监督者才能把它合并进更大的工作流。
- handoff 任务直接把完成的输出返回，让编排器负责投递。
