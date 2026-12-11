---
name: museloop-workflow
description: 编写并运行 museloop 的 Python 工作流脚本——由 `museloop workflow run` 执行的多步骤、
  带参数、可扇出的编排。用户想要可重复的多步骤任务时使用（例如对一堆文件做数据分析、
  一条评审流水线、一次带参数的批量处理）。用户说「写一个 museloop 工作流脚本」
  或「对每个文件都做一遍」，或者问「恢复的运行为什么以 409 中止」时也用本技能。
  编写阶段止于一个通过校验的脚本文件；运行是另一件事，需要用户批准。
---

# museloop 工作流

museloop 工作流是一个**Python 脚本**：你编写它、校验它，然后——只有在征得用户同意之后——
用 `museloop workflow run` 运行它。每个脚本通过 museloop 的共享底座驱动一个或多个助手的*步骤*，
你可以把工作扇出到多个助手、收集它们的结果，并恢复一个被中断的运行。

> 作为编写者，你的职责止于**磁盘上一个通过校验的脚本文件**。编写不等于运行工作流。
> 当你只是把脚本写出来时，绝不能声称工作流已经跑过或将要运行。运行是独立的步骤，
> 必须由用户批准（见生命周期步骤 c）。

## 何时使用

用户要求**搭一套或跑一套多步骤 / 带参数的工作流**时用本技能——例如：

- 「分析 `reports/` 下的每个文件并总结结论。」
- 「跑一条评审流水线：先实现，再评审，再验证。」
- 「同样的批量任务，但每次换一个输入目录。」

如果只是一次性的单次助手调用，你不需要工作流。工作流在有多个步骤、需要扇出、需要参数化、
或者需要恢复时才划算。

## 脚本 API

脚本从 `museloop_workflow` 包导入。这个包**只在脚本子进程里**运行，不导入 `museloop.*`
的任何东西——它通过 HTTP 和 museloop 说话。它的公开接口：

- `step(provider, agent, prompt, *, recovery, step_id=None, timeout=None, **opts) -> StepHandle` —
  运行一个助手步骤，并**声明**重跑它意味着什么。`recovery` 是仅限关键字的参数且没有默认值，
  所以不传它会在调用处抛 `TypeError`。在选定取值之前先看下面的「声明恢复策略」。
- `run_step(provider, agent, prompt, *, step_id=None, timeout=None, **opts) -> StepHandle` —
  同样的调用，但**不声明任何策略**。两者唯一的差别就是这个。传给 `run_step` 的 `recovery=`
  会落进 `**opts`；服务端会校验它，shim 不会——见下文。
- `StepHandle` 有**五个**字段：`.step_id`、`.terminal_id`、`.output`、`.status`、`.replayed`。
  **`.replayed` 限定 `.terminal_id` 的含义。** 它为 `True` 时，服务端返回的是存好的结果，
  什么都没跑，而 `.terminal_id` 是原始那个 id——它指向一个**已经不存在**的 terminal。
  这个标志是你和「拿着一个死 id 去读、去写、去等」之间唯一的东西，所以在碰 `.terminal_id`
  之前先看它。存好的那次尝试在 terminal 出现之前就失败时，重放出来的 `.terminal_id` 是 `None`。
- `get_inputs() -> dict` — 本次运行解析出的输入（见「带参数的工作流」）。没声明任何输入时
  返回 `{}`；缺失时不会抛异常。
- `emit_output(value)` — 打印运行级的 `MUSELOOP_WORKFLOW_OUTPUT:` 哨兵（也就是本次运行的返回值）。
- `ShimError`（以及 `ShimIdentityError`、`ShimTransportError`、`ShimHTTPError`）——`step` 和
  `run_step` 会抛的失败层级。失败原样透出——shim 从不重试。带非空字符串 `detail.kind`
  的结构化 HTTP 错误会打印成 `run-step returned HTTP <status> (<kind>): <message>`
  （没有 message 后缀时省略）；非结构化错误保留原来的 `run-step returned HTTP <status>` 文本。

