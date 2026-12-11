# 自学习

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 的自学习闭环让一个多智能体工作流在反复运行中不断改进：智能体上报它们工作的
**结果（outcome）**，一个**复盘器（retrospector）**智能体把这些结果蒸馏成持久记忆里的
**教训（lesson）**，而在第二道更严的门后面，被强化的教训可以由运维方运行
`museloop memory promote` **提升（promote）**成智能体 profile 文件，让之后每个会话
一开始就带上它们。

本文涉及的一切都是**可选开启、默认关闭**的。从不碰这些标志的 museloop 部署，表现与
没有这个功能时完全一致。

## 闭环一览

```
worker/supervisor ──report_outcome (MCP)──▶ workflow_outcomes (SQLite)
                                                   │
session/package completes                          ▼
supervisor ──handoff──▶ retrospector ──reads──▶ list_outcomes (MCP)
                            │
                            └──store_lesson(target_agent_profile)──▶
                               the WORKER's agent-scope memory lessons
                                                   │
lessons recalled in later sessions                 │ (each recall bumps
(memory_recall; not injected)                      │  access_count)
                                                   ▼
operator ──museloop memory promote <agent> --apply──▶ "## Learned Patterns" block
                                                 in the agent's profile .md
```

三层、三个风险等级：

1. **结果采集**（阶段 1）——对「发生了什么」的廉价、不含内容的记录。只有信号。
2. **教训存储**——由复盘器写入的普通 agent 作用域记忆；是建议性的上下文，可以被遗忘，
   像其他任何记忆一样接受 lint 检查（见[记忆](memory.md)）。
3. **指令提升**（阶段 2）——会改动每个会话共享的 profile markdown。风险最高、门最严，
   默认只做 dry-run。

## 功能标志

这些标志是嵌套的：**提升 ⊂ 学习 ⊂ 记忆**。父级被关掉时，无论子级怎么设置，所有子级
都会被强制关闭。

| 设置项（settings.json 的 `memory` 段） | 默认值 | 环境变量覆盖 | 门控什么 |
|---|---|---|---|
| `enabled` | `true` | `MUSELOOP_MEMORY_ENABLED` | 整个记忆子系统 |
| `learning_enabled` | **`false`** | `MUSELOOP_MEMORY_LEARNING_ENABLED` | 结果采集（`report_outcome`、`/outcomes`） |
| `instruction_promotion_enabled` | **`false`** | `MUSELOOP_MEMORY_INSTRUCTION_PROMOTION_ENABLED` | profile 改动（`museloop memory promote --apply`） |

开启学习：

```bash
# settings.json
{ "memory": { "learning_enabled": true } }

# or per-process
export MUSELOOP_MEMORY_LEARNING_ENABLED=true
```

关闭时的行为（与记忆子系统的惯例一致）：

- **写入大声失败，且在校验之前**——`record_outcome()` 抛 `LearningDisabledError`；
  `PromotionService.apply()` 抛 `PromotionDisabledError`。任何东西都不会被部分写入。
- **读取静默失败**——`list_outcomes()` 返回 `[]`；`GET /outcomes` 与 `POST /outcomes`
  返回 404；`report_outcome` MCP 工具返回一个 `{"disabled": true}` 载荷，智能体可以
  把它呈现出来然后继续。
- **出错时默认关闭，但会说明**——设置文件读不出来时，两个学习标志都保持 `false`
  （可选开启的功能默认关闭；这与 `memory.enabled` 刻意相反，后者是可选关闭的，所以
  默认放行）。不过默认关闭并不等于*报告*「已禁用」：`settings.json` 存在但读不出来时，
  `GET`/`POST /outcomes` 回答 **503**，MCP 工具会把它变成一个普通的 `error`，**不带
  `disabled` 键**。这个区别是要紧的——智能体被告知要静默跳过 `disabled: true` 载荷，
  所以把一个权限故障标成「已禁用」，正是让一个坏掉的数据目录看起来像有意关闭的路径。
  `GET /settings/memory` 出于同样的理由报告 `settings_readable`。
- **服务器连不上也不等于「已禁用」**——`report_outcome` 与 `list_outcomes` 是通过 HTTP
  访问 museloop-server 的，所以后端挂掉时返回的是
  `{"success": false, "error": "Failed to connect to museloop-server…"}`，绝不是
  disabled 载荷。

## 阶段 1——结果采集

一个**结果**是描述一个智能体工作单元的一行记录：一个 workflow 步骤、一次包转换、
一轮评审。

