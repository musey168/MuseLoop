---
name: museloop-learning
description: 当一个被委派的工作单元完成、结果应当被汇报时使用；当工作流走到一个自然的
  边界、该由回顾助手提炼经验时使用；当已存的经验应当影响下一次尝试时也使用。汇报任务
  结果并提炼经验，让团队在多次运行中持续改进——每个工作单元结束后调用 report_outcome，
  在自然边界交接给 retrospector，以及召回已存的经验。在反复处理相似工作项的工作流里
  也要用。本技能需要 memory.learning_enabled；工具报告被禁用时静默降级。
---

# museloop 自我学习

museloop 工作流在重复中会变好：你汇报的结果会喂给一个回顾助手，由它把耐用的经验提炼进记忆，
这些经验存进记忆，供之后的会话召回。你的具体职责取决于你的角色。

这一切都是可选基础设施。**如果 `report_outcome` 或某个记忆工具返回 `disabled: true`，
就静默跳过，继续你的任务**——本次运行的学习是关掉的（通常是有意为之，比如对照运行），
这是预期结果，不是错误。

**只有一个不带 `disabled` 键的 `error` 是另一回事：要说出来，不要跳过。**
这种形态说明工具没能给出结论——museloop-server 不可达，或者它的 `settings.json` 读不出来——
所以学习很可能还开着，却什么也没被记录。在回复里提一句，然后继续任务。

## 如果你是 SUPERVISOR

### 每个有意义的工作单元结束后汇报结果

每个完成的步骤、被委派的任务或工作项，调用一次 `report_outcome`——
在校验/评审之后，不要在校验之前：

```
report_outcome(
    task_label="convert package CustomerETL (iteration 2)",
    success=false,
    workflow_name="ssis-migration",
    agent_profile="transformer",           # who did the work (defaults to you)
    score=40,                              # optional 0-100 metric if you have one
    friction_notes="Lookup with partial cache emitted an invalid join; "
                   "improver patched the cache-mode mapping."
)
```

`friction_notes` 的规则：
- 1–3 句，**只写结论**——根因，不是过程。
- 绝不粘贴对话记录、日志、堆栈、文件内容或密钥。
- 顺利通过时留空字符串也行；success 标志本身已经带了信号。

如实汇报失败——失败的迭代是最有价值的学习信号。不要因为某一步不顺利就跳过汇报。

### 在自然边界派出回顾助手

每个完成的工作项（一个包、一个功能、一轮评审）之后——不是每一步之后——把任务交给
`retrospector` 助手：

```
"Retrospect on session <session_name>, workflow <workflow_name>,
 item <item name>. Agents involved: <profiles>."
```

等它给出一行总结（读了哪些结果、存了哪些经验），记进你的运行日志。
没有可用的 retrospector profile，就跳过这一步。

### 把经验往下传

经验存放在 agent 作用域，新会话里注入的 `<museloop-memory>` 块不含 agent 作用域，
所以那里看不到它们。你自己的 `memory_recall` 只返回存在你自己 profile 名下的经验，
不是 worker 的。要把 worker 的经验传下去，就在交接消息里让 worker 开工前先跑
`memory_recall`：worker 召回自己的经验，或者这些经验已经被提升进它的 profile。

## 如果你是 WORKER

1. **先查经验。** 经验不会注入你的会话。开工前针对任务跑一次 `memory_recall`，
   并在自己的指令里找 `## Learned Patterns` 小节（只有操作者提升过经验后才出现），
   找 `Applies when:` 子句与当前任务对得上的经验。先套用它们，再回到第一性原理。
2. **发现耐用的东西立刻存**——一个能用的映射、一个反复出现的坑、一个工具怪癖：

   ```
   memory_store(
       content="Preserve a Lookup transform's cache mode instead of defaulting "
               "to a full-table read. Applies when: translating a Lookup whose "
               "CacheType is not full cache.",
       scope="agent",
       memory_type="feedback",
       key="honor-lookup-cache-mode"
   )
   ```

   格式约定：1–2 句结论，然后 `Applies when: <触发条件>`。
   这个触发子句让你在召回经验时能判断它适不适用于当前任务。
3. **纠正，不要堆积。** 如果存下的经验被证明是错的，就用同一个 key 重新存纠正后的内容
   （或者用 `memory_forget` 删掉）。绝不要用新 key 存一条互相矛盾的经验。

## 如果你是 RETROSPECTOR

照你的 profile（`retrospector.md`）做。用 `list_outcomes` 工具读结果；
用 `store_lesson(target_agent_profile=..., content=...)` 存 worker 工艺方面的经验——
不要用 `memory_store`，后者把 agent 作用域的经验记在你自己的 profile 名下，worker 永远看不到。
质量标准简述：每次回顾 0–3 条经验，每条都有具体结果支撑、可执行、通用到能复用、
400 字符以内、以 `Applies when:` 结尾。「没有经验」也是合法且往往正确的答案。

## 经验之后会怎样

- 经验就是普通的 agent 作用域记忆。它们不会注入新会话；助手通过调用 `memory_recall` 才看得到。
  每次召回返回一条经验，就给它 `access_count` 加一（每条经验最多每分钟一次）。
  它们还会被检查是否自相矛盾，并接受审计。经验按 profile 名单存放，
  所以一个每次启动都换名字的临时助手找不到上一次存的经验。
- 没有任何东西会自动提升。只有操作者运行
  `museloop memory promote <agent> --apply`（并且打开了 `instruction_promotion_enabled`）时，
  被召回至少 `--min-recalls` 次（默认 3）的经验才会被复制进你 profile 的 `## Learned Patterns` 块——
  那个块由 museloop 维护；把它的内容当作指令，不要手工改。