## 声明恢复策略

`recovery=` 是**你对这个步骤的声明，仅此而已。** museloop 没有机制能证明一个步骤对外界做了什么，
所以它不能也不会核对这个声明。恢复策略**声明的是重跑这个步骤意味着什么；它从不授予许可。**

三个取值，都是你在做陈述，不是在获取保护：

| 取值 | 你在断言什么 |
| --- | --- |
| `"idempotent"` | 重跑这个步骤和跑一次效果相同 |
| `"reconcile"` | 重跑它之前需要先做一次对账（**暂缓**——目前 museloop 的处理与 `idempotent` 完全一样） |
| `"manual"` | 这一步不要自己拿主意——停下来问 |

**`"idempotent"` 不授予任何东西，也不保护任何东西。** 它不会让一个步骤变得可以安全重跑；
它只是告诉恢复闸门：*你*认为它已经可以安全重跑——于是凡是闸门原本会停下来问人的地方，
它会凭你的一句话把步骤重新执行一遍。你在一个要刷卡、发邮件或开工单的步骤上声明它，
museloop 就会照你说的再刷一次卡。如果你没法证明这个步骤可以安全重复，`"manual"` 才是诚实的声明。

不声明策略是**第四种、独立的状态**——它绝不会被悄悄当成 `"manual"`。
有意识地用 `run_step` 来表达它：没声明的步骤照样能重放（重放不执行任何东西），
但在该重新执行的地方它会停下来等人。

**`run_step` 上的 `recovery=` 是后置检查，不是完全不检查。** `run_step` 没有 `recovery` 参数，
所以这个值搭着 `**opts` 送到服务端，服务端会存下它、让恢复闸门认它，
并且**对未知取值返回 `422`**——这条路由把这个字段定义成封闭的策略枚举。
`run_step` 缺的是 `step()` 的客户端检查：后者会在*任何 HTTP 尝试之前*拒掉坏值；
在 `run_step` 上，写错取值会变成那个步骤在运行中途失败。两个入口的取值都不是由 `validate`
检查的（lint 器看到的是关键字，不是它的内容），所以 `validate` 把 `run_step` 这种写法报成
`unenforced-recovery-policy`。用 `step()` 声明，用 `run_step` 只表示「什么都不声明」。

## 生命周期

整个顺序：**描述 → 编写 → 校验 → 提交计划 → 批准 → 运行 → 观察**。**任何一步都不能跳过**——
校验是强制的，批准是人类的行为，运行前你必须询问用户。

**Python 就是格式。** 你从来不需要在 YAML 和 Python 之间做选择，也绝不询问用户：
你编写的工作流就是 Python，没有例外。（YAML 工作流仍然*可以运行*——它们比这更早——
但不会再有新的 YAML 流程被生成。）

### a. 编写

**通过 museloop 创建规格文件，不要自己动手写文件。**

```
museloop workflow create <name> --from-file ./draft.py     # human at a terminal
workflow_create(name="<name>", source="<the Python>")  # agent, via MCP
```

两者都返回 `path` 和一个 `content_hash`——**把哈希留好**，因为 `museloop workflow update` /
`workflow_update` 需要它来证明你改的正是你上次读的那一版。

工作流**按文件名主干运行**（`<name>`），所以名字必须是不带路径的纯主干——**不能有路径分隔符**，
不能带目录前缀。

走 `create` 而不是自己往 `~/.museloop/workflows/` 里写，能拿到三个只在这条路径上才存在的检查：
写入被限制在目录内且有大小上限，校验与索引和写入是原子操作，
而且**同名跨层冲突会在写入任何东西之前就被拒绝**。最后一条比听上去更重要：
在已有的 `<name>.yaml` 旁边直接写一个 `<name>.py` 会*成功*，
然后每次运行或查看 `<name>` 都会因为层冲突失败——文件一落地就变成了够不到的东西。