| 字段 | 说明 |
|---|---|
| `task_label` | 短标签，例如 `"convert package CustomerETL (iteration 2)"`（≤200 字符） |
| `success` | 布尔值 |
| `score` | 可选的 0–100 质量指标（例如某个基准分数） |
| `friction_notes` | 1–3 句说明哪里难或哪里错——**只要结论，绝不要转录文本/日志/文件内容**（≤1000 字符） |
| `workflow_name`、`agent_profile` | 分组标签；`agent_profile` 默认取自调用方终端 |
| `session_name`、`source_terminal_id` | 从调用方的 `MUSELOOP_TERMINAL_ID` 自动解析 |

入口界面：

- **MCP 工具**——`report_outcome`（智能体如何上报；会话与 agent profile 从调用方终端
  自动解析）与 `list_outcomes`（复盘器如何读回，最新的在前，默认是调用方自己的会话）。
- **HTTP** `POST /outcomes`（写作用域门控）与
  `GET /outcomes?session_name=&agent_profile=&workflow_name=&limit=`
  （读作用域门控）——运维方界面。
- 存储：museloop SQLite 里的 `workflow_outcomes` 表，按 `(session_name, created_at)`
  与 `(agent_profile, created_at)` 建索引。

**把结果关联到一次启动。** museloop 为每次终端启动保留一小份记录（标签、时间与 id，
绝不包含提示词或输出），并且在终端被删除后仍然保留。`report_outcome` 接受一个可选的
`terminal_id`：就是完成这单元工作的那个 worker 终端。只有两个上报者可以关联它：worker
自己，或者直接用 `assign` 或 `handoff` 创建了它的那个终端（worker 被删除之后也可以）。
祖辈或其他任何终端都会被拒绝：工具返回 `success: false` 及一个错误，什么都不会被
记录。当你传了 `terminal_id`，结果还会带上 `launch_linked`：

- `true`：结果被记录并与那次启动关联；
- `false`：结果被记录但没有关联，例如那个 id 没有启动记录（在另一个节点上的 worker），
  或者 worker 在启动已经结束后才上报自己的启动。

### 为学习接线工作流

两项 SOP 增补能让一个工作流变得可学习（见 `agent_store/retrospector.md` 和下面的
实例）：

1. **Supervisor 在每个有意义的步骤后上报结果：**

   > 8. **上报结果**——调用 `report_outcome` MCP 工具：
   >    `task_label="convert package <name> (iteration N)"`、
   >    `success=<validator PASS/FAIL>`、`workflow_name="ssis-migration"`、
   >    `agent_profile="transformer"`、
   >    `friction_notes=<1-2 句根因，通过时为 "">`
   >
   > 如果工具返回 `disabled: true`，静默跳过继续——这次运行学习是关着的，这是预期的。

2. **Supervisor 在每个工作项之后交给复盘器：**

   > 18. **交给复盘器**——消息："复盘会话 <session_name>、工作流 <name>、包 <item>。
   >     参与的智能体：transformer、improver。"把它的单行摘要记进运行日志。

