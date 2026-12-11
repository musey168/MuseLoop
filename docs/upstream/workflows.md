# museloop 工作流

> 本文为上游归档技术文档的中文翻译，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

**工作流**（workflow）是一套保存下来的多步骤 Agent 流水线，你只需编写一次，之后按需运行。它驱动一个或多个 Agent *步骤*——把工作分派给多个 Agent、收回它们的结果，并能从一个被中断的运行中、依据持久化日志（journal）恢复继续执行。

编写方式有两个层级：

- **Python 脚本层**（推荐，功能齐全）——一个 `.py` 程序，通过 `museloop_workflow` shim 驱动 Agent 步骤。这是**主要的编写路径**：它支持真正的分支、并发扇出（fan-out）、按迭代对 Agent 输出做 Python 处理，以及参数化输入。[`museloop-workflow` 技能](../skills/museloop-workflow/SKILL.md) 会教你如何使用。（旧的声明式 `workflow-author` YAML 技能已**退役**。）
- **YAML 层**（更简单、更受限）——一份针对固定顺序的声明式规格。它更易编写、易 lint，但其中的 `parallel` / `pipeline` / `loop` 模式**已被保留、当前构建尚不可执行**（它们校验为 `pass_reserved`，不会运行）。它适用于顺序规格：一步可以依据与更早某步答案的一次比较来决定运行还是跳过（见 [YAML 步骤字段：`when`](#yaml-步骤字段when)）；对于任何控制流更复杂的情况，请写脚本。YAML 规格在 Web UI 的工作流构建器中创建与编辑（见 [Web UI 中的工作流](web-ui.md#workflows)），或通过 HTTP 在 `POST /workflows` 与 `PUT /workflows/{name}` 上带 `tier: "yaml"` 提交，走与 Python 规格相同的受保护写入路径（见 [API 概览中的工作流](api.md#工作流)）。CLI 动词与 MCP 编写工具只写 Python 规格，它们从不发送 `tier`，且有测试会检查 MCP 工具发送的请求体，因此 FR-10 仍然成立：没有任何编写工具要求用户选择格式。不过 `tier` 并非安全边界。任何能访问 HTTP 路由的东西都能发送它，而认证默认关闭。

拿不准时，就写脚本。

关于 shim 契约的深入讲解（`run_step`/`emit_output`、重试/确定性、`reuse_terminal_id` 陷阱），见 [docs/workflow-scripts-authoring-guide.md](workflow-scripts-authoring-guide.md)。

## 快速开始

把一个小脚本作为**草稿写到任意你喜欢的文件里**，用 `museloop workflow create` 安装它（安装前会先校验），然后运行。你永远不必自己往 workflows 目录里写文件：`create` 会把草稿的**文本**发给服务器，由服务器通过 [生命周期](#生命周期) 所述的受保护写入路径决定规格文件落在哪里。

```python
# ./hello.py — a draft; its own path and name are yours and are not kept
from museloop_workflow import run_step, emit_output

# Step 1 — a developer writes a note.
note = run_step("claude_code", "developer", "Write a one-line hello note. Return it only.")

# Step 2 — a reviewer critiques it (read-only role: it READS and RETURNS).
review = run_step("claude_code", "reviewer", f"Critique this note in one line: {note.output}")

emit_output({"note": note.output, "review": review.output})
```

```bash
# create validates the draft, installs it under the name you give it, and prints the content_hash
museloop workflow create hello --from-file ./hello.py

# run it by its stem, with a pre-announced run-id
museloop workflow run hello --run-id hello-1
# -> refused: 403 approval_required, carrying the plan_id. This is by design — a plan
#    identifier does not exist until a run computes it. Present the plan_id to the user
#    and stop; approval is a human act (see Plan approval below).

# the USER approves at their terminal, then you run again
museloop workflow approve plan-v1:<digest-from-the-refusal>
museloop workflow run hello --run-id hello-1
```

工作流是**按主干名（stem）运行**的（`hello`），所以你传给 `create` 的名字必须是不含路径分隔符的裸名字——草稿文件自身的文件名无关紧要。同名跨层冲突（在本次创建的 `hello.py` 旁边存在一个 `hello.yaml`）会被 `create` 在**任何写入发生之前**拒绝。自己把文件写进 workflows 目录仍然可行，且是一条被明确承认的替代做法，但代价真实——在选择它之前请先看 [生命周期](#生命周期) 的第 1 步。

## 生命周期

每个工作流都走同一条路径。没有任何一步是可选的。

1. **编写** —— 把脚本作为**草稿写到任意你喜欢的地方**，然后通过受保护写入路径安装它：`museloop workflow create <name> --from-file <draft>`（要替换已有规格：`museloop workflow update <name> --from-file <draft> --expected-hash <hash>`，hash 来自 `get <name>`）。草稿的**文本**发给服务器，由**服务器**决定规格落在哪里。每一道防护都在那条路径上，每一个检查都先于任何写入，因此一次拒绝会让文件系统保持逐字节不变：
   - **路径收敛（path containment）** —— 无论请求要什么，写入都无法落在规格目录之外；
   - **源码大小上限** —— 在创建任何文件之前强制；
   - **文件存在前先校验 + lint** —— museloop 绝不会写下一个它会拒绝运行的规格，因此失败的 `create` 什么都没写；
   - **原子发布（atomic publication）** —— `create` 用原子链接发布一个完整写好的临时 inode，`update` 原子替换，因此并发读取者永远看不到半成品规格；
   - **同名跨层预检** —— 在已存在的 `<name>.yaml` 旁边创建 `<name>.py` 会被当场拒绝；裸写则会成功，并留下一个之后对 `<name>` 的每次 `get`/`run` 都会以 `TierCollisionError` 失败的规格——一个文件一落地就不可达。

   `create` 拒绝覆盖已有规格（请用 `update`），并打印新的 `content_hash`，后续 `update` 需要它。

   自己把文件写进 `~/.aws/museloop/workflows/` 是一条被明确承认的替代做法，但它放弃了上面每一层防护：没有路径收敛，没有大小上限，没有写入前校验或 lint 门，没有原子发布（读取者可能看到写了一半的文件），也没有跨层冲突预检。它之所以仍然可行，是因为那个目录是你的；它不是推荐路径。
2. **校验（强制门）** —— `create` 与 `update` 在写入前会在服务端校验草稿源码。它们拒绝写入带阻塞错误的规格。对于已安装到 workflows 目录中的规格，`museloop workflow validate <path>` 运行同一个 linter；相对 `<path>` 会相对该目录解析。发现的问题**承载实质后果**，不是风格挑刺：
   - **禁止 `import museloop`。** 脚本在独立子进程中运行，只能通过 `museloop_workflow` shim 经由 HTTP 访问 museloop。导入服务器包会破坏该边界并校验失败。
   - **`random` / `time` / `datetime` / `uuid` 警告。** 恢复（resume）会**自顶向下重新执行脚本**并重放已记入日志的步骤结果。任何在模块顶层的不确定值在重放时会不同，并抛出 `ReplayDivergenceError`。从输入派生 ID，而不是从时钟或 RNG 派生。（关于为何没有重试，见编写指南。）
   - **`missing-recovery-policy` 是阻塞错误。** 一个声明了 `recovery=` 缺失的 `step()` 调用无法通过校验。两条同级警告不阻塞：`unverifiable-recovery-policy`（一个传入 `**kwargs` 的 `step()` 调用，linter 看不出里面是否有策略）和 `unenforced-recovery-policy`（`run_step` 上的 `recovery=`，恢复会遵守它、服务器会用 `422` 校验它，但 shim 在发送前不检查——所以一个拼写错误会在运行中途让那一步失败，而不是事先失败）。见编写指南的恢复策略章节——策略是一份*声明*，绝不是一种许可。
   - **超过 131,072 字符（128 KiB）的脚本校验失败**，在解析之前就以 `syntax` 错误失败。该限制是 CPython 3.10 解析器的崩溃防护，不是风格规则；把这么大的脚本拆成更小的。规格字节预算（256 KiB）仍然叠加适用。
3. **运行** —— 使用显式、预先声明的 `--run-id`，以便可取消。**工作流绝不会被 Agent 自动运行。** 每次运行都由用户批准。
4. **状态 / 取消 / 恢复** —— `museloop workflow status <run-id>`、`museloop workflow cancel <run-id>`、`museloop workflow resume <run-id>`。

一次报告 `valid`（状态为 `pass` 或 `pass_reserved`）的校验退出码为 0；失败的规格退出码为 1 并列出每个错误。较旧格式的 YAML 文件（状态 `upgrade_required`）也退出码 1，并有一行说明它需要升级。

## 参数化工作流（输入）

不必每次运行都改一个常量，而是声明一次输入、在调用时传值——这正是让工作流可复用为一个**工具**的关键：编写一次，用不同输入调用。

工作流声明一个**模块级 `INPUTS` dict**，并在运行时用 `get_inputs()` 读取解析后的值：

```python
# ./summarize.py — a draft; `museloop workflow create` decides where the spec lands
from museloop_workflow import run_step, emit_output, get_inputs

INPUTS = {
    "target_file": {"type": "path", "required": True},
    "max_points":  {"type": "int",  "required": False, "default": 3},
    "verbose":     {"type": "bool", "required": False, "default": False},
}

inputs = get_inputs()                      # {} when nothing was declared; never raises
target_file = inputs["target_file"]        # canonicalized absolute path
max_points = inputs.get("max_points", 3)

review = run_step(
    "claude_code", "reviewer",
    f"Summarize {target_file} in {max_points} bullet points. Return the summary only.",
)
emit_output({"summary": review.output})
```

安装草稿并用 `--input key=value` 运行它（可重复）：

```bash
museloop workflow create summarize --from-file ./summarize.py
museloop workflow run summarize --run-id sum-1 \
  --input target_file=/abs/path/to/report.md \
  --input max_points=5 \
  --input verbose=true
```

每个 `INPUTS` 条目声明一个 `type`（`string` | `int` | `bool` | `path`）、是否 `required`，以及一个可选的 `default`。在运行开始、创建任何步骤或终端之前，值会**按声明校验**——未声明的键、类型错误的值、或缺失的必填输入都是明确的错误（400），且什么都不运行。`path` 类型的输入会通过 museloop 共享的路径校验器（realpath + 禁止目录拒绝）规范化。解析后的映射**上限为 32 KiB**，并会**记入日志、在恢复时逐字重放**，因此恢复的运行看到逐字节相同的输入（确定性）。

CLI 会符合人体习惯地强制转换 `--input` 值——`true`/`false` → bool，裸整数 → int，其他一律保持字符串——但引擎仍会按声明的类型校验转换后的值，因此不匹配会以一个错误浮现，而不是带着错误的值运行。

## YAML 步骤字段：`call` 与 `params`

一个 YAML 步骤可以携带两个可选字段，`call` 与 `params`。

```yaml
version: 2
name: order-sync-check
description: Order sync smoke check
mode: sequential
inputs:
  run_label: {type: string, required: true}
steps:
  - id: check-ddb-row
    provider: claude_code
    agent: ddb-checker
    call: handoff
    params:
      aws-profile-name: "beta"
      table-name: "example-table"
    prompt: "Check that the order row for {{workflow.inputs.run_label}} exists. Reply PASS or FAIL."
    next:
```

`call` 表示引擎如何把该步骤交给它的 Agent。值是 `handoff`、`assign` 或 `send_message`，没有 `call` 的步骤就是 `handoff`。本构建中只有 `handoff` 会运行。`assign` 与 `send_message` 被保留：

- 校验报告 `pass_reserved`，并附一条说明，如 `construct 'assign' is reserved (not built yet)`；
- 使用它们的运行在 `POST /workflows/runs` 与 `POST /workflows/runs:submit` 上都会被以 `501` 拒绝，且在写入任何日志之前。

循环字段（`until`、`max_iterations`、`on_stall` 与 `on_no_progress`）以同样方式被保留。校验报告 `pass_reserved`，设置了它们的运行在两条运行路由上都会被以 `501` 拒绝，且在写入任何日志之前。恢复会拒绝其日志化规格设置了它们的运行，同样以 `501`，因为一个在此拒绝存在之前记入日志的运行可能携带其中之一。

`params` 是一个名称到字符串值的映射，是步骤的 Agent 所需要的，例如一个 profile 名或一个表名。语法检查强制以下规则：

- 每步最多 32 个条目；
- 每个名称以字母开头、最多 64 个字符，使用字母、数字、`_`、`.` 与 `-`；
- 每个值是一个最多 512 字符的字符串，单行，不含 `{{...}}` 占位符。

数字和布尔要加引号（`"123456789012"`、`"true"`）。不加引号的值会被解析为数字或布尔，校验失败并给出一条点明步骤和参数的消息。

引擎按声明顺序把参数追加到步骤提示（prompt）末尾：

```text
Check that the order row for run-7 exists. Reply PASS or FAIL.

Parameters for this step:
- aws-profile-name: beta
- table-name: example-table
```

值按原样发送。包含 `{{...}}` 占位符的值无法通过语法检查，因为参数值在工作流构建时就已固定：

```text
step 'check-ddb-row': param 'table-name' contains a {{...}} placeholder. Param values are fixed when the workflow is built.
```

单花括号是允许的，例如 JSON 值 `{"a": 1}`。语法检查在保存、校验和运行时都会运行，因此这样的值在每一处都会失败。没有参数、也没有 `output_schema` 的步骤得到的提示与参数功能存在之前完全一样。带 `output_schema` 的步骤，其首个提示中还会得到 `workflow_return` 指令及其 schema。重试、结构化输出重询问（reprompt）以及 `museloop workflow step` 重放都会发送相同的参数块。

**参数以明文记入日志**，与其余规格一起存入运行的快照，和输入一样。永远不要把机密放进参数。传递 profile 或机密的名称，在步骤内部解析实际值。

### Profile 声明的参数

Agent profile 可以声明一个使用它的步骤必须填充的参数（见 [工作流步骤参数](agent-profile.md#workflow-步骤参数)）。当它这样做时，服务器会按声明检查每个步骤的值：

- 必填参数已设置且非空（空字符串视为缺失）；
- `int` 值是最多 18 位的整数，如 `"25"` 或 `"-3"`；
- `bool` 值恰好是 `"true"` 或 `"false"`；
- 带 `enum` 的参数值必须是其中一个 enum 值，写成字符串。

步骤的值保持为带引号的字符串。步骤也可以设置 profile 未声明的参数。错误点明步骤和参数，绝不点明值：

```text
step 'read-orders': missing required param 'table_name' (declared by profile 'dynamodb-query-agent')
step 'read-orders': param 'limit' must be a whole number
step 'read-orders': param 'partition_key_type' must be one of: S, N, B
```

该检查在两处运行：

- **校验。** `museloop workflow validate` 与 `POST /workflows/validate`，无论其路径形式还是源码形式，都在语法检查通过后运行它。每个错误被加入 `errors`，结果为 `fail`。
- **运行开始。** `POST /workflows/runs` 与 `POST /workflows/runs:submit` 以 `422` 拒绝运行，错误放在 `detail` 中，且在写入任何日志之前。`museloop workflow run` 打印这些错误并退出码 1。

它在工作流保存时不运行，因此一个工作流可以在未安装其 profile 的机器上保存。它不在恢复或重放时运行，因为那使用运行的日志化规格。未安装、或加载失败的 profile 在此不产生错误；该步骤的启动会报告它，一如从前。

运行开始时什么都不填充。运行发送的正是文件中的值。声明的默认值只有在工作流构建器把它写进文件时才到达步骤，因此之后更改 profile 的默认值无法改变已保存工作流发送的内容。

## YAML 步骤字段：`when`

一个 YAML 步骤可以仅当更早某步的答案匹配某个值时运行。该步骤指定那个答案的一个字段、一个运算符和一个值：

```yaml
version: 2
name: nightly-check
steps:
  - id: check
    provider: kiro_cli
    agent: dlq-checker
    prompt: Check the DLQ and give a verdict.
    output_schema:
      type: object
      properties:
        verdict: {type: string, enum: [pass, fail]}
      required: [verdict]
    next: report
  - id: report
    provider: kiro_cli
    agent: report-writer
    when: "steps.check.output.verdict == 'pass'"
    prompt: Write the nightly report.
    next: escalate
  - id: escalate
    provider: kiro_cli
    agent: escalator
    when: "steps.check.output.verdict == 'fail'"
    prompt: "Escalate the DLQ check. Verdict: {{steps.check.output.verdict}}"
    next:
```

被跳过的步骤仍会通过它的 `next` 把运行传递下去，因此无论 `report` 是否运行，`escalate` 都会到达。要路由运行而不是逐个守护每个步骤，请使用 `next` 决策（见 [规格格式版本](#规格格式版本)）。

`when` 恰好包含一次比较：`steps.<id>.output.<field>`、一个运算符和一个值。

| 运算符 | 当该字段… | 值 |
|---|---|---|
| `==` | 恰好等于该值 | 带引号的字符串、整数、`true` 或 `false` |
| `!=` | 不等于该值 | 同上 |
| `>` | 是大于该值的整数 | 一个整数，位于 `integer` 字段上 |
| `>=` | 至少为该值 | 同上 |
| `<` | 是小于该值的整数 | 同上 |
| `<=` | 至多为该值 | 同上 |
| `contains` | 包含该文本，忽略大小写 | 带引号的非空字符串 |
| `!contains` | 不包含该文本，忽略大小写 | 同上 |

`contains` 用于 Agent 用自己的话填充的字段，例如 `steps.collect.output.response contains 'stuck'`。对自由文本做精确 `==` 很少成立，因为 Agent 很少两次写出相同的话。四个数值比较作用于 `integer` 字段，因此当计数大于 1 时 `steps.count.output.n > 1` 会运行该步骤。词运算符两侧需要空格。其他都不解析：没有 `and` 或 `or`，文本也绝不作为代码求值。像 `1 < n < 10` 这样的双边范围是两个决策 case，不是一次比较。两个条件相反的步骤构成一个双向分支。更复杂的情况，请写 Python 工作流。

语法检查会拒绝一个条件（消息点明步骤），当：

- 它无法解析；
- 它指定了一个不在列表中更早位置的步骤；
- 所指定步骤的 `output_schema` 没有同时在 `properties` 与 `required` 下列出该字段；
- 该字段没有声明单一类型：`string`、`integer` 或 `boolean`；
- 对于 `==` 与 `!=`，值的类型不同，或不是该字段 `enum` 值之一；
- 对于 `>`、`>=`、`<` 与 `<=`，该字段不是 `integer`，或值不是整数；
- 对于 `contains` 与 `!contains`，该字段不是字符串，值不是带引号的非空字符串，或该字段的 `enum` 值都不包含它。

```text
step 'report': when compares steps.check.output.verdict with 'passed', which is not one of its enum values ("pass", "fail")
```

引擎在运行到达该步骤时、步骤开始之前判断每个条件：

- **所指定的步骤已完成。** 引擎按那一步的 `output_schema` 检查其答案，然后比较该字段与值。对于 `==` 与 `!=`，类型必须匹配，因此 `1` 绝不等于 `true`，`"1"` 绝不等于 `1`。若比较成立，步骤照常运行。若不成立，则跳过。
- **所指定的步骤被其自身条件跳过。** 比较为假，因此本步骤也被跳过，分支可以接分支。
- **所指定的步骤没有已校验的答案。** 它在 `on_failure: continue` 下失败了，它 settle 为 `completed_unvalidated`，或它的答案与 `output_schema` 不匹配。决策无法做出，因此该步骤失败，错误种类为 `condition`，无尝试，其自身的 `on_failure` 生效。

带 `output_schema` 的步骤通过 `workflow_return` 工具返回其答案。引擎在该步骤提示末尾加上一条要求这样做的指令，连同 schema，因此答案能在第一次尝试就到达。

该步骤的 Agent 必须能够调用 `workflow_return`。museloop 自己的工具门总会放行它，但 Kiro CLI 只给 Agent 其已安装 `tools` 列表中的工具。`museloop install` 会为任何声明了 `museloop-mcp-server` 的 profile 把 `workflow_return` 加入该列表（见 [Provider 强制](tool-restrictions.md#provider-强制机制)），因此要把那个服务器保留在 `mcpServers` 下，并重装此前安装的 Kiro Agent。没有该工具，答案永远到不了运行：该步骤在其 reprompt 之后 settle 为 `completed_unvalidated`，而 `when` 读取它的步骤会以错误种类 `condition` 失败。

被其条件跳过的步骤从不开始：它没有终端、没有尝试。它的 `step.skipped` 事件携带原因 `condition_false`，没有答案文本。条件本身在运行的规格快照中。

提示可以用 `{{steps.<id>.output.<field>}}` 引用更早某步的答案。当那一步被跳过时，它没有答案，提示无法构建，因此使用它的步骤也被跳过，原因为 `upstream_skipped`。无论那一步自身是否有 `when` 都如此，跳过会传递给任何之后使用其答案的步骤。要让一个步骤在每条路径上都运行，给它一个只使用总会运行的步骤的提示。

一个所有步骤都以这种方式完成或被跳过的运行以 `completed` 结束。

**恢复**保留已完成的步骤及其答案，并重新运行其他每个步骤，包括被跳过的。每个条件都对相同答案再次求值，因此给出相同结果。用 `museloop workflow step` [重跑单步](#重跑单步) 会无论其条件说什么都运行一个条件步骤，且绝不改变该运行。

## 规格格式版本

YAML 工作流用顶层 `version:` 声明其格式。本 museloop 读取格式 2。没有 `version` 的文件是格式 1，即 `next` 存在之前的格式。

### `next`：步骤之后运行去向何处

在格式 2 中每个步骤都有 `next`。没有默认值。其值是以下之一：

- 列表中更靠下的步骤 id：运行去往该步骤；
- 空（`next:` 后面什么都没有）：运行在此步骤后结束；
- 一组 case 的列表，使该步骤成为一个决策。

决策取第一个 `when` 成立的 case。若都不成立，则取 `else` case。空的 `to:` 或 `else:` 结束运行。

没有 `else` 的列表只有在它总能找到路径时才被允许。它的 case 必须全部对同一字段使用 `==` 并覆盖该字段的所有值：一个布尔，或一个带 `enum` 的字段。决策还需要一个答案来读取。因此，当一个 case 读取一个可被跳过的步骤，或决策步骤本身可被跳过时，没有 `else` 的列表会被拒绝。一个步骤可被跳过，当它有 `when`，或当其提示使用了可被跳过步骤的答案。消息点明这两个步骤：

```text
step 'decide': its next needs an else, because step 'report' can be skipped
```

读取被跳过步骤的 case 为假，因此有 `else` 时运行走 `else`。

```yaml
version: 2
name: order-check
steps:
  - id: classify
    provider: kiro_cli
    agent: classifier
    prompt: Classify the order as A or B.
    output_schema:
      type: object
      properties:
        path: {type: string, enum: [A, B]}
      required: [path]
    next:
      - when: "steps.classify.output.path == 'A'"
        to: handle-a
      - when: "steps.classify.output.path == 'B'"
        to: handle-b
  - id: handle-a
    provider: kiro_cli
    agent: worker
    prompt: Handle path A.
    next:
  - id: handle-b
    provider: kiro_cli
    agent: worker
    prompt: Handle path B.
    next:
```

`next` 目标必须是列表中更靠下的步骤，因此列表保持为有效的运行顺序，`next` 绝不会循环。每个步骤都必须可达，且一个步骤只读取通往它的每条路径上各步骤的答案。`next` 是决策的步骤不能同时携带 `when` 或使用 `on_failure: continue`，因为任一都会让运行在无可决之答案的情况下到达该决策。运行绕过的一个步骤以原因 `not_on_path` 被跳过。

### 运行较旧的工作流

格式 1 文件在运行开始时被以 `409` 拒绝，并给出一条升级消息。用 Workflows 页面上的 Upgrade 按钮、`museloop workflow upgrade <name>`，或对每个需要升级的用 `museloop workflow upgrade --all` 升级它。升级会加上 `version: 2` 并给每个步骤加一个 `next`，最后一个为空。它保留格式 2 认识的每个键。它移除格式 1 忽略的键并列出它们：museloop 不认识的键，以及步骤的 `when`（格式 1 从不运行它）。因此工作流以相同顺序运行相同的步骤。注释不保留，因为 museloop 会重写文件。在升级前已开始的运行仍可恢复：它保存的副本在内存中同样被升级，日志保持原样。

`version` 比本 museloop 新的文件会被拒绝，并给出一条升级 museloop 的消息。本发布之前的 museloop 版本不认识 `version` 或 `next`。它们忽略两者，也忽略 `when`，因此它们会自顶向下运行一个格式 2 文件，包含每一个分支。不要在较旧的 museloop 上运行格式 2 文件。

## 运行：提交并跟随、脱离、或阻塞

`museloop workflow run` **异步提交运行，然后跟随它**——一旦运行被持久记录就打印 run id，然后轮询直到运行到达终态，在 `completed` 时退出码 0，在 `failed`/`cancelled` 时退出码 1。因为 id 在运行结束之前就打印，运行在其整个生命周期内都可寻址（`status`、`wait`、`result`、`cancel`）。

三种形态：

| 调用 | 行为 |
| --- | --- |
| `museloop workflow run <name>` | 提交、打印 id、跟随后到终态。**Ctrl-C 脱离**——它从不取消；运行在服务端继续。 |
| `museloop workflow run <name> --detach` | 提交、打印 id、立即退出 0，不跟随。 |
| `museloop workflow run <name> --wait` | 保留的完全阻塞路径：握住 socket 直到运行结束。 |

> **破坏性变更（issue #505）——`--json` 输出形态。** `run --json` 以前会回显完整的 `WorkflowRunResult`（`run_id`、`workflow_name`、`state`、`steps[]`、时间戳、`kind`）。因为默认路径现在*跟随*而非阻塞，它只发出稳定的终态对象：
>
> ```json
> { "run_id": "hello-1", "state": "completed" }
> ```
>
> 一个非 TTY 的普通 `run`（不带 `--json`）也发出此 JSON，因此管道调用有一个稳定的机器格式。**从 `run --json` 读取 `steps[]` 或 `workflow_name` 的脚本必须更改**：用 `museloop workflow result <id> --json`（或运行中途快照用 `museloop workflow status <id> --json`）显式获取完整结果。退出码不变，且在 TTY、非 TTY 与 `--json` 之间完全一致。
>
> **`--wait --json` 是例外**：它仍发出完整的 `WorkflowRunResult`。`--wait` 是保留的完全阻塞路径，因此一次调用返回所有内容正是使用它的理由。只有默认跟随路径与 `--detach` 发出窄的 `{run_id, state}` 对象。

因此有两种机器形态，由调用方式选择：

| 调用 | `--json` 形态 |
| --- | --- |
| `museloop workflow run <name>`（默认跟随） | `{run_id, state}` |
| `museloop workflow run <name> --detach` | 202 响应体——`{run_id, state, links}` |
| `museloop workflow run <name> --wait` | 完整的 `WorkflowRunResult` |
| `museloop workflow result <id>` | 完整的 `WorkflowRunResult` |
| `museloop workflow status <id>` | 运行中途快照 |

注意 `result`、`status` 或 `workflow_result` / `workflow_wait` MCP 工具都不返回运行级 `output` 字段：运行级输出不记入日志，因此只能从阻塞的 `run --wait` 路径获得。每步输出总是在 `steps[].output` 上存在。

根据运行如何被触发的选择形态，因为客户端上限不同：

- **`museloop workflow run`（CLI）** 通过轮询跟随，因此没有单个请求需要挺过整个运行。`--wait` 使用 **~8820s（~2.45h）** 的客户端 socket 超时。
- **`workflow_run` MCP 工具（从 Agent 会话内）** 阻塞，受 **MCP 宿主自身的每工具调用超时** 约束——一个取决于宿主的限制（几十秒到几分钟），可能 **丢掉一个长的阻塞调用并丢失其返回值，即便服务端运行仍在继续**。对于来自 Agent 的长运行，优先用提交 + 轮询：`workflow_run` 带一个预先声明的 id，然后 `workflow_status` / `workflow_wait`。

始终在开始前 **预先声明 run-id**，以便你（或用户）可以 `museloop workflow status <id>` 与 `museloop workflow cancel <id>`。

## 观察一次运行

Web UI 的运行视图显示每个步骤的状态、其最终答案及其终端。它从三处读取它们，任何有读权限的客户端也能读取。

**最终答案。** 当一个 YAML 步骤 settle 时，它像脚本步骤一样保存其最终答案：步骤最后一条终端消息，机密已脱敏，上限 32 KiB。`GET /workflows/runs/{run_id}` 把它作为 `steps[].result` 返回，一个含 `text`、`status`、`truncated` 与 `redacted` 的对象。一个失败、或在运行中被取消的步骤，保存一个 `text` 为空的答案，其状态（`failed` 或 `skipped`）作为 `status`。对于尚未 settle 的步骤，以及来自此变更之前运行的步骤，`result` 为 `null`。恢复会清除它重新运行的每个步骤的已保存答案。答案无论 `workflow_journal_capture_output` 如何都保留在运行日志中，与步骤行的其余部分一样（见 [配置](configuration.md#记忆memory)）。

**实时屏幕。** 步骤的 `terminal_id` 在其终端存在时、步骤运行期间就被设置。`GET /workflows/runs/{run_id}/steps/{step_id}/screen` 把那个终端的屏幕作为纯文本返回：最后 200 行，已脱敏。终端按宽度换行的行会先被拼接，因此一个换行的机密仍被脱敏。herdr 无法拼接它们，因此在 herdr 上被跨行拆分的机密不会被脱敏。这是一次只读抓取。它从不附着到终端、发送输入或调整 Agent 窗口大小。一旦终端结束，它返回 `410`。

**转录（transcript）。** 当步骤的终端结束时，museloop 保存其滚动缓冲（scrollback），换行的行以同样方式拼接。之后，`GET /workflows/runs/{run_id}/steps/{step_id}/transcript` 返回其最后 256 KiB，已脱敏。清理服务在 14 天后（`RETENTION_DAYS`）随终端的其他日志一并删除它。已保存的答案保留，因为它在日志中。一个超时或崩溃的步骤保持其终端打开以供检查，因此其屏幕仍可读，其转录只在该终端被删除时出现。

**事件时序。** `terminal.created` 在步骤终端存在时、步骤结束前即发出。每次打开终端的尝试发出一个，在 `step.attempt.started` 之后、尝试的结果（`step.completed`、`step.attempt.failed`、`step.failed` 或 `step.skipped`）之前。当一个步骤的结构化输出缺失或无效时，它的唯一一次 reprompt 在同一次尝试中于新终端上运行：该步骤的 `terminal_id` 移到那个终端，第二个 `terminal.created`（相同尝试编号）说明此事。

## 扇出（并发）

要并发运行步骤，使用一个 `concurrent.futures.ThreadPoolExecutor`，并给**每个并发 `run_step` 一个显式、稳定的 `step_id`**：

```python
import hashlib
import re
from concurrent.futures import ThreadPoolExecutor
from museloop_workflow import run_step, emit_output, ShimError

def step_id_for(name):
    # [A-Za-z0-9_-], at most 64 chars; the digest keeps "a b" and "a.b" apart
    slug = re.sub(r"[^A-Za-z0-9_-]", "_", name)[:40]
    return f"summarize-{slug}-{hashlib.sha256(name.encode()).hexdigest()[:12]}"

def summarize(name):
    try:
        h = run_step("claude_code", "reviewer",
                     f"Summarize {name}. Return the summary only.",
                     step_id=step_id_for(name))     # STABLE, explicit step_id (required)
        return name, h.output
    except ShimError as exc:                          # per-unit tolerance
        return name, f"ERROR: {exc}"

items = sorted(some_items)                            # sorted() → stable item→step_id map
with ThreadPoolExecutor(max_workers=2) as pool:       # 2 is a good default for claude_code
    results = dict(pool.map(summarize, items))
emit_output(results)
```

为什么有这些规则：

- **扇出必须显式 `step_id`。** 默认的 `call-N` 计数器并发调度下是无*竞争*的，但**跨运行不确定**——线程时序决定哪个调用认领哪个 `call-N`，因此恢复会重放错误的结果并抛出 `ReplayDivergenceError`。`validate` 在见到 executor 使用而无 `step_id` 时警告；把警告视为承载实质后果。
- **对输入 `sorted()`** 以便 item→`step_id` 映射跨运行稳定。
- **`step_id` 是 1-64 个来自 `[A-Za-z0-9_-]` 的字符。** `validate` 检查 f-string id 的字面文本，因此格式进其中的每个值也必须遵守该规则。像文件名这样的 item 名通常不遵守，因此上面用了 slug 加 digest。不要用列表索引作键：如果输入在暂停与恢复之间改变，相同 id 就指向不同 item 并重放错误的已存结果。
- **`max_workers=2` 是 `claude_code` 的合理默认**（实测：更高的值会饿死最重的步骤）。当步骤轻时，调优它——把它暴露为一个输入。

端到端模式见 [`docs/examples/fanout_example.py`](examples/fanout_example.py)。

## 运维提示

- **机密是引用，绝不是字面输入。** 输入以明文记入日志并在恢复时重放。传递一个*名称*（环境变量名、secret id）并在步骤内解析实际机密，而不是作为 `--input`。
- **把步骤匹配到 Agent 的能力。** 一个**只读角色**（如 `reviewer`）被要求*写*文件，会把整个步骤预算耗在等待一个它得不到的许可上。只读步骤必须 READ 其输入并 RETURN 内联发现。只有可写角色（如 `developer`）才应被要求写文件。
- **把大输出写到文件，返回路径。** 不要内联返回数兆字节——让步骤写到磁盘并返回路径。
- **优先无头 provider（`claude_code`）。** `kiro_cli` 目前会在工作流步骤的交互式提示上挂起（修复已计划）；在它落地之前，使用无头 provider。

## 恢复

`museloop workflow resume <run-id>` 重新驱动一个被中断的运行。你的脚本从不检查 "我是否在恢复？"——它**每次都自顶向下重新执行**，服务器在每个步骤调用到达时决定它。每个步骤落到三种结果之一：

| 结果 | 会发生什么 |
| --- | --- |
| **replayed（重放）** | 返回已存结果，**什么都不运行**。`StepHandle.replayed` 为 `True` |
| **executed（执行）** | 步骤真正再次运行 |
| **halted（暂停）** | museloop 不会独自决定这个：运行在该步骤停下并等待人工 |

第四种结果结束的是整个运行而非一个步骤：如果脚本在某步骤的 key 处改变了，该步骤**发散（diverge）**，运行以 `ReplayDivergenceError` 失败。**确定性**脚本（见校验）无代码改动即可干净恢复；非确定性的会发散。

> **`replayed` 限定 `terminal_id`。** 一个被重放步骤的 handle 携带 ORIGINAL（原始）`terminal_id`，而那个终端**已不存在**。`replayed` 是唯一阻止你对一个死 id 读取、写入或等待的东西——在你触碰 `terminal_id` 之前检查它。当已存尝试在其终端存在之前失败时，一个被重放的 `terminal_id` 为 `None`。

哪些步骤可重放由该步骤的*影响执行的*输入决定——provider、agent profile 名、提示，以及决定实际运行内容的其他字段。在相同步骤 key 处更改其中之一，该步骤会发散而非重放。这就是上面确定性规则承载实质后果的原因。

> **恢复在重新驱动任何东西之前，会检查它仍是同一个工作目录。** 当审批强制开启时，恢复会把运行的工作目录根与运行被接纳时记录的标识比较，若该路径下的目录已不再是获批准的那个——或无法再读取——则以 `409 plan_inputs_changed` 拒绝。这发生在恢复**接纳**时、generation 递增之前、写下任何恢复决策之前，因此一次被拒绝的恢复什么都不改，并让该运行任何仍活着的进程保持不动。该检查覆盖两种根类型；关于标识是什么、以及它抓不到什么，见 [Plan 审批](#plan-审批脚本层)。恢复在其他方面不受影响：目录从未移动的运行完全像以前一样恢复，在此检查存在之前被接纳的运行没有记录标识，会在无此检查下恢复。

### 暂停与 `--decide`

一个步骤在其结果确实未知或无法验证时暂停：它被派发却从未 settle 且没有声明的恢复策略允许重执行；其已存结果不可读；其记录的来源在当前方案下无法验证；或其作者声明了 `recovery="manual"` 并要求查看它。脚本内部该暂停作为 `409` 到达——一个 `ShimHTTPError`，其响应体点明 `kind: "decision_required"`、`step_id` 以及触发的条件；`str(exc)` 现在也显示 `(decision_required)` 和消息。

通过为每个暂停步骤指定一个决策并再次恢复来解决它：

```bash
museloop workflow resume <run-id> --decide <step_id>=rerun   # re-execute that step
museloop workflow resume <run-id> --decide <step_id>=skip    # accept its stored result
```

`--decide` 可重复——每个暂停步骤一个。通过 MCP，`workflow_resume` 把相同的东西作为一个 `decisions` map，`{step_id: "rerun"|"skip"}`。

> **一个决策恰好授权一次尝试。** 如果那次尝试在 settle 前崩溃，下一次恢复会再次询问，而不是在旧同意上重执行。**同意不会跨恢复持续**——一个 `rerun` 绝不是之后某次的永久授权。

重跑一个步骤究竟是否可接受，是*你*用 `step()` 的 `recovery=` 关键字声明的。museloop 无法验证这样的声明，也不尝试：恢复策略声明重跑该步骤意味着什么，绝不授予做它的许可。声明之前见 [编写指南](workflow-scripts-authoring-guide.md)。

上面扇出模式中笼统的 `except ShimError` 有两条警告：`ShimHTTPError` 是 `ShimError`，因此一个 catch-all 会吸收一次暂停或一次发散，并让运行以一个哨兵值完成，而那里本该需要一个人工决策。当 `.status == 409` 时重新抛出。

## 重跑单步

`museloop workflow step <run-id> <step-id>` 重执行一个已记录运行的**单个**步骤——通常是一个已完成（或失败）的步骤——而不重跑整个工作流。编写一个长工作流过去意味着每次改提示都要完整重跑——在 57 步中的第 55 步改两句话，代价是要再次到达第 55 步。这个动词闭合了那个循环：

```bash
# re-run step 55 exactly as recorded
museloop workflow step run-abc123 draft-summary

# re-run it with an edited prompt (from a file, or inline)
museloop workflow step run-abc123 draft-summary --prompt-file /tmp/better-prompt.md
museloop workflow step run-abc123 draft-summary --prompt-override 'Be terse. {{steps.research.output.notes}}'
```

该步骤的提示从**已记录的**运行解析——其日志化输入与其前驱的输出——因此一个从更早步骤取模板的步骤，用它原本看到的值运行。替换提示替换的是*模板*：其中的 `{{...}}` 引用仍对该运行解析，这正是让编辑过的提示可原地运行的原因。

源运行**绝不修改**：不写日志行，不发事件，已记录步骤自身的输出仍可读。想重放多少次都行。解析后的提示与输出并排打印，因为看起来错的输出，通常是提示解析得与预期不同。

一个**仍在运行**的运行也照样可以，故意如此：同样的不可变性正是让它安全的原因，因此你可以在运行还在磨第 30 步时就迭代第 12 步的提示。并发重放——哪怕是同一步骤——相互独立；每个都有自己的私有槽用于结构化输出。

限制：仅 YAML 层运行（脚本层步骤的输入来自脚本，不来自规格快照），且前驱从未产生输出的步骤无法重放——那会以点名缺失引用的方式失败，而不是带着空白运行。空的 `--prompt-override`（或空的 `--prompt-file`）会被拒绝而非运行：省略该标志以复用记录的提示。一次重放不可取消——一个被观察的步骤会跑到步骤超时。步骤运行了退出码为 0，失败了为 1。

重放故意不出现在日志与事件流中，这正是让它们非破坏性的原因——因此它们对任何把这些当作执行审计日志读取的东西也不可见。每一次都由服务器以 INFO 记录；那就是痕迹。

## CLI 参考

全部十七个动词都在 `museloop workflow` 之下。

| 动词 | 标志 | 描述 |
| --- | --- | --- |
| `validate <file>` | `--json` | 校验一个已安装的规格而不运行它。路径相对 workflows 目录解析。有效退出 0，无效退出 1。需要升级的文件也退出 1。用 `create` 或 `update` 校验并安装草稿。 |
| `create <name>` | `--from-file <path>`（必填），`--json` | 从源码文件创建一个名为 `<name>` 的**新** Python 规格。拒绝覆盖已有规格——请用 `update`。仅 Python；YAML 层的名字会被拒绝并给出一条点明该限制的消息。源码作为文本发送，由**服务器**决定它落在哪里（校验、lint 门、路径收敛、原子写入、索引更新全在服务端发生）。打印新的 `content_hash`，这正是 `update` 接下来需要的。创建成功退出 0，被拒绝/出错退出 1。 |
| `update <name>` | `--from-file <path>`（必填），`--expected-hash <hash>`（必填），`--json` | 替换一个**已有**规格的源码，拒绝过期的更新。拒绝创建——请用 `create`。`--expected-hash` 必填且绝不替你计算：它是你对你相信自己正在替换的内容的主张，而一个从即将被覆盖的文件派生的 hash 会永远匹配。没有 `--force`。从 `get <name>`（`Hash:` 行）获取当前 hash。 |
| `list` | `--dir <path>`、`--json` | 列出已索引的工作流（从磁盘上的规格文件重建）。脚本层行在步骤计数处显示 `-`。 |
| `get <name>` | `--json` | 显示某个名字或文件路径对应的已解析/已校验规格。 |
| `delete <name>` | `--yes` / `-y`、`--json` | 删除一个工作流的规格文件与索引行（除非 `--yes`，否则提示确认）。 |
| `upgrade <name>` | `--all`、`--yes` / `-y`、`--json` | 把一个存储在 workflows 目录中的 YAML 工作流升级到当前规格格式。显示 diff，然后除非 `--yes` 否则在提示后写入。`--json` 不提示，因此需要 `--yes`，并列出每个目标的 `removed_keys` 与 `has_comments`。`--all` 升级每个需要升级的已存工作流：一个失败不会阻止其他，每个结果都打印，若有任何失败命令退出 1。见下方 [规格格式版本](#规格格式版本)。 |
| `run <name_or_path>` | `--input k=v`（可重复）、`--run-id <id>`、`--working-directory <path>`、`--detach`、`--wait`、`--json` | 提交一次运行并跟随后到终态。`--detach` 提交后退出；`--wait` 内联阻塞。完成退出 0，失败/取消退出 1。`--json` 发出 `{run_id, state}`——见上面的破坏性变更说明。 |
| `status <run_id>` | `--json` | 某次运行的时点状态快照（完整细节，含步骤）。 |
| `runs` | `--state <state>`、`--limit <n>`、`--json` | 从持久日志列出已记录的运行，最新在前。 |
| `wait <run_id>` | `--json` | 通过轮询跟随一个已提交的运行直到终态。退出码与 `run` 相同。 |
| `result <run_id>` | `--json` | 某次运行的完整 `WorkflowRunResult`——`run --json` 不再打印的全细节面。也对**进行中**的运行作答（迄今已 settle 的步骤），不只对已完成的，并且对脱离的或重启后的运行有效，因为它由日志组装。 |
| `events <run_id>` | `--follow/--no-follow`、`--after-seq <n>`、`--json` | 以 SSE 流式传输每次运行的实时有序进度。`--no-follow` 做一次性批量读取。需要 issue #504 的事件路由——在没有它的构建上，两种模式都报告流不可用并指向 `wait`/`status`，而不是声称运行未知。 |
| `resume <run_id>` | `--decide STEP_ID=rerun\|skip`（可重复）、`--json` | 从日志恢复一个崩溃/失败的运行（阻塞）。每个步骤被重放、执行或暂停。`--decide` 解决一个暂停步骤并授权**恰好一次尝试**——见上面的暂停与 `--decide`。 |
| `step <run_id> <step_id>` | `--prompt-file <path>`、`--prompt-override <text>`、`--json` | 实时重执行一个已记录步骤（阻塞），从已记录的运行解析其提示。让运行不被触碰。两个提示标志互斥。仅 YAML 层。运行了退出 0，失败退出 1。 |
| `cancel <run_id>` | — | 协作式取消一个运行中的工作流。 |
| `approve <plan_id>` | `--json` | 批准一个 plan 标识符，使该 plan 的运行可以开始。幂等——重复会报告原始批准者与时间戳而不是覆盖它们。**没有撤销。** 认证启用时需要 `museloop:admin` 范围。批准（无论新近还是已批准）退出 0，被拒绝/不可达退出 1。见下方 [Plan 审批](#plan-审批脚本层)。 |

## MCP 工具参考（从 Agent 会话内）

十五个工作流工具通过 MCP 暴露。每个在每条路径上都返回结构化的 `{ok, ...}` 信封，且绝不向 Agent 循环抛出异常。

| 工具 | 描述 |
| --- | --- |
| `workflow_create` | 从源码**文本**（不是路径）创建一个**新** Python 规格。`POST /workflows` 上的瘦客户端；拒绝覆盖已有规格。 |
| `workflow_update` | 替换已有规格的源码，拒绝过期更新。需要 `expected_hash`——你认为该规格当前拥有的 hash。 |
| `workflow_get` | 读回一个规格，含其源码与 `content_hash`。FR-10 的 "inspect" 操作：工作流当前**是什么**，而不是你最后发送的。 |
| `workflow_validate` | **不创建任何东西**地 lint 规格源码。接收文本，因此草稿可在到处都不存在时先检查——校验、修改、然后创建。 |
| `workflow_run` | **内联**（阻塞）运行一个工作流直到完成。受 MCP 宿主每工具调用超时约束——见上面的上限说明。 |
| `workflow_start` | **异步**提交一次运行；立即返回 run id 而不等待。 |
| `workflow_status` | 某次运行的时点状态快照。 |
| `workflow_wait` | 轮询一个已提交运行到终态，然后返回 `{ok, run_id, state, kind, steps}`。 |
| `workflow_result` | 某次运行的完整保留结果；对脱离的或重启后的运行可作答。 |
| `workflow_list` | 从持久日志列出已记录的**运行**（不是规格）。 |
| `workflow_events` | 读取每次运行的实时有序进度。需要 issue #504 的事件路由。 |
| `workflow_resume` | 从日志恢复一个崩溃/失败的运行。每个步骤被重放、执行或暂停；一个 `decisions` map（`{step_id: "rerun"\|"skip"}`）解决一个暂停步骤并授权**恰好一次尝试**。 |
| `workflow_cancel` | 协作式取消一个运行中的工作流。 |
| `workflow_return` | 由 worker 调用，把其结构化步骤输出交还给运行。 |
| `workflow_plan_approval` | **只读。** 报告某次运行的 plan 标识符以及该 plan 是否已批准。故意**没有授予审批的 MCP 工具**——见下面的不对称说明。 |

### CLI ↔ MCP 名字映射

两个界面各自演化，名字**并不**对齐。在假定一个动词和一个名字相似的工具做同样的事之前，先读这张表：

| 概念 | CLI 动词 | MCP 工具 |
| --- | --- | --- |
| 创建规格 | `create --from-file <path>` | `workflow_create`（源码**文本**） |
| 更新规格 | `update --from-file <path> --expected-hash` | `workflow_update`（源码**文本**） |
| 读取规格 | `get <name>` | `workflow_get` |
| 校验 | `validate <file>`（已安装规格） | `workflow_validate`（源码**文本**，含草稿） |
| 列出工作流**规格** | `list` | *（无——MCP 没有规格列表工具）* |
| 列出工作流**运行** | `runs` | `workflow_list` |
| 异步提交 | `run`（默认） | `workflow_start` |
| 内联/阻塞运行 | `run --wait` | `workflow_run` |
| **授予** plan 审批 | `approve <plan_id>` | *（无——故意）* |
| **报告** plan 的审批 | *（无）* | `workflow_plan_approval` |

> **四对编写操作按名字对齐，但不按输入对齐。** CLI 上的 `create` 与 `update` 取一个**草稿文件路径**，而 `validate` 取一个已在 workflows 目录中的规格路径；这三者在 MCP 上都取**源码文本**。这是故意的——一个 Agent 把草稿握在上下文中，无处安放文件，而一个人磁盘上已经有一份——但这意味着 CLI 标志与工具参数不可互换。两个方向都由服务器做校验、收敛检查和写入；两个界面都不自己写规格目录。
>
> **`list` 与 `workflow_list` 是假朋友。** CLI 的 `list` 列出**规格**；MCP 的 `workflow_list` 列出**运行**。一个 Agent 伸手去拿 "列表工具" 期望规格，得到的却是运行。`workflow_list` 的 CLI 等价物是 `museloop workflow runs`。
>
> `run` 与 `workflow_run` 也不等价：CLI 的裸 `run` 异步提交并跟随，而 MCP 的 `workflow_run` 内联阻塞。CLI 默认的 MCP 对应物是 `workflow_start`。
>
> **审批的不对称是故意的，不是遗漏。** CLI 能授予审批而 MCP 不能；MCP 能报告一个审批而 CLI 没有专门的动词做那件事（`museloop workflow approve` 找到已有记录时报告它）。一个 MCP 授予工具会让 Agent 批准它刚写的 plan，而这恰恰是审批门存在要防止的。遇到拒绝的 Agent 应调用 `workflow_plan_approval` 并请人工运行 `museloop workflow approve`。

## Plan 审批（脚本层）

脚本 plan 在运行前需要人工审批：操作者用 `museloop workflow approve <plan_id>` 使用来自 `403` 拒绝的确切标识符批准它，然后再次运行。新或已改脚本 plan 的首次运行按设计被拒绝。Agent 必须把标识符呈现给用户并停止；没有授予审批的 Agent 端工具。

**本节内容都不适用于 YAML 工作流。** 脚本层审批强制默认开启。

对于任何 Git 仓库之外的工作目录，plan 标识符记录该目录的规范路径、该目录在文件系统上的自身标识（其 device 与 inode），而关于其内容则什么都不记录。

脚本层运行在运行开始时冻结一份**执行清单（execution manifest）**——工作流的源码 hash、其解析后的输入、仓库/worktree 基线，以及已安装 agent profile 集合的 digest——并从影响执行的字段派生一个 **plan 标识符**（`plan_id`，形式为 `plan-v2:<digest>`）。更改其中任何一个，`plan_id` 就改变，这就是已改 plan 需要自己审批的机制。清单实际持久化的是结果性的不透明 `plan_id`，而不是 profile 集合 digest 本身——digest 被计算、折入 `plan_id` 并丢弃；它绝不作为自身的值写入清单。

> **agent profile 集合是 plan 身份的一部分，且是整个集合。** 一个步骤的行为与工具策略来自它所命名的任意 agent profile，在启动时从一个位于脚本之外的文件解析，因此编辑一个 profile 会改变一个已批准 plan 的执行方式。脚本层步骤是通过执行 Python 发现的，因此在审批时刻并没有一份运行将命名哪些 profile 的清单——digest 因此覆盖**每一个已安装 profile**，而不只是脚本碰巧用到的那些。实际后果：`museloop install <anything>`，或编辑你 agent 存储中的任何 profile，或编辑 `museloop install` 为某个 profile 写下的任何文件（Kiro agent JSON、Copilot 或 OpenCode agent 文件、共享的 OpenCode `opencode.json`、已安装的 context 副本），都会使每一个既有审批失效，每个 plan 的下一次运行都会被拒绝，直到重新批准。打包的内置 profile 也在集合中，因此一次改了某个内置 profile 的 museloop 升级也会移动每一个 `plan_id`。

> **Git 之外的工作目录受其身份约束，而不是其路径。** 路径不是身份：一个目录被移走并被同一路径下的另一个目录替换，仍保留该路径。因此对于非 Git 根，标识符记录该目录的 device 与 inode（`st_dev`、`st_ino`）连同其规范路径，启动守卫在运行中每次 agent 启动时重新检查这对值。把目录移走并在该路径放一个不同的目录——或在那里挂载一个不同的文件系统——下一次运行得到一个新的 `plan_id` 并被拒绝，直到重新批准；在运行进行中做这件事，该运行的下一次 agent 步骤会以 `plan_inputs_changed` 被拒绝，对它的一次**恢复**也是如此。这**不**能抓到的，是一个目录被**删除后又重建**在同一路径：ext4 与 XFS 会把刚释放的 inode 号发出去，因此重建的目录可能拿回同一对值并保住审批。见 [一次审批不覆盖什么](#一次审批不覆盖什么)。
>
> 一个 **Git** 根的 `plan_id` 故意不这样绑定——它的身份是 commit 加上 worktree digest，这是内容而非位置，因此同一路径下的不同目录已经产生不同的 `plan_id`，且两个处于相同状态的 checkout 继续共享一个审批，无论在一台机器还是两台。
>
> **启动守卫也绑定 Git 根，而那并不是同一回事。** 上面的论证只解决了**跨运行**的情况。运行内部或恢复时没有任何东西重算 `plan_id`：恢复复用已冻结在运行上的标识符，一次 agent 启动只比较每次运行的记录。因此在一次长步骤期间 `git worktree remove` 然后 `git worktree add <same path> <other branch>`，或在路径处重新 clone，否则会让脚本在旧目录中继续运行（其工作目录让旧 inode 保活），而之后每一个终端都**按路径**在替换的 checkout 内启动，处于原始审批之下。因此守卫为两种根记录同一 device 与 inode 对，取自标识符所用的同一次 `stat`。那一对值从不进入 `plan_id`，因此 **没有任何 Git 标识符移动，也没有任何既有 Git 审批失效。**
>
> 那一对值标识本机上的一个目录，因此一个非 Git plan 的标识符按构造就是机器本地的，任何在不改变目录的前提下重新编号它的东西——从备份恢复、`rsync` 进一个新目录、一次分配了不同 device 号的重新挂载——都要付出一次重新批准。这就是绑定的代价，而且它是应当优先的方向：一次虚假的重新批准只是一次提示，而一次被复用的审批则是一个无人审查的目录。**对于一次已在进行的运行，代价可能是这次运行本身**，而不只是一次重新批准：有些文件系统在挂载时取 device 号（NFS 就是一例），因此崩溃与恢复之间的一次重启或重新挂载会让记录的对值无法匹配。那次恢复以 `plan_inputs_changed` 被拒绝，操作者启动一个新运行，这是失败关闭的方向——守卫无法区分 "同一目录，新的 device 号" 与 "不同目录"。
>
> **当文件系统提供不了可用的身份时，museloop 回退并明说。** 有些网络挂载、容器 overlay 与 Windows 卷对目录报告没有 inode。museloop 不拒绝那些运行——那会让这样的文件系统上的每个脚本运行都不可批准——它也不悄悄跳过绑定。清单记录 `repo_baseline.root_identity: {"bound": false, "reason": "root_identity_unsupported"}`（如果目录根本读不了则为 `root_identity_unreadable`），服务器记录一条携带该原因、不含路径的警告，且未绑定标记本身是 `plan_id` 的一部分——因此一个根身份无法绑定的 plan，其标识符与能绑定的不同，你能看出自己批准的是哪一个。在这样的文件系统上，非 Git 根回退到仅路径身份，也就是在此变更之前每个非 Git 根所拥有的。

> **迁移：新运行移到 `plan-v2`；已批准的 `plan-v1` 恢复仍然通过。** 升级之后计算的 `plan_id` 总是使用新的 `plan-v2:` 方案，因此每个 plan 的首次新运行会被拒绝，直到以其 `plan-v2:` 标识符重新批准——一个 `plan-v1` 审批证明的是一个从未审查过其 agent profile 的 plan，因此它无法满足新方案。这**不**触及一个在升级前已冻结并批准、且保持可恢复的运行：恢复逐字复用该运行已冻结的 `plan_id`，而不是重算它，因此一个已批准的 `plan-v1` 恢复仍在其原始审批上继续。它的每次运行启动守卫记录不携带方案标记，因此其每次 agent 启动仍按它被接纳时的规则检查（仅 profile 文本，不含已安装文件）；新运行记录 `launch-guard-v2` 并按完整规则检查。每个 plan 一旦全新运行就重新批准一次。
>
> 上面的根身份绑定**不**提升方案——`plan-v2` 命名的是字段集合，而根身份是既有字段中的新内容，而不是新字段。它确实会改变每个工作目录位于 Git 之外的 plan 的标识符，因此那些 plan 被拒绝一次并在其新的 `plan-v2:` 标识符下重新批准。位于 Git 工作目录中的 plan 保留其既有标识符。一个已被接纳并保持可恢复的运行继续启动其步骤：其 `launch-guard-v2` 记录不携带根身份，而在该绑定存在之前写下的记录会在无它的情况下检查，而不是被拒绝。

### 它默认开启

审批强制**默认开启**。

> **这是一次行为变更，不是一个修复。** 一个昨天在无审批下运行的脚本层 plan 今天会被拒绝。如果你非交互地运行脚本层工作流，先用 `museloop workflow approve <plan_id>` 批准每个 plan，或如下所示选择退出。YAML 层工作流不受影响。

无需任何东西来启用它。环境变量仍然有效，现在用于重新声明默认值，而不是打开它：

```bash
# the default -- the gate is already on
museloop-server

# re-assert it explicitly (for example in a script whose settings.json you do not control)
MUSELOOP_WORKFLOW_REQUIRE_APPROVAL=1 museloop-server

# invoke the CLI client normally
museloop workflow run my-script
```

#### 选择退出

只有服务器的 `settings.json` 能关闭该门：

```json
{
  "workflow": {
    "require_approval": false
  }
}
```

#### 从畸形设置中恢复

当 `MUSELOOP_WORKFLOW_REQUIRE_APPROVAL` 未设置、不可读、无法解码、JSON 畸形或审批设置无效时，**失败关闭**：门保持开启。修复 `settings.json` 并重启或重载 museloop 服务器。一个有效的显式 JSON 布尔 `workflow.require_approval: false` 是唯一的设置文件退出方式；`null`、字符串与数字无效，不会禁用强制。

#### 一次拒绝长什么样

拒绝原因故意各不相同，因为操作者接下来的动作不同：

| 状态 | 含义 | 该做什么 |
|---|---|---|
| `403` | 该 plan 的 `plan_id` 没有审批。 | `museloop workflow approve <plan_id>`，然后再次运行。 |
| `409` | `plan_inputs_changed`：当审批强制开启时，运行记录的 agent profile 或 memory 设置改变了，其工作目录路径处的目录被替换或移除，其启动状态不可读，审批强制在这次运行开始后被打开，或审批设置无法读取。这从某个 agent 步骤的 `POST /terminals/run-step` 浮现，而非首次运行尝试。 | 因输入改变、工作目录被替换、启动状态不可读或强制新近启用而启动一个新运行。一个被**移除**而非替换的工作目录需要先恢复——在不存在的路径里启动新运行会以 `422` 被拒绝。如果审批设置无法读取，修复 `settings.json`，然后恢复。 |
| `503` | museloop 无法计算 plan 标识符：未跟踪文件超过 64 MiB 或含不支持的条目、Git 不可用/不可读/超时、快照期间文件改变、profile 不可读、冻结失败，或较旧的运行没有记录身份。 | 遵循消息；仅当它说原因是暂时性时才重试。任何审批都无济于事。 |
| `503` | 审批存储无法读取，因此 museloop 无法判断该 plan 是否已批准。 | 恢复数据库访问，然后重试。运行保持被拒绝。 |

操作者可以把设置文件 [退出](#选择退出) 作为一个明确的策略决定。Agent 必须遵循拒绝消息，且不得禁用审批强制。

缺审批与缺身份的拒绝响应体把标识符作为**字段**携带，而不只在消息中（issue #583 Bolt 3），因此脚本或 Agent 依据它分支，而不是解析散文：

```json
{
  "detail": {
    "kind": "approval_required",
    "plan_id": "plan-v2:9f3c…",
    "message": "Plan 'plan-v2:9f3c…' has not been approved. …"
  }
}
```

`kind` 是权威的，状态镜像它：`approval_required` → 403，`plan_identity_unavailable` → 503 且 `plan_id: null`，因为那种情况下没有可批准的标识符。`museloop workflow run` 与 `workflow_run` 工具都读取该字段并打印——或返回——确切的 `approve` 命令。

注意 `plan_id` 在运行开始时计算，因此**新或已改 plan 的首次运行按设计被拒绝**——那就是已改 plan 需要自己审批的机制。

不可用的审批存储返回 `503`，带一个解释数据库故障的字符串 `detail`。它不会让你再次批准该 plan；检查服务器日志并恢复数据库访问。

> **该变量配置的是服务器，不是 CLI 客户端。** 仅仅在一次短暂的 `museloop workflow run` 调用上设置 `MUSELOOP_WORKFLOW_REQUIRE_APPROVAL=1` 并不会配置一个已在运行的 museloop 服务器。在启动该服务器的环境中设置它，或使用 `settings.json`。

> **环境变量只能把强制打开。** 把它设为 `0`/`false` **不会**禁用一个已由 `settings.json` 启用的门——只有 `settings.json` 能关闭它。这偏离了其他每一个 museloop 设置（在那里环境变量 outright 获胜）。原因是：一个任何能设置环境变量的东西都能关掉的控制，就不是控制。

### 任何 plan 的首次运行都被拒绝

`plan_id` 直到一次运行开始并计算它才存在，因此**新或已改 plan 不可能已被批准**。循环是：

```bash
museloop workflow run my-script          # refused; the error carries the plan_id
museloop workflow approve plan-v2:<digest>
museloop workflow run my-script          # starts
```

Bolt 3 围绕这个循环交付了对话式编写序列：创建或更新脚本（写入前会校验它）、提交审查、做出上面的 plan 发现运行、并呈现被拒运行的 `plan_id` 供人工在重试前批准。发现运行仍然必要，因为 `plan_id` 在运行接纳计算它之前不存在。

### 审批是什么，不是什么

- **幂等。** 批准两次什么都不改，并报告原始批准者与时间戳，因此 "我刚批准了这个" 与 "这个之前由别人批准了" 可区分。
- **不可撤销。** 故意没有撤销、更新或过期。一条更新路径可能把一个既有审批指向一个已改的 plan，那会让无人审查的工作在背后有一个真实审批的情况下执行。
- **以本地 OS 账户作为批准者记录。** 该值是**来源（provenance），不是身份**——没有东西验证它。
- **一个同用户的本地控制，不是特权边界。** museloop 以调用用户身份运行，因此一个蓄意的本地脚本能直接编辑设置或审批记录。该门提供的是：一个已改的脚本、已改的输入或已改的仓库状态，无法在为另一个 plan 授予的审批下不被察觉地执行。它不绑定 agent profile 或 memory 内容；见 [一次审批不覆盖什么](#一次审批不覆盖什么)。
- **启用时失败关闭**：一个清单缺失或不可读的运行被拒绝而非接纳。

### Memory 也被冻结，Agent 看到的副本是脱敏过的

脚本层运行在其第一个终端处**一次**解析 museloop memory，并把内容、其来源以及**完整**解析内容的 hash 记录进同一清单。该运行的每个后续终端——以及每一次恢复，无论多久之后——都被给予那份记录副本。**因此在失败后编辑 museloop memory 不会改变一个恢复运行看到的内容。** 一次 memory 解析错误之后，什么都不被记录，因此之后的终端或恢复会再次解析它。Memory 内容不是 plan 身份的一部分；memory 启用设置会在审批强制开启时的审批检查处被记录，更改它会在强制保持开启时停止该运行进一步的 agent 启动。

有一个后果值得直说，因为它不同于非工作流终端：

> **在工作流驱动的终端上，注入的 memory 块是冻结的、已脱敏的副本**，如果清单的大小界限触发则被截断（记录为 `memory.truncated`）。你自己启动的终端仍收到实时的、未脱敏的块。冻结副本正是让一次重放与原始运行逐字节相同的东西——并且它意味着一个躺在 curated memory 中的机密在这条路径上不再到达 Agent 的上下文。

记录下的 hash 覆盖完整解析内容，取自在脱敏**之前**，因此它标识解析了什么，而不是经历了当日脱敏规则后幸存的东西。

### 一次审批不覆盖什么

一次审批绑定四样东西：脚本源码、其解析后的输入、运行被接纳时该运行工作目录的状态，以及已安装的 agent profile 集合（每个 profile 的源码文本加上 `museloop install` 为它写下的文件，含共享的 OpenCode `opencode.json`，后者被整体绑定，因为 OpenCode 读整个文件，因此编辑你在其中的自己的 key 也移动每个 `plan_id`）。对于一个 Git 仓库，目录状态是 commit 与 worktree 变更，不是路径，因此两个处于相同状态的 checkout 共享一个审批。对于任何 Git 仓库之外的目录，它是该目录的规范路径加上其 device 与 inode，因此在一个既有审批下，路径不能被指向一个被*移走*目录的替换物，或指向一个不同的挂载——但仍然关于其内部文件什么都不管，也不是一个被删除后又重建在同一路径的目录（见下面的 inode 复用条目）。

其他一切在步骤运行时读取，因此一个已批准 plan 的新运行可以做与所审查内容不同的事，而仍匹配同一个 `plan_id`：

- **单次运行内的 agent profile 编辑。** 运行被接纳后的一次 profile 编辑会在该运行的下一次 agent 启动时被抓住（`plan_inputs_changed`）；下一个新运行得到新的 `plan_id` 并被拒绝直到重新批准。一次 profile 编辑无法改变的，是一个已经启动了其步骤的运行。
- **Memory 内容。** museloop memory 在运行的首个 agent 终端解析，且不是 `plan_id` 的一部分。审批后添加或编辑的 memory，包括通过 `memory_store` 工具，会在原始 `plan_id` 下到达下一次运行的步骤。只有 memory 启用设置会被检查，且只在单次运行内。跟踪于 #828。
- **非 Git 工作目录中的文件。** `plan_id` 记录它是哪个目录——其路径及其 device 与 inode——而不是里面有什么。审批后在那里添加、更改或移除的文件，由下一次运行在原始 `plan_id` 下使用。一个目录被*移走或改名*并在路径处被另一个替换会被抓住，在路径处挂载一个不同的文件系统也会被抓住；重写*内容*则不会。
- **一个非 Git 根在同一路径被删除并再次创建。** device 与 inode 对是该目录在文件系统上的身份，而文件系统**复用 inode 号**。在 ext4 与 XFS 上——Linux 默认——一次 `rm -rf <root> && mkdir <root>`，或任何擦除并重建该目录的工具，常常在同一 device 上给新目录刚释放的 inode 号。那对值于是不变，因此 `plan_id` 不变，新目录保住审批，正如重写旧目录的内容一样。一个被**移走**而非删除的目录保持其 inode 被分配，这就是那种情况总会被抓住的原因。同样的缺口适用于一个在运行内或跨恢复被替换的 **Git** 根：每次运行的启动守卫用同一对值绑定 Git 根，因此移走的情况被抓住，删除再重建的情况则不会。一个更强的身份——出生时间（birth time），在平台暴露它之处——跟踪于 #1050；`os.stat` 在 Linux 上不提供它。
- **一个位于没有可用 inode 的文件系统上的非 Git 根。** 当文件系统对该目录报告没有 inode 时，根回退到仅路径身份，清单记录 `root_identity.bound: false` 及其原因。这样的 plan 可批准，且在那个文件系统上，一个在相同路径被替换的目录确实复用审批，正如每个非 Git 根在此 device/inode 绑定之前所做的。未绑定标记是 `plan_id` 的一部分，因此较弱的绑定在你批准的标识符中可见，而不是静默。
- **Profile 引用的受管 `.env` 值。** 一个 profile 的 `${VAR}` 占位符在步骤启动时从 museloop 受管的 `.env` 文件（`museloop env set`）解析。占位符文本被绑定；值不绑定，因为那个文件是凭证所在之处，而替换后文本的 digest 会把每个凭证的 hash 带进一个会被记录和显示的标识符。用 `museloop env set` 更改一个被引用的值不会改变 `plan_id`。
- **来自已安装 agent 插件的 MCP 服务器，针对在启动时接收它们的 provider。** 当 `museloop install` 把 agent-plugin MCP 服务器物化进 provider 读取的文件（Kiro agent JSON、共享 OpenCode `opencode.json`）时，它们**会**被绑定：一次 agent-plugin 安装或卸载会为每个已安装 profile 重写那些文件，因此它移动每个 `plan_id`。对于在启动时接收 agent-plugin MCP 服务器的 provider（`with_plugin_mcp`：Claude Code、Codex、Copilot、Kimi、Cursor、Grok、OMP、Antigravity、MiniMax），profile 在磁盘上没有任何改变，因此在那里添加或移除一个 agent 插件不会改变 `plan_id`。
- **`museloop install` 不写下的 Kiro 启动输入。** 一个 Kiro agent 的 `resources` 指向的文件（除已安装的 context 副本之外），以及当 profile 用 `useLegacyMcpJson`（`includeMcpJson`）选择加入时的全局 Kiro `mcp.json`，在启动时被 Kiro 读取，且不是 `plan_id` 的一部分。
- **已安装技能。** museloop 技能目录下的技能目录被注入到启动 agent 的上下文中，且不是 `plan_id` 的一部分。
- **一个在较低优先级目录中被遮蔽的同名 profile。** 只有赢得解析的 profile，加上 `museloop install` 为该名字写下的文件，才被绑定；一个在解析中落败目录里的同名文件不被绑定。
- **保留的 ephemeral 命名空间。** Ephemeral profile 由运行在接纳之后创建，并在其自身路径上绑定，因此它们按设计位于已安装集合 digest 之外。

这些都是下一次运行实时读取的启动输入。绑定其中任何一个都是与 #827 分离的一项变更；`.env` 情况需要一个不泄露值的设计，其余需要一个产品裁定：操作者的 agent-plugin 或 skill 变更是否应在每个 provider 上都使每个审批失效（今天它只在 `museloop install` 把服务器写到磁盘的地方这样做）。

- **接纳后的仓库变更。** 仓库状态在运行被接纳时读取一次。之后所做的更改，包括在一次已提交运行等待空闲槽期间，都不会被检测到。
- **一个步骤用 assign 或 handoff 委派给的 Agent。** 它们以其当前 profile 运行，包括通过那条单独的 claim/launch 路径的创建者拥有的 ephemeral agent。一个已批准脚本运行中的新 agent 步骤仍拒绝保留的 ephemeral profile，直到其定义被绑定。

在 API 认证关闭（默认）时，任何以你身份运行的进程都能改变这些输入，也能运行 `museloop workflow approve`。该门确保一个已改的脚本、已改的输入、已改的仓库状态，或一个已不再是同一目录的工作目录，无法在为别的东西授予的审批下不被察觉地运行。它不检测上面列出的输入的更改。

1. **有六个清单字段被省略而非记录**——provider、model、profile、permissions、limits 与 retry policy。脚本层步骤通过执行 Python 发现，因此那些值在冻结时没有运行级存在；它们被源码 hash 传递性地覆盖，因为更改其中任何一个都意味着编辑脚本。当审批强制开启时，profile 集合与 memory 启用设置在审批检查处记录；若两者中任一在强制保持开启时改变，运行会拒绝启动进一步 agent 步骤。

> **过期源码 hash 拒绝现在会运行**（issue #583 Bolt 3）。本节以前把它列为第二个缺口。`museloop workflow update` 与 `workflow_update` 工具都要求你最后读取的 `content_hash`，如果规格此后已移动则拒绝写入——因此一次从过期读取做出的编辑会被停止，而不是悄悄覆盖别人的。不要通过在写入前立即重读 hash 来绕过它：从你即将覆盖的文件的读取的 hash 总是匹配，这取消了检查而不是满足它。

## 另见

- [docs/workflow-scripts-authoring-guide.md](workflow-scripts-authoring-guide.md) — shim 契约深入讲解：`run_step`/`emit_output`、不重试的确定性义务、扇出与 `step_id`，以及 `reuse_terminal_id` 422 陷阱。
- [`docs/examples/`](examples/) — 可运行脚本，每个都配一个对应的 e2e 测试：
  - [`loop_example.py`](examples/loop_example.py) — 顺序循环，默认 `step_id` 计数器。
  - [`conditional_example.py`](examples/conditional_example.py) — 分支，每个分支显式 `step_id`。
  - [`fanout_example.py`](examples/fanout_example.py) — 通过 `ThreadPoolExecutor` 的并发扇出。
  - [`loop_raw_http_example.py`](examples/loop_raw_http_example.py) — 同一个循环，无 shim，针对标识环境变量的裸 `urllib`。
- [`examples/workflows/pr-health/`](../examples/workflows/pr-health/) — 一个确定性的 open-PR 健康评分器，含仅评论通知、一个按 epoch 限界的通知生命周期（固定宽限期、90 天再入冷却，以及超过即只能报告决策的生命周期上限）、一份日志可见的每 PR 决策记录，以及一个双周调度流示例。其 apply 模式由 plan 审批而非提示散文把关。
- [`skills/museloop-workflow/SKILL.md`](../skills/museloop-workflow/SKILL.md) — 面向 Agent 的、教授此生命周期的技能。
