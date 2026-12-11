# 编写 `museloop workflow` 脚本

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

本指南面向所有要写 Python 脚本、在 `museloop workflow run <name>` 下运行的人
（也就是「脚本层」—— 一个完整的 Python 程序，驱动一个或多个 agent 步骤，与声明式的
YAML 层相对）。脚本放在 `~/.aws/museloop/workflows/`，并**按主干名**运行：那里的
`<name>.py` 会以 `museloop workflow run <name>` 运行。没有 `--script` 参数，
该目录之外的路径会被拒绝。

脚本运行在一个项目根下执行：即运行请求的 `working_directory`，默认为调用方终端的目录
（MCP）、当前目录（CLI）或 museloop-server 的目录（直接 REST）。同一个目录会被取指纹
用于审批，并被那些没有指定目录的 agent 步骤使用。恢复（resume）会复用记录下来的根目录。

本文涵盖 `museloop_workflow` 这层壳的契约、什么时候该用脚本而不是 YAML、恢复所依赖的
确定性义务、如何声明恢复策略，以及恢复本身的边界。

## 契约：`step`、`run_step` 与 `emit_output`

你的脚本与 museloop server 之间的全部接口就是 `museloop_workflow` 包 —— 一个轻量的、
仅用标准库的客户端库（`urllib` 传输，零 `museloop` 导入），它跑在*你自己的脚本进程
内部*，而不是 server 内部。

```python
from museloop_workflow import step, emit_output

handle = step("kiro_cli", "reviewer", "review this diff", recovery="idempotent")
print(handle.output)   # handle.terminal_id, handle.status, handle.replayed also available

emit_output({"reviewed": True})
```

- **`step(provider, agent, prompt, *, recovery, step_id=None, timeout=None, **opts) -> StepHandle`**
  运行一个 agent 步骤，**并声明重跑它意味着什么**。`recovery` 是仅限关键字参数且没有
  默认值，所以漏掉它会在调用处直接抛一个普通的 `TypeError`，而 `museloop workflow
  validate` 会把它报告为阻断性的 `missing-recovery-policy` 错误。见下面的「声明恢复
  策略」—— 这个值是你做出的断言，不是你得到的保护。
- **`run_step(provider, agent, prompt, *, step_id=None, timeout=None, **opts) -> StepHandle`**
  是同一个调用，**只是不声明策略**，而这就是两者唯一的区别。两者都通过 server 自己
  的 handoff 路径所用的同一套共享底座来运行步骤：它们从环境中解析出你这次运行的
  身份，向 `/terminals/run-step` 发起请求，并返回一个 `StepHandle`。
  **传给 `run_step` 的 `recovery=` 会被 server 校验，但壳层不校验** —— 至于坏值什么时候
  会被抓到，见恢复那一节。
- **`StepHandle` 有五个字段：** `.step_id`、`.terminal_id`、`.output`、`.status` 和
  `.replayed`。**`.replayed` 限定了 `.terminal_id` 的含义。** 当它为 `True` 时，
  server 返回的是一个存下来的结果、什么都没跑，而 `.terminal_id` 是**原始** id ——
  它指的是一个**已经不存在**的终端。这个标志是你和「去读、去写、去等待一个死 id」
  之间唯一的屏障，所以在碰 `.terminal_id` 之前先检查它。它默认为 `False`，所以你在
  测试里自己构造的 `StepHandle` 依然照常可用。当存下来的那次尝试在其终端存在之前就
  失败时，被重放的 `.terminal_id` 是 `None`。
- **`emit_output(value)`** 打印运行级的 `MUSELOOP_WORKFLOW_OUTPUT:{json}` 哨兵行，
  server 会在你的脚本退出后扫描它 —— 这是一行的便利，让你永远不用自己拼前缀/JSON
  编码。它就是纯 `print()`；没有 HTTP 调用，没有状态。