Worker 还会额外拿到一个 `## Memory` 段，告诉它们去查教训并存储新教训
（[museloop-learning 技能](#museloop-learning-技能)把这份指引打包好了）。

## 复盘器智能体

`agent_store/retrospector.md` 是一个内置的单用途 profile，参照 `memory_manager` 的
模式：它读取会话的结果（`list_outcomes`），检查已经存在哪些教训（`memory_recall`），
并通过 `store_lesson` 蒸馏出**每次复盘 0–3 条教训**。

之所以有 `store_lesson`，是因为 `memory_store` 从**调用方**终端的 profile 解析 agent
作用域——复盘器用它的话，每条教训都会被归到 `retrospector` 名下。`store_lesson` 接受
一个必填的 `target_agent_profile`，并存入**那个 worker 的** agent 作用域（类型固定为
`feedback`），这样 worker 自己的 `memory_recall` 和 `museloop memory promote <worker>`
才能找到这些教训。agent 作用域不属于会话启动时注入的 `<museloop-memory>` 块，所以一条
教训只能通过 `memory_recall` 到达 worker，或者在提升之后通过它 profile 里的
`## Learned Patterns` 块到达。教训按 profile 名归档；临时智能体每次启动都会得到一个
生成的名字，所以为某一次启动存的教训不会被后一次找到。来源字段仍会把复盘器记为写入者。

跨智能体写入是**在服务端授权**的：调用方的 profile——从它的终端记录解析，绝不从工具
参数解析——必须在 frontmatter 里声明 `store_lesson` 能力（内置的复盘器有；普通 worker
profile 不该有）。没有它，worker 调用 `store_lesson(target_agent_profile="reviewer", ...)`
会被拒绝——否则任何智能体都能把永久性的反馈注入到其他任何智能体未来的会话里。写入
*自己*的作用域不需要任何能力（它不授予超出 `memory_store(scope="agent")` 的东西），
而终端上下文无法解析的调用方会被直接拒绝。`list_outcomes` 同样默认关闭：没有显式的
`session_name` 时它要求是调用方自己的会话，绝不回退到跨会话列举。

教训契约（由 profile 的规则强制）：

- **agent 作用域**（`scope="agent"`）用于技艺类教训；关于代码库的事实用项目作用域。
  绝不用全局/联邦作用域。
- 来之不易的纠正用类型 `feedback`（永久），项目事实用 `project`。
- **1–2 句话，以 `Applies when: <trigger>` 结尾**——这个触发条件子句让智能体在回忆教训
  时能判断它是否适用于当前任务。
- 从失败**和**成功中学习；引用任务标签；没有出现可泛化的模式时什么都不存（「没有教训」
  也是一个有效结果）。
- 绝不存储转录文本、日志、堆栈或机密。

因为教训就是普通记忆，[记忆](memory.md)里的一切都适用于它们，唯一的例外是 agent 作用域
不会注入新会话：回忆（会 bump `access_count`——这是强化信号，每条教训最多每分钟一次）、
`museloop memory lint` 的矛盾检查、保留策略和审计日志。

## 阶段 2——指令提升

提升把*被强化过的*教训从记忆里搬进智能体的 profile markdown，放在一个带定界符的块里：

```markdown
<!-- museloop-learned:begin -->
## Learned Patterns
<!-- lesson: honor-lookup-cache-mode -->
- Preserve a Lookup transform's cache mode (full, partial, or no cache) ...
  Applies when: translating a Lookup transformation whose CacheType is not full cache.
<!-- museloop-learned:end -->
```

### 提升门控

一条教训在满足以下**全部**条件时是**合格（eligible）**的：

- agent 作用域，以目标 profile 为键；
- 类型为 `feedback` 或 `project`（记忆的**类型标签**——提升只会从*agent 作用域*的记忆
  里取；项目作用域的记忆不可提升）；
- `access_count >= 3`（可通过 `--min-recalls` 配置）——也就是说存入之后至少被*回忆*过
  3 次。回忆频率就是强化信号：每次回忆都意味着智能体又一次觉得这条教训相关；
- ≤ 400 字符（更长就先压缩）。

### 提升、回忆与保留

提升是**复制，从不移动**。底层记忆留在 wiki 里，照常参与回忆；被提升的文本额外成为
profile 本身的一部分——确定性地出现在**每个**会话里，不与注入预算竞争，也不需要
`memory_recall`。重跑 `promote` 不会再次提议一条已经提升过的教训，除非它的记忆文本
变了；那种情况下它提议的是对同一个块条目的**更新**。

被提升的教训**不受记忆保留策略约束**：profile 块是一个文件，不是一条记忆，所以
`cleanup_service` 永远不会碰它——一旦提升，即使底层记忆后来被遗忘了，这条学习也会
留存。（实践中底层记忆同样不会过期：agent 作用域没有保留窗口，而且 `feedback` 类型的
记忆无论在哪个作用域都是永久的。）移除一条被提升的教训永远是显式操作——一个 remove
增量，或者直接编辑 profile——绝不会靠定时器。

### 安全设计

> **⚠️ 安全：被提升的教训是不受信任的指令。** 教训文本由智能体根据智能体观察到的结果
> 写成。提升会校验长度并拒绝标记注入，但它**不会**——也不可能——校验教训*内容*是否
> 带有对抗性或细微错误的指令。`museloop memory promote --apply` 会把那段文本提升为
> 常驻的 profile 指令，智能体之后每个会话都会遵守它。要把每一次 promote 的 diff 都
> 当作**不受信任指令的改动**来对待：在应用之前，用与「修改智能体系统提示词的 pull
> request」同样的严格程度去审它。绝不要把 `--apply` 接进无人值守的流水线。

- **默认 dry-run。** `museloop memory promote <agent>` 打印计划；只有 `--apply` 会改动，
  而且只在 `instruction_promotion_enabled` 为真时才改动。（与 `museloop memory heal`
  一致。）
- **逐条增量，绝不整体重写。** 每条教训是一个可寻址的 `<!-- lesson: key -->` 条目；
  提升只增/改/删单个条目，绝不整体重新生成那个块——这避免了迭代式整体重写带来的
  简洁性偏好 / 上下文坍塌失效模式。
- **定界块之外的一切逐字节保留**；写入是原子的（临时文件 + rename）；通过教训文本的
  标记注入会被拒绝；标记损坏/未闭合时只丢掉标记记号，绝不丢用户内容。
- **上限：**每个 profile 最多 10 条教训，每条 400 字符。到达上限时，新增的*跳过*
  （会被报告），绝不静默逐出——移除永远是显式操作。
- **只写可写的存储。** 提升的目标是你配置的智能体目录里的 profile；内置的包 profile
  在默认查找和显式 `--profile-path` 两条路径上都会被拒绝（先把它们复制到某个智能体
  目录里）。profile 文件必须已经存在。
- **有审计。** 每次 apply 都会往记忆审计日志写一条不含内容的条目（profile + 教训键）。
- **可审可回滚。** profile 就是文件——把它们放进 git，像审任何改动一样审 promote 的
  diff，用 `git checkout` 回滚。如果某次提升后指标退步，就回滚 profile 并用
  `memory_forget` 忘掉那条教训。

### CLI

```bash
# Inspect what would be promoted (dry run, always allowed)
museloop memory promote transformer

# Apply (requires instruction_promotion_enabled=true)
museloop memory promote transformer --apply

# Options
museloop memory promote transformer --min-recalls 5 --profile-path ~/agents/transformer.md
```

## museloop-learning 技能

`museloop-learning` skill（`skills/museloop-learning/SKILL.md`）把这些智能体习惯打包
起来：supervisor 学会何时 `report_outcome`、如何派发复盘器；worker 学会回忆教训、
以及用 `Applies when:` 触发条件存储新教训。像加 `museloop-memory` 那样把它加进 profile。

## 推荐运行模式（A/B 验证过）

这个闭环是用一次 20 个包的对照 A/B 实验验证过的（任务完全相同，学习开 vs 关；见
`docs/self-learning-validation.md`）。有效的模式是：

1. 对反复出现的生产型工作流开启 `learning_enabled`；一次性/调试会话保持关闭
   （垃圾教训会污染 agent 作用域）。
2. 让教训先积累并强化一批工作项（约 10 项）再提升任何东西。
3. 在**批次之间**提升，先 dry-run，然后审 diff。除那一刻之外保持
   `instruction_promotion_enabled` 关闭（或者永久关闭、手工提升）。
4. 用*下一批*的指标作为本次提升的评测；一旦退步就回滚。
5. 批次之间跑 `museloop memory lint`——出现矛盾或投毒发现意味着复盘器在存噪音。

实测结果（由 LLM 评分的代理任务，取 3 次的中位数）：在基线本就吃力的工作项上，学习组
6/6 全胜，平均 +11 分（符号检验 p = 0.016）；在基线本来就能轻松处理的条目上效果中性
（−0.1）。成本：注入的教训上下文让 worker 延迟大约翻倍（实验分支注入了教训；当前的
museloop 不注入）——在替代方案是反复返工的地方，这笔买卖划算。

## 限制

- **教训不会被注入，也没有任何东西会自动提升。** 新会话不会在自己的
  `<museloop-memory>` 块里收到 agent 作用域的教训，提升只在运维方运行
  `museloop memory promote --apply` 时发生。
- **没有会话结束自动触发。** 复盘是在 supervisor 交给复盘器时跑的；今天没有任何东西
  在 `post_kill_session` 时自动触发它。
- **回忆计数门控是一个不含信号的启发式。** 如果一个工作流有真正的适应度指标（validator
  分数、基准测试），就在外部按它来门控提升——museloop 只检查强化，不检查「质量有没有
  变好」。
- **教训要花 token。** 每次 `memory_recall` 以及被提升的 `## Learned Patterns` 块都会
  增加智能体的上下文，而且两者都随教训库增长；对延迟敏感的场景要少提升几条。

## 另见

- [记忆](memory.md)——作用域、注入、lint/heal、审计日志
- [配置](configuration.md#记忆memory)——全部 `memory.*` 设置项
- [API](api.md)——`/outcomes` 端点
- `docs/self-learning-validation.md`——A/B 实验记录