### b. 校验（强制闸门）

你可以 lint 一份**还不在磁盘上**的草稿，这也是最省事的顺序——先校验，再改，再创建：

```
workflow_validate(source="<the Python>")               # agent: no file needed
museloop workflow validate ~/.museloop/workflows/<name>.py   # a spec on disk
```

`create` 和 `update` 在服务端也会 lint，并且**拒绝写入**有阻断性错误的规格，
所以先校验能省一次往返，而不是替掉一次检查。

继续之前把**每一条**发现都修掉——lint 的这些发现是**承重的**，不是风格挑刺：

- **`import museloop` 是禁止的。** 脚本跑在独立子进程里，
  只能通过 HTTP（`museloop_workflow` shim）访问 museloop。导入服务端包会破坏这条边界。
- **`random` / `time` / `datetime` / `uuid` 的警告。** 恢复会**从头重新执行脚本**，
  并重放已记账的步骤结果。任何在顶层算出来的非确定性值在重放时都会不同，
  从而抛 `ReplayDivergenceError`。让脚本保持确定性：id 从输入推导，不要从时钟或随机数来。
- **`missing-recovery-policy` 是阻断性 ERROR。** 没有 `recovery=` 关键字的 `step()` 调用
  通不过校验——函数签名要求有它，lint 器也要求。相关但不停阻断的有两个警告：
  `unverifiable-recovery-policy`（`step()` 调用传了 `**kwargs`，lint 器看不到里面有没有策略）
  和 `unenforced-recovery-policy`（`recovery=` 写在 `run_step` 上，恢复时会被认，
  服务端也会用 `422` 校验，但发出去之前客户端不检查）。见上面「声明恢复策略」。

### c. 询问用户——绝不自动运行

脚本层会执行生成的 Python 代码。**绝不在没有用户明确批准的情况下运行工作流。**
把校验过的文件给用户看，得到批准再做步骤 d–e 的事。

在步骤 d **之前**问，不要在它之后问：步骤 d 是靠*尝试运行*来得知计划标识符的，
而如果那个计划碰巧已经被批准，这次尝试不会停下——它会执行。

### d. 提交计划并取得批准

**一个新建或改动过的工作流，首次运行会被拒绝，这是设计使然。** *计划标识符*是在运行开始时
根据一切会影响执行的东西算出来的，所以在你尝试运行之前它并不存在——被拒绝正是你得知它的方式。

尝试运行。如果被拒绝，响应会告诉你是下面两种情况中的哪一种，以一个**字段**给出——
读字段，别读句子：

| `class` / `kind` | 发生了什么 | 怎么办 |
| --- | --- | --- |
| `approval_required` | 这个计划还没有批准 | 把 `plan_id` 呈现给用户，然后**停止** |
| `plan_identity_unavailable` | museloop 无法为当前工作目录算出计划标识符 | 没有东西可批准；照 `message` 处理，只有它明说可以重试时才重试，否则告诉用户 |

遇到 `approval_required`，把标识符和那条授予批准的命令给用户看：

```
museloop workflow approve <plan_id>
```

然后**停止并等待**。不要重试运行，不要轮询等批准出现，也不要去寻找授予批准的工具——
**刻意没有这样的工具。** 一个能批准自己刚写下的计划的助手，会让它存在的那个场景彻底失去意义。
批准是人类在人类终端上做的动作。

批准之后，再跑一次就会继续。批准绑定脚本、它的输入、工作目录的状态和已安装的助手 profile 集合：
改动其中任何一项，下一次运行都需要自己的批准。改动或安装**任何**助手 profile
都会改变所有计划的 `plan_id`，不只是提到它的那些计划。改动 museloop 记忆、
改动某个 profile 引用的受管 `.env` 值、改动已安装的技能或插件 MCP server，都不会改变 `plan_id`，
所以同一个计划之后运行时不用再问。你每次改动这些内容时都要告诉用户。