- **错误是带类型的，而且从不重试：** `ShimIdentityError`（身份环境变量缺失 ——
  什么都没尝试）、`ShimTransportError`（网络失败，包装底层的 `urllib` 错误）、
  `ShimHTTPError`（非 2xx 响应，带 `.status`/`.body`）。当响应的 `detail.kind` 是一个
  非空字符串时，`str(ShimHTTPError)` 会打印
  `run-step returned HTTP <status> (<kind>): <message>`（没有消息时省略该后缀）；
  没有结构的响应保留原来的 `run-step returned HTTP <status>` 文本。这四个
  （`ShimError` 加这三个子类）都能直接从 `museloop_workflow` 导入：
  `from museloop_workflow import run_step, ShimHTTPError`。
- **`step_id` 对并发扇出是必需的。** 如果你在多个线程里调用 `step` 或 `run_step`
  （例如通过 `concurrent.futures`），每次调用都要传一个显式、稳定的 `step_id`。
  见下面的「扇出与 `step_id`」—— 这不是可选的 ergonomics，而是一条正确性要求。
- **两个入口都不支持 `reuse_terminal_id`。** 壳层总是发送身份 `env_vars`，而 server
  会无条件拒绝同时带 `env_vars` 和 `reuse_terminal_id` 的请求（422）—— 这次调用会在
  客户端快速失败并抛 `ShimError`，而不是绕一圈拿回一个不透明的 422。如果你真的
  需要在不带身份围栏的情况下复用终端，就直接调 HTTP API。

## YAML 还是脚本：这个工作流该用哪一层？

当你的工作流是一个固定序列、或者能用 YAML 语法表达的简单分支/循环时，用 **YAML 层**
（`museloop workflow validate`/`list`/`get`/`run` 对着一份声明式规格）—— 它更容易编写、
更容易 lint、更容易推理，而且 museloop 的大部分工具默认都假定是这一层。

当你的工作流控制流需要一些 YAML 还表达不了的东西时，用**脚本**（本指南）：不平凡的
分支逻辑、真正的并发扇出（`concurrent.futures`/`threading`），或者对 agent 输出做
逐轮的 Python 计算。脚本是一个完整的 Python 程序 —— 能力更多，责任也更多（见下一节的
确定性义务）。

拿不准就先从 YAML 开始。只有在撞到具体的限制时再换脚本。

## 确定性义务

`step` 和 `run_step` 都不重试、不退避、不重连。在完成状态未知时发生的传输失败之后做
一次客户端重试，可能会把同一份 agent 工作发起两次，所以失败会原样返回给你的脚本。

这就给**你的脚本**加上了一条义务：它的控制流和它发出的提示词，在**同一份**脚本源码
的多次运行之间必须是确定性的。如果你的脚本行为可能每次运行都不同 —— 一个没有设种子的
`random()` 调用、一条嵌入了 `datetime.now()` 的提示词、依据挂钟时间分支 —— 那么在
**恢复**时，它的步骤调用就不再匹配第一次尝试记录的内容，这次运行会以
`ReplayDivergenceError` 失败，而不是悄悄地去做不一样的工作。

这正是 linter 的 `nondeterminism` 警告所针对的，也是它承载实际意义而非风格问题的原因：
恢复会从头重新执行脚本，所以任何在模块级计算出来的东西都会再算一遍。要从这次运行的
输入推导步骤 id 和提示词，而不是从时钟、随机数生成器或 `uuid4()`。

## 扇出与 `step_id`

当你省略 `step_id` 时，`step` 和 `run_step` 的步骤键都默认取一个受锁保护的顺序计数器
（`call-1`、`call-2`……）。这个计数器在并发调用下是**无竞态**的 —— 锁保证不会有两次
调用拿到同一个键 —— 但它**不适合扇出**。决定哪次调用占用哪个 `call-N` 的是线程调度，
而不是计数器的正确性，所以同一个扇出脚本跑两次，可能因为操作系统如何调度你那些线程
而把 `call-1`/`call-2` 分配给不同的逻辑调用。

