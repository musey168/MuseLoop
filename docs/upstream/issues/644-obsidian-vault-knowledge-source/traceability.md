# 可追溯性：验收标准到实现单元

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#644](https://github.com/musey168/museloop/issues/644)
**状态：** 规划记录。
**修订：** 第 3 版，2026-10-21 修订 —— AC10 在 #644 脱敏并注入裁定后标记为**已满足**（此前在 N1、R5、R14 之后为「有条件」）；AC9 的条件被明确写清。在主管修正测试基线前提后修订：**`main` 上 `6c890ca` 的 CI 是绿的。**
**相关：** [design.md](design.md)、[implementation-boundaries.md](implementation-boundaries.md)、[test-strategy.md](test-strategy.md)

---

## 目录

1. [如何阅读这张表](#如何阅读这张表)
2. [第 2 版复审](#第-2-版复审)
3. [第 3 版复审](#第-3-版复审)
4. [表格](#表格)
5. [注 5：重命名](#注-5重命名)
6. [注 9：证明边界](#注-9证明边界)
7. [注 10：裁定 R5 之后的密钥扫描](#注-10裁定-r5-之后的密钥扫描)
8. [注 11：Obsidian 关闭 vs Obsidian 打开](#注-11obsidian-关闭-vs-obsidian-打开)
9. [注 12：七个字段无法表示](#注-12七个字段无法表示)
10. [天然满足的标准](#天然满足的标准)
11. [没有对应标准的单元](#没有对应标准的单元)
12. [不属于验收标准的行为变更](#不属于验收标准的行为变更)

---

## 如何阅读这张表

- **满足单元**是指让该标准成立的那个单元。多个单元都有贡献时，把真正收口的那个排在前面。
- **首个版本**的取值是 `Satisfied`（已满足）、`Conditional`（有条件）、`Partial`（部分）或 `No`（否）。每一个 `Partial` 以及那唯一一个 `Conditional` 都在下方有明确注记，写清哪部分没满足、为什么。没有任何暗示。
- **`Conditional`** 意味着该标准是否满足取决于某个配置取值，因此这个标记如果压缩成一个词就会藏掉一些东西。它只用过一次，就是 AC10，而注记会写明是哪个设置、朝哪个方向。一个仅仅因为默认值而被判为 `Satisfied` 的标记，正是这张表存在的意义所要避免的那种过度声称。
- **第 1 版**记录上一版声称了什么，好让差异可见，而不是被悄悄改掉。

## 第 2 版复审

评审称赞了三条声明为 Partial 的注记，并要求对十条声称 Satisfied 的适用同样的标准。这样做改了两个标记，确认了八个。

| AC | 第 1 版 | 第 2 版 | 为什么变 |
| --- | --- | --- | --- |
| 3 | Satisfied | **Satisfied，但按设计并不成立** | F2：`_parse_wiki_file` 在没有 `## <ISO8601Z>` 标题时返回 `None`，而两处回读都丢弃假值，于是普通笔记被排进名次后又凭空消失。现在由 U6 的 vault `Memory` 构建器满足 |
| 4 | Satisfied | **Satisfied，同样的注意点** | 同一个根因：没有 `Memory` 对象，也就没有可报告的来源字段 |
| 9 | Satisfied | **Satisfied，并给出一条具名的证明边界** | F5/D2：字节相等的证明无法构造，因为 `MemoryRelationshipModel.id` 是服务方铸出的 `uuid4`。现在证明改为两组比较，边界被写明而不是被过滤掉 |
| 10 | Satisfied | **Partial** | 复审发现：该标准列出的七个防护家族中，**密钥扫描只作用于写入与导出路径**，刻意不作用于读取或索引。这是一个站得住脚的设计决策，但声称该标准被完全满足就是夸大 |
| 13 | Satisfied | **Satisfied，语料已修正** | F4/D1：固定语料原本全是 ASCII 安全的，所以它会一路通过，而设计里的 `safe_join_under_base` 选择其实会拒绝任何含名为 `museloop Design` 目录的 vault。现在语料带上了空格、撇号、逗号、括号和非 ASCII 名字 |
| 1、2、6、7、8、11、12、5 | 未变 | 未变 | 复审中确认；5、11、12 因已陈述过的理由仍是 Partial |

## 第 3 版复审

两条标准受第 2 版评审及其裁定影响。一个标记发生变化。

| AC | 第 2 版 | 第 3 版 | 为什么 |
| --- | --- | --- | --- |
| 10 | **Partial** | **Conditional** | 第 2 版 Partial 的两半都已关闭：R5 把密钥闸门移到索引期，因此密钥扫描现在**在** vault 边界**生效**而不只是在写入与导出时生效；N1 也被修好了，而这一点比看上去更重要，因为第 2 版声明的缓解手段是「在 `inject: false` 时，绝不会自动抵达 agent 的提示词」，而 `promotion_service` 正是让这句话**变成假的**那条路径，并且是持久地变成假的 —— 写进了一个系统提示词。但 R14 保留了 `secret_gate: "warn"` 这个选项，而这样设置的映射会重新引入该标准所描述的暴露 —— 所以标记是 `Conditional`，不是 `Satisfied`。仅凭默认值就标为 Satisfied，会是第 2 版被修正掉的那种夸大 |
| 9 | Satisfied，边界已具名 | **Satisfied，边界已具名且被强制** | 裁定 R6 采纳了语义解读，并认可拒绝绕过 FR-2.1 的做法，条件是这个完整性检查必须是**未分类列的硬测试失败**。该条件现在在 ADR-006 与 test-strategy 中都是明确的 |
| 3、4 | Satisfied | Satisfied | 标记未变，但 N1 与 N3 表明它们成立的理由现在由静态检查保证，而不是靠一份枚举 |

**十条 Satisfied，三条 Partial。** AC5、AC11 与 AC12 因已陈述过的理由仍是 Partial；这三条都没有被本轮影响。

## 表格

| # | 验收标准 | 满足单元 | 第 1 版 | 首个版本 | 证据 |
| --- | --- | --- | --- | --- | --- |
| 1 | vault 访问是显式选择的，并被限制在一个配置好的根目录内，带明确的包含/排除规则 | **U1**；U4 | Satisfied | **Satisfied** | `test_config_validation.py`、`test_scan_exclusions.py` |
| 2 | 文件夹到 scope 的映射是显式的；私密与短生命周期 scope 不会被静默写入被广泛共享或同步的目录 | **U1**；U8 | Satisfied | **Satisfied** | `test_config_validation.py` —— 重叠、重复的 `(scope, scope_id)`、`federated`、`session`，以及位于可写映射之外的 `managed_folder`，都会加载失败 |
| 3 | 既有且允许的 vault 笔记通过一个派生出来的、带排序的索引参与 `memory_recall` | **U6**（`Memory` 构建器）；U5；U5 的 F9 守卫 | Satisfied *但无法抵达* | **Satisfied** | `test_vault_memory_builder.py` 是承重的；然后是 `test_recall_source_fields.py`、`test_recall_scope_isolation.py`、`test_native_maintenance_guards.py` |
| 4 | 召回结果标明 vault 来源、笔记路径、映射后的 scope 与索引新鲜度 | **U6**；U2 | Satisfied *但无法抵达* | **Satisfied** | `test_recall_source_fields.py` —— 四个字段齐全，`source_path` 为相对 vault 的路径，touch 后为 `stale` |
| 5 | 外部的创建、编辑、重命名与删除操作，在一次有界且可观测的对账步骤之后被反映出来 | **U5**；U11 | Partial | **Partial** —— [注 5](#注-5重命名) | `test_reconcile.py`、`test_rename_detection.py` |
| 6 | 可解析的 wiki 链接以图关系的形式出现，格式错误或有歧义的链接被报告而不是被悄悄误解析 | **U3**；U5；U9 | Satisfied | **Satisfied** | `test_links.py`、`test_findings_table_covered.py`、`test_memory_provider_vault.py` |
| 7 | `memory_store` 只在受管目录里创建与更新普通 Markdown 笔记 | **U8** | Satisfied | **Satisfied** | `test_managed_write.py`，含一个构造出来的穿越 key |
| 8 | 普通记忆操作绝不修改未受管的 vault 笔记 | **U8**；U4 与 U6 按构造 | Satisfied | **Satisfied** | `test_unmanaged_never_written.py`、`test_forget_contract.py` |
| 9 | museloop 派生出的 SQLite/BM25/图状态可以被删除，并从 vault 确定性地重建 | **U5**；U2 | Satisfied（证明无法构造） | **Satisfied，但有证明边界** —— [注 9](#注-9证明边界) | `test_rebuild_determinism.py`，三条断言，两组列 |
| 10 | 既有的 scope、授权、密钥扫描、路径穿越、符号链接、审计与并发写防护在 vault 边界上生效 | **横切**：密钥由 U3/U4，覆盖范围由 U4、U6、U7、U8，审计与四个维护守卫由 U5 | Partial（第 2 版）、Conditional（第 3 版） | **Satisfied**（2026-10-21）—— `reject` 在 reconcile 时隔离；`warn` 照常索引，但每一次面向模型的读取都在 `load_candidate` 处被脱敏，原始字节只有通过按发现项的 `museloop.secret_ok` 豁免才能放行，而 status 会报告这些豁免。[注 10](#注-10裁定-r5-之后的密钥扫描) | `test_secret_gate_redact_and_inject.py`（召回与注入上的十二模式脱敏、豁免通过/失败的形态、status、结构性收口点守卫）、`test_scan_symlinks.py`、`test_recall_scope_isolation.py`、`test_managed_write.py`、`test_concurrent_edits.py`、`test_reconcile.py`、`test_curator_recall_gate.py`、`test_native_maintenance_guards.py`、`test_secret_gate_index_time.py`、`test_promotion_service_native_only.py`，外加二十个「有牙齿」的测试 |
| 11 | 工作流在 Obsidian 应用关闭的情况下也能运行 | **结构性**，由 U11 断言 | Partial | **Partial** —— [注 11](#注-11obsidian-关闭-vs-obsidian-打开) | `test_obsidian_closed.py` |
| 12 | 一次显式迁移可以把选定的原生 museloop 记忆移入受管目录，保留可表示的元数据并报告有损字段 | **U10** | Partial | **Partial** —— [注 12](#注-12七个字段无法表示) | `test_migrate_lossy.py` |
| 13 | 有针对性的测试覆盖格式错误的 YAML、重名笔记、被排除的路径、悬空链接、符号链接、不完整的文件、并发编辑与重建 | **U3、U4、U5、U8**，通过固定 vault | Satisfied（语料不具代表性） | **Satisfied** | 八个具名条件，各有一个固定用例和一个断言用的测试；语料现在带有真实世界的名字 |

**九条 Satisfied，一条 Conditional，三条 Partial。** 第 1 版声称十条 Satisfied，而其中两条按设计其实无法抵达、一族防护被夸大。第 3 版修掉了这些成因 —— vault 的 `Memory` 构建器（AC3、AC4）、索引期密钥闸门与 `promotion_service` 谓词（AC10）—— 随后拒绝直接声称第十条，因为 AC10 是否满足现在取决于一个设置。这与第 2 版中 AC10 自我降级时适用的是同一个标准：一个需要脚注才能成立的标记，不该是一个光秃秃的 `Satisfied`。

## 注 5：重命名

`reconcile` 完整地反映了创建、编辑与删除。重命名则分成四种情形；两种已满足，两种被报告而不是被解决。

| 重命名情形 | 首个版本 |
| --- | --- |
| 笔记带有 `museloop.key`，在其映射内被改名或移动 | **完全满足。** 身份不涉及路径，因此那一行、访问计数与带类型的边都能保留 |
| 没有 `museloop.key`，纯改名且内容未变 | **已满足**，靠内容哈希别名吸收实现；旧路径被记录在 `vault_note_alias` 里 |
| 没有 `museloop.key`，在同一个 reconcile 窗口内**既改名又被编辑** | **不满足。** 哈希对不上，因此推断不出重命名。被报告为「删除加创建」并带 `rename_with_edit_unresolved`（warn）；`museloop_key` 发生变化，`origin="vault"` 的边被丢弃并从当前正文的链接重新派生 |
| 两条内容逐字节相同的笔记，其中一条被改名 | **不满足。** 有歧义；被报告为 `rename_ambiguous`（warn）；全部当作新笔记处理 |

为什么它没被关闭：唯一的修法是往未受管笔记里写 `museloop.key`（AC8 与那条非目标都禁止），或者做内容相似度匹配（那恰好重新引入了 AC6 禁止的猜测）。见
[adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)，
被否决的替代方案 B 与 D。

文档给出的补救办法是由人在 Obsidian 里加上 `museloop.key`，而 `museloop memory vault status` 会报告有多少已索引笔记缺这个键，因此暴露程度是可度量的。`museloop memory vault adopt` 是第二个版本的候选方案。

**第 2 版补充。** 一件本来会悄悄**恶化**这条注记的事现在修好了：第 1 版基于路径派生的键依赖 `_sanitize_key` 的 60 字符截断，于是同一个嵌套目录里两条长标题笔记会相撞并双双被隔离 —— 那是一次看起来像重命名失败的误撞。相对映射的摘要后缀消除了它（F14）。

## 注 9：证明边界

重建确定性对本设计所控制的一切都成立，而证明恰好说明了哪些列属于这一部分。

**逐字节确定**，因为每个标识符都是摘要、每个时间戳都来自文件、frontmatter 或一次抓取的运行起点：`vault_note` 的身份列与内容列、`vault_finding` 的内容列、`vault_note_alias` 除 `created_at` 外的部分、vault 的 `memory_metadata` 行（含 `id`），以及 `memory_relationships` 的端点、类型、来源、状态、置信度、排名、属性与 `source_updated_at`。

**不是逐字节确定的，改用结构化比较：** `vault_note.last_reconciled_at`、`vault_finding.id`/`reconcile_run_id`/`created_at`、`vault_note_alias.created_at`，以及 `memory_relationships.id`/`created_at`/`updated_at`。

关系相关的列是这条边界的实质部分。
`MemoryRelationshipModel.id` 默认是 `str(uuid.uuid4())`，而边必须通过 `MemoryRelationshipService` 写入，因为它有文档化的单边界不变式（FR-2.1）。铸一个确定性 id 意味着为了满足一个测试而绕过端点解析、scope 检查、分类法校验、去重与审计输出。这个取舍被否决；见 [adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md) 的替代方案 F。

**按一种严格的解读 —— 「每一派生行的每一列在两次重建之间逐字节相同」—— 该标准是 Partial 而不是 Satisfied。** 按一种契合该标准既定目的的解读 —— 派生状态可以被删除并从 vault 重建，且无语义漂移、无残留 —— 它是 Satisfied。本文档采用第二种解读，并把第一种写明，好让评审者可以对这个解读提出异议，而不是自己发现它。

第 1 版那句「规范导出不排除任何东西」让证明无法通过，而且更糟的是，让「按列过滤」成了唯一可用的补救 —— 这正是确定性测试变成空转的方式。两组划分加上「每一列恰好属于一组」的完整性断言，才让它既可通过又有意义。

**裁定 R6 采纳这一解读，并附加一条硬条件：完整性检查必须是未分类列的测试失败，绝不能只是一条警告。** 否则，这个划分就会以一条更慢的路径退回第 1 版的过滤问题 —— 未来的作者新增一列、不给它分类、看到测试套件通过，于是比较范围悄悄缩小。因此这条断言用 `PRAGMA table_info` 读取四张表的实时 schema，并断言它与两个声明组的并集**集合相等**；在 schema 里却不属于任何一组的列会失败，一个已声明却不再存在的列同样会失败。该裁定还明确认可了拒绝绕过 `MemoryRelationshipService` 的 FR-2.1 单边界不变式，因此这个取舍已经关闭，不再重开。

## 注 10：裁定 R5 之后的密钥扫描

第 2 版把它标为 Partial，因为密钥扫描当时只跑在写入与导出路径上。裁定 R5 把它移到了索引期，N1 又关掉了第二个使第 2 版声明的缓解手段变假的漏洞。两半都关闭了 —— 但标记是 **Conditional** 而不是 Satisfied，因为裁定 R14 保留了 `secret_gate: "warn"` 这个选项，而这样设置的映射会重新引入该标准所描述的暴露。

**一句话说清这个标记：** 在随包发布的默认 `secret_gate: "reject"` 下是 Satisfied；在运维人员主动选择的 `"warn"` 下是 Partial。

**直白地说：把 `secret_gate: "warn"` 设上，等于运维人员知情地接受了该标准所描述的暴露。** 他们必须把它写进某个具体映射 —— 没有全局开关，也无法靠省略抵达它，因为缺失的值会解析为 `reject` —— `secret_detected` 发现项仍会为每一处匹配而报告，而 `museloop memory vault status` 会在该设置持续存在期间一直点名那个映射。这正是它成为一次知情选择而非一个漏洞的原因。它并不能让该标准无条件满足，所以标记是 `Conditional` 而不是 `Satisfied`。

该标准点名的全部七个防护家族现在都在 vault 边界生效：

| 家族 | 如何生效 |
| --- | --- |
| Scope | 互不重叠的映射让一条笔记恰好有一个 scope；别名感知的 binding 让 `(scope, scope_id)` 的解析保持稳定；跨 scope 的边被丢弃 |
| 授权 | `scope_write_allowed(caller_scope, scope)` 在 vault 写入路径上原样运行 |
| **密钥扫描** | **现在在索引期**（R5）：`scan_for_secrets` 在 reconcile 期间运行；`secret_gate: "reject"`（默认）会隔离并产生 `secret_detected` 发现项，`"warn"` 则索引并报告。写入路径与导出上仍然强制 |
| 路径穿越 | `os.path.realpath` 加上紧贴每个文件系统落地点内联施加的一个正向 `startswith(root + os.sep)`；写入路径上的 `safe_join_under_base`；**以及 `promotion_service` 不再无约束地读取 vault 的 `file_path`**（N1） |
| 符号链接 | root 之下任何被符号链接的组件都会让该笔记被拒绝；硬链接同样被拒绝 |
| 审计 | 三个白名单事件；发现项与审计字段都不含内容 |
| 并发写 | `locked_atomic_rewrite` 加上锁内的 `content_sha256` 冲突检查 |

**为什么 N1 对这个标记特别重要。** 第 2 版的 Partial 被一句声明软化了：含密钥的笔记「在 `inject: false` 时，绝不会自动抵达 agent 的提示词」。`promotion_service.plan()` 恰恰是打破该保证的那条路径：它无约束地读取笔记的 `file_path`，并把内容提升到一个 profile 的 learned-patterns 段落 —— 也就是磁盘上的一个**持久系统提示词**，跨会话持久，而且完全在注入策略之外。所以那个缓解手段不只是不完整，它是假的。有了 `source_kind = 'native'` 谓词之后，它才如文字所写成立。

**两处残留，点名而不是藏起来。** 它们都不是「防护是否生效」上的缺口；两者界定的是覆盖范围。

1. **这道闸门是一份启发式拒绝清单。** 它的十二个模式（写下这段时是六个）之一是
   `(?i)(?:password|passwd|secret|pwd)\s*[:=]\s*\S{6,}`，它会匹配普通的 vault 散文 —— 一份把 `password: hunter2` 当示例引用的运行手册、一份关于凭据处理的设计笔记。在 `reject` 下，这样一条笔记变得不可召回。`secret_gate: "warn"` 就是为那些了解自己语料库的运维人员提供的、有文档说明的逐 mapping 选择，而 `reject` 是随包发布的默认值，因此安全姿态无需任何配置。
   **该模式由裁定 R14 敲定**：同一个键、同两个取值、`reject` 为默认，并且两种模式下都会报告发现项，因此这个选择改变的是「什么被索引」，而绝不是「运维人员被告知了什么」。
2. **这道闸门是 reconcile 期的。** 后加到一条已索引笔记里的密钥，在下一次 reconcile 之前都处于暴露状态。这直接源于「不做持续监听」这条非目标，并通过 `index_freshness` 暴露出来；一条非目标既然禁止持续监听，标准就不可能同时要求持续强制。

### 为什么 `warn` 让这一条是 Conditional 而不是简单的 Satisfied

在 `secret_gate: "warn"` 下，含密钥的笔记会被索引，并可被刻意的查询召回。有一个体面的论证认为这属于**运维人员主动选择的放宽**，而不是缺口 —— 就像 `memory.enabled = false` 不是记忆子系统的缺口一样 —— 因此该标记应当凭「控制存在且默认安全」判为 Satisfied。另有两点支持它：发现项在**两种**模式下都会被报告，因此运维人员不会不知情；而 `warn` 今天在**写入**路径上就已经随包发布，所以索引期的 `warn` 并没有引入随包代码所不具备的任何性质。

这个论证被记录下来是因为它有道理，而**它并不是**这张表所遵循的那个。该标准问的是这些防护*是否在 vault 边界生效*。在 `warn` 下，扫描生效、报告也生效，但强制不生效 —— 一条被闸门识别为凭据形态的笔记会进入召回语料库。把它压缩成一个光秃秃的 `Satisfied`，会要求读者早就知道一个这个字眼并未提及的设置，那恰恰是第 2 版被修正掉的那种夸大。`Conditional` 只多花一个词，却承载了全部真相。

### 2026-10-21 修订：已满足，靠脱敏并注入（#644 AC10 裁定）

上面那个论证对标记是对的，对补救办法是错的：它把 `warn` 当成一种需要贴标签的放宽，而真正的缺陷是 `warn` 会把原始凭据字节转发给一个第三方模型，而那个模型的请求日志会留存它们。维护者裁定采用脱敏并注入加按发现项的允许清单 —— 这是所有被调研过的扫描器都用的形态（默认阻断、按发现项豁免、豁免留痕）。在 `warn` 下，笔记照常索引、照常可召回，但每一处匹配都会在唯一的读取收口点 `services/vault/reader.py::load_candidate` 变成 `[REDACTED:<pattern_name>]`；自动注入、显式召回、关联键扩展与 BM25 排序都经过这个点。原始字节只有在笔记自身 frontmatter 里针对那一段精确跨度带有 `museloop.secret_ok: [{pattern, sha256}]` 时才放行；布尔值或仅写模式的豁免会让该笔记被隔离。上面两处残留都因此缩小：误报这一问现在由「按发现项的豁免」回答，而不是由「按目录的模式」回答；而 reconcile 之后才加入的密钥会在读取时被脱敏，于是 reconcile 期的窗口暴露的是一个 `stale` 标签，而不是字节。

**证据。** `test/services/vault/test_secret_gate_redact_and_inject.py`：在召回与注入两条路径上对全部十二个模式做参数化脱敏；带正确模式与哈希的豁免放行原始字节；错误哈希、错误模式、布尔值、裸名字、非十六进制与未知模式这些形态都不放行；豁免在 `reject` 下无效；status 列出豁免；一个结构性测试断言 `load_candidate` 通过脱敏器绑定正文、断言除 `load_candidate` 之外没有任何别处构建读取 vault 字节的 vault `Memory`，并断言 `load_candidate` 面向 agent 的消费者是一个枚举出来的集合。变异测试：关掉收口点会让召回与注入测试失败；把豁免检查弱化成只看模式会让错误哈希测试失败。

**这是怎么漏过去的。** R14 判定的是一份配置是否连贯，而不是它所允许的数据流是否安全；而模式表在 ADR 写完之后从六个悄悄翻倍到十二，没有任何 ADR 注意到，于是 R14 所推理的那个误报面在实现时已经过时。

有两件事让 `Conditional` 不至于变成和稀泥。方向被写明了（`reject` 是 Satisfied，`warn` 是 Partial），因此评审者可以按自己的配置去判断，而不是按某种假设配置去判断。而暴露面最大的那一对 —— `warn` 搭配 `inject: true` —— 在 [adr-007-configuration-surface.md](adr-007-configuration-surface.md) 规则 20 下是配置加载时的一条警告和一条永久存在的 `status` 行，因此那个最可能让本标准明显不达标的组合无法被静默抵达。

## 注 11：Obsidian 关闭 vs Obsidian 打开

按字面写的标准是满足的，而且是结构性的：没有任何单元会启动进程、打开 socket，或引用 Obsidian 可执行文件或插件路径。没有任何地方要求 Obsidian 曾经运行过。

**没有**得到保证的是该标准没点名的相邻情形：Obsidian 打开着并在积极写入。reconcile 期间保存的笔记会被两次 stat 的稳定性检查抓住，并按 ADR-006 最多带短暂退避重读三次；在该窗口内完成的保存会基于那次干净的重读被索引（`test_scan_unstable_reread.py`）。超过该界限仍在变化的笔记会被跳过并带 `unstable_skipped`（warn），其发现项详情会记录尝试了多少次读取，而它先前的那一行保持原样。这是正确行为 —— 绝不索引一个写坏了一半的文件 —— 但它意味着与持续编辑并发的 reconcile 仍可能合法地跳过一些笔记，于是运维人员看到的是一个 warn 计数，而不是一次干净的运行。

记录在此，是为了让这个缺口被写明而不是令人意外，也让没人把 AC11 读成「与 Obsidian 并发」，因为它写的是「在 Obsidian 关闭时」。

## 注 12：七个字段无法表示

迁移本身是完整的：默认 dry-run，`--apply` 才写入，`--delete-source` 需要第二次确认。部分的是「保留」，而该标准预料到了这一点，要求有损字段必须被**报告**。它们确实被逐一具名报告。

| 原生字段 | 可表示 | 处置 |
| --- | --- | --- |
| `key`、`scope`、`scope_id` | 是 | `museloop.key` 加上该映射的 scope |
| `memory_type` | 是 | `museloop.type` |
| `tags` | 是 | 顶层 frontmatter 的 `tags`；写入方只在缺失时填充，绝不覆盖用户的值 |
| `created_at` | 是 | 顶层 frontmatter 的 `created`；写入方只在缺失时填充，绝不覆盖用户的值 |
| `updated_at` | 是 | 笔记的 mtime |
| 内容正文 | 是 | 笔记正文 |
| 带类型的 `memory_relationships` 行 | 是 | `museloop.links`，带类型、状态、置信度与来源 |
| `access_count` | **否** | 报告为有损 —— 派生的使用数据在 Markdown 笔记里没有归宿 |
| `last_accessed_at` | **否** | 报告为有损，理由同上 |
| `last_compiled_at` | **否** | 报告为有损 —— 描述的是一条不在 vault 笔记上运行的原生编译流水线 |
| `source_provider` | **否** | 报告为有损 —— 人类编辑之后 museloop 无法保持准确的来源出处 |
| `source_terminal_id` | **否** | 报告为有损，而且是短暂易失的 |
| `related_keys`（旧文本列） | **否** | 报告为有损 —— 编译器的计算状态标记，已被带类型关系取代，而后者**确实**会迁移 |
| 超出可容纳部分的只追加 `## <ISO8601Z>` 历史 | **部分** | 放得下时写入受管笔记；放不下的条目连同数量报告为有损，绝不静默截断 |
| 超出 `MAX_MUSELOOP_LINKS = 64` 的带类型关系 | **部分** | 前 64 条迁入 `museloop.links`；被省略的数量作为有损的 `museloop.links` 报告，绝不静默截断。这是流水线限额的损失，而不是所列举的七种原生字段类型之一 |

**为什么会有裁定 R2。** 如果不加宽 `uq_memory_key_scope`，不带 `--delete-source` 的 `migrate` 会按设计保留 key，于是每一条迁移过来的记忆都会与它的原生原件相撞，而默认迁移模式将不可用 —— 那会进一步削弱本标准。这就是拒绝相撞 key 被否决的原因。

## 天然满足的标准

两条标准没有单一的实现单元，值得为那些在找实现单元的读者点出来。

- **AC10** 本质上是横切的：它不是一个功能，而是「既有控制家族要在一个新边界上继续工作」这一要求。分散在 U4（穿越、符号链接、硬链接）、U6（内联约束、scope 隔离）、U7（注入策略与 curator 闸门）、U8（授权、密钥闸门、并发）以及 U5（审计与三个维护拒绝守卫）之中。那些「有牙齿」的测试才是实质证据。
- **AC11** 根本没有实现单元。它是一项由设计「拒绝新增运行时依赖」而拥有的性质，靠一条断言保护，而不是由代码产生。

## 没有对应标准的单元

| 单元 | 它为什么存在 |
| --- | --- |
| U2 `vault-schema` | 本身不承载任何标准，是 AC3、AC4 与 AC9 的前置条件。它单独存在的真正理由是风险：在一张共享表上加宽约束却没有漂移守卫，而一个可空的判别列会悄悄消除原生 key 的唯一性 |
| U9 `vault-graph` | AC6 说 wiki 链接「以图关系的形式出现」。U3 与 U5 让这些行存在；U9 让它们出现在 `GraphView` 里。之所以单列，是因为它独立发布、触及不同模块，而且是一个**暴露面**，需要自己的安全评审以及排在 U7 之后的固定位置 |
| U11 `vault-cli` | 承载 AC5 中「可观测」的那一半 —— 一次没人能调用、也没人能检视的对账步骤并不观测 —— 外加运维界面与 `tui/src/catalog.rs` 那项义务 |
| U12 `vault-docs` | AC4 的「索引新鲜度」与 AC6 的「被报告」只有当用户能查到某个发现项代码意味着什么时才有意义。它同时是 ADR-004 边界表的归宿（issue 要求把它写进文档），以及修正后 `SKILL.md` 里 Forget 措辞的归宿 |

## 不属于验收标准的行为变更

三处刻意的行为变更落在标准之外，记录在此是为了让它们被评审，而不是被偶然发现。

1. **对 vault 笔记调用 `forget()` 是取消索引而不是删除**（裁定 R3），其返回类型从 `bool` 改为 `ForgetResult`，后者的 `__bool__` 保留旧值。MCP 的 `memory_forget` docstring 目前写的是「Deletes the wiki topic file」却返回 `{"deleted": true}`；两者都会修正，**两份** `skills/museloop-memory/SKILL.md` 副本也会一并修正，它们是面向 agent 的契约。
2. **`museloop memory export --scope <vault-bound>` 会被拒绝。** 今天 `_collect_topics` 遍历的是原生路径，所以它会悄悄输出一个空的包。首个版本用「拒绝并指向 vault」是诚实的做法；vault 本来就是 Markdown。见 [design.md](design.md) 的开放问题 3。
3. **对 vault 绑定的 scope，`wiki_lint` 富化不可用**，通过 `GraphView.meta` 以一个**有判别力的原因**报告 —— `disabled_by_setting`、`unavailable_vault` 或 `failed` —— 而不是笼统的「unavailable」。后果是：vault 节点不带孤儿、矛盾、过时结论或图密度这些标记。这不触及任何标准，但它意味着对 vault scope 而言图的信息量低于对原生 scope 而言；而且没有这个有判别力的原因，用户就无法分辨一个永久性的设计边界与一个真实的故障。这个区分本身就值得做 —— vault 用户应当看到边界，原生用户应当看到故障 —— 而**不是**因为 lint 现在正在失败：`main` 上 `6c890ca` 的 CI 是绿的，因此 `_build` 的 `except Exception` → `meta["lint_error"]` 路径是真正的优雅降级，目前并没有触发。这里不存在可供本次变更延续的既有遮蔽。
   值得明确说出的是：vault 设计从不*依赖* lint 正确。`wiki_lint`、`wiki_healer`、`cleanup_service` 与 `promotion_service` 是靠**拒绝与排除**处理的，而不是优雅降级，因此正确性只依赖 `source_kind` 谓词被正确应用。正是这个性质让 F9 的发现被降级，而且它**无论 lint 子系统处于什么状态都成立** —— 这才是正确的表述方式，因为「它是坏的」这个前提已被证明是假的。
4. **默认情况下，含凭据的 vault 笔记在 reconcile 时被隔离**（裁定 R5），因此一条在第 2 版设计下可召回的笔记，在第 3 版下不可召回。运维人员可以逐 mapping 选择 `secret_gate: "warn"`，自 2026-10-21（#644）起它意味着「照常索引，但在每次面向模型的读取时脱敏」，原始字节只能通过按发现项的 `museloop.secret_ok` 豁免放行。隔离、发现项与豁免在 `museloop memory vault status` 中都可见。
5. **`promotion_service` 永远不会提升一条由 vault 支撑的经验**（N1）。如果以后确实想要由 vault 撰写的 agent 经验，它们必须像其他每一次 vault 读取一样，经由 `resolve_candidates(require_injectable=True)` 抵达 —— 那是一个刻意的未来决策，而不是一个缺失的谓词顺手带来的结果。