> **这个暂停不是缺陷，它也不会让 FR-10 失败。** 这条需求的失败条件是*要求用户选择格式*——
> 而这从来不会发生，因为 Python 就是格式。由人类批准即将在自家机器上执行的内容，
> 正是这条需求在正常工作。

### e. 运行：使用明确且事先公布的 run-id

开始之前先公布 run-id，用户才能取消它：
「开始运行 `kb-1`——用 `museloop workflow cancel kb-1` 取消。」

按运行的触发方式选择调用形式，因为这两条路径的客户端上限差别很大：

- **`museloop workflow run`（CLI）** 提交运行，打印 run id，然后轮询跟到结束。
  `completed` 时退出码 0，`failed` 或 `cancelled` 时退出码 1。
  没有哪个单次请求需要撑完整场运行。**Ctrl-C 只是脱离，不会取消**：运行在服务端继续，
  `museloop workflow wait <id>` 可以重新接上。
  - `--detach` 提交后打印 id，不跟踪，直接退出 0。
  - `--wait` 是完全阻塞的路径。它把一个请求一直挂到运行结束，
    客户端 socket 超时是 **~8820s（约 2.45 小时）**，也是唯一一种 `--json`
    会返回完整 `WorkflowRunResult` 的 `run` 形式。
- **`workflow_run` MCP 工具** 会阻塞，且受**MCP 宿主自身的单次工具调用超时**限制——
  这是取决于宿主的、更短的上限，可能会**丢掉一次长时间阻塞调用及其返回值，
  即使服务端的运行还在继续**。

所以：

- **短运行**：调用 `workflow_run` MCP 工具（阻塞）并直接读结果。
- **助手发起的长运行**：不带阻塞地提交，然后轮询。走 MCP 时，用事先公布的 run id
  调 `workflow_start`，再 `workflow_status` 或 `workflow_wait`，最后 `workflow_result`。
  从 shell 走：
  ```
  museloop workflow run <name> --run-id <id> --detach
  museloop workflow status <id>
  museloop workflow result <id> --json
  ```
- **用户在自己终端里跑长运行**：直接 `museloop workflow run <name> --run-id <id>` 就行；
  它会跟踪运行，Ctrl-C 只是脱离。

### f. 恢复

```
museloop workflow resume <run-id>
```

恢复会**从头重新执行脚本**——步骤 b 的确定性警告说的就是这件事——
服务端则对每个到达的步骤调用单独做决定。绝不要假设你的顶层代码不会被重跑。
每个步骤落在三种结果之一：

- **replayed**——返回存好的结果，**什么都不跑**。`StepHandle.replayed` 是
  `True`，它的 `.terminal_id` 指向一个已经不存在的 terminal；如果存好的那次尝试在 terminal
  出现之前就失败，它则是 `None`。
- **executed**——这个步骤真的又跑了一遍。
- **halted**——museloop 不愿独自决定这一步，于是运行停在那里等人。

还有第四种结果终结的是整个运行，而不是单个步骤：如果脚本在某一步的键上变了，
那一步就**发散**了，运行会以 `ReplayDivergenceError` 失败。确定性脚本（见步骤 b）恢复得很干净；
非确定性的会发散。

#### 解除停机

停机会以 `ShimHTTPError` 的形式到达脚本，`.status` 是 `409`，`.body` 里标明
`kind: "decision_required"`、对应的 `step_id` 以及是什么条件让它停下来的；
`str(exc)` 现在会同时显示 `(decision_required)` 和消息本身。
一个步骤会在这些情况下停机：它被派发出去了却始终没有落定，且没有声明的策略允许重新执行；
它存好的结果读不出来；它记录的来源在当前方案下无法核验；
或者它的编写者声明了 `recovery="manual"` 并要求人工过目。

做法是给每个停机的步骤指定一个决定，然后再次恢复：

