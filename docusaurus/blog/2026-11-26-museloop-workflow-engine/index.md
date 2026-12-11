---
title: "museloop 工作流如何扛过崩溃：引擎内部机制"
authors: [fanhongy]
tags: [deep-dive]
description: "走进一次 museloop 工作流运行：脚本子进程、运行日志、恢复时决定每一步的重放检查，以及排在最前面的人工审批。"
---

museloop 负责协调 AI 编程 CLI，让主管智能体把工作派给各专精一角的智能体。用过 `museloop workflow` 的话，你会碰到几个乍看有点怪的行为：新脚本的第一次运行会被带 `plan_id` 的错误挡回来；恢复运行时，已经跑完的步骤会被跳过，那些 `step()` 调用返回时带着 `replayed=True`；偶尔恢复会停下来，让你用 `--decide` 决定某一步怎么办。

这些行为来自两个设计目标。一个多步骤的智能体任务，崩了之后要能接着干，既不重做已经做过的部分，也不对看不见的部分瞎猜。同时，任何计划在人批准之前都不该运行。设想一条 12 步的评审流水线在第 9 步崩了，从头再跑一遍，前面 8 个跑完的步骤要付两次钱，最后发 PR 评论那一步也可能发两次。

museloop 的工作流用一个引擎解决这件事：记录每一步，恢复时重新判定每一步，判定不了的时候去问人。这篇文章讲这个引擎怎么工作，以及为什么这么设计。命令和参数见 [museloop 工作流参考文档](https://github.com/musey168/museloop/blob/main/docs/workflows.md)。

{/* truncate */}

下面讲的都是 museloop `v2.5.5` 的行为。

## 引擎必须保证什么

先弄清楚引擎承诺了什么，后面的实现就容易跟。这一节列出这些承诺，再引入全文会一直用的那个脚本。

### 五条保证

1. **隔离。** 工作流脚本跑在服务进程之外，只能通过 HTTP API 接触 museloop。服务端的环境不会渗进脚本。
2. **可持久。** museloop 会在步骤开始前记一次、结果落定后再记一次；如果写运行状态那行失败了、之后也没存下任何行，恢复时就把这步当作从未派发。
3. **恢复时忠实。** 已经完成的步骤不会因为意外再跑一遍。
4. **确定而非自主。** 某一步要不要重跑，由固定规则加作者自己的声明决定，不由模型判断。规则判不出来时，museloop 停下来问人。
5. **审批把关。** 脚本计划要跑，先得过审批。没有哪个 MCP 工具能给出这个审批；但默认关闭鉴权时，任何本地进程（包括带 shell 工具的智能体）都能执行 `museloop workflow approve <plan_id>`。打开鉴权后，审批需要 `museloop:admin` 权限。

后文讲的就是这几条各自靠什么维持。

### 贯穿全文的例子

这是一个小评审工作流：先规划评审，再每次并行两个评审智能体跑三路评审，最后在 PR 下发一条评论：

```python
from concurrent.futures import ThreadPoolExecutor
from museloop_workflow import step, emit_output, get_inputs, ShimError, ShimHTTPError

INPUTS = {"target": {"type": "string", "required": True}}
target = get_inputs()["target"]

# Reading and returning text has the same effect when repeated.
plan = step("claude_code", "reviewer", f"Read {target} and list what to check.",
            step_id="plan", recovery="idempotent")

def review(check):
    try:
        h = step("claude_code", "reviewer",
                 f"Review {target} for {check} only. Plan:\n{plan.output}",
                 step_id=f"review-{check}", recovery="idempotent")
        return check, h.output
    except ShimHTTPError as exc:
        if exc.status == 409:
            raise                      # a stop or a divergence: never absorb it
        return check, f"ERROR: {exc}"
    except ShimError as exc:
        return check, f"ERROR: {exc}"  # timeout or transport: keep the survivors

with ThreadPoolExecutor(max_workers=2) as pool:
    findings = dict(pool.map(review, ["style", "security", "performance"]))

# Posting a comment changes the outside world. Ask before doing it again.
posted = step("claude_code", "developer", f"Post one PR comment summarising: {findings}",
              step_id="post-comment", recovery="manual")

emit_output({"findings": findings, "comment": posted.output})
```

这是段草图，不是仓库里的某个文件。最接近的已发布示例是
[`examples/workflow/`](https://github.com/musey168/museloop/tree/e2f2978c26c1b50cee2db90b524e7656ef64f46f/examples/workflow)，
形状一样，也是先规划再扇出。

## 一次运行的结构

一次工作流运行由两个进程和一个数据库组成。这一节讲它们怎么分工、脚本能拿到什么，以及 museloop 怎么挡住旧的那份脚本继续动手。

![museloop 工作流运行的架构](./architecture.svg)

### 脚本跑在 museloop 之外

启动运行时，museloop 把你的脚本拉成一个独立的操作系统进程，绝不在服务进程内部跑它。脚本的环境是从零构造的，不是从服务端复制来的，里面只有六个变量：`MUSELOOP_WORKFLOW_RUN_ID`、`MUSELOOP_WORKFLOW_GENERATION`、`MUSELOOP_API_BASE_URL`、`MUSELOOP_WORKFLOW_INPUTS`、`PATH` 和 `HOME`。恢复运行时再加一个 `MUSELOOP_WORKFLOW_RESUME`。别的什么都不越界，所以服务端环境里的密钥不会漏进脚本。

脚本只通过 HTTP 和 museloop 说话。`museloop_workflow` 这个包（也就是 shim）是个只依赖 Python 标准库的薄客户端。每次 `step()` 调用对应一次 `/terminals/run-step` 请求；除非要重放这一步，否则服务端会为它开一个智能体终端。linter 会拒绝任何 import `museloop` 的脚本，那样等于把服务端代码塞进了你的进程。shim 只是方便，不是必须：[示例之一](https://github.com/musey168/museloop/blob/e2f2978c26c1b50cee2db90b524e7656ef64f46f/docs/examples/loop_raw_http_example.py)用裸 `urllib` 打同一个端点。

shim 从不自动重试某一步。请求失败且结果未知时，重试有可能让智能体把同一件事做两遍。所以 shim 把失败原样交回脚本，要不要再来一次留给恢复阶段决定——那时候 museloop 有运行日志可查。

### 世代栅栏

每次运行都有一个世代号，脚本发出的每个请求都带着它和运行 ID。恢复和取消都会把世代号往上抬。服务端启动某一步之前，会把请求里的世代号跟日志里的比一比，世代号更旧的请求直接以 `409` 拒绝。

这在进程活得比运行久的时候才显出意义。被取消的脚本可能还在收尾一个循环，崩掉那次的脚本也可能还活着。它接下来的 `step()` 调用带着旧世代号，于是被栅栏挡在外面，不会在新一轮旁边再拉起一个智能体。

还有一种情况，光靠数字不够。脚本还在跑的时候服务端重启了，世代号仍然对得上，但服务端已经不知道这次运行是谁发起的。这一步同样会被拒绝，`museloop workflow resume` 会从日志里把这次运行重新绑上。

## 日志记了什么

正常跑完的每一步都会在 SQLite 日志里留下行。这一节讲一步是怎么被写进去的、为什么分成两次写，以及事件日志保留哪些内容。

![一个工作流步骤的生命周期](./step-lifecycle.svg)

### 一步写两次

日志是运行的唯一事实来源。服务端为图快会留一份内存副本，但重启后这份副本是从日志重建出来的。

每一步分两段写。先在智能体启动之前，`begin_step` 尝试写一行 `running` 状态，同时带上这一步的指纹（这次调用要做什么的哈希，后文再讲）。等智能体跑完，`settle_step` 用一条 SQL 语句把最终状态、尝试次数、结果、输出和错误一起写下去。

分开写正是关键。智能体还在干活时服务端挂了，那行只到 `running`，意思是「已派发，结果未知」，绝不会出现标着 `completed` 却没有结果的情况。

第一次写是插入行；如果行已经在，就改成更新，所以同一步被再次派发时也走同一条路径。最后那个子句[决定这一行保留哪个指纹](https://github.com/musey168/museloop/blob/e2f2978c26c1b50cee2db90b524e7656ef64f46f/src/museloop/services/workflow_journal.py#L1222-L1225)：

```python
"call_fingerprint = CASE "
"WHEN workflow_run_step.state != 'completed' "
"THEN excluded.call_fingerprint "
"ELSE workflow_run_step.call_fingerprint END",
```

这个 `CASE` 会保留已完成那一行的指纹，因为那个指纹是对着真实结果记下来的。行没完成过，就记新一次调用的指纹，这样重跑的一步才是按实际跑过的东西来判定。

尝试次数由 SQL 自己维护：第一次落定为 `1`，之后每次加一。服务端内存里的计数器重启后从零开始，要是让它来写次数，计数反而会往回退。

### 事件日志

除了步骤行，YAML 引擎的运行还会维护一份只追加的事件日志：`run.started`、`step.attempt.started`、`terminal.created`、`step.completed`、`run.failed` 等等。每次运行有自己独立的事件编号序列。`museloop workflow events <id>` 可以实时跟这份日志。脚本运行不写事件，要看进度用 `museloop workflow status <id>` 或者运行视图。

事件要是丢了，服务端会显式发一个表示缺口的事件。客户端不会靠编号缺失去猜有没有丢，因为两边各猜各的，结果可能不一致。

输出采集默认关闭，所以事件日志只留元数据：状态、耗时、错误类型，输出一律用摘要代替。有两样东西保留原文而不是摘要。一是每一步的最终答复，存回它所在的那一行，做过脱敏并截断在 32 KiB，因为重放返回的就是它。二是运行的输入，按原样保存，所以要传密钥就传密钥的名字，别传密钥本身。服务启动时会清理旧运行：超过 30 天的，或者排在最近 100 次之外的。

## 恢复：脚本重跑一遍，决定权交给服务端

日志的价值在恢复这一步才体现出来。这一节讲 museloop 怎么认出见过的步骤、对每一步问哪四个问题，以及开头的例子崩了之后会怎样。

### 整个脚本会重跑一遍

`museloop workflow resume <run-id>` 不会跳到失败的那一步。它把脚本的一份冻结副本从头跑一遍，换一个新的世代号。每个 `step()` 调用都发出真实请求，和第一次运行时完全一样。shim 里没有 `if resuming:` 这种分支，你也别写。变的是服务端拿到每个请求之后怎么处理。

为了认出某一步，服务端会算出这次调用的指纹：按固定顺序取十个字段，做一次 SHA-256 哈希。字段依次是 provider、智能体配置档案名、提示词、模型、engine、允许的工具、工作目录、worktree 标志、终端复用标志和超时时间。值以 `v2:` 开头，这样存下来的指纹能说明自己出自哪套哈希方案。

指纹里只有配置档案的名字，没有它的内容。改了配置档案，已完成的步骤照样按旧结果重放。不过在开启审批的情况下，下一个要拉起这个配置档案的步骤会被拒绝，你得换一次新的运行（见后面的计划审批）。

### 四个问题，按顺序问

对每一步，服务端读出日志里对应的那一行，按顺序问四个问题。第一个能定下这步走向的回答说了算。

![重放检查拆成的四个问题](./replay-check.svg)

1. **这一步以前跑过吗？** 没有对应的行，或者你明确让 museloop 重跑，这一步就执行。
2. **它跑完了吗，结果 museloop 读得到吗？** 行还停在 `running`，说明结果未知。只有作者声明过重跑安全，这一步才会再跑；否则 museloop 停下来问你。行是完成了但结果读不出来，同样停下来问。
3. **还是同一步吗？** museloop 先确认存下来的指纹是不是当前哈希方案算的。不是的话没法比较：声明过重跑安全就再跑一遍，没声明就问你。两个指纹对不上，说明脚本在这一步变了，整个运行以 `ReplayDivergenceError` 失败。
4. **存下来的结果能顶替一次新运行吗？** 步骤失败过、存的文本被截断或脱敏过、或者作者标了 `manual`，都不行，这些情况停下来问你。其余情况直接返回存下的结果，什么都不跑，这就是重放。

简单说：能证明的，museloop 重放；你声明过安全的，它再跑一遍；剩下的都问你。脚本变了，运行就停。

顺序是刻意的。museloop 先问「这条记录能不能信」，再问「对不对得上」，这样真相其实是「我们判断不了」的时候，不会被报成「你的脚本变了」。用 `skip` 解除一次停止（意思是「用存下来的结果」），放开的也只有最后那个问题，脚本变了照样会明确失败。

连日志本身都读不到时，museloop 不会退回去直接跑这步。那正好会在恢复存在的意义最明确的情况下重做已经完成的工作。这种情况下错误会直接抛给你。

### 例子崩了之后

假设 `museloop-server` 在 `review-style` 刚跑完、`review-security` 还在跑、`review-performance` 还没开始的时候停了。重新启动服务后执行 `museloop workflow resume`：

- `plan` 和 `review-style` 的指纹对得上、也有结果：**重放**（第 4 个问题）。对应的 `step()` 调用返回时带着 `replayed=True`。
- `review-security` 状态是 `running`，声明是 `idempotent`：**重新执行**（第 2 个问题）。
- `review-performance` 从没开始过：**执行**（第 1 个问题）。
- `post-comment` 还没有对应的行，正常执行。

换个情况：如果崩溃发生在 `post-comment` 正在跑的时候，评论到底发出去了没有？museloop 不知道，而 `manual` 的意思正是不要猜，所以第 2 个问题会让运行**停在**这一步。

在脚本里，一次停止表现为 `409` 错误。让它往上抛——这就是 `review()` 遇到 `409` 时重新抛出，而不是当成超时处理的原因。

你去看那个 PR，没看到评论，于是这样恢复：

```bash
museloop workflow resume <run-id> --decide post-comment=rerun
```

这个决定只授权一次尝试。这次尝试要是也崩了，下次恢复还会再问一次，授权不会顺延到后面的恢复里。另一个决定 `skip` 是接受某一步存下来的结果，适合那种其实跑完了、只是因为标了 `manual` 才停下的步骤。

### 什么会让脚本分歧

同一个 `step_id` 上指纹变了，这一步就分歧了。常见原因是不确定的脚本：提示词里带了 `datetime.now()`、没设种子的随机选择、或者 `uuid4()` 生成 ID。恢复时这些会产出不一样的提示词，运行以 `ReplayDivergenceError` 失败，而不是悄悄跑去干另一件事。linter 之所以在脚本 import `random`、`secrets`、`time`、`datetime`、`uuid` 时报警，就是因为这个。

扇出有自己版本的问题。不显式给 `step_id` 的话，shim 会按 `call-1`、`call-2` 这样给调用编号。这个计数器在多线程下是安全的，但哪个调用拿到哪个编号由线程调度决定。恢复时，一个评审可能顶着另一个评审的编号出现，指纹随之不同，脚本其实一个字没改，运行却以 `ReplayDivergenceError` 失败。所以每个并发调用都要有稳定的 `step_id`，比如 `review-security`，由字母、数字、`_` 和 `-` 组成，最长 64 个字符。

## 恢复策略是声明，不是授权

每个 `step()` 调用里的 `recovery=` 参数，是「确定而非自主」这条原则体现得最明显的地方。某一步能不能重复执行，museloop 从不自己判断，由作者声明，那四个问题照着声明行动。

| 取值 | 你在声明什么 |
| --- | --- |
| `idempotent` | 再跑一次和跑一次效果相同。 |
| `reconcile` | 再跑之前需要先做一次对账。这个还没实现，目前按 `idempotent` 处理。 |
| `manual` | 这一步别替我做主，停下来问我。 |
| *(none)* | 什么都没声明。仍然允许重放；要再跑一遍会停下来问你。 |

museloop 看不见一步对外界做了什么，所以它不去核实这句声明，只是照着做。给发邮件的步骤声明 `idempotent`，那一步崩了之后恢复，邮件就会照声明再发一遍。如果你证明不了一步重跑是否安全，`manual` 是诚实的选择，代价只是恢复时多问一个问题。

你也可以什么都不声明，改调 `run_step` 而不是 `step`。这跟 `manual` 不一样：没有策略的步骤仍然可以重放，但 museloop 不会不问就再跑一遍。`step()` 则要求必须写策略，linter 会拦下漏写的调用。

## 计划审批：人来签字放行

恢复保护的是已经跑过的工作，审批保护的是第一次运行。这一节讲审批覆盖什么、为什么没有 MCP 工具能给出审批，以及审批管到哪里为止。

### 计划标识覆盖什么

脚本运行启动时，museloop 会冻结一份执行清单（记录这次运行要执行什么），并从中算出一个 `plan_id`，形式是 `plan-v2:<digest>`。对脚本来说，进去的是脚本源码的哈希、解析后的输入、工作目录的状态（Git 仓库里是提交号和 worktree 改动），以及每个已安装智能体配置档案的摘要。这些里面任何一样变了，`plan_id` 就变。

它和步骤指纹不是同一个哈希，原因很简单。脚本里的步骤要等 Python 跑起来才存在，审批的时候还没有步骤列表可哈希。提示词仍然算数，因为它们就在源码里。

配置档案的摘要覆盖所有已安装的配置档案，不只是脚本里点名的那些，理由一样：没人能提前知道脚本会用上哪几个。

### 第一次运行会被拒绝

`plan_id` 要等运行算出来才存在，所以新的或改过的计划根本没法提前审批。第一次运行被拒绝是设计如此：

```bash
museloop workflow run review --run-id review-1 --input target=src/app.py   # 403 approval_required, carries the plan_id
museloop workflow approve plan-v2:<digest>                                  # a human, at their own terminal
museloop workflow run review --run-id review-1 --input target=src/app.py   # runs
```

给审批的只有 CLI 命令，没有能给审批的 MCP 工具。这个不对称是刻意的。默认关闭鉴权时，任何本地进程（包括带 shell 工具的智能体）都能执行 `museloop workflow approve <plan_id>`；打开鉴权后，审批需要 `museloop:admin` 权限。撞上拒绝的智能体应该把 `plan_id` 报给你，然后停下来。

审批默认开启，只有服务端的 `settings.json` 能把它关掉。`MUSELOOP_WORKFLOW_REQUIRE_APPROVAL` 这个变量只能开不能关——要是它也能关，任何能设环境变量的进程都能把检查关掉。审批不能撤销也不能修改，所以一次已有的审批永远不会被挪用到改过的计划上。

### 运行期间记忆是冻结的

脚本运行在第一个智能体终端那里解析一次 museloop 记忆，把脱敏后的副本存进清单。这次运行之后的每一步、以及每次恢复，拿到的都是同一份字节。崩了之后再改记忆，不会改变恢复后的运行看到的东西。[记忆那篇](https://musey168.github.io/museloop/blog/2026/10/08/museloop-memory-design#让工作流重放保持一致)解释了为什么重放不能把旧输入和新事实混在一起。

### 审批管不到的地方

审批是同一用户下的本地控制手段，不是权限边界。museloop 以你的身份运行，一个执意为之的本地进程就能改设置或者改审批存储。这道闸门保证的范围要窄一些：改过的脚本、改过的输入、改过的仓库或者被换掉的工作目录，不能借着为别的东西给出的审批悄悄跑起来。

有些启动时才读的东西不在 `plan_id` 里：记忆内容、museloop 托管的 `.env` 文件里的值、已安装的技能，以及对部分 provider 而言 agent plugins 在启动时加进来的 MCP 服务器。已经审批过的计划再来一次新运行，会看到这些变化，不再问一次。参考文档里列了全部情况。

## 代价与限制

这个引擎要你付出一些东西，自己也有漏洞。集中列一下：

- **确定性得你保证。** 重放检查有多可靠，取决于你的脚本有多稳定。ID 和提示词要从输入推导，绝不要从时钟取。
- **审批的范围偏宽。** 安装或改动任何一个智能体配置档案，所有 `plan_id` 都会变，于是每个计划都得重新审批。这是没法提前知道脚本步骤所付的代价。
- **两块还没做完。** `reconcile` 目前和 `idempotent` 表现完全一样。YAML 这一层只跑普通序列，它的 `parallel`、`pipeline`、`loop` 三种模式能通过校验，但跑不起来。
- **目录身份有个漏洞。** 在 Git 之外，工作目录靠设备号和 inode 来认。把它删掉再在同一个路径重建，可能复用同一个 inode，审批也就还在。
- **长时间运行需要合适的配置。** 工作流步骤优先用 `claude_code` 这种无头 provider。从智能体里发起长任务，用 `workflow_start` 启动再轮询，因为阻塞式的 `workflow_run` 工具受 MCP 宿主自身超时限制。

工作流已经在承载真实工作了：[museloop 怎么交付了 32 个经过评审的 PR](https://musey168.github.io/museloop/blog/2026/11/01/32-reviewed-prs-from-my-phone)那篇里的独立评审，就是作为 museloop 工作流跑的。

## 小结

一个 museloop 工作流就是一段 Python 脚本，由 museloop 当作独立、带栅栏的进程来跑。每一步在跑之前和跑之后都会记进日志。每次恢复都把脚本从头再跑一遍，服务端用同一套四个问题对着日志判定每一步，从不靠判断。恢复策略补上 museloop 看不见的那一个事实，人工审批则挡在写好的计划和它的第一次运行之间。两者合起来，让一个长任务可以在中途失败后从断点接着做，做完的部分不重做。

## 关于作者

Stan Fan（`fanhongy`）是 AWS 的解决方案架构师。他和团队一起做智能体系统和开发者工具，
特别关注智能体怎么在跨会话、跨模型、跨工具的情况下稳定地积累和复用上下文。
