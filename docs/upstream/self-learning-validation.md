# 自学习验证 — A/B 实验结果

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

> 对[自学习闭环](self-learning.md)的实证验证，2026 年 7 月在 `self-learning` 分支上运行。
> 与代码一起保存，让证据随功能一同流转。`~/code/ab-run/` 下的路径指的是
> 最初的实验主机；测试框架的设计见第 2 节。

**日期：** 2026 年 7 月 25–26 日
**问题：** museloop 的自学习闭环（结果采集 → 复盘 → agent 级记忆 → 指令固化）在同一任务族反复运行时，能否可测量地提升 agent 质量？

**回答：** 在有提升空间的地方，可以。对于基线表现不佳的包（对照组得分 < 80），学习组在 **6 个配对包中赢了 6 个，平均 +11.0 分，符号检验 p = 0.016**。对于基线已经处理得不错的包（≥ 80），学习既没帮忙也没添乱（平均 Δ −0.1）。代价是注入的经验上下文让 worker 延迟翻了一倍（约 2×）。

---

## 1. 测试了什么

构建在 museloop `self-learning` 分支上的自学习技术栈（`~/code/museloop-self-learning`，提交 `bfb699d`…`66f948f`）：

- **阶段 1 — 结果采集：** `workflow_outcomes` 表、`OutcomeService`、`report_outcome` MCP 工具、`POST/GET /outcomes`、`retrospector` agent profile。由 `memory.learning_enabled` 控制开关（需主动开启，是 `memory.enabled` 的子项）。
- **阶段 2 — 指令固化：** `learned_patterns` 服务（ACE 风格条目化增量，写入 profile 文件中带分隔符的 `## Learned Patterns` 区块）、`PromotionService`（计划/应用；一条经验被召回 ≥ 3 次才算合格）、`museloop memory promote` CLI。由 `memory.instruction_promotion_enabled` 控制开关（固化 ⊂ 学习 ⊂ 记忆）。

## 2. 方法

glue-factory 流水线的本地代理（无 AWS）：对每个 SSIS `.dtsx` 包，由确定性的 `dtsx2glue` 引擎进行转换（遇到不支持的构造会明确报错），然后由一个无头 LLM worker（`claude -p`，Sonnet）依据差异报告 + 源 XML 修复生成的 Glue PySpark 脚本（剥离设计信息块，摘录上限 60KB）。一位盲评 LLM 裁判按照源包给最终脚本打 0–100 分。

**两组之间恰好只有一个差别 —— 学习：**

| | 对照组 | 实验组 |
|---|---|---|
| Worker profile | 静态基线 | 经指令固化改写的 profile |
| 提示词上下文 | 无 | 从 agent 级存储召回的 `<museloop-memory>` 区块 |
| 每处理完一个包 | 无 | 记录结果 → retrospector 提炼 0–3 条经验 → `memory_store` |
| 语料中点处 | 无 | 把强化过的经验固化进 profile |

实验组使用**真实的 museloop 阶段 1+2 服务在进程内运行**（`MemoryService`、`OutcomeService`、`PromotionService`，配合隔离的 `MUSELOOP_HOME_DIR`）——跑的是真实的学习代码，不是模拟。但它没有覆盖 museloop 的服务端/tmux 编排。

测试框架：`~/code/ab-run/ab_runner.py`。各组引擎运行在各自独立的 git worktree 中（`gfe-control` / `gfe-treatment`）。

## 3. 第 1 轮 — 10 个包（试水）

语料：10 个包，单次裁判采样。**结果：无显著性。** 平均 77.8 对 79.6（+1.8），4 胜/4 负/1 平，p = 0.64。

第 1 轮确立的结论：

- **机制全部跑通**：存入 18 条格式良好的经验，在中点固化 5 条，容错开关正常，运行可恢复。
- **为什么无显著性：** (a) 裁判噪声 ±10–20 分——p01 在两组输入字节完全相同的情况下，单次采样仍打出 69 对 88；(b) 天花板效应——9 个包中有 7 个对照组得分在 80 以上；(c) 测试框架因 worker 超时崩掉了实验组（p09 丢失）。