```
museloop workflow resume <run-id> --decide <step_id>=rerun   # re-execute that step
museloop workflow resume <run-id> --decide <step_id>=skip    # accept its stored result
```

`--decide` 可以重复给，每个停机步骤一个。

**一个决定只授权一次尝试。** 如果那次尝试在落定之前崩了，
下一次恢复会重新发问，而不是拿旧的授权去重跑。授权不会延续——
绝不要把一个 `rerun` 当成后续恢复的长期授权告诉用户。

**绝不要用一个笼统的 `except ShimError` 吞掉停机**（见 R4）：`ShimHTTPError` 是
`ShimError`，所以一个包住步骤的兜底捕获会一起吞掉恢复时抛的 409——运行于是带着一个哨兵结束，
而那本该由人做决定的地方，结果被人替了。`.status == 409` 时要重新抛出。

### g. 观察——根据字段而不是消息来决定恢复还是修复

```
museloop workflow result <run-id> --json
workflow_result(run_id="<run-id>")
```

失败运行的 `failure_envelope` 带一个 **`classification`**。读它；
不要从消息、状态或状态码去推断失败类别：

| `classification` | 含义 | 怎么办 |
| --- | --- | --- |
| `transient` | 一次已持久化的超时；产物可能仍然可用 | **重试——瞬时失败**：恢复同一个运行 |
| `artifact_defect` | `error` 和 `provider_error` 都归到这里。`provider_error` 指 provider 在带内拒绝了这一步（鉴权、配额、未知模型、限流）。 | **修规格——产物缺陷。** 对 `error`：先检查并修好脚本，再编写新的一次运行。如果失败步骤的 `error_kind` 是 `provider_error`：读它的错误并告诉用户；除非它指错了模型，否则不要改脚本，也不要陷入恢复循环。 |
| `cancelled` | 这次运行是被有意取消的 | **人类取消了它**：先看取消意图再决定下一步；不承诺自动重试 |

`plan_inputs_changed` 会出现得更晚，来自助手的步骤调用 `POST /terminals/run-step`，
而不是来自最初那次运行尝试。它以 `ShimHTTPError` 的形式到达脚本，`.status` 是 `409`，
`.body` 里标明 `kind: "plan_inputs_changed"` 以及原因；没有步骤被记录。
运行记录里不带这个 `kind`：如果脚本让这个错误逃逸，运行会以 `FAILED` 结束，
kind 是 `error`（归类为上面的 `artifact_defect`），它的 stderr 尾部会显示
`run-step returned HTTP 409 (plan_inputs_changed): <message>`。审批强制开启时，
这意味着记录在案的 profile 或记忆设置变了、启动状态读不出来，或者审批设置读不出来。
审批强制是在本次运行开始之后才打开的，也属于这一种。
输入变了、启动状态读不出来、或者刚开启了强制，就重新发起一次运行；
如果审批设置读不出来，先修好 `settings.json`，然后再恢复。

这就是这个顺序承诺的后半段：按发出的字段分支，然后只对已知的瞬时超时做恢复。
provider 拒绝时，读失败步骤的错误并告诉用户；不要陷入恢复循环，也不要推断持久化记录里
根本没有的 provider 专属重试原因。遇到普通的持久化错误，先检查并修好，再编写新的一次运行。

## 带参数的工作流

不要为每次运行改一个常量，而是声明一次输入，在调用时传值。

加一个**模块级的 `INPUTS` 字典**，运行时用 `get_inputs()` 读解析后的值：

```python
from museloop_workflow import get_inputs

INPUTS = {
    "target_dir": {"type": "path", "required": True},
    "max_files":  {"type": "int",  "required": False, "default": 20},
    "verbose":    {"type": "bool", "required": False, "default": False},
}

inputs = get_inputs()
target_dir = inputs["target_dir"]
max_files = inputs.get("max_files", 20)
```

