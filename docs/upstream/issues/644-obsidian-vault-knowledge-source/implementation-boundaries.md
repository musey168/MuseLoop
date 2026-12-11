# 实现边界

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#644](https://github.com/musey168/museloop/issues/644)
**状态：** 规划记录。尚未实现任何单元。
**修订：** 第 3 次，修订版 —— U2 增加三处迁移修正，U5 增加一次安全评审和 N1 谓词，U6 增加一条静态断言，谓词位置清单从十三处增加到十七处。在主管纠正测试基线前提后修订：**`main` 在 `6c890ca` 上的 CI 是绿的**，因此 U5 的契约是针对一个**可正常工作的** lint 子系统写的。实现之前的最后一轮。
**相关文档：** [design.md](design.md)、[test-strategy.md](test-strategy.md)、[traceability.md](traceability.md)

---

## 目录

1. [规模规则](#规模规则)
2. [第 3 次修订的变更](#第-3-次修订的变更)
3. [单元清单](#单元清单)
4. [依赖图](#依赖图)
5. [属于策略而非便利的顺序约束](#属于策略而非便利的顺序约束)
6. [各单元详解](#各单元详解)
7. [安全敏感单元](#安全敏感单元)
8. [跨语言与枚举集合的义务](#跨语言与枚举集合的义务)
9. [建议的 pull request 顺序](#建议的-pull-request-顺序)
10. [刻意不放进首个发布版本的东西](#刻意不放进首个发布版本的东西)

---

## 规模规则

每个单元是一个 pull request，可以单独评审、单独保持绿色，并且在它后面的单元还没合并
时也能合进 `main`。这个拆分有两个后果：

- **`vault-recall` 之前的每个单元在生产环境都是惰性的。** 该功能由
  `memory.vault.enabled`（默认 false）以及「必须已配置 vault」双重把关。1 到 5 号单元
  可以进入任何发布版本而不改变任何一个现有用户的行为 —— 除了 U2 里提到的一个例外，
  它会碰到一张共享表。
- **没有任何单元会让代码树处于「半成品路径可达」的状态。** 尤其是，任何暴露面都
  不会先于它所依赖的闸门落地。

单元名就是分支名的主干。

## 第 3 次修订的变更

| 变更 | 单元 | 驱动因素 |
| --- | --- | --- |
| `promotion_service.plan()` 增加了 `source_kind == 'native'` —— 它此前读某行的 `file_path` 时**完全没有收敛**，并把内容提升成持久的 agent 系统提示词 | **U5**（比必需的更早） | N1 [HIGH] |
| 第十六处谓词位置 `memory_service.py:1388` 的 `_candidate_keys_for_topic`，缺少它会让 native 键和 vault 键互相污染对方的 `related_keys` | U6 | N3 [MED] |
| `ck_related_keys_length` 从重建后的表中**省略** | U2 | 裁决 R12 |
| 幂等性闸门变成**列清单比较**，因为带名字的表级 UNIQUE 会丢掉它的名字，而名字检查永远匹配不上 | U2 | N5 |
| 索引重建相对于 `_migrate_memory_indexes` 的**顺序**被钉死并加以断言 | U2 | N6 |
| 位置清单更正为 **17** 处而不是 13 处，且 `compact()` 的作用域过滤在 **1271** 而不是 1275 | U2 | 评审人 |
| 密钥闸门在**索引时**运行，在 `reject` 下隔离、在 `warn` 下报告 | U3、U4 | 裁决 R5 |
| **U5 增加一次安全评审**，带有自己的评审确认清单和带牙齿的测试 | U5 | 裁决 R13 |
| 五消费者枚举被一条**静态断言**取代，成为执行手段 | U6 | 评审人措辞 |
| `GraphView.meta` 区分 lint 增强缺失的三种原因 | U9 | 自查发现 |
| 每个新增的拒绝守卫都获得**它自己的、在当前代码树上就能通过的测试** | U5 | 自查发现 |
| U5 的身份差异变成一道**闸门**，并且基线身份**连同确切的调用方式**一起记录 —— 本地失败集合依赖调用方式，跨调用方式比较会制造出幽灵回归 | U5 | 主管基线，修订 |

### 第 2 次修订的变更

| 变更 | 驱动因素 |
| --- | --- |
| U2 大幅膨胀：R2 的约束放宽是一次 **SQLite 表重建**，`source_kind` 必须是 **NOT NULL DEFAULT 'native'**，并且一处查询位置清单要加上谓词（第 2 次修订时十三处；第 3 次修订时十七处）。U2 是整个计划里风险最高的单元，单独交付 | F3、裁决 R2 |
| U2 拥有全部十七处 `source_kind` 谓词，包括 `wiki_lint`、`wiki_healer` 和 `promotion_service`；U5 拥有 `wiki_healer`、`cleanup_service` 和 `binding.py` 里那些不同的行为性拒绝 | R15 |
| U6 增加 **vault 的 `Memory` builder** —— 没有它 AC3 和 AC4 无法达成 —— 外加 OKF 导出拒绝，并诚实地重述它「逐字节相同」的说法 | F2、F6、F7、F9 |
| U7 增加 **curator 召回闸门**，成为关闭 F1 的那个单元 | F1、裁决 R1 |
| U8 增加 **`ForgetResult`** 返回形态和两份 `SKILL.md` 副本 | F11、F10、裁决 R3 |
| U9 加入**安全评审清单**，必须落在 **U7 之后**，并且只投影 `status='indexed'` 的笔记 | F12、指定修复 D3 |
| 修正 U12 的目标：`docs/settings.md` 和 `docs/configuration.md` **已经存在** | F10 修正 |
| F16 CodeQL 纪律加入 U4、U6 和 U8 的评审清单 | F16 |

## 单元清单

| # | 单元 | 依赖 | 安全评审 | 大致规模 |
| --- | --- | --- | --- | --- |
| U1 | `vault-config` | — | **是** | 中 |
| U2 | `vault-schema` | — | **是** | **大** |
| U3 | `vault-parse` | U1 | **是** | 中 |
| U4 | `vault-scan` | U1、U3 | **是** | 中 |
| U5 | `vault-reconcile` | U2、U4 | **是** | 大 |
| U6 | `vault-recall` | U5 | **是** | 大 |
| U7 | `vault-inject-gate` | U6 | **是** | 中 |
| U8 | `vault-write` | U5、U6 | **是** | 大 |
| U9 | `vault-graph` | U5、**U7** | **是** | 小 |
| U10 | `vault-migrate` | U8 | 否 | 中 |
| U11 | `vault-cli` | U5、U7、U8、U10 | 否 | 中 |
| U12 | `vault-docs` | U11 | 否 | 小 |

**十二个里有八个**需要安全评审。第 2 次修订加入了 U2 和 U9；第 3 次修订加入 U5（裁决
R13）。这三处的理由属于同一类：U2 是因为对一张共享表放宽约束可能悄无声息地毁掉一个
不变式；U9 是因为 `Node.label` 就是键，而键编码了结构；U5 是因为它那四个维护性拒绝是
唯一挡在「无人值守的作业 —— `cleanup_service` 的 90 天项目保留期、
`wiki_healer --apply` 依赖 LLM 判断 —— 和用户 vault 笔记被静默取消索引」之间的东西。
一个拒绝即使只有三行谓词，也是一项安全控制。

## 依赖图

```
U1 vault-config --+--> U3 vault-parse --> U4 vault-scan --+
                  |                                       |
U2 vault-schema --+---------------------------------------+--> U5 vault-reconcile
                                                                     |
                          +------------------------------------------+
                          v
                  U6 vault-recall
                          |
              +-----------+-----------+
              v                       v
    U7 vault-inject-gate      U8 vault-write
              |     |                 |
              |     +-----+           v
              |           |   U10 vault-migrate
              v           v           |
      U9 vault-graph      +-----------+
              |                       |
              +-----------+-----------+
                          v
                   U11 vault-cli --> U12 vault-docs
```

U9 那条来自 U7 的边是第 2 次修订新增的，它是一条策略约束，而不是技术上的必要。

## 属于策略而非便利的顺序约束

有两条边不能因为排期原因而放松。

1. **U7 紧跟 U6。** 不能有任何一个发布版本里 vault 内容已经可召回、而注入策略却还没
   生效。U6 是第一个对已配置用户改变行为的单元；U7 则是让 issue 强制的两条策略中的
   第二条真正落地的东西。
2. **U9 在 U7 之后。** `Node.label` 就是键，而一个从路径派生的键编码了目录路径和文件名，
   所以图是一个暴露面，会一路到达 `GraphView`、MCP Apps 的 `ui://museloop` 视图和浏览器
   仪表盘。U9 必须通过 U7 建立的收口点投影，带着与召回相同的 `status='indexed'` 谓词，
   这样图的暴露面才等于召回的暴露面，而不是超出它。先落 U9 会把被隔离笔记的键 ——
   也就是它们的路径和标题 —— 发布出去，而那些笔记是刻意排除在召回之外的。

## 各单元详解

### U1 — `vault-config`

**交付。** `services/vault/config.py`，含 `VaultConfig`、`VaultSpec`、`FolderMapping`，
以及来自
[adr-007-configuration-surface.md](adr-007-configuration-surface.md) 的全部**二十**条
校验规则。`settings_service.get_vault_config()`。`config_service.MemoryConfig` 上的
`vault`。`ENV_REGISTRY` 中的 `MUSELOOP_MEMORY_VAULT_ENABLED`。`services/vault/findings.py`，
含封闭的 finding 词汇表，以及把
[adr-004-supported-markdown-boundary.md](adr-004-supported-markdown-boundary.md) 的受支持
边界表作为数据收录。

**不交付。** 任何对笔记的读取。任何数据库访问。任何 CLI 命令。

**第 2 次修订注记。** 规则 7 和 8 是 D1 的修正：一个映射的 `folder` 会针对形状和包含
关系做校验，但**不**做字符允许名单校验；而 `managed_folder` 会做字符集校验，因为它要喂给
`safe_join_under_base`。把这个搞反 —— 正如第 1 次修订那样 —— 会让这个功能对任何含有
空格或非 ASCII 字符目录的 vault 都无法配置。

**之所以能单独评审，是因为**它的全部表面就是「给定这份 JSON，它能否加载、报什么错」。
测试是针对有效和无效文档的表驱动测试。

### U2 — `vault-schema`

**交付。** 三张表（`vault_note`、`vault_finding`、`vault_note_alias`）、一列
（`memory_metadata.source_kind`）、一条**放宽的唯一约束**，以及**十七**条既有查询上的
`source_kind` 谓词。

**为什么它现在是风险最大的单元。** 三件事叠加在一起：

1. **`source_kind` 必须是 `TEXT NOT NULL DEFAULT 'native'`，不能可空。** SQLite 在
   UNIQUE 索引里把 `NULL != NULL` 当作成立，所以一个可空的判别列会让放宽后的约束
   **对每一个 native 行都失效** —— native 的重复键变得可插入，而一个自第 2 阶段以来一直
   成立的不变式就悄无声息地消失了。`RELATIONSHIP_SCOPE_ID_SENTINEL`
   （`database.py:139`）正是为此存在，它的注释就是先例；`access_count` 的
   `nullable=False, default=0, server_default="0"` 则是「新增列无需回填」的先例。
2. **在 SQLite 里放宽 UNIQUE 约束是一次表重建。** 没有 `ALTER ... ADD CONSTRAINT`。
   创建 `memory_metadata_new`、`INSERT ... SELECT ..., 'native'`、drop、rename、重建三个
   索引 —— 一个事务，并以 `PRAGMA index_list`/`index_info` 把关，让第二次 `init_db()`
   成为空操作。
3. **这张表没有漂移守卫。** 已核实：`_REQUIRED_*_COLUMNS` 这种相等性模式只存在于
   `services/workflow_journal.py` 里的 `workflow_run` 和 `workflow_run_step`。漏掉一个镜像
   不会有什么大声失败，所以 [design.md](design.md) 里那份十三处清单必须被机械地逐条走过。

**那十七处位置**，按路径和行号：`memory_service.py` 341、395、**1271**、1388、1480、
2089、2126；`memory_reconciliation.py` 608、948；`memory_relationship_service.py`
286、805；`wiki_healer.py` 270、317、453、681；`promotion_service.py` 136；
`wiki_lint.py` 1002-1004。每一处位置的后果都列在
[design.md](design.md) 的完整表格里。

第 2 次修订带来的三处修正，每一处都会留下一处真实未被修补的谓词：

- **`compact()` 的作用域过滤在 1271，不在 1275。** 1275 行只是可选的 `key ==` 子句。
  既然本单元的规格说这份清单要机械地逐条走过，那么行号写错*本身就是*一处漏掉的谓词 ——
  机械流程会去改一行根本不需要改的地方。
- **`memory_reconciliation.py:608` 根本没有过滤** —— 那是
  `db.query(MemoryMetadataModel).all()`，喂给 `museloop memory repair` 的 `_load_rows()`。
- **`wiki_lint.py:1002-1004`** 在 design.md 的组件表里被提到过，却没有出现在枚举里 ——
  这正是机械清单本该防止的那种失败模式。

在正确行为是「只服务 native 的代码不能看到 vault 行」的地方，谓词是
`source_kind = 'native'`，同时它也就是 F9 守卫。
`memory_service.py:1388` 是唯一一处既非「只服务 native」也非「绑定感知」的位置：它必须
过滤到与它正在计算候选的那个 topic **相同**的后端。

**单独交付。** 这个 pull request 里没有其他内容。这是唯一一个对现有用户**不**惰性的
单元：它会在下一次 `init_db()` 时重写一张共享表。

**第 2 次修订评审带来的三处迁移修正**，每一处都会让 U2 永久地而非显眼地出错：

- **`ck_related_keys_length` 从重建后的表中省略**（裁决 R12）。`database.py` 里现有的
  注释写明 CHECK 只作用于新建数据库，既有数据库依赖的是 `_parse_related_keys` 里的
  解析侧上限，所以省略它会让重建后的表与它替换掉的那张行为一致。于是 U2 只改唯一性，
  别的一概不改，这正是一个「放宽约束」的迁移该做的事。`substr` 截断被直接否决 ——
  在唯一性迁移中静默销毁数据是它绝不能做的事 —— 而「先扫描再拒绝」也被否决，因为那
  仍然会阻塞启动。
- **幂等性闸门是列清单比较，不是名字检查**（N5）。SQLite 里一个带名字的表级 `UNIQUE`
  会产生 `sqlite_autoindex_<table>_1`，其 `origin='u'`，而**名字 `uq_memory_key_scope`
  被丢弃** —— 它永远不会出现在 `PRAGMA index_list` 里。所以基于名字的闸门永远匹配不上，
  这次迁移会在**每一次** `init_db()` 时重建一张共享表，永远如此，而且没有任何报错可以
  察觉。闸门必须枚举 `PRAGMA index_list(memory_metadata)`，保留 `origin='u'` 的行，并把
  每一行的 `PRAGMA index_info` 列清单与 `('key','scope','scope_id','source_kind')` 比较。
- **索引重建的顺序必须被钉死**（N6）。`idx_memory_scope`、`idx_memory_updated` 和
  `idx_memory_type` 是在 `database.py:386`、`:389`、`:392` 由**另一个**幂等的
  `_migrate_memory_indexes()` 用 `CREATE INDEX IF NOT EXISTS` 创建的。如果重建跑在那个
  函数**之前**，就不必重建它们；如果跑在**之后**，就必须把三个都重建，否则它们会被
  悄无声息地丢失直到下次进程启动。位置要显式钉住。

**测试。** 新建数据库；改动之前创建的数据库；`init_db()` 两次是空操作**且不会发生第二
次重建**（N5 断言 —— 数重建的次数，不要只检查最终状态）；放宽后的约束拒绝重复的
`(key, scope, scope_id, 'native')`；放宽之后重复的 native 键**仍然**被拒绝（抓住可空
错误的断言）；迁移之后三个二级索引在新建库和既有库上都在（N6）；重建后的表不带
`ck_related_keys_length`，且一个超长的 `related_keys` 值能原样挺过重建（R12）；以及
十七处位置每一处都带着它的谓词。

### U3 — `vault-parse`

**交付。** `parser.py`、`identity.py`、`links.py`。全部是纯函数：不碰文件系统，不碰
数据库。带字节上限的 frontmatter 解析、安全加载器、锚点/别名拒绝。`museloop` 块的校验
**导入** `memory_relationship_service` 里的 `VALID_TYPES`、`VALID_STATUSES`、
`VALID_ORIGINS`，而不是重新声明它们。`museloop_key` 的提取，以及映射相对的、从路径
派生的兜底**并带上它稳定的摘要后缀**（F14 —— 没有它，`_sanitize_key` 的 60 字符截断
会让嵌套目录里长标题的笔记悄无声息地碰撞）。`note_uid` 的派生。Wiki 链接解析到五种
结果之一。写者后续会用的 frontmatter 区域保留映射。

**一并交付（裁决 R5）。** `secret_detected` 这个 finding 代码，以及基于纯
`scan_for_secrets` 的分类，这样索引时闸门的判定就是一个可测试的内容函数，没有任何
I/O。严重级别是**依赖映射的** —— `secret_gate: "reject"` 下是 `error`，`"warn"` 下是
`warn` —— 这一点在词汇表里是独一份的，所以 `findings.py` 必须为这一个代码把严重级别建模
成配置的函数，而不是常量。

**不交付。** 从磁盘读文件。写任何东西。

### U4 — `vault-scan`

**交付。** `scan.py`。有序遍历、排除项应用、总是排除的路径、通过
`memory_reconciliation._first_symlink_component` 拒绝符号链接、**拒绝硬链接**
（`st_nlink > 1`，配合按映射的 `allow_hardlinks` 逃生口）、`max_note_bytes` 与
`max_notes`、双次 stat 的稳定性检查、同步冲突文件名的拒绝、UTF-8 严格性、哈希前的
行尾归一化、`content_sha256` 与 `frontmatter_sha256`。一个冻结的确定性 `ScanReport`。
**以及索引时的密钥闸门**（裁决 R5）：每个候选的正文都会过一遍 `scan_for_secrets`，命中
则在 `reject` 下隔离该笔记，或在 `warn` 下记录该 finding。它之所以跑在这里而不是读取
时，是因为它是内容的纯函数 —— 每次读取都免费，只在内容哈希变化时重跑，而且在
`rebuild` 下是确定性的。

**不交付。** 任何数据库写入。任何 vault 写入。

**F16 义务。** `scan.py` 拥有自己的 `open()` 落地点，并在每个落地点旁边内联地重新断言
`real_path.startswith(root + os.sep)`，采用单一的肯定形式，接收和返回裸 `str`。

### U5 — `vault-reconcile`

**交付。** `reconcile.py`、`binding.py`、`status.py`。计划与应用。重命名吸收。向
`vault_note`、`vault_finding`、`vault_note_alias`、`memory_metadata`
（`source_kind='vault'`）的 upsert，以及 `origin="vault"` 边的 `replace_set`。带作用域
删除的全量重建路径。冻结的报告。往 `NOWAIT_AUDIT_EVENTS` 里新增三个审计事件：
`vault_reconcile_completed`、`vault_note_quarantined` 和 `vault_secret_quarantined`。
注册刻意先于发出：否则封闭的审计白名单会悄无声息地丢掉一个事件。`VALID_ORIGINS` 里的
`origin = "vault"` 及其另外两处枚举位置。`binding.resolve()` 里**别名感知的 `scope_id`
规范化**，外加孤儿映射和 `unmapped_project_write` 的警告（F13）。

**R15 归属划分。** U2 拥有全部十七处位置上的每一个 `source_kind` 谓词，包括
`wiki_lint.py`、`wiki_healer.py` 和 `promotion_service.py` 里的谓词。U5 拥有下面这些
不同的行为性拒绝以及 `binding.py`。`cleanup_service.py` 不是谓词位置。

- `wiki_healer.py` —— 早期拒绝 vault 绑定的作用域。否则 `museloop memory heal --apply`
  会为一个原生路径已不存在的笔记走到 `_delete_row`（第 306 行）：没有文件被 unlink，
  但**元数据行被删除** —— 这是凭 LLM 的判断对用户 vault 笔记的一次静默取消索引。今天不可
  达，纯粹是侥幸。
- `cleanup_service.py` —— 拒绝 vault 绑定的作用域。否则保留期清理会解析一份过期的原生
  `index.md` 并在第 195 行调用 `forget()`，在一个曾经是原生的作用域上按 90 天保留期
  无人值守地给 vault 行取消索引。
- `binding.py` —— 以别名感知方式解析映射，并为孤儿映射、cwd 哈希项目 scope id 和未映射
  的项目写入提供无内容的警告。

**放置说明。** 评审说「在 U7 之前修掉 N1」；它实际落在 U5 里，那严格来说更早。U5 是
vault 的 `memory_metadata` 行首次存在的地方，所以任何更晚的放置都会留下一个窗口；而这处
改动与其他三个守卫属于同一类，所以它应该出现在同一份评审清单上。*可利用*的窗口要稍晚
才打开 —— `DEFAULT_MIN_ACCESS_COUNT` 是 3，而一个 vault 行在 U6 出现召回之前达不到 3 ——
所以放在 U5 是在窗口打开之前就把它堵上。**一个降低可能性而不降低严重程度的缓解因素：**
vault 的 `Memory` builder 会把缺失的 `museloop.type` 默认为 `reference`，而
`PROMOTABLE_TYPES` 是 `("feedback","project")`，所以利用它需要一个带显式
`museloop.type: project` 或 `museloop.type: feedback` 的笔记。

**不交付。** 对 `recall()`、`store()` 或注入的任何改动。在这个单元之后，派生状态可以
构建和重建，而没有任何东西去读它。

**U5 可以假定 lint 子系统是能用的。** `main` 在 `6c890ca` —— 正是本单元的基线 ——
上的 CI **连续三次运行都是绿的**。早前的一份简报把 lint、heal 和图缓存子系统描述为
「在 `main` 上已经是红的」；那是对某台开发机的一次测量，不是对代码树的测量，已经被撤回。
U5 的契约要针对一个能正常工作的子系统来写：不存在「尽力而为而且可能已经死了」这种
余地。

**每个守卫仍然要有它自己的、在当前代码树上就能通过的新测试。** 原因不是子系统的健康
状况，而是断言所在的位置。`TestMemoryHeal` 和 `test_wiki_lint.py` **在实现者的机器上**
可能因为本地环境原因而是红的，而一个塞进某个在到达断言之前就报错的类里的断言，可能
显得被覆盖了却从未真正执行。所以这四个守卫每一个都需要一个位于新文件里的全新测试
函数，在本地和 CI 里都是绿的。这个要求独立于基线问题，并且在基线被纠正后依然成立。

**身份差异是一道闸门，不是建议 —— 而且调用方式是闸门的一部分。** 本地失败集合是
**依赖调用方式的**：单独跑那四个受影响的文件会产生 25 个失败，而同样的文件在完整运行中
只产生 18 个。一个用一种方式测量、却与另一种方式测量的集合比较，会制造出幽灵回归，这
比没有基线还糟。所以 U5 记录**产生这些失败的身份标识和确切的命令**，用**与 CI 完全一致
的调用方式**取基线，并用同样的调用方式来比较。

**CI 是仲裁者。** 开发机上的红色本地运行是一个**应当被当作本地环境产物来诊断的**
东西 —— 观察到的两个失败是时间戳渲染测试
（`TestT3DetectedAtVisible::test_cli_json_uses_iso8601_z_suffix`、
`test_cli_table_renders_detected_at`），与时区或库版本差异相符，而不是逻辑坏了。
它绝不该在 vault 的 pull request 里被「修好」：在那里修一个无关的子系统会让 diff 变得
无法评审，而且如果失败是环境性的，那就没有什么可修的。

**关注项。** `AUDIT_EVENT_WHITELIST` 是封闭的 —— 未列出的事件会被悄无声息地丢掉，
那会让「无内容审计」的断言空洞地通过。在三个事件的 U5-B 发出位置之前注册全部三个事件
（`vault_reconcile_completed`、`vault_note_quarantined`、`vault_secret_quarantined`）；
注册和发出不必落在同一个提交里。重建确定性测试落在这里，那份双组 dump 与
[test-strategy.md](test-strategy.md) 里拆开的部分对应。

### U6 — `vault-recall`

**交付。** `services/vault/reader.py` —— **候选收口点**：
`resolve_candidates()` 及其无默认值的 `require_injectable` 参数、`load_candidate()`，
以及 **vault 的 `Memory` builder**。

这个 builder 不是可选的点缀。`_parse_wiki_file`（第 2601 行）执行
`timestamps = re.findall(r"## (\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z)", ...)`，然后
`if not timestamps: return None`，而**两处**回读都丢弃了假值结果 —— `_metadata_recall`
里的第 2237 行和 `_bm25_search` 里的第 2470 行。一篇普通的 Obsidian 笔记会被发现、被
排序，然后被扔掉，这让 AC3 和 AC4 无法达成。builder 必须接进**两处**位置，字段映射见
[design.md](design.md)，而且 vault 那两条分支绝不能调用 `_parse_wiki_file`。

一并交付：`MemoryService` 在 `recall()` 里咨询 `binding.py`；一个新增的 `_resolve_sources()`
**并排放在**未改动的 `_get_search_dirs()` 旁边；`_metadata_recall` 的 vault 分支；
`_bm25_search` 和 `_bm25_relevance` 的语料库提供方参数化，**加上 `_apply_sort_and_increment`
上的尾部关键字参数** —— 它是 `_bm25_relevance` 唯一的调用方（第 1997 行），因此无法回避 ——
第 1 次修订既声称语料库已参数化，又声称这个方法没有改动，而两者不可能同时为真；vault
BM25 分支上每个候选只读一次（T2-minor）；vault 的相关扩展走收口点（F8）；读取时在落地
点旁内联地重新收敛；正文预算与 `token_estimate`（F15）；新鲜度打戳；`Memory`、
`MemorySummary` 和 `MemoryDetail` 上的 `source_kind`、`source_path`、`indexed_at`、
`index_freshness`、`content_truncated`，以及 MCP `memory_recall` 映射里的对应字段；还有
`export_memories()` 里对 vault 绑定作用域的 **OKF 导出拒绝**（今天 `_collect_topics` 会
遍历原生路径，悄无声息地产出一个空包）。

**诚实的「逐字节相同」说法（F7）。** `_get_search_dirs` 被**原样保留**。既有方法上
每一个新参数都是一个**尾部关键字参数，且默认值保持原生行为**，不使用它的调用保持原样，
而不是显式传一个 `None`。这让既有的召回测试无需修改就能通过，这是比改过断言更强的
证据。

**关注项。** `_bm25_relevance` 的 docstring 解释了为什么语料库必须是完整的文档总体 ——
一个只含候选的语料库在每个候选都包含查询词时会让 IDF 塌缩；vault 提供方必须产出整个
已索引作用域。在改动任何与注入相邻的签名之前，先 grep 那些**替换**该函数而不是调用它的
代码：这个套件里有一个模块级 monkeypatch，给
`terminal_service.inject_memory_context` 赋了一个双参数 lambda。

**F16 义务。** `reader.py` 拥有每一个可被污点到达的读取落地点，守卫就内联其中，并返回
`Memory` 或字节，绝不返回路径。

**收口点不变式由一条静态断言来强制，而不是由消费者清单**（N1/N3）。第 2 次修订枚举了
五个消费者并声称闸门是穷尽的；评审随后又发现了扫描漏掉的两条读取路径 ——
`promotion_service` 和 `_candidate_keys_for_topic`。一份枚举的好坏只取决于它背后那次
扫描，所以 U6 往 `test_no_enumeration_outside_scan.py` 里补充：

> `reader.py` 以外的任何模块都不得对源自 `memory_metadata.file_path` 的值调用 `open`
> 或 `read_text`。

消费者清单在 [design.md](design.md) 里以**非规范性的导览**形式保留 —— 那是今天存在的
东西 —— 而断言才是未来作者的新读取路径会撞上的东西。「可证明而非断言」这件事，只有在
这种形式下才真的可证明。

**N3 —— 第十六处位置。** `_candidate_keys_for_topic`（`memory_service.py:1388`）按作用域
加 scope_id 过滤，没有 `source_kind`，还有 `.limit(200)`，它喂给 `find_related` 和 LLM
编译器的候选集合。没有这个谓词，一条 **native** 记忆的编译过程就可能把 **vault** 键当作
相关候选收到，并把一个 vault 键写进 native 行的 `related_keys` —— 反过来也一样 ——
之后这种污染会流入 `_expand_related` 在 `:1691-1693` 的旧版兜底。与其他位置不同，这一处
既非「只服务 native」也非「绑定感知」：它必须过滤到与它正在计算候选的那个 topic
**相同**的后端，因为它的用途是语料库内部的相关性。

### U7 — `vault-inject-gate`

**交付。** 两个注入入口处的 `require_injectable` 推导，以及关闭 F1 的 curator 闸门：

- `get_memory_context_for_terminal` 把 `require_injectable=True` 传进收口点，第 2854 行
  的相关扇出也包括在内。
- **一个解析出的终端上下文是注入 curator 的召回，同样传 `require_injectable=True`**
  （裁决 R1）。`get_curated_memory_context` 已经通过
  `_find_context_manager_terminal(session_name)` 定位 curator；curator 是靠它的
  `agent_profile` 识别的。
- **curator 无法识别时 fail closed**：不派发，回退到带闸门的确定性 builder。
- 指明可注入映射的 `status` 警告行。

**为什么它不再是一个小单元。** 第 1 次修订把它估得很小，因为它以为 builder 里一个
过滤器就够了。事实并非如此：`terminal_service.inject_memory_context`（第 118 行）调用
`get_curated_memory_context`（第 135 行），而后者**成功路径在第 2972 行返回 curator 的
原始块**，只有**它的兜底在第 2976 行**才到达那个带闸门的 builder。

**关注项。** `_is_memory_enabled()` 是 `get_curated_memory_context` 的第一行；不允许有
任何新路径绕过它。任何未来的冻结记忆注入分支都必须以 `require_injectable=True` 走
收口点。

### U8 — `vault-write`

**交付。** `writer.py`：`store()` 按绑定分支；在 `managed_folder` 下的
`safe_join_under_base` 组装；vault 密钥闸门；`locked_atomic_rewrite`，锁文件和临时文件
都放在 museloop 拥有的位置；frontmatter 合并时**逐字**重发原始 frontmatter 的**文本
区域**，除了 `museloop` 块；锁内可见失败的 `content_sha256` 冲突检查；写后单笔记刷新会
抛出既有的 `MemoryPartialWriteError` 形态。

**外加 `forget()` 契约变更**（F11、裁决 R3）。`forget()` 返回一个冻结的 `ForgetResult`，
其 `__bool__` 返回原先的布尔值，所以全部七处既有调用点 —— `cli/commands/memory.py:215`
和 `:256`、`api/main.py:6849` 和 `:6904`、`mcp_server/server.py:2066`、
`cleanup_service.py:195`、`memory_archive/okf.py:366` —— 都无需改动即可保持行为一致。
它增加了 `action`（`deleted` | `deindexed` | `absent`）、`source_kind` 和 `path`。MCP 的
`memory_forget` 保留 `deleted`，增加 `action` 和 `path`，而且**它的 docstring 不再声称
「Deletes the wiki topic file」** —— 今天在那句 docstring 之下它返回的是
`{"deleted": true}`，于是 agent 被告知删掉了一个文件，其实并没有。**两份
`skills/museloop-memory/SKILL.md` 副本**的 Forget 章节都要更正，通过
`python scripts/sync_skills.py` 编辑。

**约束。** 原生的 `store()` 那条分支保持逐字节相同。

**F13 的后续。** U8 拥有 `record_unmapped_project_write()` 调用点，以及是否做持久化记录的
决策。U5 的计数器今天刻意是进程内的，所以它没法由一个独立的
`museloop memory vault status` 进程作为持久值呈现出来。

**F16 义务。** `writer.py` 拥有每一个写入落地点，守卫就内联其中。

### U9 — `vault-graph`

**交付。** `MemoryGraphProvider` 从**收口点**取它的节点集合，带着召回所用的同一个
`status='indexed'` 谓词。`is_vault` 节点属性。而且 `GraphView.meta` 报告缺失的 lint
增强时给出一个**有区分的原因**，而不是笼统的「unavailable」：`disabled_by_setting`
（既有的 `is_memory_lint_enabled` 路径）、`unavailable_vault`（这个作用域是 vault 支持的，
所以 `wiki_lint` 的 `MEMORY_BASE_DIR` 包含性检查按构造把它的行丢掉了 —— 这是首个发布
版本里一道永久的设计边界）、或者 `failed`（既有的 `meta["lint_error"]` 路径）。第 2 次
修订把第二种和第三种混为一谈，于是读者无法区分一个刻意的边界和一个活的故障。
`graph/providers/memory.py:82-95` 处的 `disabled_enrichments` 形态就是如何报告这件事的
先例。

注意这**没有**修的是什么。`_build` 那个宽泛的 `except Exception` →
`meta["lint_error"]` 确实是优雅降级，而且目前在 `main` 上**没有**被触发（CI 在
`6c890ca` 是绿的），所以并不存在一个既有的静默掩盖问题供这次改动去延伸。三种原因的
划分本身就值得做：vault 用户应当看到一道永久的设计边界，原生用户应当看到一个故障，
而一个不作区分的「unavailable」说不出是哪一个。

**不交付。** 任何新的 `EdgeType`，所以 `museloop_mcp_apps/src/graph/types.ts` 和 web 端的
图组件都不动。**也不交付 `quarantined` 节点属性** —— 第 1 次修订提议过，那正是泄漏：
`Node.label` 就是键，一个从路径派生的键编码了目录结构，所以一个被隔离的节点会发布一篇
刻意不可召回的笔记的路径和标题。任何节点或边属性里都不出现 `vault_relpath` 或任何
路径形状的值。

**安全评审，而且必须落在 U7 之后。** 见
[属于策略而非便利的顺序约束](#属于策略而非便利的顺序约束)。

**关注项。** 保留既有约束：关系读取发生在 **`wiki_lint.run_lint` 之后** —— 那次调用
上方的注释记录了一个曾经被修过的真实 bug。

### U10 — `vault-migrate`

**交付。** `migrate.py`。先 dry-run 的原生作用域迁移进托管文件夹。可表示元数据的映射。
一份形似 OKF `ImportReport` 的有损字段报告。`--delete-source` 放在 `--apply` 之后，
外加第二次确认。

**按名字报告的有损字段：** `access_count`、`last_accessed_at`、`last_compiled_at`、
`source_provider`、`source_terminal_id`、旧的 `related_keys` 文本列，以及超出托管笔记
容量的只追加段落历史。有类型的 `memory_relationships` 行**是**可表示的，会迁移进
`museloop.links`。

**为什么有 R2。** 没有放宽后的约束，`migrate` 不带 `--delete-source` 会按设计保留键，
于是每一条迁移过来的记忆都会与它的原生原件碰撞，默认的迁移模式就没法用 —— 这正是
「拒绝碰撞的键」被否决的原因。

### U11 — `vault-cli`

**交付。** `museloop memory vault {status,scan,reconcile,rebuild,migrate}`。只读的
`GET /memory/vault/status`。**以及 `tui/src/catalog.rs` 的改动。**

**不交付。** 任何 MCP 工具。一个能触发 vault 重扫的 agent，可以让 museloop 按操作员
没有选择的周期去读文件。

### U12 — `vault-docs`

**交付。** 一份新的 `docs/obsidian-vault.md`，逐字收录受支持边界表、两条策略的解释、
完整的带注释配置示例、`project_id` 固定建议，以及有记录的行为差异（`forget()` 会取消
索引；`rebuild` 会重置 vault 的访问计数；导出拒绝 vault 作用域）。对既有
`docs/memory.md` 的修改（`vault` 这个 origin 以及指向新页面的链接）和对
`docs/configuration.md` 的修改（`memory.vault` 块和一行 `MUSELOOP_MEMORY_VAULT_ENABLED`）。
U1 拥有 `docs/configuration.md` 的 **Memory** 章节及其配置界面；U12 拥有完整的面向用户的
vault 文档。`docs/settings.md` 是一个三行的「本文档已迁移」存根，不是 vault 文档的目标。
两份 `SKILL.md` 副本里的 vault 章节通过 `scripts/sync_skills.py` 同步。

**对评审的修正：** `docs/settings.md` 和 `docs/configuration.md` 已在这个 worktree 中核实
存在。两者都不是被创建的。

**关注项。** `scripts/validate_markdown_links.py` 会校验每个**被 git 跟踪的** `.md` 里的
本地链接和标题片段，所以每个相对链接和锚点在提交后都必须能解析。

## 安全敏感单元

**八个**单元会获得一次独立的安全评审，与功能评审分开。

| 单元 | 评审必须确认什么 |
| --- | --- |
| U1 `vault-config` | `root` 通过 `resolve_and_validate_path`；与 `MEMORY_BASE_DIR`、`MUSELOOP_HOME_DIR` 或图导出根无重叠；映射之间不能重叠；`federated`/`session` 不可映射；没有 `index` 却有 `inject` 被拒绝；**`secret_gate` 缺失时默认为 `reject`，而 `warn` + `inject: true` 会发出警告而不是悄无声息地放行**（R14）；没有哪个路径能通过环境变量设定；每条规则都是拒绝而不是净化；边界不可禁用；**以及只读映射的文件夹不受字符集限制，而 `managed_folder` 受限制** |
| U2 `vault-schema` | `source_kind` 带服务端默认值且 NOT NULL，所以放宽后的 UNIQUE 索引是穷尽的；放宽之后重复的 **native** 键仍被拒绝；表重建是事务性的；**幂等性闸门比较的是索引的列清单，不是约束名**（N5），且第二次 `init_db()` 不会发生第二次重建；三个二级索引都还在（N6）；`ck_related_keys_length` 不存在且没有数据被截断（R12）；全部**十七**处位置都带着谓词；只服务 native 的消费者按 `source_kind = 'native'` 过滤 |
| U5 `vault-reconcile` | **那三个行为性拒绝都存在且有效** —— `wiki_healer` 的早期拒绝、`cleanup_service` 的拒绝，以及 `binding.py` 的警告/拒绝界面。U2 拥有重叠的 `wiki_lint`、`wiki_healer` 和 `promotion_service` 位置上的 native 谓词；每个守卫测试在当前代码树上都是绿的，而不是塞在一个本来就是红的类里的断言。重建的删除按 `source_kind`/`origin` 限定作用域；三个审计事件都在 `NOWAIT_AUDIT_EVENTS` 里；索引时的密钥闸门在 `reject` 下隔离，且它的 finding 只带模式名 |
| U3 `vault-parse` | frontmatter 在解析**之前**就做大小上限；安全加载器；拒绝 YAML 锚点和别名；`museloop.links` 有上限；分类法是导入而不是重新声明；非法值走隔离而不是取默认值；`museloop.key` 不符合随包发布的字符集时被拒绝；派生出的键在构造上就有长度上限，所以截断不可能决定身份；没有任何解析出的值被插进提示词 |
| U4 `vault-scan` | 拒绝符号链接组件；**拒绝硬链接**；总是排除的路径无条件生效；排除项在任何 open **之前**应用；稳定性检查不会被同尺寸写入绕过；非 UTF-8 被隔离；上限被执行；**F16 —— 这个模块拥有自己的 open 落地点，守卫以内联的单一肯定形式存在，传入裸 `str`** |
| U6 `vault-recall` | 收敛在**落地点旁内联地**重新断言，独立于该行；失败的行被跳过并记录，而不是抛错；被隔离的笔记不能成为候选；作用域过滤不变；API 只携带 vault 相对路径；`require_injectable` 没有默认值；正文预算在 builder 里被执行；**F16 同上** |
| U7 `vault-inject-gate` | 注入默认拒绝；**被把关的是 curator 的召回输入，而不是它的输出**；无法识别的 curator 会回退而不是派发；无法解析的绑定会排除该候选；第 2854 行的相关扇出被把关；`_is_memory_enabled()` 未被绕过 |
| U8 `vault-write` | 每个目标都在 `managed_folder` 下组装；不可写的映射会失败而不是回退；密钥闸门会运行；锁文件和临时文件都在 vault 之外；冲突检查在锁内；只有 `museloop` 这个 frontmatter 键被重写；`forget()` 从不 unlink；**F16 同上** |
| U9 `vault-graph` | 节点集合使用带 `status='indexed'` 的收口点；**没有 quarantined 节点**；没有路径形状的属性；没有新的 `EdgeType`；落在 U7 之后 |

每次安全评审都包含一次**带牙齿的测试**：去掉守卫、植入攻击、确认泄漏、恢复、确认泄漏
消失，并确认之后 `git diff` 是空的。具体的带牙齿测试在
[test-strategy.md](test-strategy.md) 里。

## 跨语言与枚举集合的义务

| 集合 | 位置 | 义务 |
| --- | --- | --- |
| CLI 命令目录 | `tui/src/catalog.rs` —— `CommandId`、`COMMAND_COUNT`（写入时 69，今天 `main` 上是 70）、`DISPLAY_ORDER`（长度即类型）、两处穷尽匹配、模块 doc 注释里硬编码的计数 | 五个新叶子意味着合并 `main` 之后 `COMMAND_COUNT` 变成 75，且每一处都要改，在 U11 的 pull request 里。`test/test_command_catalog_matches_click.py` 在**两个方向**上都断言一致性 |
| Rust TUI 构建 | `tui/` | U11 运行 `cargo fmt --check`、`cargo clippy --locked --all-targets -- -D warnings`、`cargo test --locked` |
| **面向 agent 的记忆契约** | **`skills/museloop-memory/SKILL.md` 与 `src/museloop/skills/museloop-memory/SKILL.md`** | 两份副本都存在，并由 `test/test_skill_packaging_parity.py` 通过 `filecmp.cmp` 保持**逐字节相同**；用 `python scripts/sync_skills.py` 同步。只改其中一份会让测试套件变红。它的 Forget 章节把 `memory_forget` 描述成删除 topic 文件，而裁决 R3 让这个说法变成错的 —— U8 更正它，U12 加上 vault 章节。第 1 次修订完全没提 skills |
| 关系来源 | `memory_relationship_service.py:55`；`database.py:169` 处的注释；`docs/memory.md:301` | U5 给三处都加上 `vault`。它**不得**碰 `_backfill_legacy_related_keys`，其源文本的哈希记在 `test/clients/test_memory_relationships_migration.py:119` |
| 边类型 | `graph/models.py` 的 `EdgeType`；`museloop_mcp_apps/src/graph/types.ts:13`；web 和 MCP-apps 的图测试 | **不变。** 它是一个 origin，不是一个类型。写在这里是为了不让任何人「顺手」加一个 |
| 审计事件 | `audit_log.py` 的 `SYNC_AUDIT_EVENTS` / `NOWAIT_AUDIT_EVENTS`，并入封闭的 `AUDIT_EVENT_WHITELIST` | U5 注册三个：`vault_reconcile_completed`、`vault_note_quarantined` 和 `vault_secret_quarantined`。注册先于 U5-B 的发出，因为未列出的事件会被悄无声息地丢掉，那样审计断言就会空洞地通过 |
| `memory_metadata` 的列与约束 | 该模型；三道 `PRAGMA table_info(memory_metadata)` 闸门；`docs/memory.md`；**以及横跨 `memory_service.py`、`memory_reconciliation.py`、`memory_relationship_service.py`、`wiki_healer.py`、`promotion_service.py` 和 `wiki_lint.py` 的十七处「键加作用域」查询位置** | U2。已核实：这张表上**没有** `_REQUIRED_*_COLUMNS` 相等性守卫，所以漏掉一处位置不会有什么大声失败。第 2 次修订的清单是 13 处且引用错了一行；第 3 次修订新增四处并更正一处 |
| 密钥闸门的执行点 | `store()` 的 federated 分支（既有）；OKF 导出（既有）；**现在还有 reconcile**（裁决 R5）。一个 `mappings[].secret_gate` 键同时管着写入点和索引点 | U3 定义 finding，U4 在扫描时应用它，U1 校验枚举 |
| `forget()` 返回契约 | `memory_service.py:2658`；七处调用点；`mcp_server/server.py:2047-2076` 的 docstring 与响应；两份 `SKILL.md` 副本 | U8。`__bool__` 是让那七处调用点无需改动的原因 |
| 记忆设置键 | `get_memory_settings()` 的默认值；`set_memory_setting()` 的封闭白名单；`config_service.MemoryConfig`；`ENV_REGISTRY`；`docs/configuration.md` | U1 增加嵌套的 `vault` 对象、一个环境变量，以及 `docs/configuration.md` 的 Memory 章节。`set_memory_setting()` 刻意不增加 vault 键；面向用户的 vault 文档由 U12 拥有 |
| Findings 词汇表 | 仅 `services/vault/findings.py` | 一个模块，所以解析器、解析器、状态视图和文档之间不会漂移 |

## 建议的 pull request 顺序

1. **U2 `vault-schema`** —— 第一个，单独提交，评审最严。它是唯一碰到共享表的单元，
   而可空判别列这个错误属于那种能通过所有测试却移除了一个不变式的错误。
2. **U1 `vault-config`** —— 安全边界，diff 里没有别的东西。
3. **U3 `vault-parse`** —— 不可信解析，diff 里没有 I/O。
4. **U4 `vault-scan`** —— 遍历、符号链接和硬链接评审。
5. **U5 `vault-reconcile`** —— 之后，派生状态可以确定性地构建和重建，而且没有任何东西
   去读它。带着那些行为性的维护拒绝，而 U2 的谓词在任何 vault 行可读之前就把只服务
   native 的路径隔离开。第一个价值演示检查点。
6. **U6 `vault-recall`** —— 第一个对已配置用户改变行为的单元。AC3 和 AC4 在这里成立，
   而且只是因为 vault 的 `Memory` builder。
7. **U7 `vault-inject-gate`** —— 紧跟 U6。策略约束。
8. **U9 `vault-graph`** —— 在 U7 之后。策略约束。
9. **U8 `vault-write`** —— AC7、AC8，以及 `forget()` 契约。
10. **U10 `vault-migrate`** —— AC12。
11. **U11 `vault-cli`** —— AC5 的可观测性那一半，加上 Rust 目录。
12. **U12 `vault-docs`**。

U9 从「U5 之后的任何时间」变成了一个固定位置。这是认真对待 `Node.label` 作为暴露面所
带来的可见后果。

## 刻意不放进首个发布版本的东西

- **文件监视器。** 非目标。
- **多个 vault。** [adr-002-vault-cardinality.md](adr-002-vault-cardinality.md)。
- **向任何可写映射的写入，而不是只向一个托管文件夹写。**
  [adr-003-read-and-write-surface.md](adr-003-read-and-write-surface.md)。
- **`museloop memory vault adopt`**，即往一篇非托管笔记里审计式地单次写入
  `museloop.key`。
  [adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)。
  第二个发布版本最强的候选。
- **frontmatter 里的按笔记注入退出开关。**
  [adr-005-index-vs-injection-policies.md](adr-005-index-vs-injection-policies.md)。
- **块引用和标题锚点解析；嵌入内联；Dataview 解释。**
  [adr-004-supported-markdown-boundary.md](adr-004-supported-markdown-boundary.md)。
- **vault 配置的 CLI 或 HTTP 设置接口。**
  [adr-007-configuration-surface.md](adr-007-configuration-surface.md)。
- **reconcile 的 MCP 工具。** U11 的注记。
- **仓库文件里的按项目 vault 配置。**
  [adr-007-configuration-surface.md](adr-007-configuration-surface.md) 的备选 D。
- **vault 绑定作用域的 OKF 导出。** 被拒绝而不是被教会去认识这种绑定，因为教会它会
  造出通往 vault 的第二条读取路径，从而多出一个收口点消费者。见
  [design.md](design.md) 里的开放问题 3。
- **vault 绑定作用域的 lint 增强。** 在 `GraphView.meta` 里报告为不可用，而不是让它能
  工作，因为 `wiki_lint` 的检测器是通过 `MEMORY_BASE_DIR` 的包含性检查读正文的。已反映
  在 [traceability.md](traceability.md) 里。