在恢复时，这种重新分配不是「日志看着费劲」，而是正确性失败：server 会拿每个键去对照
当初记录在它下面的内容，所以落到别的分片键上的分片要么**分歧**（这次运行以
`ReplayDivergenceError` 失败），要么更糟 —— **重放出另一个分片存下来的结果**，而你的
脚本没有任何办法把它和自己那份区分开。

**规则：** 任何时候你在多个线程里调用 `step` 或 `run_step`
（`concurrent.futures.ThreadPoolExecutor`、手写的 `threading.Thread`），每次调用都要传
一个显式、稳定的 `step_id`：

```python
def _run_shard(shard):
    return step(
        "claude_code",                    # headless: kiro_cli currently hangs a step (SKILL.md R5)
        "reviewer",
        f"review {shard}",
        step_id=f"shard-{shard}",         # explicit and stable — the rule above
        # A reviewer READS the shard and returns findings inline, so re-running it has the same
        # effect as running it once. That is what makes "idempotent" an honest claim HERE — it is
        # a statement about this step, not a default. A step that filed a ticket or sent mail
        # would need "manual", and museloop would halt and ask rather than repeat it.
        recovery="idempotent",
    )

with ThreadPoolExecutor(max_workers=3) as pool:
    futures = [pool.submit(_run_shard, s) for s in ("alpha", "beta", "gamma")]
```

linter（`museloop workflow validate`）不会推断并发，也不会检查这条规则。它会报告语法
错误、被禁止或无法验证的动态导入、与不确定性相关的导入，以及那三条恢复策略规则
（见上：`missing-recovery-policy`、`unverifiable-recovery-policy`、
`unenforced-recovery-policy`）。为扇出提供稳定的 `step_id` 值是作者的责任。

## 声明恢复策略

`recovery=` **只是你对这一步的断言，仅此而已。** museloop 没有任何机制能证明一个步骤
对外界做了什么，也不需要证明。**恢复策略声明的是重跑这一步意味着什么；它绝不授予
许可。** 在你做出这个断言之前和之后，museloop 里没有任何东西会验证它 —— 恢复闸门只是
按你的话行事。

把这三个值读成*你*在断言的句子：

| 值 | 你在断言什么 |
| --- | --- |
| `"idempotent"` | 重跑这一步与跑一次效果相同 |
| `"reconcile"` | 重跑它之前需要一个对账步骤（**已推迟** —— 今天闸门把它与 `idempotent` 完全同等对待） |
| `"manual"` | 这个别替我决定 —— 停下来问我 |

**`"idempotent"` 不授予任何东西，也不保护任何东西。** 它不会让一步变得可以安全重跑，
也不会要求 museloop 让它安全。它告诉恢复闸门：*你*认为这一步已经是安全的 —— 而在
闸门本来会停下来问人的地方，它就凭你这句话重新执行这一步。把它声明在一个会刷卡、
发邮件、提交工单或往账本里追加记录的步骤上，museloop 就会照你的指示原样再执行一遍。
如果你没法证明这一步可以安全重复，`"manual"` 才是诚实的声明 —— 它在恢复时只花你一个
提示，别的什么都不花。

漏掉策略是**第四种、独立的状态**，绝不会被悄悄读成 `"manual"`。当你就是想不声明时用
`run_step`：一个未声明的步骤照样会被重放（因为重放什么都不执行），但在原本会重新执行
的地方，它会停下来等人。

### `run_step` 上的 `recovery=` 是被晚检查，而不是完全不检查

`run_step` 没有 `recovery` 参数，所以你传给它的 `recovery=` 会被 `**opts` 吞掉，
并作为普通的 body 字段转发给 server。server 会存下它，恢复闸门会遵守它，而该路由的
请求模型把这个字段类型化为封闭的策略枚举 —— **所以未知值会被以 `422` 拒绝。**
这个值是被校验了；`run_step` 不做的是**提前**校验。