每个条目声明 `type`（`string` | `int` | `bool` | `path`）、`required` 和可选的 `default`。
这样一份编写好的脚本可以复用——「编写一次，带输入调用」。

## 运行纪律

这些规则是承重的。每条都配有它存在的原因。

### R1 —— 扇出确定性

要并发跑步骤，用 `ThreadPoolExecutor`，并且给**每一个并发的 `run_step` 一个明确、稳定的
`step_id`**。顺序执行的 `call-N` 计数兜底没有竞态，但*不是*跨运行确定的——并发调度下
恢复会重放错误的结果。遍历时用 `sorted()`，让「条目 → step_id」的映射保持稳定。

`step_id` 必须是 1-64 个 `[A-Za-z0-9_-]` 字符；别的会从 `run-step` 得到 422。
`validate` 只检查 f-string id 的字面文本，所以你格式化进去的每个值也必须守规矩。
文件名带 `.`，还经常带空格，所以像下面的示例那样，用 slug 加名字的摘要来拼 id。
不要用列表下标：如果输入在停机和恢复之间变了，同一个 id 会指向另一个条目。

`claude_code` 的 `max_workers` 默认取 2（实测：4 会让最重的那条任务饿着）。
把它做成可调的输入；步骤轻量时调大没问题。

### R2 —— 密钥只作引用，绝不作字面量

输入会**明文记账，并在恢复时重放**。绝不要把字面密钥（token、key、口令）当输入传。
传一个**名字/引用**，在步骤内部（环境变量、密钥管理器）解析出真正的密钥。

### R3 —— 角色与能力匹配

只有**可写的角色**（例如 `developer`）才该被告知去写文件。
一个**只读角色**（例如 `reviewer`）被要求写文件，会**耗尽整个步骤预算**，
等一个它永远拿不到的权限。只读步骤必须读取自己的输入并**把发现内联返回**。

### R4 —— 按单元容错

**在每个扇出单元内部捕获 `ShimError`**，这样一个步骤的超时降级成「存活下来的那批」，
而不是整个运行以 504 失败。失败的单元返回一个哨兵/`None`，让聚合继续。

**但不要吞掉停机或发散。** `ShimHTTPError` 是 `ShimError`，所以同一个捕获也会吞掉
恢复时步骤停机或发散抛的 409——运行于是带着一个哨兵结束，替掉了那本该由人决定的结果。
`.status == 409` 时重新抛出（见「解除停机」）。

### 大输出纪律

结果很大时，让步骤**写文件并返回路径**——不要内联返回几兆字节。
无 schema 的步骤的单步输出是 `null`；文件（以及你据此构建的聚合结果）才是准的。

### R5（临时）—— 优先用无头 provider

优先用 **`claude_code`** 作为步骤 provider。`kiro_cli` 目前会启动一个交互式 TUI，把 `run_step`
卡住。**这只是临时指引**——kiro 的缓解措施是一个在跟踪的后续项，不是一劳永逸的结论——
但在那之前，请用无头 provider。

### 投影排序

**运行时的日志是进度和界面的准绳**——它反映真正跑过什么。
静态的脚本→YAML 预览是**可选且有损的**；绝不要把它当成准绳，也绝不要照着它编写。

## 只读时的交接

如果你没有写权限（建不了那个 `.py` 文件），**把编写工作交接给一个 `developer` 助手**，
并在交接消息里带上本技能的名称（`museloop-workflow`），让 developer 遵守同一个生命周期。

## 诚实纪律

- 绝不声称一个没跑过的工作流跑过了。
- 编写止于一个**通过校验的文件**；运行是独立的、需要用户批准的步骤。
- 对失败要诚实——把 `ShimError` 和非零的校验发现摆出来，不要粉饰。

## 示例 —— 带参数的扇出

一个并发总结目录里每个文件的脚本，每个文件一个稳定的 `step_id`，
带按单元容错，结果写到磁盘：

