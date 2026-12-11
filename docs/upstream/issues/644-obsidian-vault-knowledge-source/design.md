# 设计：把 Obsidian vault 作为 museloop 的规范化知识源

> 本文为上游归档快照（#644 设计文档第 3 修订版），仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准，本方案尚未落地，没有任何代码、迁移或表结构变更。

**Issue：** [#644](https://github.com/musey168/museloop/issues/644)
**状态：** 已定稿规格，未实现。没有代码、没有迁移、没有表结构变更被应用。
**修订：** 第 3 版，已修正 —— 纳入第 2 版评审的发现 N1-N6、裁定 R5-R13，以及三处自己找出的薄弱点。见 [Revision 3 changes](#修订-3-的变更)。在主管纠正了测试基线前提之后再次修正：**`main` 在 `6c890ca` 上的 CI 是绿的**；本地的 20 个失败是本地环境造成的假象。这是实现前最后一次设计评审。
**配套记录：** 本目录下七份 ADR 与三份规划笔记。

---

## 目录

1. [概述](#概述)
2. [修订 3 的变更](#修订-3-的变更)
3. [文档集](#文档集)
4. [今天已经存在的东西](#今天已经存在的东西)
5. [对 issue 的更正](#对-issue-的更正)
6. [接缝](#接缝)
7. [模块边界](#模块边界)
8. [派生状态](#派生状态)
9. [候选收敛点](#候选收敛点)
10. [读取路径](#读取路径)
11. [写入路径](#写入路径)
12. [注入路径](#注入路径)
13. [对账、状态与重建](#对账状态与重建)
14. [各现有组件的接入点](#各现有组件的接入点)
15. [安全姿态](#安全姿态)
16. [失效模式](#失效模式)
17. [运维表面](#运维表面)
18. [遵守的非目标](#遵守的非目标)
19. [已定裁定](#已定裁定)
20. [留待人类回答的开放问题](#留待人类回答的开放问题)

---

## 概述

museloop 的记忆子系统今天有三层：Markdown 主题文件承载内容，SQLite 承载元数据用于带过滤的查询，进程内的 BM25 一遍打分给正文排序。本设计把这三层全部保留，只改变一件事：**对于运维显式映射到 Obsidian vault 的那些 scope，内容层指向哪些文件**。

机制是在既有的 `MemoryService` 契约之背后加一个 **vault 源与对账适配器**。它引入两个新的权威：一个 `ScopeBinding` 解析器，回答某一个 `(scope, scope_id)` 组合是由原生 wiki 服务、还是由映射的 vault 目录服务；以及一个**候选收敛点**，所有 vault 读取都必须经过它。它还引入一项新义务：vault 只由对账器遍历，查询永不遍历。

有四条性质是承重的，每个决定都服从它们：

- **vault 里的 Markdown 是规范源。** SQLite 行、BM25 语料、图投影、访问计数与缓存都是可丢弃的投影，必须能仅凭 vault 确定性地重建。
- **每个 scope 恰好一个内容后端。** 未映射的 scope 保留原生 wiki；映射的 scope 由 vault 服务。任何时刻都不存在两者同时可写的情况，分歧从不静默。
- **两条彼此独立的策略。** 一条笔记**能否被索引**，与一条笔记**能否被注入 agent 上下文**，是分开的两件事，各有各的默认值。
- **每类暴露面一个收敛点。** 把 key 变成 vault 字节的每条路径 —— 主召回、BM25 回读、相关记忆扩展、curator 自己的召回、图投影 —— 都走同一个函数，因此某个调用方忘了过闸也绕不过去。

## 修订 3 的变更

第 2 版评审给出的结论是「**可以在这个基础上开工，但修复要绑定到具体的单元**」，而不是推翻重来。它无法从召回这一侧突破候选收敛点。它真正找到的，是一批根本不经过收敛点的读取路径，以及两个会让 U2 永久性行为异常的迁移细节。

| 变更 | 驱动 |
| --- | --- |
| **`promotion_service.plan()` 增加 `source_kind == 'native'`。** 它原来只按 scope、scope_id、`memory_type` 和 `access_count` 过滤；直接从行里拿 `file_path`；**没有任何路径收敛**就读它；而且它的分节解析器接受**任意** `## ` 标题，所以一条普通 Obsidian 笔记会干净地解析成功，而不是安全失败。目的地是磁盘上一个持久化的 system prompt。放在 **U5**，比评审要求的更早 —— 见下面那段说明 | N1 [高] |
| **第 16 个谓词位点：`memory_service.py:1388` 的 `_candidate_keys_for_topic`。** 只按 scope 加 scope_id，没有 `source_kind`，`.limit(200)`，供 `find_related` 与编译器的候选集使用 —— 于是一条原生记忆的编译可以收到 vault 的 key，并把它写进原生行的 `related_keys`，反过来也一样 | N3 [中] |
| **五个消费者的枚举被降级为非规范性参考**，其作为强制机制的角色被一条**静态断言**取代：除 `reader.py` 之外，任何模块都不得对来自 `memory_metadata.file_path` 的值调用 `open`/`read_text` | 评审人的框架，采纳 |
| **`ck_related_keys_length` 在重建后的表中被省略**，因此 U2 只改唯一性，别的一概不动 | 裁定 R12 |
| **U2 的幂等判据被规定为列清单比对，而不是名字检查。** 具名的表级 UNIQUE 在 SQLite 中会生成 `sqlite_autoindex_<table>_1`，约束名被**丢弃**，所以基于名字的判据永远匹配不上，会永远在每次 `init_db()` 时重建一张共享表 | N5 |
| **明确了索引重建相对于 `_migrate_memory_indexes` 的顺序** | N6 |
| **secret 闸口现在在索引时（对账）运行**，把携带机密的笔记隔离，并报告一个发现码。这推翻了我第 2 版的建议 | 裁定 R5 |
| **`mappings[].secret_gate` 管辖两个边界**，默认 `reject`，`warn` 是刻意的逐映射选择，两种模式下都报告发现；`warn` + `inject: true` 会在配置加载时告警，并在 `status` 中具名。**2026-10-21 修正（#644 AC10）：** 在 `warn` 下，每一次面向模型的读取都会在 `load_candidate` 收敛点被脱敏；只有通过逐发现的 `museloop.secret_ok` 接受项才会放行原始字节；`warn` + `inject` 的加载告警已撤销 | 裁定 R14，已修正 |
| **U5 要做安全评审** —— 它承载的四道维护拒绝防线，是唯一阻止用户 vault 笔记被无人值守地去索引的东西 | 裁定 R13 |
| **U9 的 `GraphView.meta` 区分三种原因**，说明 lint 增强为何缺席，而不是把一条设计边界与一次在线故障混为一谈 | 自查 |
| **每个新加的拒绝防线都有自己的测试，且在当前树上就能通过**，因为一条被塞进在实现者机器上本来就是红的测试类里的断言，可以看起来「已覆盖」却从未执行 | 自查 |
| **U5 的身份差异比对变成闸口而非建议**，并把基线身份**以及产出它们的准确调用命令**记录为前提 —— 本地失败集是调用相关的（单独跑四个文件得 25 个失败，同样的文件在全量运行中得 18 个），所以跨调用比对会凭空造出幻影回归 | 主管基线，已修正 |
| AC10 在 N1 之后重新标记；AC9 的完备性断言被要求必须是硬失败 | 裁定 R5、R6 |

**一处位置修正，作为提议而非既定。** 评审说「在 U7 之前修 N1」。我把 N1 放在 **U5**，这严格更早，理由有两条。U5 是 vault 的 `memory_metadata` 行第一次存在的地方，任何更晚的位置都会留一个窗口让 `promotion_service` 看见它们。而且这次编辑与 U5 的其他四个原生专属谓词属于同一类，所以它应当进同一份评审人的检查清单，而不是混进另一个单元的 diff。**可被利用**的窗口其实开得更晚一点 —— `plan()` 要求 `access_count >= 3`（`DEFAULT_MIN_ACCESS_COUNT`），而 vault 行要等到 U6 有了召回才可能到 3 —— 所以 U5 位置是在洞打开之前就把洞补上，还留有余量。

**关于 N1 的缓解因素，之所以要说明，是因为严重性与可能性不是一回事。** vault 的 `Memory` 构造器把缺失的 `museloop.type` 默认为 `reference`，而 `PROMOTABLE_TYPES` 是 `("feedback", "project")`，所以一条普通 vault 笔记是不可提拔的。要利用它，需要一条显式带 `museloop.type: project` 或 `museloop.type: feedback` 的笔记。这降低的是可能性，不改变严重性：目的地是一个持久化的 agent system prompt，而 `_lesson_text` 读文件时完全没有做任何收敛。

### 修订 2 的变更

一次独立的对抗式评审返回了五个地基级缺陷。改了这些：

| 变更 | 驱动 |
| --- | --- |
| 注入闸口改为施加在**curator 的召回输入**上，而不是注入的块上。第 1 版在三处断言闸口是全量的；三处都错了，因为 `get_curated_memory_context` 的成功路径返回的是 curator 的原始块，只有它的回退路径才会到达带闸的构造器 | F1，裁定 R1 |
| U6 现在规定一个**vault `Memory` 构造器**并接入两处回读点。`_parse_wiki_file` 对任何没有 `## <ISO8601Z>` 标题的笔记返回 `None`，两处回读都会丢弃假值结果，所以第 1 版会把普通 Obsidian 笔记排好序然后丢掉 —— AC3 与 AC4 都不可达 | F2 |
| `uq_memory_key_scope` 用 `source_kind` **加宽**，且 `source_kind` 是 **NOT NULL DEFAULT 'native'** 而非可空。可空的判别列会让加宽后的约束对原生行失效，静默摧毁原生 key 的唯一性 | F3，裁定 R2，外加我自己的一处新发现 |
| 笔记路径收敛改为**内联 `realpath` + `startswith`**，与每个 sink 共处一处，而不是用 `safe_join_under_base` —— 后者 `[A-Za-z0-9._-]` 的字符集拒绝真实的目录名。`safe_join_under_base` 只在写入路径保留 | F4，定向修复 D1 |
| 确定性 dump **拆分**为字节相等列组与结构化列组，fixture 工厂增加固定 mtime | F5，定向修复 D2 |
| U9 加入安全评审清单，必须在 U7 之后落地，并且只投影 **`status='indexed'`** 的笔记。第 1 版里 `quarantined` 这个节点属性本身就是泄漏 | F12，定向修复 D3 |
| 相关记忆扩展被**加上闸口**（把它接到收敛点上），而不是宣布不在范围内 | F8 |
| `wiki_lint`、`wiki_healer`、`cleanup_service` 与 OKF 导出被列为 vault scope 交互，其中三个需要拒绝防线 | F9 |
| `forget()` 返回带 `__bool__` 的 `ForgetResult`，两份 `skills/museloop-memory/SKILL.md` 都被点名 | F11、F10 |
| `ScopeBinding` 通过项目别名表解析；分歧被上报，从不静默 | F13 |
| 路径派生的 key 相对映射生成并带稳定路径摘要，从源头消除截断这一碰撞来源 | F14 |
| vault `Memory.content` 有正文预算，并填充 `token_estimate` | F15 |
| `reader.py` 与 `writer.py` 拥有每一个受污染可达的文件系统 sink，防线内联重断言，跨边界一律用裸 `str` | F16 |
| 硬链接被拒绝，并提供逃生阀 | T5-gap |
| BM25 的 vault 分支对每个候选只读一次 | T2-minor |
| 裁定 R3（`forget()` 只去索引）与 R4（`session`/`federated` 不可映射）作为已定事项关闭 | R3、R4 |

## 文档集

| 文件 | 用途 |
| --- | --- |
| `design.md` | 本文 —— 架构、模块边界、收敛点、读/写/注入/对账路径。 |
| [adr-001-typed-relationship-representation.md](adr-001-typed-relationship-representation.md) | 类型化边的规范表示、置信度、来源、提议状态。 |
| [adr-002-vault-cardinality.md](adr-002-vault-cardinality.md) | 第一版支持一个 vault 还是多个。 |
| [adr-003-read-and-write-surface.md](adr-003-read-and-write-surface.md) | 全 vault 读取 vs 映射目录读取；托管目录写入。 |
| [adr-004-supported-markdown-boundary.md](adr-004-supported-markdown-boundary.md) | 别名、嵌入、标题链接、附件、重复标题、插件元数据。 |
| [adr-005-index-vs-injection-policies.md](adr-005-index-vs-injection-policies.md) | 索引资格 vs 自动上下文注入，包括 curator。 |
| [adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md) | 跨重命名的稳定身份；确定性重建。 |
| [adr-007-configuration-surface.md](adr-007-configuration-surface.md) | vault 配置存放位置与校验方式。 |
| [implementation-boundaries.md](implementation-boundaries.md) | 十二个可独立交付的单元、依赖关系、安全评审标记。 |
| [test-strategy.md](test-strategy.md) | fixture vault 设计、逐验收项覆盖、准确的验证命令。 |
| [traceability.md](traceability.md) | issue 的十三条验收标准逐条映射到单元，诚实标注。 |

## 今天已经存在的东西

下面每一条都是从这个工作树里读源码得到的，不是从 issue 里推断的。

### 记忆服务、存储与召回契约、scope 模型、授权

`src/museloop/services/memory_service.py`（3055 行）。

| 关注点 | 位置 |
| --- | --- |
| 总开关 | `_is_memory_enabled()` 第 76 行 |
| 项目身份解析 | `resolve_project_id()` 第 210 行 —— 先看 override，再看归一化后的 `git remote.origin.url`，最后 `sha256(realpath(cwd))[:12]` |
| 服务构造 | `MemoryService.__init__` 第 268 行 —— `base_dir` 与 `db_engine` 是唯一的注入点 |
| 元数据 upsert / 删除 | `_upsert_metadata()` 第 299 行，`_delete_metadata()` 第 389 行 |
| 调用方 scope | `resolve_caller_scope()` 第 411 行 |
| scope id 解析 | `resolve_scope_id()` 第 438 行；`_sanitize_scope_id()` 第 479 行 |
| key 清洗 | `auto_generate_key()` 第 536 行，`_sanitize_key()` 第 548 行 —— 小写 slug `[a-z0-9-]`，**截断到 60** |
| 路径拼装 | `_get_project_dir()` 第 570 行，`get_wiki_path()` 第 591 行，`get_index_path()` 第 633 行 |
| 存储 | `store()` 第 662 行 |
| 人类可读索引重写 | `_update_index()` 第 1709 行 |
| 相关 key 查询 | `_related_keys_lookup()` 第 1465 行 |
| 相关记忆加载 | `_load_related_memory()` 第 1492 行 —— 仅原生，第 1528 行再对原生 scope 目录做一次收敛 |
| 召回 | `recall()` 第 1814 行；`_apply_sort_and_increment()` 第 1952 行 |
| 元数据召回 | `_metadata_recall()` 第 2156 行；第 2237 行回读时丢弃假值 |
| BM25 | `_bm25_tokenize()` 2261 行，`_bm25_relevance()` 2265 行（唯一调用方在第 1997 行），`_bm25_search()` 2359 行；第 2470 行回读时丢弃假值 |
| 语料发现 | `_get_search_dirs()` 第 2474 行 —— 第 2523-2546 行包含 `cwd_hash` 别名目录 |
| 解析器 | `_parse_index()` 第 2553 行，`_parse_wiki_file()` 第 2601 行 |
| 遗忘 | `forget()` 第 2658 行返回 `bool`，`_purge_relationships()` 第 2717 行 |
| 上下文注入 | `get_memory_context_for_terminal()` 第 2744 行，相关扩展在第 2854 行，渲染在第 2863 行，超上限 `break` 在第 2870 行 |
| 编排式注入 | `get_curated_memory_context()` 第 2906 行 —— **成功路径在第 2972 行返回 curator 的原始块；只有第 2976 行的回退路径才到达带闸的构造器** |
| 归档委托 | `export_memories()` 第 2982 行，`import_memories()` 第 3002 行 |

`store()` 按顺序执行：启用检查、scope 与类型校验、仅对 `federated` 的 secret 闸口、经 `memory_scoring.scope_write_allowed(caller_scope, scope)` 的跨 scope 写保护、scope-id 解析（非全局 scope 无法解析时硬失败）、key 清洗、标签归一化、围绕整个读-改-写过程的按主题 `fcntl.flock`（锁文件 `.<stem>.lock`）、临时文件加 `os.replace` 原子发布、可选的延迟 LLM 编译、`_update_index()`，最后 `_upsert_metadata()`。持久写入之后的元数据失败会抛 `MemoryPartialWriteError`（`repair_command = "museloop memory repair --apply"`）。

`_parse_wiki_file()` 是塑造整条读取路径的约束：它执行
`timestamps = re.findall(r"## (\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z)", file_content)`
然后 `if not timestamps: return None`。一条普通 Obsidian 笔记没有这种标题。

`models/memory.py` 定义 `Memory`、`MemoryScope`（`global`、`project`、`session`、`agent`、`federated`）、`MemoryType`（`user`、`feedback`、`project`、`reference`），以及拒绝优先的受约束类型 `MemoryKey`（`^[a-z0-9-]{1,60}$`）与 `MemoryScopeId`（`^[a-zA-Z0-9._-]{1,128}$`）。

`memory_scoring.py` 持有 `scope_write_allowed`、`SCOPE_PRECEDENCE`、`validate_sort_by`、`score_memory`、`normalise_bm25_scores`。`memory_format.py` 持有 `parse_index_entry`、`normalize_memory_tags`、`TOPIC_HEADER_RE`。

### 终端注入的接线

`services/terminal_service.py:118` 的 `inject_memory_context(first_message, terminal_id)` 在第 135 行调用 `get_curated_memory_context(terminal_id, task_description=first_message[:200])` 并把它前置；第 1233 行把它施加到外发消息上。这才是真正的注入入口，而它到达的是 curator 的原始输出，不是带闸的构造器。

### SQLite 元数据表结构与迁移机制

`src/museloop/clients/database.py`。

- `MemoryMetadataModel` 第 77 行 —— 第 **118 行**的 `UniqueConstraint("key", "scope", "scope_id", name="uq_memory_key_scope")`，外加 `ck_related_keys_length`。
- `MemoryRelationshipModel` 第 141 行，第 139 行有 `RELATIONSHIP_SCOPE_ID_SENTINEL = ""`，并附注释解释原因：SQLite 在 UNIQUE 索引中把 `NULL != NULL` 视为成立，所以可空列会让去重索引失效。**该注释正是本次修订应用到 `source_kind` 上的先例。**
- `access_count = Column(Integer, nullable=False, default=0, server_default="0")` 就是「新增一个带 server 默认值的 NOT NULL 列、使既有行无需回填也读得正确」的先例。
- **没有 `schema_version` 表**。迁移是一系列零参数、自连接、幂等的函数，由 `init_db()`（第 296 行）调用：`PRAGMA table_info(<table>)` 判据加 `ALTER TABLE ADD COLUMN`（`_migrate_add_access_count` 398 行、`_migrate_add_last_compiled_at` 426 行、`_migrate_add_related_keys` 448 行），`CREATE TABLE IF NOT EXISTS`（`_migrate_memory_relationships` 472 行），`CREATE INDEX IF NOT EXISTS`（`_migrate_memory_indexes` 377 行）。
- 已核实：`memory_metadata` **没有** `_REQUIRED_*_COLUMNS` 相等性漂移防线（该模式只存在于 `services/workflow_journal.py` 里的 `workflow_run` 与 `workflow_run_step`）。它列集的镜像只有模型、`database.py` 里三处 `PRAGMA table_info(memory_metadata)` 判据，以及 `docs/memory.md`。
- SQLite 不能 `ALTER` 约束，所以加宽 `uq_memory_key_scope` 是一次表重建迁移，而不是 `ADD COLUMN`。

### BM25 索引与排序路径

**没有持久化的 BM25 索引**。`rank-bm25>=0.2.2` 是直接依赖，`_bm25_search()` **每次查询**都构造一个 `BM25Okapi`，文档来自 `_get_search_dirs()` 返回的每个目录下 `wiki_root.rglob("*.md")`。`_bm25_relevance()` 用第二种方式为 `sort_by="score"` 构建同一份语料，并且是有意覆盖全部文档总体以保证 IDF 正确；它唯一的调用方是第 1997 行的 `_apply_sort_and_increment`，而后者本身在 `recall()` 中被四处调用（第 1879、1900、1915、1941 行）。`_bm25_search` 把每个候选文件**读两次** —— 第 2422 行偷看 `memory_type` 头，第 2444 行读正文。

### 类型化记忆关系，随 #511 交付

`memory_relationship_service.py` 是 `memory_relationships` 表的唯一权威边界。封闭的分类枚举：`VALID_TYPES` 第 47 行、`VALID_STATUSES` 第 48 行、`CURATION_TERMINAL_STATUSES` 第 54 行、`VALID_ORIGINS` 第 55 行。边界 `MAX_EDGES_PER_MUTATION = 64`、`MAX_ATTRIBUTES_BYTES = 2048`。审计事件 `relationship_mutation`。两个端点必须解析在同一个 `(scope, scope_id)` 内；`_assert_endpoint_exists` 在第 286 行查询 `MemoryMetadataModel`；`_source_updated_map` 在第 805 行。`MemoryRelationshipModel.id` 默认 `str(uuid.uuid4())` —— 所以关系行**不是**字节确定性的，这约束了重建证明能做到什么程度。

### 只读图层与 Obsidian 导出 sink，随 #348 交付

- `graph/models.py` —— `Node`、`Edge`、`GraphView`、`NodeStatus`、`EdgeType`。**`Node.label` 就是 key**，`GraphView` 校验边的端点与节点 id 唯一性。
- `graph/providers/memory.py` —— `MemoryGraphProvider`。节点集来自 `MemoryService._parse_index()`；边来自 `MemoryRelationshipService.list_relationships(status="active", source_keys=keys)`，在 `wiki_lint.run_lint` **之后**读取。第 82-95 行已有 `lint_enabled: False` / `disabled_enrichments` 的 meta 先例，用来报告被关闭的增强。
- `graph/cache.py` —— `GraphViewCache`、`make_meta`，带 TTL 的单飞。
- `graph/sinks/` —— `base.py` 里的 `confine_under_export_root`；`obsidian.py`、`okf.py`、`graphml.py`。`constants.py` 第 308-324 行的 `MUSELOOP_GRAPH_EXPORT_ROOT`。
- `museloop_mcp_apps/src/graph/types.ts` 第 13 行镜像了边类型联合。本设计不新增边类型。

### OKF 导出与导入，随 #345 交付

`services/memory_archive/` —— `base.py`、`okf.py`、`__init__.py` 注册表。`_collect_topics` 在第 537-560 行通过 `get_wiki_path`（第 343 行）枚举主题，即只走原生路径。frontmatter 键顺序固定（`type`、`title`、`description`、`tags`、`timestamp`、`created`）；`_RESERVED_FILES = {index.md, manifest.md}`；`history/` 无 frontmatter。`_strip_leading_h1` 与 `_escape_structural_markers` 是可复用的先例。`okf.py:366` 在替换冲突策略下调用 `MemoryService.forget()`。`python-frontmatter>=1.1.0` 与 `pyyaml>=6.0` 已是直接依赖。

### 触及记忆 scope 的原生专属维护代码

四个模块假定原生布局，且被普通命令触达：

- `services/wiki_lint.py` —— `run_lint` 先加载元数据行，然后在第 1044-1056 行的循环里读正文，其中 `base_resolved` 的包含性检查（`str(resolved).startswith(str(base_resolved) + os.sep)`）对任何在 `MEMORY_BASE_DIR` 之外的 `file_path` 直接 `continue`。vault 行被静默跳过，于是对该 scope，所有 lint 检测器看到的是空语料。
- `services/wiki_healer.py` —— 第 502-511 行的矛盾消解通过 `get_wiki_path` 解析败方路径，若存在则 unlink，重写 `index.md`，然后调用 `_delete_row(db, loser_key_s, scope, scope_id)`（第 306 行）。对 vault 绑定的 scope，原生路径不存在，所以**不会 unlink 任何文件**，但元数据行**确实**被删除了 —— 因一次 LLM 的判断而静默地去索引了用户的 vault 笔记。
- `services/cleanup_service.py` —— 保留期清扫解析 `index.md`（第 145 行起），并在第 195 行通过 `_forget_sync` 调用 `forget()`。对一个**曾是**原生、现在被 vault 映射的 scope，陈旧的原生 `index.md` 仍列出旧 key，所以无人值守的 90 天保留策略会去索引由 vault 支撑的行。
- `services/memory_archive/okf.py` —— 对 vault 绑定的 scope 执行 `museloop memory export --scope project` 会遍历原生路径并静默产出一个**空包**。

### 基础目录、收敛、符号链接、机密、原子写入、审计

| 关注点 | 位置与行为 |
| --- | --- |
| 基础目录 | `constants.py:610` `MEMORY_BASE_DIR = MUSELOOP_HOME_DIR / "memory"`；`MUSELOOP_HOME_DIR` 在 import 时从环境变量取得，chmod `0o700` |
| 绝对路径策略 | `resolve_and_validate_path` —— expanduser、`realpath`、绝对路径守卫、`BLOCKED_SYSTEM_DIRECTORIES`、存在性策略 |
| 路径段策略 | `validate_path_component` —— 拒绝空、`.`、`..`、NUL、分隔符，以及**任何不匹配第 138 行 `_SAFE_PATH_COMPONENT_RE = \A[A-Za-z0-9._-]+\Z` 的东西** |
| 包含性 | `safe_join_under_base` —— 逐段校验后做 `realpath` 包含性检查 |
| 读取期遍历守卫 | `_metadata_recall` 第 2218 行对 realpath 不在 `wiki_resolved + os.sep` 之下的索引项跳过而非抛错。**vault 读取路径采纳的正是这种内联写法** |
| 符号链接检测 | `memory_reconciliation.py::_first_symlink_component` 第 205 行，`_under` 第 197 行 |
| secret 闸口 | `services/secret_gate.py` —— 十二条有次序的具名模式（`aws_access_key`、`aws_secret_access_key`、`pem_private_key`、`anthropic_api_key`、`openai_api_key`、`github_fine_grained_pat`、`github_pat`、`gitlab_pat`、`slack_token`、`jwt`、`bearer_token`、`secret_assignment`）；`scan_for_secrets` 返回模式**名**；`redact_secrets` 用于导出；`redact_secrets_with_acceptances` 用于 vault 读取收敛点（#644） |
| 原子写入与加锁 | `utils/atomic_file.py` —— `locked_atomic_write`、`locked_atomic_rewrite`、`_file_lock`、`LockTimeoutError`，尊重 umask 的模式，唯一临时文件加 `os.replace` |
| 审计 | `services/audit_log.py` —— 仅追加的每日 Markdown，`O_NOFOLLOW`/`O_CLOEXEC`，`fstat` 的 `0o600` 检查，每日上限，注入内容净化。`AUDIT_EVENT_WHITELIST` 是**封闭**的：未列入的事件被静默丢弃 |
| CodeQL 路径注入先例 | `services/workflow_spec_service.py:162-200` 记录：`str.startswith` 是**流敏感、函数局部**的屏障，所以一个检查过的路径无法跨越 `return` 存活；告警 166/167/168 正是这么来的。`_read_contained_spec_bytes`（第 198 行）就是修复形态：解析，**内联**重断言包含性，然后在同一函数里拥有 `isfile`/`open` 两个 sink。第 238-243 行补充：守卫必须是**单个正向**的 `startswith(base + os.sep)`，而不是复合的 `!= base and not startswith(...)`，后者「等于 base」的分支会无守卫地到达 sink |
| 对账先例 | `services/memory_reconciliation.py` —— `RepairAction`（含 `MALFORMED`、`CONFLICT`、`UNSAFE_PATH`）、冻结的 `RepairRecord`/`RepairReport` 带稳定计数、`discover_canonical_scope_dirs` 第 220 行、先 dry-run 再 apply |

### 配置

`~/.aws/museloop/settings.json` 是唯一文件。`settings_service.get_memory_settings()` 第 287 行叠加默认值、持久化的 `memory` 对象与 `MUSELOOP_MEMORY_*` 环境变量覆盖，并且执行 `result.update(saved)`，所以无法识别的嵌套键会原样穿过。`set_memory_setting()` 第 520 行有封闭的键白名单。`config_service.py` 暴露带 `MemoryConfig` 段的 `MUSELOOPConfig`、一个 `ENV_REGISTRY`，以及 `CLI flag > MUSELOOP_* env var > config file > built-in default` 的链条。`docs/configuration.md` 拥有记忆配置表面，由 U1 更新该节。`docs/settings.md` 只是一份三行的「本文档已迁移」存根，不是 vault 文档的落点；完整面向用户的 vault 文档由 U12 负责。

### 活在 Python 之外的枚举集合

`tui/src/catalog.rs` 每个 CLI 叶子一行，带 `COMMAND_COUNT: usize = 69`、长度即类型的 `DISPLAY_ORDER` 数组、封闭的 `CommandId` 枚举，以及穷尽匹配。`test/test_command_catalog_matches_click.py` 在**两个方向**上断言一致。

**`skills/museloop-memory/SKILL.md` 存在两份** —— `./skills/museloop-memory/SKILL.md` 与 `./src/museloop/skills/museloop-memory/SKILL.md` —— 由 `test/test_skill_packaging_parity.py` 用 `filecmp.cmp` 保持字节相同，由 `python scripts/sync_skills.py` 同步。它是**面向 agent 的记忆契约**，其 Forget 一节声明 `memory_forget` 会删除主题文件。

## 对 issue 的更正

**C-1 —— 「复用 SQLite 与 BM25，而不是每次查询都扫文件系统」描述的是一项变更，不是现状。** 并没有持久化的 BM25 索引；`_bm25_search()` 每次调用都会 glob 并新建 `BM25Okapi`，而 `_metadata_recall()` 会读每一个 `index.md` 再读它引用的每一个主题文件。要满足这个意图，需要新工作：候选来自 `memory_metadata`，并且只打开这些候选的文件。

**C-2 —— 「全 vault 读取 + 托管目录写入」这个备选与 AC2 冲突。** 全 vault 读取必须给不在任何映射目录里的笔记分配一个 scope，那意味着要么给一个默认 scope（静默暴露，AC2 禁止），要么不索引（那就是映射目录读取）。见 [adr-003-read-and-write-surface.md](adr-003-read-and-write-surface.md)。

**C-3 —— 「museloop 命名空间 frontmatter 里的类型化关系」不可能对称**，因为 museloop 永远不能写非托管笔记。museloop 在两条非托管笔记之间推导出的边没有规范归宿，只能保持派生。见 [adr-001-typed-relationship-representation.md](adr-001-typed-relationship-representation.md)。

**C-4（修订 2）—— 一条普通 Obsidian 笔记无法通过既有解析器变成一个 `Memory`。** `_parse_wiki_file` 要求 `## <ISO8601Z>` 标题，没有就返回 `None`，而两处回读点在第 2237 与 2470 行丢弃假值结果。任何复用该解析器处理 vault 笔记的设计都会静默返回空：笔记被发现了、被排序了，然后被丢掉。专用的 vault `Memory` 构造器是必须项，不是优化项。

## 接缝

现有代码提供了一个干净的插入点，而它不是 `MEMORY_BASE_DIR`。`_get_search_dirs()` 返回的是*项目容器目录*，而两条读取路径随后都假定 `<container>/wiki/<scope>[/<scope_id>]/<key>.md` 外加一个同级的 `index.md`。vault 完全没有这种结构。

接缝是一个在任何路径拼装之前被咨询的绑定解析器，加上一个所有 vault 读取都要经过的候选收敛点。

```
   memory_store / memory_recall / memory_forget    terminal_service.inject_memory_context
   (MCP, CLI, API)                                              |
              |                                                 v
              v                                    get_curated_memory_context
   +------------------------------+                   |                |
   |        MemoryService         |                   | success        | fallback
   |  store() recall() forget()   |<--- curator ------+                v
   +---------------+--------------+     recall,               get_memory_context_
                   |                    gated at the          for_terminal
                   v                    chokepoint                    |
   +------------------------------+                                   |
   |  vault/binding.py            |  resolves through project_aliases |
   |  resolve(scope, scope_id)    |<----------------------------------+
   |   -> NativeBinding           |
   |   -> VaultBinding(vault_id,  |
   |        root, mapping,        |
   |        index, inject,        |
   |        writable)             |
   +-------+--------------+-------+
   native  |              |  vault
           v              v
  <MEMORY_BASE_DIR>   +-------------------------------------------+
  /.../wiki/          |  vault/reader.py  --  THE CHOKEPOINT      |
  (unchanged)         |  resolve_candidates(binding, ...,         |
                      |      require_injectable: bool)            |
                      |  load_candidate(row) -> Memory            |
                      |  owns every taint-reachable open/isfile,  |
                      |  re-asserts startswith(root + os.sep)     |
                      |  INLINE beside each sink                  |
                      +-------------------+-----------------------+
                                          ^
                                          | populates
              +---------------------------+-----------------------+
              |  vault/reconcile.py  --  the ONLY vault walker    |
              |  scan -> parse -> identity -> links -> upsert     |
              +---------------------------+-----------------------+
                                          v
          memory_metadata(source_kind='vault') . vault_note .
          vault_finding . vault_note_alias .
          memory_relationships(origin='vault')     all derived, all rebuildable
```

由此得出三条不变量，三条都可测：

- **只有 `vault/reconcile.py` 调用的 `vault/scan.py` 会枚举 vault 目录。** 一个测试断言 `reader.py`、`writer.py` 或 `binding.py` 中不出现 `rglob`、`glob`、`iterdir`、`walk` 或 `scandir`。
- **每次 vault 读取都经过 `reader.py`。** 一个测试断言 `services/vault/` 之外没有任何模块会为 vault 支撑的行打开由 `memory_metadata.file_path` 派生的路径。
- **`ScopeBinding` 每次公开调用解析一次并向下传递**，所以调用中途的配置变更无法把一次存储劈成两个后端。

## 模块边界

新包 `src/museloop/services/vault/`。低层不导入高层。

| 模块 | 拥有 | 永不 |
| --- | --- | --- |
| `config.py` | `VaultConfig`、`VaultSpec`、`FolderMapping`；加载期校验；`root` 经 `resolve_and_validate_path`；映射重叠、scope 白名单、inject 需先 index 的规则 | 读笔记、碰 SQLite、**把调用方将要打开的路径交给它** |
| `findings.py` | 封闭的发现码词表、`VaultFinding`，以及作为数据的支持边界表 | 任何 I/O |
| `identity.py` | `museloop_key` 提取、映射相对的路径派生回退（带稳定摘要）、`note_uid` 推导、碰撞检测 | 文件系统、SQLite |
| `parser.py` | 有界的 frontmatter 与正文解析；`museloop:` 按导入的分类枚举校验；用户键保留区 | 文件系统、SQLite |
| `links.py` | wikilink 提取与解析为 `resolved`/`ambiguous`/`dangling`/`excluded`/`unsupported` | 文件系统、SQLite |
| `scan.py` | vault 遍历器：有序遍历、排除、符号链接与硬链接拒绝、上限、稳定性检查、哈希。**拥有自己的 `open()` sink，防线内联** | SQLite、任何写入 |
| `binding.py` | `ScopeBinding` 解析，别名感知；原生与 vault 的唯一权威 | 文件系统遍历 |
| `reader.py` | **候选收敛点。** `resolve_candidates()`、`load_candidate()`、vault `Memory` 构造器、正文预算。**拥有每一个受污染可达的读取 sink，防线内联，返回字节或 `Memory`，绝不返回路径** | 目录枚举 |
| `reconcile.py` | 计划与应用；重命名吸收；全量重建路径；报告；审计发射 | 写入 vault |
| `writer.py` | 托管目录写入：`safe_join_under_base` 拼装、frontmatter 合并、secret 闸口、原子发布、冲突检测、写后刷新。**拥有每一个写入 sink，防线内联** | 写到 `managed_folder` 之外 |
| `status.py` | 只读状态投影：计数、新鲜度、发现、injectable 映射与孤儿映射告警 | 任何写入 |
| `migrate.py` | dry-run 优先的迁移；可表示的元数据映射；有损报告 | 在没有显式第二个开关的情况下删除原生源 |

**F16 规则，只说一次，却在三个模块里适用。** `config.py` 做校验，`binding.py` 携带配置，但两者都不把一个路径交给会打开它的调用方。`scan.py`、`reader.py`、`writer.py` 各自拥有自己的文件系统 sink，在 sink 之前**内联**立即重断言 `real_path.startswith(root + os.sep)`，使用**单个正向**形式而非复合的 `!= root and not startswith(...)`，并且在跨模块边界时传**裸 `str`** 而不是 `Path`，与 `_read_contained_spec_bytes` 一致。这不是风格问题：`startswith` 是流敏感、函数局部的 CodeQL 屏障，而 `Path(...)` 包裹的值在 sink 处不被识别，这正是 `workflow_spec_service.py` 里告警 166/167/168 的成因。若不遵守这条规则，这里提议的模块切分将复现完全相同的形态。

包外会改动的模块：`memory_service.py`、`graph/providers/memory.py`、`wiki_lint.py`、`wiki_healer.py`、`cleanup_service.py`、`memory_archive/okf.py`、`clients/database.py`、`memory_relationship_service.py`、`memory_reconciliation.py`、`settings_service.py`、`config_service.py`、`cli/commands/memory.py`、`mcp_server/server.py`、`api/main.py`、`tui/src/catalog.rs`，以及两份 `skills/museloop-memory/SKILL.md`。

## 派生状态

四张新表、一个加宽约束和一个新列，全部沿用既有的幂等迁移惯用法，由 `init_db()` 调用。

**`vault_note`** —— 每条被索引或被隔离的笔记一行。

| 列 | 说明 |
| --- | --- |
| `note_uid` TEXT PK | 派生摘要，不是 uuid4 |
| `vault_id` TEXT NOT NULL | 第一版即存在，尽管只允许一个 vault |
| `scope`、`scope_id` TEXT | 与 `memory_metadata` 相同的可空约定 |
| `museloop_key` TEXT NOT NULL | 规范的 museloop key |
| `vault_relpath` TEXT NOT NULL | 相对于 vault 根的 POSIX 路径 |
| `managed` BOOLEAN NOT NULL | 是否在 `managed_folder` 内 |
| `content_sha256`、`frontmatter_sha256` TEXT | 变更检测与重建确定性 |
| `size_bytes` INTEGER、`mtime_ns` INTEGER | 便宜的变更判据 |
| `status` TEXT NOT NULL | `indexed`、`quarantined`、`excluded`、`unsupported` |
| `last_reconciled_at` DATETIME | 该轮次唯一捕获的时间戳 |
| 唯一约束 | `(vault_id, scope, scope_id, museloop_key)` 与 `(vault_id, vault_relpath)` |

**`vault_exclusion`** —— 每个 `(vault_id, scope, scope_id, museloop_key)` 一条持久化的用户遗忘墓碑。`last_known_relpath` 与 `content_sha256` 仅作诊断。对账在解析完实时扫描之后应用这个以身份为键的权威，因此重建、畸形 frontmatter、隔离与路径复用都无法抹掉或误用一个被遗忘的作者身份。既有的 `vault_note.status = 'excluded'` 行会被幂等回填。

**`vault_finding`** —— `id`、`vault_id`、`vault_relpath`、`code`、`severity`（`info`/`warn`/`error`）、有界且不含内容的 `detail`、`reconcile_run_id`、`created_at`。

**`vault_note_alias`** —— `vault_id`、`former_relpath`（与 `vault_id` 组成主键）、`museloop_key`、`scope`、`scope_id`、`content_sha256`、`created_at`。仿照 `ProjectAliasModel`。

### source_kind 列与加宽的唯一约束

裁定 R2 把 `uq_memory_key_scope` 加宽为 `(key, scope, scope_id, source_kind)`，好让原生行与 vault 行可以共用一个 key。有两件事必须做对，其中第二件裁定里没说，而它否则会是一次静默回归：

1. **`source_kind` 是 `TEXT NOT NULL DEFAULT 'native'`，不是可空。** SQLite 在 UNIQUE 索引内把 `NULL != NULL` 视为成立，所以可空的判别列会让加宽后的约束**对每一条原生行都失效** —— 原生重复 key 变得可插入，一条自 Phase 2 起就成立的不变量会静默消失。这正是 `RELATIONSHIP_SCOPE_ID_SENTINEL`（`database.py:139`）被引入所要避免的危险，而 `access_count` 的 `nullable=False, default=0, server_default="0"` 就是「新增此类列而不做回填」的先例。第 1 版的「NULL 或缺失即表示原生」是错的，此处更正。
2. **在 SQLite 中加宽 UNIQUE 约束就是表重建。** 没有 `ALTER ... ADD CONSTRAINT`。迁移在一个事务内创建带最终 schema 的 `memory_metadata_new`、`INSERT INTO ... SELECT ..., 'native'`、删除旧表、改名、重建索引。这是整个计划里侵入性最强的变更，它作用在一张**没有漂移防线**的表上，也正是 U2 单独交付、不夹带其他内容的原因。
3. **`ck_related_keys_length` 在重建后的表中被省略**（裁定 R12）。`database.py` 自己的注释写明 CHECK 只对**新建**数据库生效，既有数据库依赖 `_parse_related_keys` 的解析侧上限。因此省略它使重建后的表行为与被替换的表完全一致，U2 只改唯一性，别的一概不动 —— 这正是约束加宽迁移该做的事。两个备选被否决：用 `substr` 截断超长值（在一次唯一性迁移中静默摧毁数据，是它唯一绝不能做的事），以及预扫描后拒绝（仍然阻塞启动）。
4. **幂等判据是列清单比对，不是名字检查**（N5）。SQLite 中具名的表级 `UNIQUE` 会产生一个 `origin='u'` 的 `sqlite_autoindex_<table>_1` 索引，**约束名 `uq_memory_key_scope` 被丢弃** —— 它不会进入 `PRAGMA index_list`。因此基于名字的判据永远匹配不上，迁移会**永远**在每次 `init_db()` 时重建一张共享表。判据必须改为枚举 `PRAGMA index_list(memory_metadata)`，保留 `origin='u'` 的行，并把每行的 `PRAGMA index_info` 列清单与 `('key', 'scope', 'scope_id', 'source_kind')` 比对。存在且匹配即表示已迁移。
5. **索引重建的顺序必须写明**（N6）。三个二级索引是 `idx_memory_scope`、`idx_memory_updated`、`idx_memory_type`，由**单独的**幂等 `_migrate_memory_indexes()` 在 `database.py:386`、`:389`、`:392` 用 `CREATE INDEX IF NOT EXISTS` 创建。重建是否必须自己重建它们，取决于它在 `init_db()` 中的位置：若重建在 `_migrate_memory_indexes()` **之前**运行，该函数会重建它们，重建本身无需重建；若在**之后**，重建必须自己重建全部三个，否则它们会静默丢失直到下次进程启动。U2 必须显式钉住顺序，并断言迁移后三个索引在全新库与既有库上都存在。

**每一条按 key 加 scope 过滤 `memory_metadata` 的查询都必须补上 `source_kind` 谓词**，否则 `.first()` 会命中两行中的任意一行。按路径与行号枚举，一个都不漏：

| 位点 | 它在做什么 |
| --- | --- |
| `memory_service.py:341`（`_upsert_metadata`） | 插入或更新之前的存在性探测 |
| `memory_service.py:395`（`_delete_metadata`） | 行删除 |
| `memory_service.py:1271`（`compact`） | scope 过滤。**不是 1275** —— 那行只是可选的 `key ==` 子句，所以第 2 版的一次误引会让真正的谓词漏改 |
| `memory_service.py:1480`（`_related_keys_lookup`） | `key.in_(...)` 的相关查询 |
| `memory_service.py:2089`（`_enrich_access_counts`） | `key.in_(...)` 的使用量增益 |
| `memory_service.py:2126`（`_increment_access_count`） | 逐 key 访问计数递增 |
| `memory_reconciliation.py:948`（`_repair_metadata`） | 原生修复 upsert |
| `memory_relationship_service.py:286`（`_assert_endpoint_exists`） | 端点存在性检查 |
| `memory_relationship_service.py:805`（`_source_updated_map`） | `key.in_(...)` 陈旧度基准 |
| `wiki_healer.py:270` | heal 读取 |
| `wiki_healer.py:317` | heal 读取 |
| `wiki_healer.py:453` | `key == k` heal 读取 |
| `wiki_healer.py:681` | heal 读取 |
| `memory_service.py:1388`（`_candidate_keys_for_topic`） | **N3。** 只有 scope 与 scope_id，没有 `source_kind`，`.limit(200)`。供 `find_related` 与 LLM 编译器的候选集使用，于是一条**原生**记忆的编译可以把 **vault** key 当作相关候选并写进原生行的 `related_keys` —— 反之亦然。这种污染随后流向 `_expand_related` 在 `:1691-1693` 的遗留回退路径 |
| `promotion_service.py:136`（`plan`） | **N1 [高]。** 只按 `scope=='agent'`、`scope_id`、`memory_type.in_(PROMOTABLE_TYPES)` 与 `access_count >= min` 过滤。直接从行里拿 `file_path`；`_lesson_text` 随后执行 `wiki_path.read_text()`，**完全没有收敛**；分节解析器是 `if line.startswith("## ")`，所以**任意** h2 都能匹配，一条普通 Obsidian 笔记会干净地解析成功，而不是在缺失 `## <ISO8601Z>` 标题时安全失败。目的地是 `apply_deltas` 写进某个 profile 的 learned-patterns 节 —— 一个**磁盘上的持久 system prompt** |
| `memory_reconciliation.py:608`（`_load_rows`） | `db.query(MemoryMetadataModel).all()` —— **完全没有过滤**，供 `museloop memory repair` 使用 |
| `wiki_lint.py:1002-1004` | 供每个检测器使用的元数据行加载 |

**十六个位点，算上 `wiki_lint` 是十七个。** 第 2 版说十三个，还误引了一行；由于 U2 的规格要求机械地逐一走过这份清单，一个错误的行号就是一个漏掉的谓词。

凡正确行为是「这段原生专属代码根本不该看见 vault 行」的地方 —— `memory_reconciliation`（两处）、`wiki_healer` 的全部四处、`wiki_lint` 的行加载，以及 `promotion_service` —— 谓词是 `source_kind = 'native'`。**R15 把十七个谓词全部划给 U2**，包括那些与后续 U5 维护工作重叠的。凡调用方是绑定感知的地方，谓词是绑定的 kind。`_candidate_keys_for_topic` 是唯一两者都不是的位点：它必须过滤到与它正在计算候选的主题**同一个**后端，因为它的用途是语料内相关性。

**`promotion_service` 在意图上就是原生专属** —— 学到的教训是 museloop 写的，不是用户写的 —— 所以 `source_kind = 'native'` 是正确修复而非临时守卫。若将来确实需要由 vault 支撑的 agent 教训，它们必须像其他所有 vault 读取那样，经 `resolve_candidates(require_injectable=True)` 到达，而那是一次刻意的未来决定，不是一条缺失的谓词顺手赋予的。

**要同步的 `memory_metadata` 镜像：** 模型、一个新的迁移函数，以及 `docs/memory.md`。已核实该表没有 `_REQUIRED_*_COLUMNS` 相等性守卫，所以漏掉一个镜像不会有任何东西大声失败 —— 这正是上面那份清单必须是穷尽的而非示意性的原因。

`memory_relationships` 不加列，只增加一个**来源值** `vault` —— 加到 `VALID_ORIGINS`（`memory_relationship_service.py:55`）、枚举注释（`database.py:169`）与 `docs/memory.md:301`，而**不**加到 `_backfill_legacy_related_keys`，因为它的源文本被 `test/clients/test_memory_relationships_migration.py:119` 的漂移防线哈希。不新增 `EdgeType`，所以 `museloop_mcp_apps/src/graph/types.ts` 不动。

## 候选收敛点

第 1 版把 vault 读取散布在主召回分支、BM25 回读、相关扩展辅助函数与图提供者里。三条独立的绕过闸口发现（F1、F8、F12）都是同一个结构问题的实例：有多条路径把 key 变成 vault 字节，而只有一条带了闸口。

第 2 版把它们收拢成 `reader.py` 里的一个函数：

```
resolve_candidates(
    binding,                     # VaultBinding, already alias-resolved
    *, keys=None, scope, scope_id,
    require_injectable: bool,    # derived, no default
) -> list[VaultCandidate]
```

规则：

1. 查询永远是 `memory_metadata` 与 `vault_note` 的连接，按 `source_kind = 'vault'`、绑定的 `(scope, scope_id)`，以及 `vault_note.status = 'indexed'` 过滤。被隔离、被排除与不支持的笔记按构造就不可能成为候选。
2. `require_injectable` 是**从调用方上下文推导出来的，永不可选**：对确定性注入构造器为 `True`，对终止上下文解析到注入 curator 的召回为 `True`，对普通召回为 `False`。它没有默认值，所以调用点无法省略它。
3. `load_candidate(candidate)` 内联重断言 `real_path.startswith(root + os.sep)`，打开文件，返回一个构造好的 `Memory` —— 绝不返回路径。
4. **不变量靠静态断言强制，而不是靠一份清单。** 第 2 版枚举了五个消费者 —— `_metadata_recall` 的 vault 分支、`_bm25_search` 的 vault 分支、`_bm25_relevance` 的 vault 语料、召回与注入中的相关记忆扩展，以及图提供者的节点集。那个枚举是这项主张里最薄弱的部分：它的可靠性只等于其背后那次扫查，而第 2 版评审找到了扫查漏掉的第六、第七条读取路径（`promotion_service`、`_candidate_keys_for_topic`）。因此清单被保留为**仅供参照的非规范性材料** —— 今天存在的那些消费者 —— 而强制机制移到一条静态断言上：

   > 除 `reader.py` 之外，任何模块都不得对来自 `memory_metadata.file_path` 的值调用 `open` 或 `read_text`。

   它与 `test_no_enumeration_outside_scan.py` 中既有的「无 `rglob`/`glob`/`iterdir`/`walk`/`scandir`」不变量并列。这才是「可证明而非断言」真正可证明的形态：未来的作者新增一条读取路径会撞上这条断言，而不是悄悄加入一份过时的清单。

这使 ADR-005 的闸口是全量的而非断言的，也正是 F8 被加上闸口而非被宣布不在范围的原因。N1 与 N3 是「静态形态是必要的」这一点的证据：两者都是既有的读取路径，重读那份枚举一个都抓不到。

## 读取路径

原生绑定的 scope 与今天字节相同。对 vault 绑定的 scope：

1. `recall()` 对涉及的每个 scope 解析一次 `ScopeBinding`。
2. **候选来自 SQLite、经收敛点取得**，绝不来自文件系统。
3. **每个候选在其 sink 处再收敛一次。** `reader.load_candidate` 计算 `os.path.realpath`，并在 `open()` 之前立即施加单个正向的 `startswith(vault_root_real + os.sep)` 守卫 —— 这是 `_metadata_recall:2218` 的形态，不是 `safe_join_under_base`。失败的行走跳过、记录一条 `warn` 发现，召回继续。`safe_join_under_base` 对读取路径是**错的**：`_SAFE_PATH_COMPONENT_RE` 是 `\A[A-Za-z0-9._-]+\Z`，它会拒绝名为 `museloop Design` 的目录、名为 `Don't Panic.md` 的笔记，以及任何非 ASCII 内容，所以用它会在任何真实 vault 上于配置加载阶段就失败。它在写入路径上仍然正确，因为那里每一段要么是配置校验过的 `managed_folder` 组件，要么是 `[a-z0-9-]` 的 key。
4. **vault `Memory` 构造器取代 `_parse_wiki_file` 在 vault 分支上的角色。** 这就是 C-4。映射关系：

   | `Memory` 字段 | vault 来源 |
   | --- | --- |
   | `id` | 派生的 `note_uid` 摘要 |
   | `key` | `museloop_key` |
   | `memory_type` | 有 `museloop.type` 则用之，否则 `reference` |
   | `scope`、`scope_id` | 映射的，永不从笔记解析 |
   | `file_path` | 绝对路径，仅内部使用，绝不由 API 返回 |
   | `tags` | frontmatter 的 `tags` 经 `normalize_memory_tags` |
   | `created_at` | `museloop.created`，否则 frontmatter 的 `created`，否则笔记的 mtime —— 永不 `now()` |
   | `updated_at` | 笔记的 mtime |
   | `content` | frontmatter 之后的正文，剥掉前导 H1（OKF 的 `_strip_leading_h1` 先例），**按下面的正文预算截顶** |
   | `access_count` | 来自元数据行，不变 |
   | `source_kind`、`source_path`、`indexed_at`、`index_freshness`、`content_truncated` | 新字段 |

   不要求也不期待有任何 `## <ISO8601Z>` 标题。构造器接入**两处**回读点 —— `_metadata_recall` 的 vault 分支与 `_bm25_search` 的 vault 分支 —— 所以任何一处都不会带着 `None` 撞上第 2237 与 2470 行的 `if memory:` 丢弃。
5. **正文预算（F15）。** `memory.vault.max_recall_body_chars`，默认 4096。更长的正文在字符边界处截断并带尾标记，`content_truncated=True`。`token_estimate` 按 `len(content) // 4` 填充，与 `store()` 的约定一致。没有这一条，`max_note_bytes` 的 262144 乘以 `limit` 10 就是大约 2.5 MB 返回给 agent；而第 2863 行的注入渲染器格式化 `- [scope] key: content`，在第 2870 行一旦超上限就 `break`，于是一条大笔记会静默截断整个 scope 的块。上限施加在构造器里，渲染器因此永远看不到超长行，原生 `break` 语义保持不变。
6. **新鲜度是比较出来的，不是假定的。** 笔记的 `(size_bytes, mtime_ns)` 会被 stat 检查；不匹配就打上 `index_freshness = "stale"` 并递增一个由 `status` 呈现的计数器。没有隐式对账 —— 第一版没有 watcher。
7. **相关记忆扩展是加上闸口，而非丢弃（F8）。** `_load_related_memory`（第 1492 行）是原生专属的：它通过 `get_wiki_path` 拼原生路径，并在第 1528 行对原生 scope 目录再收敛一次，所以对 vault scope 它永远返回 `None` —— 静默地，且与 issue 的 Query Behavior 第 2 条相矛盾，后者把相关记忆扩展列为保留契约的一部分。修复方案是把 vault 的相关扩展路由到 `resolve_candidates(keys=[...])`。由于收敛点施加与主路径相同的 `status='indexed'` 与 `require_injectable` 谓词，第 2854 行注入侧的分发 —— 它按 key 加载，否则会完全绕过闸口 —— 被同一处改动关掉，而不需要第二处补丁。
8. **`_apply_sort_and_increment` 确实会变（F6）。** 第 1 版声称它不变，同时又把 `_bm25_relevance` 的语料发现参数化了。这两者不可能同时为真：`_apply_sort_and_increment`（第 1952 行）是 `_bm25_relevance` 的**唯一**调用方，在第 1997 行。因此它新增一个尾部关键字参数承载已解析的源，带默认值以让第 1879、1900、1915、1941 行的四个调用点无需改动即保持有效，并把它转发下去。`memory_scoring` 里的**排序数学**不动；这才是更窄也更准确的说法。
9. **BM25 的 vault 分支对每个文件只读一次（T2-minor）。** 原生分支读两次 —— 第 2422 行偷看 `memory_type` 头，第 2444 行读正文。vault 分支从元数据行取 `memory_type`，所以每个候选只读一次。
10. **IDF 正确性得到保持。** vault 语料提供者给出整个被索引的 scope，而不只是命中项，因为当每个候选都含查询词时，只给候选的语料会把 IDF 压塌 —— 这正是 `_bm25_relevance` 的 docstring 已经点出的性质。
11. `Memory`、`MemorySummary`、`MemoryDetail` 与 MCP 的 `memory_recall` 映射新增 `source_kind`、`source_path`、`indexed_at`、`index_freshness` 与 `content_truncated`。`file_path` 仍被排除在 API 摘要之外，所以离开进程的是 vault 相对路径。

**诚实说明什么保持字节相同（F7）。** 第 1 版说 `_get_search_dirs` 被「取代」，那不是应该发生的事。`_get_search_dirs` **原样保留**；在它旁边新增 `_resolve_sources()`，返回原生容器目录（通过调用 `_get_search_dirs`）加上 vault 候选提供者。既有方法上每个新参数都是**带原生保持默认值的尾部关键字参数**，不使用它的调用保持现有形态，而不是显式传 `None`。这才是让既有召回测试无需改动即通过的原因，那比改过断言更有说服力。在改动任何靠近注入的签名之前，先 grep 有没有代码**替换**该函数而不是调用它：这套测试里有一个模块级 monkeypatch 先例，把双参数 lambda 赋给 `terminal_service.inject_memory_context`。

## 写入路径

对 vault 绑定的 scope，`memory_store`：

1. 解析 `ScopeBinding`。若映射不是 `writable`，**失败**并具名该映射 —— 绝不回退到原生 wiki，那正是 issue 禁止的双副本结果。
2. 原样、按序执行既有检查：启用、scope 与类型校验、`scope_write_allowed(caller_scope, scope)`、scope-id 解析、`_sanitize_key`。
3. 运行 secret 闸口。`mappings[].secret_gate` 默认 `reject`。日志只带模式**名**。
4. 把目标拼成 `safe_join_under_base(vault_root, *managed_folder_segments, f"{key}.md")`。这是 `safe_join_under_base` 唯一正确的地方：`managed_folder` 的各段按它的字符集做过配置校验，而 key 已经是 `[a-z0-9-]`。
5. 加锁并通过 `locked_atomic_rewrite` 发布，其锁文件位于 museloop 自己的位置 —— 用户 vault 里不会留下 `.lock` 或 `.tmp` 残渣让 Obsidian 显示、让云同步复制。
6. **frontmatter 合并，而非覆盖。** 除 `museloop` 之外的每个顶层键都从原 frontmatter 的**文本区域**逐字重新发射，而不是经 YAML 往返，从而保住注释、键顺序与插件内联字段。正文内容按 `store()` 已在用的 `## <ISO8601Z>` 分节形式追加，保持只追加的顺序规则与 `_occurred_at_would_clamp`。
7. **冲突可见地失败。** 笔记的 `content_sha256` 在锁内与 `vault_note` 行比对。不匹配则拒绝，并给出具名路径与 `museloop memory vault reconcile` 的独立错误。永不靠覆盖解决。
8. 同一次调用里刷新那一条笔记的派生状态 —— `vault_note`、`memory_metadata`，以及其 `origin="vault"` 边的 `replace_set`。持久写入之后的刷新失败抛出既有的 `MemoryPartialWriteError` 形态，这样 `museloop memory repair` 与 MCP 的 `partial_write` 响应继续可用。
9. 发射 `memory_stored`；vault 特有的信息以不含内容的字段承载。

### forget() 只去索引，并且如实说明

由裁定 R3 定案。对 vault 绑定的 scope，`forget()` **不删除 vault 文件**。它把身份记入 `vault_exclusion`，删除 `memory_metadata` 行，把该权威反映为 `vault_note.status = 'excluded'`，清除该笔记的 `origin="vault"` 边，并报告人类可在 Obsidian 中删除的路径。那条独立的、以身份为键的行才是持久意图；`vault_note.status` 仍是可重建的投影状态。路径只是诊断，从不是权威：同一路径上的新 key 不继承墓碑，而被遗忘的 key 若日后出现在另一路径上仍保持被排除。

第 1 版声称 `forget()`「保持其含义」，这在要紧的地方是错的（F11）：它在七个调用点之间返回 `bool`（第 2658 行），所以没有通道告诉调用方发生了什么，而 `mcp_server/server.py:2047-2076` 在 docstring 写着「Deletes the wiki topic file」的情况下返回 `{"deleted": true}` —— 于是 agent 会被告知一个文件被删了，而它并没有。

因此契约做最小改动：

- `forget()` 返回冻结的 `ForgetResult`，其 `__bool__` 返回原先的布尔值，所以现有七个调用点 —— `cli/commands/memory.py:215` 与 `:256`、`api/main.py:6849` 与 `:6904`、`mcp_server/server.py:2066`、`cleanup_service.py:195`、`memory_archive/okf.py:366` —— 无需改动即行为一致。
- 它新增 `action`（`"deleted"` | `"deindexed"` | `"absent"`）、`source_kind`，以及 `path`（对 vault 笔记为 vault 相对路径）。
- MCP 的 `memory_forget` 保留 `deleted` 以兼容，新增 `action` 与 `path` 作为权威信息，并且**它的 docstring 不再声称文件被删除**。
- **两份 `skills/museloop-memory/SKILL.md`** 的 Forget 一节都要改，通过 `python scripts/sync_skills.py` 编辑，以保证 `test/test_skill_packaging_parity.py` 的 `filecmp.cmp` 仍是绿的。这份文件是面向 agent 的契约；让它继续写着主题文件被移除，会让每个 agent 的心智模型都是错的。

## 注入路径

这一节正是第 1 版搞错的地方，共三处。更正即裁定 R1。

**第 1 版断言的是：** 在 `get_memory_context_for_terminal` 内部过滤就使注入闸口成为全量。

**代码实际怎么走。** `terminal_service.inject_memory_context`（第 118 行）调用 `get_curated_memory_context`（第 135 行）并前置其结果。该函数的**成功**路径 —— 会话中存在 `memory_manager` curator 终端且空闲时 —— 把任务描述派发给 curator，并逐字返回 curator 自己的 `<museloop-memory>` 块（第 2972 行）。它**只在回退路径**（第 2976 行）才到达 `get_memory_context_for_terminal`。所以放在构造器里的闸口，在每一次成功的编排式注入中都被绕过。

**修复：给 curator 的召回输入加闸。** curator 在产出注入块时，只能召回 `inject:true` 的笔记。于是无论它如何改写，它输出的一切按构造就是可注入的。

机制，复用既有的判别方式：

1. `get_curated_memory_context` 已经用 `_find_context_manager_terminal(session_name)` 定位 curator；curator 终端由其 `agent_profile` 识别。
2. 解析出的终止上下文是该 curator 的召回，会把 `require_injectable=True` 传进 `resolve_candidates`。由于该标志没有默认值，而收敛点是到达 vault 字节的唯一通路，curator 在物理上无法召回一条不可注入的 vault 笔记。
3. **curator 无法识别时失败闭合。** 若 curator 终端无法解析到 profile，注入路径就不派发给它，而是回退到确定性的（带闸）构造器。
4. 确定性构造器保留自己的过滤，包括第 2854 行的相关扩展，现在经收敛点实现。

**为什么不事后过滤 curator 返回的块。** 明确否决：curator 是一个会改写与合成的 LLM。基于 key 或路径对生成文本做过滤，无法抓住用模型自己的话复述的机密内容，所以它看起来是一项控制，实际什么也没有。给输入加闸是唯一能让保证成为结构性的位置。

**前向风险，不在当前基线上。** 别处设计的「冻结记忆」注入分支为了确定性刻意绕过 `MemoryService`。任何此类分支都必须以 `require_injectable=True` 走同一个收敛点，且不得跳过 `_is_memory_enabled()` —— `get_curated_memory_context` 的第一行。记在这里，好让那条分支的下一位作者继承此约束。

## 对账、状态与重建

三个显式操作。没有 watcher；唯一的隐式刷新是存储刚写入的那一条笔记。

**`reconcile`** —— 默认 dry-run，`--apply` 才写，与 `museloop memory repair` 一致。

1. 捕获一个 `reconcile_run_id` 与一个 `run_started_at`。该轮次写入的每个时间戳都取这个值，或取自文件。
2. `scan.py` 按相对路径排序遍历每个映射的目录，施加排除、拒绝符号链接组件与硬链接、执行 `max_note_bytes` 与 `max_notes`、运行两次 stat 的稳定性检查。
3. `parser.py` 与 `identity.py` 推导 `museloop_key`、`note_uid` 与 `museloop:` 块。碰撞使**两条**笔记都被隔离。
4. **secret 闸口在这里运行，在索引时**（裁定 R5）。`scan_for_secrets` 施加到笔记正文。按映射的 `secret_gate` 设置：`reject`（默认）隔离该笔记并给出 `secret_detected` 发现，只带匹配的**模式名**，永不带匹配到的字节；`warn` 索引该笔记并记录同样的发现而不隔离。这推翻了我第 2 版「读取完全不加闸」的建议。索引时是正确的落点，因为闸口是内容的纯函数：每次读取零成本，只在内容哈希变化时重跑，并且在 `rebuild` 下保持确定性。我原先的反对意见 —— 给读取加闸是隐形的数据丢失 —— 由「发现在 `status` 中被报告」来回答，而不是靠把笔记暴露在外。
5. `links.py` 只在 scope 内解析 wikilink。
6. 与 `vault_note` 做差异比对：未变、新建、更新、重命名、删除、被隔离、被排除、不稳定跳过。
7. 应用：upsert `vault_note` 与 `memory_metadata`（`source_kind='vault'`），插入 `vault_finding` 行，按源笔记 `replace_set` 其 `origin="vault"` 边，并删除已消失笔记的行。**U5 还会在笔记离开 `indexed` 时收回其投影**：删除它的 vault `memory_metadata` 行并清除其 `origin="vault"` 边；反向转变会恢复两者。
8. 发射 `vault_reconcile_completed`、`vault_note_quarantined` 与 `vault_secret_quarantined`，它们**必须**被加入 `NOWAIT_AUDIT_EVENTS` —— 白名单是封闭的，未列入的事件会被静默丢弃，那会让一条「审计不含内容」的断言空洞地通过。
9. 返回冻结的报告，计数稳定，形态仿照 `memory_reconciliation.RepairReport`，带一个 `has_unresolved` 属性。

**`status`** —— 纯读。按映射给出：按状态计数的笔记数、按发现码计数的发现数、最旧与最新的 `last_reconciled_at`、stat 已不再匹配所记录哈希输入的行数、一条具名列出每个 `inject: true` 映射的显式告警、对任何 `scope_id` 解析不到已知项目 id 或别名的映射给出**孤儿映射**告警，以及对一个被映射的 `project` scope_id 是由 cwd 哈希而非钉住值或 git 推导而来时给出告警。

**`rebuild`** —— AC9 的证明。删除 `vault_note`、`vault_finding`、`vault_note_alias`、`memory_metadata WHERE source_kind = 'vault'` 与 `memory_relationships WHERE origin = 'vault'`，然后一次完整的 `reconcile --apply`。删除按 `source_kind` 与 `origin` 划定范围，所以原生行与其他生产者的边不会被碰到。重建还会重置 vault 行的 `access_count` 与 `last_accessed_at` —— 这是正确的，它们是派生值 —— 命令的帮助文本里写明了这一点。

确定性条件在 [adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)；证明（包括哪些列做字节相等比对、哪些做结构化比对）在 [test-strategy.md](test-strategy.md)。

## 各现有组件的接入点

| 现有组件 | 变更 |
| --- | --- |
| `memory_service.store()` | 在 `_sanitize_key` 之后按 `ScopeBinding` 分支；vault 分支委托给 `writer.py`。原生分支**字节相同** |
| `memory_service.recall()` | `_get_search_dirs()` **原样保留**；在它旁边新增 `_resolve_sources()` |
| `memory_service._metadata_recall()` | vault 分支遍历收敛点候选并使用 vault `Memory` 构造器。vault scope 不写 `index.md` |
| `memory_service._bm25_search()` | vault 分支从收敛点取得语料，并每个文件只读一次 |
| `memory_service._apply_sort_and_increment()` | **确实会变** —— 新增一个尾部关键字参数承载已解析的源，并转发给 `_bm25_relevance`，它是后者唯一的调用方（第 1997 行） |
| `memory_service._load_related_memory()` | vault 分支经收敛点路由；原生分支不变 |
| `memory_service.forget()` | vault 分支去索引；返回带 `__bool__` 的 `ForgetResult` |
| `memory_service.get_memory_context_for_terminal()` | 注入过滤经收敛点并传 `require_injectable=True`，包括第 2854 行的相关扩展 |
| `memory_service.get_curated_memory_context()` | **会变。** curator 识别必须可解析，否则该路径回退；curator 自己的召回在收敛点处加闸。它首行的 `_is_memory_enabled()` 不得被绕过 |
| `memory_service.export_memories()` | 对 vault 绑定的 scope **拒绝**并给出清晰错误。`okf.py` 的 `_collect_topics`（第 537-560 行）遍历 `get_wiki_path` 原生路径，所以今天它会静默产出一个**空包**。vault 本身已经是 Markdown，所以拒绝并指向 vault 是第一版诚实的行为 |
| `clients/database.py` | 三张表、一个 NOT NULL 列、一次表重建式约束加宽，全部接入 `init_db()` |
| `memory_relationship_service.py` | 一个新的 `VALID_ORIGINS` 值；`_assert_endpoint_exists`（286）与 `_source_updated_map`（805）加上 `source_kind` 谓词 |
| `graph/providers/memory.py` | 节点集来自收敛点（仅 `status='indexed'`）；`is_vault` 属性；**无路径属性、无 `quarantined` 节点** —— 见下文。保留「关系读取发生在 `run_lint` **之后**」这一既有约束 |
| `wiki_lint.py` | U2 的 `source_kind = 'native'` 元数据谓词把原生专属边界显式化；没有它，vault 行会被 `base_resolved` 包含性检查顺带丢掉，每个检测器看到的都是空语料。U9 通过 `GraphView.meta` 报告该边界，区分**三种原因**而非一种 —— 见下文 |
| `promotion_service.py` | U2 的 `source_kind = 'native'` 谓词排除 vault 行。没有它，一条显式携带 `museloop.type: project` 或 `feedback` 且被召回三次的 vault 笔记会被**毫无路径收敛**地读取，并被提拔进某个 profile 的 learned-patterns 节 —— 一个持久化的 agent system prompt。它意图上就是原生专属，所以该谓词是正确修复而非临时守卫 |
| `wiki_healer.py` | U2 拥有它的四个 `source_kind = 'native'` 元数据谓词；U5 另行在入口处拒绝 vault 绑定的 scope。否则 `museloop memory heal --apply` 会在 `_delete_row`（第 306 行）删除一条原生路径根本不存在的笔记的元数据行 —— 因一次 LLM 的判断而静默地去索引用户的 vault 笔记 |
| `cleanup_service.py` | **拒绝** vault 绑定的 scope。否则保留期清扫会解析一份陈旧的原生 `index.md`，在第 195 行调用 `forget()`，对一个曾经原生的 scope 在 90 天保留期里无人值守地去索引 vault 行 |
| `memory_reconciliation.py` | `discover_canonical_scope_dirs` 跳过 vault 绑定的 scope，其元数据查询（948）加上 `source_kind = 'native'` |
| `graph/sinks/obsidian.py` | 不变，另加一条校验规则：解析到某个已配置 vault 根之下的导出 `dest` 被拒绝，从而投影永远不会被误认成源 |
| `settings_service.py` / `config_service.py` | `get_vault_config()`、`MemoryConfig.vault`、一个环境变量 |
| `cli/commands/memory.py` | 新的 `vault` 子组 |
| `tui/src/catalog.rs` | 新的 `CommandId` 变体，`COMMAND_COUNT` +5（合并 `main` 后从 70 到 75；本文件写作时为 69 到 74），`DISPLAY_ORDER`，两处穷尽匹配，文档注释里的计数 |
| `mcp_server/server.py` | `memory_recall` 结果新增来源字段；`memory_forget` 新增 `action`/`path`，其 docstring 被修正。不新增 MCP 工具 |
| `api/main.py` | `MemorySummary`/`MemoryDetail` 新增来源字段；只读 `GET /memory/vault/status` |
| `skills/museloop-memory/SKILL.md` **与** `src/museloop/skills/museloop-memory/SKILL.md` | 更正 Forget 措辞；新增 vault 一节。经 `python scripts/sync_skills.py` 保持字节相同 |
| `docs/configuration.md`、`docs/memory.md`、新的 `docs/obsidian-vault.md` | U1 拥有 `docs/configuration.md` 的记忆一节，包括 `MUSELOOP_MEMORY_VAULT_ENABLED` 那一行与 `memory.vault` 块；U12 拥有完整的面向用户 vault 文档；`docs/memory.md` 记录 `vault` 来源。`docs/settings.md` 只是迁移存根 |

### 图暴露面等于召回暴露面

定向修复 D3，而它找到了第 1 版自己的一个缺陷。第 1 版说 vault 节点会「新增 `is_vault` 与 `quarantined`」属性。**`quarantined` 属性本身就是泄漏。** `Node.label` 就是 key，而路径派生的 key 编码了目录路径与文件名，所以投影一条被隔离的笔记，会把一条刻意**不可召回**的笔记的结构与标题发布出去 —— 发到 `GraphView`、MCP Apps 的 `ui://museloop` 视图与浏览器看板，中间没有任何策略闸口。

因此规则是：**图只投影召回能到达的东西，一件不多。** U9 的节点集来自同一个收敛点、带同一个 `status='indexed'` 谓词，所以图暴露面可证明等同于召回暴露面，而不是它的超集。节点或边属性里不出现 `vault_relpath` 或任何路径形态的值。被隔离的笔记只在 `museloop memory vault status` 这个由运维主动调用的表面可见。U9 必须在 U7 **之后**落地，好让收敛点及其闸口在任何投影出现之前就存在 —— 这是本计划里的第二条硬性顺序约束。

### 缺席的 lint 增强有三种原因，并且必须说明是哪一种

第 2 版说 U9 会把 vault 绑定 scope 的 lint 增强报为「不可用」，复用 `disabled_enrichments` 先例。那会把一条刻意的设计边界与一次在线故障混为一谈，读者无法区分。`GraphView.meta` 必须携带一个带区分的原因：

| 原因 | 含义 |
| --- | --- |
| `disabled_by_setting` | `is_memory_lint_enabled()` 为假 —— 既有的、已在报告的路径 |
| `unavailable_vault` | 该 scope 由 vault 支撑，所以 `wiki_lint` 的 `MEMORY_BASE_DIR` 包含性检查按构造丢弃其行。这是**设计边界**，在第一版里是永久性的 |
| `failed` | `run_lint` 抛出并被捕获 —— 既有的 `meta["lint_error"]` 路径 |

这个区分不是装饰性的。`graph/providers/memory.py::_build` 用一个宽泛的 `except Exception` 包住 `await wiki_lint.run_lint(...)`，退化成无 lint 的图，这在孤立看来是正确行为；但若 lint 对原生 scope 也在失败，同样的沉默会把它藏起来。报告原因意味着 vault 用户看到边界，原生用户看到故障，而不是两者都看到同一片空白。

**为什么这不会在别处削弱正确性。** vault 设计从不*依赖* lint 正确：`wiki_lint`、`wiki_healer` 与 `cleanup_service` 是靠**拒绝与排除**处理的，不是靠优雅降级。因此正确性只依赖 `source_kind` 谓词被施加，从不依赖 lint 子系统的行为。这是一次刻意的架构选择，也正是它让本特性的正确性在任何一个方向上都独立于 lint 的健康状况：它只依赖 `source_kind` 谓词被施加，从不依赖 lint 是否正确。这个推理正是 F9 被降级的原因，而它无论 lint 子系统处于何种状态都成立 —— 这一点很重要，因为「它当时在失败」这个前提后来被证明是假的。**`main` 在 `6c890ca` 上的 CI 是绿的。** 这套架构不是为了绕开一个坏掉的子系统而选的，也不得用那种说法为它辩护。

## 安全姿态

vault 边界是一个新的信任边界：文件不是 museloop 写的，目录不属于它，常常由第三方同步服务复制，有时与他人共享。十项控制，每项映射到一个既有原语。

1. **显式开关且受收敛。** `memory.vault.enabled` 默认假。`root` 经过 `resolve_and_validate_path`，因此阻塞系统目录策略适用。
2. **读取路径收敛在每个 sink 处内联。** `os.path.realpath` 然后单个正向的 `startswith(root + os.sep)`，紧接在 `open()` 之前、同一函数内 —— `_metadata_recall:2218` 的形态与 `_read_contained_spec_bytes` 的纪律。这里刻意**不**用 `safe_join_under_base`：它 `\A[A-Za-z0-9._-]+\Z` 的段字符集会拒绝真实 vault 里的目录名与笔记名，用它会用一个能用的特性换一种虚假的严谨感。它在写入路径上保留，那里各段要么是配置校验过的，要么是 `[a-z0-9-]`。
3. **CodeQL 纪律（F16）。** `scan.py`、`reader.py` 与 `writer.py` 拥有**每一个**受污染可达的 `open`/`isfile`/`write`；防线在每个 sink 旁内联重断言，采用单个正向形式；裸 `str` 跨模块边界。没有这一条，模块切分会精确复现告警 166/167/168 背后的形态 —— 一个在 `config.py` 里做的检查，其检查状态被 CodeQL 在 `return` 处丢弃，以及一个在 sink 处查询不认识的 `Path(...)` 包裹值。
4. **root 之下的符号链接被拒绝。** `root` 本身可以是符号链接，加载时解析一次。其下任何符号链接组件都以 `symlink_refused` 拒绝该笔记，复用 `_first_symlink_component`。
5. **硬链接保守地拒绝（T5-gap）。** `_first_symlink_component` 看不见硬链接：vault 内指向外部文件的硬链接与普通文件无法区分，而且与副本不同，它**跟踪目标的后续变更**，所以指向凭证文件的硬链接会随着该文件轮换而持续泄漏。`st_nlink > 1` 的候选以 `hardlink_refused`（warn）拒绝。已知残留，明说：`st_nlink` 只说明存在第二个链接，不说明它在哪，所以这是保守拒绝，vault 内合法的硬链接也会被拒 —— 因此有逐映射的 `allow_hardlinks` 逃生阀，默认假。
6. **scope 隔离不变且更窄。** 映射不得重叠，所以一条笔记恰好一个 scope。`federated` 与 `session` 不可映射（已定，R4）。跨 scope 的边被既有关系服务不变量丢弃。
7. **不可信的解析是有界的。** frontmatter 在解析前先按大小截顶，用安全加载器解析，若使用 YAML 锚点或别名则拒绝。链接数、`museloop.links` 长度与正文大小都有上限。超界的笔记以发现码隔离，绝不静默截断。
8. **两条独立的暴露策略，一个收敛点。** 索引资格与注入资格是分开的配置键，注入默认拒绝，两者都在 `resolve_candidates` 中强制 —— 包括对 curator 自己的召回（R1）与相关扩展（F8）。见 [adr-005-index-vs-injection-policies.md](adr-005-index-vs-injection-policies.md)。
9. **审计与不含内容的报告。** 对账与隔离发射白名单内的事件。发现、审计字段与 API 响应只携带发现码、计数与相对路径 —— 永不带笔记字节，永不带 secret 闸口的匹配。复用 `_sanitize_for_log`。
10. **机密扫描在索引时生效**（裁定 R5），所以携带凭证的笔记默认被隔离，而不是变得可召回。两项残留，写明而不粉饰。其一，闸口是一份**启发式拒绝清单** —— 它的十二个模式之一（写作时是六个；见 R14 修正）是 `(?i)(?:password|passwd|secret|pwd)\s*[:=]\s*\S{6,}`，它会匹配普通 vault 散文，比如一份 runbook 里把 `password: hunter2` 当例子引用 —— 所以 `secret_gate: "warn"` 作为有文档的逐映射选择而存在，供了解自己语料的运维使用，`reject` 是出货默认（裁定 R14），而发现在**两种**模式下都报告，所以该选择改变的是被索引什么，从不改变被告知什么。其二，闸口是**对账期**的，所以加进一条已索引笔记的机密会一直暴露到下一次对账。那个窗口是「不做持续监视」这一非目标的直接后果，不是疏漏，而 `index_freshness` 正是让它可见的东西：一条验收标准不能既要求持续强制，又有一条非目标禁止持续监视。
    **2026-10-21 修正（#644 AC10）：** 两项残留现在都被读取期脱敏所界定。在 `warn` 下笔记仍被索引，但每一次匹配都在 `load_candidate` 处、在通往任何 agent 的路上被脱敏，对账之后才加入的机密同样被脱敏，所以对账期窗口暴露的是一个 `stale` 标签，而不是字节。只有通过逐发现的 `museloop.secret_ok` 接受项才放行原始字节。见下面的 R14 修正。

**分歧从不静默（F13）。** 以裸 `scope_id` 为键的 `ScopeBinding` 曾是一个洞：`resolve_project_id`（第 210 行）会回退到 cwd 哈希，而 `_get_search_dirs` 已经靠纳入记录的 `cwd_hash` 别名目录（第 2523-2546 行）来补偿。若项目 id 发生 churn —— 目录被改名或移动 —— `binding.resolve()` 会静默返回 `NativeBinding`，`store()` 会无错地写进原生 wiki：一个逻辑 scope 出现两个副本，且是静默到达的，而这正是明示的 Non-Goal。三处改动把它关掉：

- `binding.resolve()` 在匹配之前通过项目别名表（`get_project_id_by_alias`）规范化 `scope_id`，这修掉了真正的 churn 场景。
- `status` 对任何 `scope_id` 匹配不到已知项目 id 或别名的映射告警（**孤儿映射**），并对任何由 cwd 哈希而非钉住值或 git 推导而来的被映射 `project` scope_id 告警。注意分工：上面的别名规范化承担了主要负载，这些告警只覆盖不可约的余量 —— 一个真的已经陈旧了的映射，或一个从头就没被起过别名的身份。
- 当 `project` 存在 vault 映射、而解析出的 `scope_id` 不在被映射之列时，对 `project` scope 的原生写入会发出具名告警并递增 `unmapped_project_write`。它**不是**硬错误，因为第二个合法的原生 project 与一个 churn 过的 id 无法区分；取消沉默本身才满足 Non-Goal。计数器今天是进程局部的，不是持久的 `status` 值；U8 同时拥有 `store()` 调用点与「是否持久记录」的决定。`docs/obsidian-vault.md` 会写明：vault 映射的 `project` scope 应钉住 `memory.project_id` 或依赖 git remote，因为 cwd 哈希身份在目录改名时就断了。

**合规性。** 在目录被映射之前不读任何东西，在映射显式开启之前不注入任何东西，托管目录之外不写任何东西，museloop 永不删除任何笔记。`museloop memory vault scan --dry-run` 在任何行被写入之前产出一份可评审的「路径与 scope」清单。

## 失效模式

| 失效 | 行为 | 理由 |
| --- | --- | --- |
| vault 根在加载时缺失或不可读 | 配置加载失败并给出具名错误；原生 scope 不受影响 | 失败闭合；绝不把 vault scope 降级为原生 wiki |
| vault 根在查询时消失 | 候选 `open()` 失败；行被跳过；`warn` 发现；召回返回它能返回的 | 一个未挂载的同步目录不该让 agent 的调用 500 |
| 笔记路径含写入路径字符集之外的字符 | 读取可行（内联收敛，无字符集规则）；对此类路径的**写入**不可能，因为 key 是 `[a-z0-9-]` | 读与写的字符集是刻意不同的 |
| 笔记自上次对账后变更 | `index_freshness = "stale"`；写入路径以独立错误拒绝 | 可见的陈旧胜过不可见的漂移 |
| Obsidian 此刻正在写该笔记 | 两次 stat 稳定性检查重试，之后 `unstable_skipped`；先前行不动 | 永不索引撕裂的文件 |
| 云同步冲突副本 | 文件名模式在解析前排除 | 冲突副本不是笔记 |
| 硬链接笔记 | `hardlink_refused`，除非 `allow_hardlinks` | 保守；硬链接跟踪 vault 之外的目标 |
| 畸形 frontmatter | 隔离，正文不索引 | 元数据决定 scope；不可信的 scope 意味着不可信的暴露 |
| 同一 scope 内重复 `museloop.key` | 两者都隔离，`key_collision` | 挑一个正是 AC6 禁止的静默误解析 |
| 路径派生的 key 将超过 60 字符 | 确定性摘要后缀让它留在预算内；只有摘要碰撞才会隔离 | 截断曾是一个未命名的碰撞来源 |
| 歧义的 `[[Basename]]` | 无边，`link_ambiguous` | 同样的理由 |
| 被链接引用的未映射笔记 | 无边，`link_excluded` | 一个能从链接漏过去的排除就不是排除 |
| 被投毒的 `memory_metadata.file_path` 行 | 内联 sink 守卫跳过它；`warn` 发现 | 纵深防御；「牙齿测试」证明它 |
| curator 终端无法识别 | 注入回退到带闸的确定性构造器 | 失败闭合 |
| 笔记正文在对账时命中 secret 闸口模式 | `reject`（默认）以 `secret_detected` 隔离，只留模式**名**；`warn` 索引并报告 | 裁定 R5。索引时是内容的纯函数，所以每次读取零成本且在重建下确定 |
| 机密被加进一条已索引的笔记 | 暴露到下一次对账；`index_freshness` 报告陈旧。在该次对账中 U5 收回 vault 投影：当笔记离开 `indexed` 时删除其 `memory_metadata` 并清除 `origin="vault"` 边；若反向转回 indexed 则恢复两者 | 对账期强制是无 watcher 这一非目标的后果，明说而非隐藏；被隔离的笔记永不投影 |
| 一条 vault 笔记携带 `museloop.type: project` 并被召回三次 | `promotion_service.plan()` 的 `source_kind = 'native'` 谓词将其排除 | 没有它，该笔记会被无收敛读取并提拔进一个持久的 agent system prompt（N1） |
| 一条原生记忆的编译请求相关候选 | `_candidate_keys_for_topic` 过滤到同一个后端 | 没有它，原生与 vault 的 key 会互相污染彼此的 `related_keys`（N3） |
| 对 vault scope 执行 `museloop memory heal --apply` | 以具名错误拒绝 | 否则它会静默地去索引一条 vault 笔记 |
| 对一个曾经原生、现被映射的 scope 做保留期清扫 | 拒绝 | 否则它会无人值守地去索引 vault 行 |
| `museloop memory export --scope <vault-bound>` | 拒绝并指向 vault | 今天它会静默产出空包 |
| 持久 vault 写入之后 SQLite 写入失败 | `MemoryPartialWriteError`，沿用既有修复手段 | 复用已出货的契约 |
| 用户删掉派生状态 | 下一次 `reconcile --apply` 或 `rebuild` 恢复它 | AC9 的保证 |
| 配置了两个 vault | 配置加载失败并具名第一版限制 | 显式拒绝胜过半可用 |

## 运维表面

```
museloop memory vault status    [--format table|json]
museloop memory vault scan      [--dry-run]
museloop memory vault reconcile [--apply] [--format table|json]
museloop memory vault rebuild   --apply
museloop memory vault migrate   --scope <s> [--scope-id <id>] [--apply] [--delete-source]
```

`scan` 与 `reconcile` 不带 `--apply` 时什么都不写，与 `museloop memory repair` 一致。`rebuild` 要求 `--apply`，因为它的 dry run 与 `reconcile` 的无法区分。`migrate --delete-source` 需要第二次确认。

只读 HTTP：`GET /memory/vault/status`。没有变更路由，没有 MCP 工具。

## 遵守的非目标

| 非目标 | 如何遵守 |
| --- | --- |
| 不对任意 vault 笔记做无限制写入 | `writer.py` 把每个路径都拼在 `managed_folder` 之下；不可写的映射失败而非回退；`forget()` 永不 unlink；`wiki_healer` 与 `cleanup_service` 拒绝 vault scope |
| 不与遗留 museloop wiki 做双向同步 | 被映射 scope 的原生 wiki 从搜索中排除且永不写入；迁移是单向的、dry-run 优先的 |
| 每个 scope 不允许两个可写副本 | 每个 `(scope, scope_id)` 一个后端；重叠映射被拒绝；别名感知绑定加非静默的分歧报告关掉了 churn 漏洞 |
| 运行时不需要 Obsidian、插件或搜索守护进程 | 用既有依赖做纯文件读取；不起进程，不开端口 |
| 第一版不做持续文件监视 | 三个显式操作；唯一的隐式刷新是存储刚写入的那条笔记 |
| 不做跨 scope 的关系语义 | 链接解析是 scope 局部的；关系服务已拒绝跨 scope 端点 |
| 不替换记忆 API、BM25 排序或类型化关系服务 | 签名保持其含义，仅有两处有文档的变更 —— `forget()` 更丰富的返回值（`__bool__` 相同），以及 `_apply_sort_and_increment` 的尾部关键字参数；`memory_scoring` 里的排序数学不动；边走 `MemoryRelationshipService`，只新增一个来源值 |

## 已定裁定

由人类裁定关闭。不再开放，评审中不得重议。

| # | 裁定 |
| --- | --- |
| R1 | 注入闸口施加在 **curator 的召回输入**上。事后过滤 curator 返回的块被否决，因为 curator 会改写，而基于 key 对生成文本做过滤会漏掉用模型自己话复述的机密内容 |
| R2 | `uq_memory_key_scope` 用 `source_kind` **加宽**。拒绝碰撞 key 的方案被否决，因为不带 `--delete-source` 的 `migrate` 按设计保留 key，于是每条被迁移的记忆都会碰撞，使默认迁移模式不可用并削弱 AC12 |
| R3 | 对 vault 笔记的 `forget()` **只去索引** |
| R4 | `session` 与 `federated` **不可映射** |
| R5 | secret 闸口在**索引时（对账时）**运行，隔离携带机密的笔记并给出稳定的报告发现码。不是逐读取（延迟，加上对未变内容反复跑启发式），不是静默丢弃，不是整目录拒绝。这**推翻**了我第 2 版的建议 |
| R6 | AC9 在**语义确定性**下判定为满足，并具名证明边界。绕过 `MemoryRelationshipService` 的 FR-2.1 单边界不变量被认可，不得重议 |
| R7 | `museloop memory vault adopt` **推迟到第二版**；AC5 诚实地保持部分满足 |
| R8 | `rebuild` 重置 vault 的 `access_count`/`last_accessed_at` 被**接受**并记录在案；幸存者表方案被否决，那等于用一个缺口换一个更难的缺口 |
| R9 | **U2 单独交付**，自己的 pull request，不夹带其他内容 |
| R10 | OKF 导出对 vault 绑定的 scope **拒绝**并给出清晰错误 |
| R11 | `allow_hardlinks` 默认**假** |
| R12 | `ck_related_keys_length` 在重建表中**省略**，所以 U2 只改唯一性，别的一概不动。`substr` 截断被彻底否决 —— 在一次唯一性迁移中静默摧毁数据，是它唯一绝不能做的事。预扫描再拒绝被否决，因为仍然阻塞启动 |
| R13 | **U5 要做安全评审。** 它那四道维护拒绝防线，是唯一阻止用户 vault 笔记被无人值守地去索引的东西 |
| R14 | `mappings[].secret_gate` —— 同一个键、同样的两个值 —— **同时管辖索引边界与写入边界**，默认 `reject`。没有第三个值，没有第二个键。发现**两种**模式下都报告：模式管辖索引，从不管辖披露。被否决的方案：永远隔离且不许覆盖（会让一个记录凭证的 vault 部分不可召回且无补救）、默认 `warn`（把 AC10 被标出来的理由反过来）、逐模式置信度策略（自然的未来改进，推迟是因为把六个模式按置信度分类本身会变成一个与安全相关的评审面）。**2026-10-21 修正（维护者裁定，#644 AC10）。** R14 判断的是配置是否*自洽*，而不是数据流是否*安全*：在 `warn` 下原始匹配会离开本机，并在留存窗口内持久存在于某个模型供应商的请求日志中 —— 这是被调查过的机密扫描器都不提供的形态（每一个默认阻断，并且**逐发现**覆盖，覆盖动作被记录）。`warn` 现在意味着**脱敏并注入**：笔记被索引且可召回，但每一次匹配都在唯一的读取收敛点 `services/vault/reader.py::load_candidate` 处被替换为 `[REDACTED:<pattern_name>]`，而每一条面向模型的路径（自动注入、显式召回、相关 key 扩展、BM25 排序）都经过那里。只有笔记自己的 frontmatter 携带绑定了模式名**与**匹配片段 SHA-256 的逐发现接受项 `museloop.secret_ok: [{pattern, sha256}]` 时，原始字节才被放行；布尔值或仅含模式的条目是无效的 `museloop` 块，会使笔记被隔离。接受项作为 `secret_accepted` 发现上报，并出现在 `museloop memory vault status`（`secret_acceptances`）里；匹配不到任何东西的接受项、或在 `reject` 映射上的接受项，是 `secret_acceptance_unmatched`。`museloop memory vault scan --fingerprints` 把运维所需的模式与哈希打印到终端，仅终端。`reject` 不变。模式表是十二个，不是六个：`aws_access_key`、`aws_secret_access_key`、`pem_private_key`、`anthropic_api_key`、`openai_api_key`、`github_fine_grained_pat`、`github_pat`、`gitlab_pat`、`slack_token`、`jwt`、`bearer_token`、`secret_assignment`。 |

## 留待人类回答的开放问题

**没有剩余的。** 第 2 版的五个开放问题由裁定 R7-R13 关闭，唯一活到修订 3 的那个 —— 索引期 secret 闸口的模式 —— 由裁定 **R14** 关闭：`mappings[].secret_gate` 以 `reject` 为默认管辖两个边界，`warn` 是刻意的逐映射选择，发现在任一模式下都报告。完整推理与三个被否决的备选记录在 [adr-004-supported-markdown-boundary.md](adr-004-supported-markdown-boundary.md) 规则 9、[adr-005-index-vs-injection-policies.md](adr-005-index-vs-injection-policies.md) 以及 [adr-007-configuration-surface.md](adr-007-configuration-surface.md) 规则 16 与 20。

R14 的一个后果被带进验收标准审计而不是留在这里：**AC10 的判定取决于配置**，因为一个设为 `warn` 的映射会重新引入该标准所描述的暴露。它在 [traceability.md](traceability.md) 中被标为 `Conditional`，而不是仅凭默认值就判为满足。

**2026-10-21 修正：** 在 `warn` 下改为脱敏并注入之后（#644 AC10 裁定，R14 修正），暴露不再取决于设置，AC10 在 [traceability.md](traceability.md) 中标为**满足**，证据列在那里。

还有两个解释性立场也被记录而不是留作隐含，两者都由裁定 R6 与 AC10 复审背书，但两者都对「评审人不同意其*解释*（而不是发现它）」开放：

- **AC9** 在语义确定性下满足，在严格的逐列字节确定性下部分满足。见 [traceability.md](traceability.md)。
- **AC10** 在这样一种读法下满足：一项保护的覆盖范围被一条明示的非目标（不做持续监视）所界定，它仍然「适用」。机密在索引之后才加入的那个窗口被具名，而非隐藏。