`step()` 会在**任何 HTTP 尝试之前**把该值对照封闭集合检查，不匹配就当场抛
`ShimError`。`run_step` 没有这个检查，所以一个拼写错误会一直活到请求抵达 server 才
失败 —— 而且是在运行中途、**那一步**上失败，此时前面的步骤早已跑完并产生了影响。

```python
step("kiro_cli", "reviewer", prompt, recovery="idempotant")      # ShimError, before any HTTP
run_step("kiro_cli", "reviewer", prompt, recovery="idempotant")  # 422 from the server, mid-run
```

两个入口的*值*都没有被 linter 检查 —— `museloop workflow validate` 看到的是这个关键字，
而不是它里面的内容。它正因如此把 `run_step` 那种形式标为 `unenforced-recovery-policy`
（一条警告）。用 `step()` 来声明策略，只用 `run_step` 来声明没有策略。同理，
`step(..., **opts)` 把策略藏在 `opts` 里也无法做静态验证，会被校验为
`unverifiable-recovery-policy` —— 如果你希望它被看到，就显式传 `recovery=`。

## 恢复会重新执行脚本，而由 server 决定每一步

无论周围的脚本是一次全新运行还是一次恢复驱动，`step()` 和 `run_step()` 的行为
**完全相同**。壳层内部没有 `if resuming:` 分支，你也不许写一个。
`museloop workflow resume` 会带着一个新的 generation token **从头**重新执行冻结的
源码快照，而每次步骤调用都会发出真实的 HTTP 请求；变化的是 *server* 如何处理这个
请求。每次调用会落到三种结果之一：

| 结果 | 会发生什么 |
| --- | --- |
| **重放** | 返回记在日志里的结果，**什么都不跑**。`StepHandle.replayed` 为 `True`，而它的 `.terminal_id` 指向一个已经不存在（或在存下来的那次尝试于其终端存在之前就失败时为 `None`）的终端 |
| **执行** | 这一步真的又跑了一遍 |
| **停止** | server 不会独自决定：这次运行停在这一步，等一个人 |

还有第四种结果结束的是整次运行而不是某一步：如果脚本在某个步骤键上变了，那一步
**分歧**，这次运行以 `ReplayDivergenceError` 失败。

重放是根据步骤那些*影响执行*的输入决定的 —— provider、agent profile 名、提示词，以及
其他决定实际运行内容的字段。在同一个步骤键上改动其中任何一个，那一步就会分歧而不是
重放。只有 agent profile 的**名字**算数，不算它的内容：编辑 profile 之后，那一步在旧
定义下仍然会重放。

所以恢复默认不再重复已完成的工作，而过去那句「为可重复的步骤做设计」的建议现在成了
兜底而不是规则。你仍然欠下的东西是：确定性（见上）、对任何有外部影响的东西给出一个
诚实的 `recovery=`，以及在碰 `terminal_id` 之前做一次 `replayed` 检查。
`MUSELOOP_WORKFLOW_RESUME=1` 会出现在被恢复的子进程环境里，供那些需要区分这次驱动的
代码使用，但 `museloop_workflow` 壳层本身不基于它分支。

### 处理一次停止

当一步的结果确实未知或无法验证时，它会停止：它被派发出去了却从未落定，且没有声明的
策略允许重新执行；或者它存下来的结果读不出来；或者它记录下来的来源在当前方案下无法
验证；或者它的作者声明了 `recovery="manual"` 并要求过目。

在你的脚本里，一次停止表现为一个 `.status == 409` 的 `ShimHTTPError`，它的 `.body`
指明 `kind: "decision_required"`、`step_id` 以及是哪个条件触发的；`str(exc)` 现在同时
显示 `(decision_required)` 和消息。处理方式是给每个被停下的步骤指定一个决策，然后
再次恢复：

```bash
museloop workflow resume <run-id> --decide <step_id>=rerun   # re-execute that step
museloop workflow resume <run-id> --decide <step_id>=skip    # accept its stored result
```