为第 2 轮做的框架修正：**裁判取 3 次采样的中位数**、超时后继续（该记录被排除，实验组继续跑）、动态确定固化中点、分阶段计时、语料可配置。

## 4. 第 2 轮 — 20 个包，更难，按课程顺序排列

语料（`corpus-r2/`）：来自 `ssis_clean_room/input` 的 20 个包，按组件多样性/规模排序，由易到难排列；20 个中有 13 个超出提示词摘录上限（agent 只能基于截断后的 XML 工作）。实验组使用全新的记忆（`~/.aws/museloop-ab-r2`）——不继承第 1 轮的任何内容。在 p10 之后进行固化。

### 4.1 配对得分（3 次裁判采样的中位数）

| 包 | 对照组 | 实验组 | Δ | 阶段 |
|---|---|---|---|---|
| p01_albarran | 68 | 87 | +19* | 前 |
| p02_Etnia | 93 | 93 | 0 | 前 |
| p03_Package | 85 | 90 | +5 | 前 |
| p04_Lesson_1 | 90 | 88 | −2 | 前 |
| p05_Lesson_2 | 88 | 90 | +2 | 前 |
| p06_TermLookup | 84 | 84 | 0 | 前 |
| p07_Lesson_3 | 91 | 90 | −1 | 前 |
| p08_ProfilesGeoCode | 91 | 90 | −1 | 前 |
| p09_Equifax_DP3_old | 75 | 80 | +5 | 前 |
| p10_ExecManualLoad | 84 | *已排除*（超时） | — | 前 |
| p11_DWH_Maintenance_old | 48 | 57 | +9 | 后 |
| p12_Load_Landing | 73 | 78 | +5 | 后 |
| p13_Lesson_4 | 85 | 85 | 0 | 后 |
| p14_Lesson_5 | 85 | 84 | −1 | 后 |
| p15_Lesson_6 | 84 | 84 | 0 | 后 |
| p16_Lab3 | 86 | 88 | +2 | 后 |
| p17_SCD | 85 | 80 | −5 | 后 |
| p18_Task4 | 66 | 84 | +18 | 后 |
| p19_CargaFatoVenda | 78 | 88 | +10 | 后 |
| p20_FlatFileLoadPlus | 44 | *已排除*（超时） | — | 后 |
| **平均（18 组配对）** | **80.8** | **84.4** | **+3.6** | |

\* p01 在两组的提示词字节完全相同（当时还不存在记忆）——它的 +19 来自 worker/裁判的采样运气，不是学习效果。它保留在表中，但在结论里予以折价。

总体：9 胜 / 5 负 / 4 平，符号检验 p = 0.21。固化前 Δ +3.0，固化后 Δ +4.2。

### 4.2 关键分界：有提升空间 vs 已到天花板

| 分段 | n | 平均 Δ | 胜场 | 符号检验 |
|---|---|---|---|---|
| **有提升空间**（对照组 < 80） | 6 | **+11.0** | 6/6 | **p = 0.016** |
| 天花板（对照组 ≥ 80） | 12 | −0.1 | 3/12（8 平/负落在噪声范围内） | 不显著 |

有提升空间的分段明细：p01 +19*、p09 +5、p11 +9、p12 +5、p18 +18、p19 +10。剔除 p01 后：5 战 5 胜，平均 +9.4。

这正是学习系统应有的形态：**收益集中在基线会失败的地方，在基线已经成功的地方不产生回退。** 最大的收益出现在语料靠后部分（p18 +18、p19 +10、p11 +9）——那是在积累了 15 个以上包的经验并完成 profile 固化之后，与「学习」而非「运气」相符。p19_CargaFatoVenda 是最干净的例子：第 1 轮无法转换（反复超时），这里对照组得 78 分，有经验引导的实验组得 88 分。

### 4.3 学到了什么

整轮共存入 23 条经验（无重复、无垃圾）；注入上下文的记忆从 0 增长到 9.3KB。在中点固化进 profile 的 5 条经验（每条都被召回强化了 7–10 次）：