```python
"""summarize_dir — fan out a summary step over every file in target_dir."""
import hashlib
import os
import re
from concurrent.futures import ThreadPoolExecutor

from museloop_workflow import step, emit_output, get_inputs, ShimError, ShimHTTPError

# Parameterized: author once, invoke with different inputs.
INPUTS = {
    "target_dir":  {"type": "path", "required": True},
    "max_workers": {"type": "int",  "required": False, "default": 2},
}

inputs = get_inputs()
target_dir = inputs["target_dir"]
max_workers = inputs.get("max_workers", 2)

# sorted() → the item→step_id mapping is stable across runs (R1 determinism).
files = sorted(
    name for name in os.listdir(target_dir)
    if os.path.isfile(os.path.join(target_dir, name))
)


def summary_step_id(filename: str) -> str:
    # A step_id allows only [A-Za-z0-9_-], up to 64 characters, and a file name
    # like "notes.txt" breaks that. Slug the name and always add a digest, so two
    # names that slug alike ("a b" and "a.b") still get different ids.
    slug = re.sub(r"[^A-Za-z0-9_-]", "_", filename)[:40]
    digest = hashlib.sha256(filename.encode("utf-8")).hexdigest()[:12]
    return f"summarize-{slug}-{digest}"


def summarize(filename: str):
    path = os.path.join(target_dir, filename)
    try:
        # Explicit, STABLE step_id per concurrent call (R1). Read-only role
        # RETURNS its summary inline (R3) — it does not write files.
        handle = step(
            provider="claude_code",          # headless (R5)
            agent="reviewer",
            prompt=f"Summarize the file at {path} in 3 bullet points. Return the summary only.",
            step_id=summary_step_id(filename),
            # DECLARED, not defaulted. This step reads a file and returns text — it writes
            # nothing and charges nothing — so "re-running it has the same effect as running
            # it once" is an honest claim about THIS step. If it sent mail or filed a ticket,
            # the honest declaration would be "manual", and museloop would halt and ask instead of
            # repeating it. `recovery=` is your claim; nothing verifies it for you.
            recovery="idempotent",
        )
        return filename, handle.output
    except ShimError as exc:
        # A halt or divergence arrives as ShimHTTPError with status 409 and needs a human
        # decision, so never absorb it (see Resolving a halt).
        if isinstance(exc, ShimHTTPError) and exc.status == 409:
            raise
        # Per-unit tolerance (R4): one timeout degrades to a survivor, not a 504.
        return filename, f"ERROR: {exc}"


with ThreadPoolExecutor(max_workers=max_workers) as pool:
    results = dict(pool.map(summarize, files))

# Big output → write to a file, return the path (big-outputs discipline).
out_path = os.path.join(target_dir, "_summaries.json")
with open(out_path, "w") as fh:
    import json
    json.dump(results, fh, indent=2)

emit_output({"summarized": len(results), "output_file": out_path})
```

它从头到尾的完整流程——注意**首次运行会被拒绝**，而标识符正是从那次拒绝里出来的：

```
# b. validate the draft before it exists anywhere
workflow_validate(source="<the script above>")

# a. create it (returns path + content_hash — keep the hash for a later update)
museloop workflow create summarize_dir --from-file ./summarize_dir.py

# c. ask the user. Then:

# d. attempt the run — refused, because this plan is new
museloop workflow run summarize_dir --run-id sum-1 --input target_dir=./reports
#   -> Plan 'plan-v2:9f3c…' needs human approval before it can run: an operator approves it with `museloop workflow approve plan-v2:9f3c…`, then runs it again. …
#      Approval is a human decision; an agent must not grant it.

# the USER approves (you must not; no tool does):
museloop workflow approve plan-v2:9f3c…

# e. run for real, with the run-id announced first
museloop workflow run summarize_dir --run-id sum-1 --input target_dir=./reports --detach
museloop workflow wait sum-1

# g. observe; on failure read failure_envelope.classification for resume-vs-repair
museloop workflow result sum-1 --json
```