`--decide` 可以重复，每个被停下的步骤一个。在 MCP 上，`workflow_resume` 接受同样的
东西，形式是一个 `decisions` 映射，`{step_id: "rerun"|"skip"}`。

**一个决策只授权一次尝试。** 如果那次尝试在落定之前就崩了，下一次恢复会重新询问，
而不是凭旧的授权重新执行。**同意不会跨恢复延续** —— 一次 `rerun` 永远不是之后另一次
的长期授权，而且绝不能以它就是长期授权的样子呈现给用户。

分歧以同样的方式到来，是一个 `409` 且 `kind: "diverged"`，`str(exc)` 也会显示
`(diverged)`，但它的补救方式不同：没有决策可做，因为修法是去看脚本在那个步骤键上
改了什么。

**不要让一个大而全的 `except ShimError` 把这两者之一吞掉。** `ShimHTTPError` 是
`ShimError` 的子类，所以一个为「按单元容忍超时」而写的兜底捕获也会把 `409` 一起
吸收 —— 那样这次运行就以一个哨兵收尾，顶替了那个本该由人来决定的结果。当
`.status == 409` 时要重新抛出：

```python
try:
    handle = step("kiro_cli", "reviewer", prompt, recovery="idempotent")
except ShimHTTPError as exc:
    if exc.status == 409:
        raise                      # a halt or a divergence — never absorb it
    return f"ERROR: {exc}"
except ShimError as exc:
    return f"ERROR: {exc}"         # timeout/transport — degrade to a survivor
```

## `reuse_terminal_id` 的 422 陷阱

如果你通过 `run_step(..., reuse_terminal_id=...)` 传了 `reuse_terminal_id`，你会立刻拿到
一个 `ShimError`，在任何网络调用之前：

```
ShimError: reuse_terminal_id is not supported by run_step() — the shim
always sends env_vars (RUN_ID/GENERATION/STEP_ID), and the server rejects
env_vars + reuse_terminal_id together (422). Omit reuse_terminal_id, or
call the HTTP API directly if you need to reuse a terminal without the
identity fence.
```

`step()` 上的限制完全一样，而且消息会指出你实际调用的是哪个函数。

这不是壳层的 bug，也不是随意加的限制：两个入口**总是**会填上身份 `env_vars` 围栏
（`MUSELOOP_WORKFLOW_RUN_ID`/`GENERATION`/`STEP_ID`），而 server 自己的请求校验器会
无条件拒绝任何同时带 `env_vars` 和 `reuse_terminal_id` 的请求 —— 这个组合永远不可能
合法地走完一轮。通过 `**opts` 传它总会产生一个不透明的 422；壳层改成快速失败，好让
这种互斥关系立刻可见。如果你需要在不带身份围栏的情况下复用终端，那就该在壳层之外
直接通过 HTTP 调 `/terminals/run-step`。

## 示例

[`docs/examples/`](examples/) 下的每个示例都端到端地演示了其中一种模式，并配有对应
的 e2e 测试证明它能跑：

- [`loop_example.py`](examples/loop_example.py) —— 顺序循环，默认的 `step_id` 计数器。
- [`conditional_example.py`](examples/conditional_example.py) —— 分支控制流，每个分支
  显式的 `step_id`。
- [`fanout_example.py`](examples/fanout_example.py) —— 通过 `ThreadPoolExecutor` 并发
  扇出，每个分片显式的 `step_id`（上面那条扇出规则的实际应用）。
- [`loop_raw_http_example.py`](examples/loop_raw_http_example.py) —— **完全没有**
  `museloop_workflow` 导入的**同样**循环形态，直接用裸 `urllib` 对着
  `museloop workflow run` 注入的身份环境变量发请求。它证明壳层是一种便利而不是要求 ——
  脚本完全可以跳过它，自己去和 `/terminals/run-step` 说话。