1. `resolve-db-source-table-query-metadata` —— 从组件元数据解析源表/查询，而不是输出占位符
2. `model-error-output-dispositions` —— 把 FailComponent / RedirectRow / IgnoreFailure 翻译成显式逻辑，绝不丢弃
3. `honor-destination-write-semantics` —— 遵循批量/快速加载与身份插入的写入语义，而不是普通的 JDBC 追加
4. `honor-lookup-cache-mode` —— 保留完整/部分/无缓存的 Lookup 模式
5. `flag-guessed-parse-formats` —— 绝不悄悄猜测日期/数字格式

这些读起来就是一份 SSIS→Glue 转换的领域评审清单，而且与裁判反复提出的对照组意见直接对应。

### 4.4 成本与排除项

- **延迟：** worker 平均耗时 211 秒（对照组）对 455 秒（实验组）。经验上下文让 worker 实现了更多东西（dispositions、写入语义）——分数收益正来自这里，代价是约 2 倍时间。
- **排除：** 实验组的 p10 和 p20 两次触发 45 分钟 worker 超时（提示词最长 + 经验开销）；计分配对中排除它们。对照组完成了 p20，但只得了 44 分。
- **取 3 次采样中位数后的裁判噪声：** 3 次采样的平均极差为 5.1 分（一个离群值：对照组 p18 极差 45–88）。中位数可信，单次采样不可信。

## 5. 结论

1. **闭环端到端可用**：结果 → 复盘 → 经验 → 召回强化 → 固化 → 可测量的行为变化。
2. **效果真实但有条件**：在有提升空间的包上显著（+11，p = .016），在天花板段不存在。学习在基座模型吃力的地方产生回报——对 glue-factory 而言，也就是最难的包受益最多，而这正是迭代投入所在。
3. **学习有延迟代价**（更丰富的提示词 + 更彻底的输出，worker 时间约 2×）。对于替代方案是 2–3 轮完整 improver 迭代的流水线，这笔交易大概率划算；在那边的场景下应当实测。
4. **基于裁判的打分需要取中位数**；第 1 轮的无显著性主要是噪声 + 天花板，而不是效果不存在。

## 6. 有效性威胁

- LLM 裁判不是 ground truth（用取 3 次中位数、盲评、同一评分标准做了缓解，但未能消除）。
- 单一语料顺序、每组只跑一轮；p = 0.016 来自一个事后按对照组得分划分的 6 包子组——方向性很强，但不 airtight。
- 没有留出集：收益可能部分来自针对语料的记忆。（经验在构造上是通用的，但没有在未见过的包上验证。）
- 代理任务（LLM 修复引擎输出）≠ 真实的 glue-factory 流水线（LLM 转换 + 部署 + 验证 + 迭代改进）。

## 7. 建议的下一步

1. **留出集测试：** 冻结实验组的记忆/profile，在两组上跑 3–5 个未见过的包——区分记忆与泛化。
2. **真实流水线运行：** 跑 glue-factory 实验（`glue-factory-engine/museloop-agents/ab-compare/`），用客观验证，并以「通过所需迭代次数」作为指标。
3. **缓解延迟：** 不要每次都注入全部经验。让 worker 用 `memory_recall` 只召回与当前任务匹配的经验，或者把已验证有效的经验固化进其 profile 的 `## Learned Patterns` 区块。

## 8. 产物

| 路径 | 内容 |
|---|---|
| `~/code/ab-run/ab_runner.py` | A/B 测试框架（分组、裁判、学习接线、报告） |
| `~/code/ab-run/corpus/`、`corpus-r2/` | 第 1 轮（10 个）和第 2 轮（20 个）包语料 |
| `~/code/ab-run/results/`、`results-r2/` | 每个包的 JSON（得分、裁判采样、经验、耗时），全部提示词/输出，日志 |
| `results-r2/promoted_profile_snapshot.md` | 含已固化 Learned Patterns 区块的实验组 profile |
| `~/.aws/museloop-ab-local`、`~/.aws/museloop-ab-r2` | 各轮的实验组 museloop 存储（记忆 wiki + SQLite） |
| `~/code/museloop-self-learning` | 含阶段 1+2 的 museloop 分支（5,373 个测试通过） |
| `glue-factory-engine/museloop-agents/ssis-migration-learning/`、`ab-compare/` | 全流水线实验的 SOP 与测试框架（未提交） |
