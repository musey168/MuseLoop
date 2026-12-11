# 测试策略：fixture vault 与逐标准的覆盖

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#644](https://github.com/musey168/museloop/issues/644)
**状态：** 规划记录。尚未编写任何测试。
**修订：** 第 3 版，已修订 —— 增加静态收口点断言、索引期密钥测试、U5 基线闸门，并把确定性完整性检查变成硬失败。在主管修正测试基线前提后修订：**`main` 上 `6c890ca` 的 CI 是绿的**，那 20 个本地失败是本地环境造成的假象。
**相关：** [design.md](design.md)、[implementation-boundaries.md](implementation-boundaries.md)、[traceability.md](traceability.md)

---

## 目录

1. [关于被测 vault 的硬规则](#关于被测-vault-的硬规则)
2. [第 3 版的修改](#第-3-版的修改)
3. [为什么 fixture vault 用代码构建](#为什么-fixture-vault-用代码构建)
4. [fixture vault 的内容](#fixture-vault-的内容)
5. [测试文件布局](#测试文件布局)
6. [逐验收标准的覆盖](#逐验收标准的覆盖)
7. [有牙齿的测试](#有牙齿的测试)
8. [确定性证明](#确定性证明)
9. [并发测试](#并发测试)
10. [本功能会触发的既有守卫测试](#本功能会触发的既有守卫测试)
11. [验证命令](#验证命令)

---

## 关于被测 vault 的硬规则

**本功能中任何测试、fixture、脚本、示例、默认值、文档片段或开发者指令，都不得引用、读取、索引或指向真实的个人 Obsidian vault。** 整个测试面都针对一个一次性的 vault：测试套件在 pytest 的 `tmp_path` 中构建它，然后丢弃。

以三种方式强制，而不只是写明：

- 没有已提交的 vault 内容。磁盘上不存在一棵 `.md` fixture 树可供意外扩大；vault 由一个工厂在测试时物化出来。
- `test/test_fixtures_no_personal_pii.py` 已经会让 CI 在 `test/` 下任何 `fixtures/` 目录中出现个人 provider 邮箱地址时失败。工厂写入的每个地址都是 `user@example.com`。
- 工厂自身测试中的一条专门断言：它创建的每条路径都在给它的 `tmp_path` 之下，而且它**拒绝一个非空的根目录**。一个可以被指向某个已填充目录的工厂，同样可以被指向一个真实 vault。

文档承载同一条规则：`docs/obsidian-vault.md` 不得把「在你自己 vault 上试试」当作第一步。建议的第一步是 `museloop memory vault scan --dry-run`，它不写任何东西。

## 第 3 版的修改

| 修改 | 驱动因素 |
| --- | --- |
| 一条**静态断言**取代了「五个消费者」的枚举，成为收口点的强制机制：`reader.py` 之外的任何模块都不得 `open`/`read_text` 一个源自 `memory_metadata.file_path` 的值。N1 与 N3 正是它被需要的证明 —— 两者都是既有的读取路径，重新读一遍消费者枚举是抓不到它们的 | 评审的框定方式 |
| 为**索引期密钥闸门**在 `reject` 与 `warn` 两种模式下新增测试，并测试发现项只携带模式**名** | 裁定 R5 |
| 为 **N1** 新增一个「有牙齿的测试」：移除 `promotion_service` 的谓词，植入一条 `museloop.type: project` 的 vault 笔记并召回三次，确认其内容抵达某个 profile 的 learned-patterns 段 | N1 |
| 新增 **N3** 跨后端污染 `related_keys` 的测试 | N3 |
| **U5 的身份差异变成一道闸门**，并记录基线身份**与确切的调用方式**。CI 是裁判；本地跑出红是本地环境的假象，要去诊断，绝不能在一个 vault PR 里「修掉」 | 主管基线，已修订 |
| U5 的三个行为性拒绝与重叠的 U2 原生谓词，各自拥有**自己的、在当前代码树上为绿的测试**，而不是塞进一个已经是红的测试类里的断言 | R15 |
| 确定性的**完整性检查对未分类的列是硬测试失败**，绝不是警告 | 裁定 R6 |
| 新增 U2 测试：第二次 `init_db()` 不触发第二次重建（N5），三个二级索引都存活（N6），重建后的表没有数据被截断、也没有 CHECK（R12） | N5、N6、R12 |

### 第 2 版的修改

| 修改 | 驱动因素 |
| --- | --- |
| fixture 语料在目录和笔记中都增加了**带空格、撇号、逗号、括号和非 ASCII 字符的名字**。第 1 版的语料全是 ASCII 安全的，而这恰恰是它会一路通过、而设计中 `safe_join_under_base` 的选择却会拒绝真实 vault 的原因 | 定向修复 D1 |
| `build_vault_fixture` 获得一个 **`fixed_mtimes` 参数**，按一张常量表套用 `os.utime`，而不稳定的情形获得一个显式的**读中变更钩子**，而不是依赖自然的 mtime 漂移 | 定向修复 D2 |
| 确定性导出**拆分**为字节相等的列组与结构化的列组。第 1 版那句「规范导出不排除任何东西」让测试无法通过 —— `MemoryRelationshipModel.id` 是服务方铸出的 `uuid4` —— 而一个无法通过的绝对命题比一个拆分更糟糕，因为唯一可用的补救就是把列过滤出去 | F5、定向修复 D2 |
| 为 vault `Memory` 构建器（F2）、受门控的关联扩展（F8）、按 R15 拆分的维护边界守卫、两份 `SKILL.md` 副本（F10）、`ForgetResult` 契约（F11）、正文预算（F15）、硬链接（T5-gap）以及 U2 的可空判别列陷阱新增测试 | F2、F8、F9、F10、F11、F15、T5-gap、F3 |
| 新增两个「有牙齿的测试」，移除一个（已被取代） | F1、F12 |

## 为什么 fixture vault 用代码构建

`test/fixtures/vault_factory.py` —— 一个 Python 模块，通过 `test/conftest.py` 里的 `pytest_plugins` 暴露，与既有的 `test.fixtures.museloop_server`、`test.fixtures.jwt_factory`、`test.fixtures.jwks_server` 和 `test.fixtures.terminal_factory` 条目并列。

它胜过已提交 fixture 树的五个理由：

1. **若干植入的情形无法可靠地提交。** 一个指向 vault 之外的符号链接、一个硬链接、一个在两次 `stat` 调用之间会改变大小的文件，以及两个仅大小写不同的文件名 —— 全都是运行中的文件系统的产物。Windows 上的 git checkout 或大小写不敏感的文件系统会把这四者全部弄坏。
2. **`scripts/validate_markdown_links.py` 会走遍每一个被 git 跟踪的 `.md`。** 带故意悬空链接的已提交 fixture 笔记需要一份排除名单；在运行时构建它们就没有任何东西需要排除。
3. **只有构建是程序化的，确定性才可被测试。** 证明需要一个以**相反顺序**创建的第二个 vault，以及一次带**固定 mtime** 的运行。两者都是工厂参数，而不是第二棵已提交的树。
4. **非 ASCII 与带空格的文件名在代码里比在仓库里存活得更好。** 一个已提交的 `Références.md` 在 checkout 时会受 macOS（NFD）与 Linux（NFC）之间 Unicode 规范化差异的影响；工厂写入测试所意图的确切字节，并且可以对规范化形式做参数化。
5. **一次性 vault 不会泄漏。** `tmp_path` 由 pytest 删除。

工厂形态：

```python
build_vault_fixture(
    root: Path,
    *,
    cases: frozenset[str] = ALL_CASES,
    creation_order: Literal["forward", "reverse"] = "forward",
    fixed_mtimes: bool = False,
    on_read_mutate: Callable[[Path], None] | None = None,
) -> FixtureVault
```

`FixtureVault` 暴露 vault 根目录、测试喂给 `get_vault_config()` 的设置字典，以及每条植入笔记的一个具名常量，这样测试引用的是它所讨论的那个情形，而不是一串裸路径。

`fixed_mtimes=True` 会在写完每个文件**之后**按一张常量 `(relpath -> epoch_ns)` 表套用 `os.utime`。`on_read_mutate` 是不稳定情形使用的钩子：因为固定 mtime 会让两次 stat 的稳定性检查轻易通过，不稳定的那条笔记必须在读取**过程中**被改动，而不是任其漂移。把 fixture 与检查互相参照着设计是刻意的 —— 见
[adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)。

## fixture vault 的内容

`museloop/` 是受管目录，在构建时为空。注意目录名与文件名：它们就是 D1 的修正，而一份没有它们的语料会让一个限制字符集的设计蒙混过关。

```
<tmp_path>/vault/
  .obsidian/app.json                          always-excluded
  .trash/Deleted.md                           always-excluded
  museloop/                                        managed folder, empty
  Projects/museloop Design/Design.md               SPACE in folder; museloop.key, aliases, links out
  Projects/museloop Design/Retrieval Path.md       SPACE in filename; NO museloop.key (derived key)
  Projects/museloop Design/Don't Panic.md          APOSTROPHE in filename
  Projects/museloop Design/Notes, drafts (v2).md   COMMA and PARENTHESES in filename
  Projects/museloop Design/Références.md           NON-ASCII in filename
  Projects/museloop Design/Malformed.md            unterminated quote in frontmatter
  Projects/museloop Design/Bomb.md                 YAML anchors and aliases
  Projects/museloop Design/Huge-Frontmatter.md     frontmatter over the byte cap
  Projects/museloop Design/Duplicate.md            basename collides with the next one
  Projects/museloop Design/Sub/Duplicate.md        same basename, different folder
  Projects/museloop Design/CollideA.md             same museloop.key as CollideB
  Projects/museloop Design/CollideB.md             same museloop.key as CollideA
  Projects/museloop Design/Deeply/Nested/<62-char title>.md   derived-key length pressure
  Projects/museloop Design/Deeply/Nested/<62-char title, differing at char 55>.md  same
  Projects/museloop Design/Dangling.md             [[No Such Note]]
  Projects/museloop Design/Excluded-Link.md        [[Private/Secret]]
  Projects/museloop Design/Symlinked.md            symlink to a file OUTSIDE the vault
  Projects/museloop Design/Escape                  symlinked DIRECTORY to outside the vault
  Projects/museloop Design/Hardlinked.md           hardlink to a file OUTSIDE the vault
  Projects/museloop Design/Traversal.md            museloop.key: ../../../../etc/passwd
  Projects/museloop Design/Unstable.md             mutated via on_read_mutate
  Projects/museloop Design/Torn.sync-conflict-1.md sync-conflict filename
  Projects/museloop Design/Credential.md           an AKIA-shaped literal in the body
  Projects/museloop Design/Embed.md                ![[Design]] and ![[diagram.png]]
  Projects/museloop Design/Heading.md              [[Design#Read path]] and [[Design#^abc123]]
  Projects/museloop Design/Plugin.excalidraw.md    excalidraw-plugin frontmatter
  Projects/museloop Design/Dataview.md             field:: value inline fields, YAML comments
  Projects/museloop Design/Big.md                  over max_note_bytes
  Projects/museloop Design/Long-Body.md            body over max_recall_body_chars
  Projects/museloop Design/NotUtf8.md              invalid UTF-8 bytes
  Projects/museloop Design/CaseA.md                pairs with casea.md
  Projects/museloop Design/casea.md                case-only difference
  Projects/museloop Design/diagram.png             attachment
  Private/Secret.md                           excluded by pattern
  Reference/Glossary.md                       mapped to the fixture-reference agent scope
  Injectable/Team Handbook.md                 mapped to the fixture-agent scope with inject: true
  Unmapped/Loose.md                           in no mapping
```

工厂返回的配置：一个 vault，`managed_folder: "museloop"`，以及四个映射 —— `Projects/museloop Design` 到 `(project, <fixture scope_id>)`，可写且 `inject: false`；`Reference` 到 `(agent, fixture-reference)`，不可写；`Injectable` 到 `(agent, fixture-agent)`，带 **`inject: true`**（这样双策略测试两臂都有）；以及 `exclude: ["Private/**"]`。要求 agent scope id 互不相同：把两个目录都映射到 `global` 会违反重复 `(scope, scope_id)` 的绑定规则。所有上限都设得足够低，好让 `Big.md`、`Long-Body.md` 与 `Huge-Frontmatter.md` 能触发它们，而不需要兆字节级的文件。

那两条 `Deeply/Nested/<62-char title>.md` 笔记就是 F14 那个情形：在第 1 版下它们会截断成同一个 60 字符的 key 并双双被隔离，而原因不可见。在第 2 版下，相对映射的摘要后缀让它们保持不同，而测试断言**两条都被索引** —— 这正是那个能抓住原始缺陷的断言。

每个情形都映射到 [adr-004-supported-markdown-boundary.md](adr-004-supported-markdown-boundary.md) 边界表中的一行。`test/services/vault/test_findings_table_covered.py` 断言这个映射在两个方向上都是完备的：每个发现项代码都有一个能产生它的 fixture 情形，而每个情形都在某处被断言。

依赖平台的情形（`Symlinked.md`、`Escape`、`Hardlinked.md`、`CaseA.md`/`casea.md`，以及在规范化激进的文件系统上的那个非 ASCII 名字）由一个显式的 `pytest.skip` 守卫，其消息会点名原因，这样一次跳过读起来像是「平台事实」而不是「覆盖缺失」。

## 测试文件布局

| 文件 | 单元 | 覆盖 |
| --- | --- | --- |
| `test/fixtures/vault_factory.py` | — | 工厂本身，加上它的自测：`tmp_path` 约束、非空根的拒绝、以及只有合成内容 |
| `test/services/vault/test_config_validation.py` | U1 | 全部十九条规则，表驱动。**包括：一个带空格的映射目录与一个带非 ASCII 字符的映射目录都成功加载**，而一个带空格的 `managed_folder` 被拒绝 |
| `test/clients/test_vault_schema_migration.py` | U2 | 全新数据库；既有数据库；重复 `init_db()` 是空操作**且不触发第二次重建**（N5 —— 要数重建次数，而不只是看最终状态）；加宽后的约束拒绝重复的 vault key；**加宽之后重复的原生 key 仍被拒绝**（可空判别列陷阱）；迁移后三个二级索引都存在（N6）；重建出的表不带 `ck_related_keys_length`，且超长的 `related_keys` 取值原样存活（R12）；全部**十七处**查询点都带该谓词 |
| `test/services/vault/test_parser_frontmatter.py` | U3 | 格式错误、锚点、超上限、非法 `museloop` 块、分类法校验、用户键保留区 |
| `test/services/vault/test_identity.py` | U3 | `museloop.key` 路径；带摘要的相对映射派生 key；**那两条 62 字符的嵌套笔记都被索引**；键字符集拒绝；自撰与派生的冲突被区分开 |
| `test/services/vault/test_links.py` | U3 | 边界表中的每一行链接 |
| `test/services/vault/test_scan_exclusions.py` | U4 | 已映射、被排除、总是排除、未映射、附件、插件格式、上限 |
| `test/services/vault/test_scan_symlinks.py` | U4 | 符号链接文件、符号链接目录、**硬链接被拒绝**、`allow_hardlinks` 逃生口、允许符号链接根 |
| `test/services/vault/test_scan_stability.py` | U4 | 经由 `on_read_mutate` 的两次 stat 重试、`unstable_skipped`、同步冲突名字、零字节但有先前哈希、非 UTF-8、行尾归一化 |
| `test/services/vault/test_reconcile.py` | U5 | 创建、编辑、删除、隔离、发现项持久化、报告计数、三个审计事件都在封闭白名单中 |
| `test/services/vault/test_rename_detection.py` | U5 | 纯改名被吸收；改名加编辑被报告；有歧义的改名被报告；一条带 `museloop.key` 的笔记在任何移动中都存活 |
| `test/services/vault/test_rebuild_determinism.py` | U5 | 证明，见下文 |
| `test/services/vault/test_native_maintenance_guards.py` | U2、U5 | **全部四条维护边界，每条都是它自己的、在当前代码树上为绿的测试函数**：U2 的 `wiki_lint` 谓词看不到 vault 行；U5 的 `museloop memory heal --apply` 与保留期清扫拒绝 vault scope；U2 的 `promotion_service.plan()` 排除 vault 行。**这个文件是新的，且不得扩展 `TestMemoryHeal` 或 `test_wiki_lint.py`** —— 后两者在 `main` 上已经是失败的；往一个红的测试类里加断言会显得已被覆盖，却从未真正执行 |
| `test/services/vault/test_vault_memory_builder.py` | U6 | **一条没有 `## <ISO>` 标题的普通 Obsidian 笔记变成一个 `Memory`**，字段映射完整；vault 这一支上从不调用 `_parse_wiki_file` |
| `test/services/vault/test_recall_source_fields.py` | U6 | `source_kind`、`source_path`、`indexed_at`、`index_freshness` 的新鲜与陈旧、`content_truncated` |
| `test/services/vault/test_recall_body_budget.py` | U6 | `Long-Body.md` 被截断；`token_estimate` 被填充；注入渲染永远不会看到超长的行 |
| `test/services/vault/test_recall_scope_isolation.py` | U6 | `Reference` 的 fixture-agent scope 对比 `Projects/museloop Design` 的 project scope；被隔离的笔记永不作候选；**召回期间不做目录枚举** |
| `test/services/vault/test_recall_native_unchanged.py` | U6 | 未配置 vault 时原生召回逐字节相同；`_get_search_dirs` 未变 |
| `test/services/vault/test_export_refuses_vault.py` | U6 | `export_memories` 对 vault scope 抛错，而不是输出一个空的包 |
| `test/services/vault/test_injection_gate.py` | U7 | 可索引但不可注入；`Injectable` 映射出现；无法解析的 binding 被排除；`memory.enabled=false` 短路；**第 2854 行的关联扇出被闸住** |
| `test/services/vault/test_curator_recall_gate.py` | U7 | **来自 curator 终端的召回看不到不可注入的 vault 笔记**；无法识别的 curator 回退到确定性构建器，而不是派发出去 |
| `test/services/vault/test_related_expansion_gated.py` | U6、U7 | vault 关联扩展返回结果（而不是静默为空），且在注入路径上不返回任何不可注入的内容 |
| `test/services/vault/test_managed_write.py` | U8 | 创建、更新、frontmatter 合并往返的字节相等（注释、键序、Dataview 字段）、冲突拒绝、密钥闸门、锁与临时文件位置 |
| `test/services/vault/test_unmanaged_never_written.py` | U8 | 在一次完整 reconcile、一次召回与一次 store 前后，对每条未受管笔记做哈希快照 |
| `test/services/vault/test_forget_contract.py` | U8 | `ForgetResult.__bool__` 在全部七种调用点形态下与旧布尔值一致；`action == "deindexed"`；文件仍然存在；MCP 响应携带 `action` 与 `path` |
| `test/services/vault/test_concurrent_edits.py` | U8 | 两个写者、一条笔记；写者对带外编辑；reconcile 对写者；两次 reconcile |
| `test/graph/providers/test_memory_provider_vault.py` | U9 | 来自收口点的节点集合；`origin="vault"` 的边；**被隔离的笔记没有节点**；没有路径形态的属性；lint 在 `meta` 中报告为不可用；lint 顺序被保留 |
| `test/services/vault/test_migrate_lossy.py` | U10 | 试运行、应用、七个有损字段全部点名、`museloop.links` 承载带类型的边、`--delete-source` 的门控、**不带 `--delete-source` 的迁移不冲突**（R2 的理由） |
| `test/cli/commands/test_memory_vault.py` | U11 | 五个叶子、默认试运行、`rebuild` 需要 `--apply`、JSON 输出形态 |
| `test/api/test_memory_vault_status.py` | U11 | 只读路由；不存在可变更的路由 |
| `test/services/vault/test_obsidian_closed.py` | U11 | `services/vault/` 中没有子进程、没有 socket、没有 Obsidian 路径引用 |
| `test/services/vault/test_findings_table_covered.py` | U3-U5 | 发现项代码的覆盖在两个方向上都完备 |
| `test/services/vault/test_no_enumeration_outside_scan.py` | U6、U8 | 两条静态不变量：(1) `reader.py`、`writer.py`、`binding.py` 中没有 `rglob`/`glob`/`iterdir`/`walk`/`scandir`；(2) **`reader.py` 之外的任何模块都没有对源自 `memory_metadata.file_path` 的值调用 `open` 或 `read_text`**。第二条取代了第 2 版那份手工维护的消费者清单，成为强制机制。实现为对 `src/museloop/` 的 AST 遍历，而不是 grep，所以经别名或属性访问的路径同样会被抓到 |
| `test/services/vault/test_secret_gate_index_time.py` | U3、U4 | 在 `secret_gate: "reject"` 下 `Credential.md` 被隔离并产生 `secret_detected`；在 `"warn"` 下被索引**并且**被报告；发现项携带模式**名**而不带被匹配的字节；这个决定是内容的纯函数（同样的正文、同样的裁决、无 I/O） |
| `test/services/vault/test_promotion_service_native_only.py` | U5 | **N1。** 一条 `museloop.type: project` 且 `access_count >= 3` 的 vault 笔记**不**出现在 `promotion_service.plan()` 的合格集合中；默认 `reference` 缓解措施单独断言，好让两道防线各自可见 |
| `test/services/vault/test_related_candidates_same_backend.py` | U6 | **N3。** 一个原生主题的 `_candidate_keys_for_topic` 不返回任何 vault key，反之亦然；vault key 绝不会被写进原生行的 `related_keys` |

## 逐验收标准的覆盖

| AC | 测试证据 |
| --- | --- |
| 1 —— 显式选择、限定根目录、明确的包含/排除 | `test_config_validation.py` 证明 `enabled` 默认 false 以及根目录策略；`test_scan_exclusions.py` 证明 `Unmapped/Loose.md` 与 `Private/Secret.md` 不产生任何行 |
| 2 —— 明确的文件夹到 scope 映射；私密与短生命周期 scope 不会被静默写入共享目录 | `test_config_validation.py` 证明重叠映射、重复的 `(scope, scope_id)`、`federated`、`session`，以及位于可写映射之外的 `managed_folder` 都会加载失败 |
| 3 —— 允许的 vault 笔记通过派生出来的带排序索引参与召回 | **`test_vault_memory_builder.py` 是承重的测试** —— 没有构建器，笔记会先排上名次然后凭空消失。然后 `test_recall_source_fields.py` 按内容召回 `Design.md`，一次 BM25 模式召回把它排上名次，`test_recall_scope_isolation.py` 证明语料来自 SQLite |
| 4 —— 结果标明来源、路径、scope、新鲜度 | `test_recall_source_fields.py` 断言全部四项、断言 `source_path` 是相对 vault 的路径，并断言触碰一条笔记会把 `index_freshness` 翻成 `stale` 且没有隐式 reconcile |
| 5 —— 外部的创建、编辑、重命名、删除在一次有界且可观测的步骤后被反映 | `test_reconcile.py`；四种改名分支各有 `test_rename_detection.py`；报告被打印由 `test_memory_vault.py` 覆盖。那两个无法满足的子情形被断言为**报告** |
| 6 —— 可解析的 wiki 链接变成图关系；格式错误或有歧义的被报告 | 逐边界行的 `test_links.py`；带 `origin="vault"` 的 `GraphView` 由 `test_memory_provider_vault.py` 覆盖；代码覆盖的完备性由 `test_findings_table_covered.py` 覆盖 |
| 7 —— `memory_store` 只在受管目录里 | `test_managed_write.py`，包括一个 `../../evil` 的构造 `museloop.key` 在路径组装之前就被 `_sanitize_key` 拒绝 |
| 8 —— 普通记忆操作绝不修改未受管笔记 | `test_unmanaged_never_written.py`；`test_forget_contract.py`；**外加 `test_native_maintenance_guards.py`**，正是它阻止 `heal` 与保留期清扫把一条 vault 笔记取消索引 |
| 9 —— 派生状态可删除且可确定性重建 | `test_rebuild_determinism.py`，见下文 |
| 10 —— 既有的 scope、授权、密钥、穿越、符号链接、审计、并发防护生效 | `test_scan_symlinks.py`、`test_recall_scope_isolation.py`、`test_managed_write.py`、`test_concurrent_edits.py`、`test_reconcile.py`、`test_native_maintenance_guards.py`、`test_curator_recall_gate.py`，外加十一个「有牙齿的测试」 |
| 11 —— Obsidian 关闭时也能工作 | `test_obsidian_closed.py`；结构上，整个测试套件在没有安装 Obsidian 的情况下运行 |
| 12 —— 显式迁移、可表示的元数据、有损报告 | `test_migrate_lossy.py` |
| 13 —— 定向测试覆盖格式错误的 YAML、重名、被排除的路径、悬空链接、符号链接、不完整的文件、并发编辑、重建 | 八个具名条件各有一个 fixture 情形和一个断言用的测试；`test_findings_table_covered.py` 防止出现未被演练的情形。**第 2 版增加了带空格、撇号、逗号、括号与非 ASCII 的名字**，没有它们语料就不真实反映一个真实 vault |

被断言**为**局限的局限，与 [traceability.md](traceability.md) 一致：

- 在同一个窗口内改名加编辑、且没有 `museloop.key`，断言 `rename_with_edit_unresolved` 与一个变化的 key。
- 一条正在 Obsidian 中被编辑的笔记断言 `unstable_skipped`，而不是成功索引。
- 对 vault scope 的 `wiki_lint` 富化断言 `meta` 报告其为**不可用**，而不是断言那些根本产生不出来的标记。

## 有牙齿的测试

每道安全敏感的守卫一个。移除守卫、植入攻击、确认泄漏、恢复、确认泄漏消失、确认之后 `git diff` 为空。一个移除后什么也不变的守卫从来就不是承重的。

| 守卫 | 植入的攻击 | 守卫被移除后期望的泄漏 |
| --- | --- | --- |
| 读取时的内联约束（U6） | 手写一行 `memory_metadata`，其 `file_path` 指向 vault 根之外 | vault 之外的文件内容作为记忆正文被返回 |
| **curator 召回闸门（U7）** | 一条 `index:true, inject:false` 的笔记；一个生成注入块的 curator 终端 | curator 召回了它，而它的内容 —— 被转述之后 —— 抵达被注入的提示词 |
| 确定性构建器的注入过滤器（U7） | 同一条笔记，curator 不在场因而走回退路径 | 该笔记的正文出现在 `get_memory_context_for_terminal` 的输出中 |
| 关联扩展闸门（U6/U7） | 一条只能作为可注入笔记的关联目标而到达的不可注入笔记 | 它经由第 2854 行的扇出抵达，绕过主过滤器 |
| 符号链接拒绝（U4） | 指向 vault 之外的 `Symlinked.md` 链接 | vault 之外的内容被索引成一条 vault 笔记 |
| **硬链接拒绝（U4）** | `Hardlinked.md` 硬链接到 vault 之外的文件 | vault 之外的内容被索引，并且会跟踪对目标的未来改动 |
| 受管目录的路径组装（U8） | 用一个被构造为可穿越的 key 调用 `memory_store` | 一个文件被写到 `managed_folder` 之外 |
| 打开之前的排除应用（U4） | `Private/Secret.md` | 被排除的笔记获得一行并变得可召回 |
| 解析之前的 frontmatter 字节上限（U3） | `Huge-Frontmatter.md` 与 `Bomb.md` | 无界的解析工作量；锚点展开 |
| `key_collision` 隔离（U3） | `CollideA.md` 与 `CollideB.md` | 一条任意的笔记赢得 key 并继承了另一条的边 |
| 锁内的冲突检查（U8） | 读与写之间的一次带外编辑 | 用户的编辑被静默覆盖 |
| `rebuild` 中的带 scope 删除（U5） | 存在的原生记忆行 | 原生行被一次 vault 重建删掉 |
| vault 路径上的 `_is_memory_enabled()`（U7） | `memory.enabled=false` | 对一个已经关掉记忆的运维者，vault 内容仍被注入 |
| **`source_kind` NOT NULL（U2）** | 两行具有相同 `(key, scope, scope_id)` 的原生行 | 两行都插入，因为可空的判别列让 UNIQUE 索引失效 —— 原生唯一性不变式悄然消失 |
| **`promotion_service` 的仅原生谓词（U5、N1）** | 一条带 `museloop.type: project` 的 vault 笔记，被召回三次 | 它的正文在没有任何约束的情况下被读取，并被提升进某个 profile 的 learned-patterns 段 —— 一个持久的 agent 系统提示词，跨会话持久，且不受 `inject: false` 影响 |
| **索引期密钥闸门（U4、R5）** | `Credential.md`，一条带 `AKIA` 形态字面量的笔记 | 该笔记被索引并可召回，且没有记录任何发现项 |
| **同后端关联候选（U6、N3）** | 一个原生主题与一个共享 scope 的 vault 主题 | 一个 vault key 被写进原生行的 `related_keys`，随后通过 `_expand_related` 的旧回退路径浮出 |
| **那条静态收口点断言（U6）** | 在 `reader.py` 之外加一个会打开 `memory_metadata.file_path` 的模块 | 它在没有任何约束、没有任何闸门的情况下读取 vault 字节，而测试套件仍然是绿的 —— 这正是 N1 与 N3 在第 2 版中存活下来的方式 |
| **被隔离节点的排除（U9）** | 一条被隔离的笔记，其派生 key 编码了它的目录路径 | 它的 key，以及因此它的路径与标题，被发布到 `GraphView` 以及每一个渲染它的 UI 中 |

被移除（已被取代）：第 1 版的「注入闸门」有牙齿测试，它只针对 `get_memory_context_for_terminal` 植入，因而在 curator 路径仍在泄漏时也会通过。它被上面两个分开的 curator 与回退测试取代 —— F1 的修复同时也是对那个本该抓住它的测试的修复。

## 确定性证明

`test/services/vault/test_rebuild_determinism.py`。

### 两个列组

第 1 版断言「规范导出不排除任何东西」，这无法通过：`MemoryRelationshipModel.id` 默认是 `str(uuid.uuid4())`，而边必须经由 `MemoryRelationshipService` 写入，因为它有单边界不变式。一个无法通过的绝对命题比一个拆分更糟糕，因为唯一可用的补救就是把列过滤出去，直到断言几乎什么都不比较。

于是导出被拆开，并配一条让它保持诚实的规则：**每一列恰好出现在一个组里，不得有一列在两个组中都缺席。**

**裁定 R6 附加一条硬条件：完整性检查对未分类的列必须是测试失败，绝不能是警告。** 这是这个拆分中承重的部分。警告只是建议性的，所以未来的作者可以新增一列、不给它分类、看到测试套件通过然后继续 —— 到那时这个两组拆分就已经以一条更慢、更不显眼的路径退化回第 1 版的过滤问题。实现方式：断言对四张表中的每一张都用 `PRAGMA table_info` 读取实时 schema，并断言它与两个声明组的并集**集合相等**。存在于 schema 中却不在任何一组里的列会失败；已声明却不再存在的列同样会失败。两者都不是跳过，也都不是警告。

| 组 | 比较方式 | 列 |
| --- | --- | --- |
| **字节相等** | 两次导出必须逐字节相同 | `vault_note`：`note_uid`、`vault_id`、`scope`、`scope_id`、`museloop_key`、`vault_relpath`、`managed`、`content_sha256`、`frontmatter_sha256`、`size_bytes`、`mtime_ns`、`status`。`vault_finding`：`vault_id`、`vault_relpath`、`code`、`severity`、`detail`。`vault_note_alias`：除 `created_at` 外的所有列。`memory_metadata`（vault 行）：`id`、`key`、`memory_type`、`scope`、`scope_id`、`source_kind`、`file_path`、`tags`、`token_estimate`、`created_at`、`updated_at`、`access_count`、`last_accessed_at`。`memory_relationships`（`origin='vault'`）：`scope`、`scope_id`、`source_key`、`target_key`、`type`、`origin`、`status`、`confidence`、`rank`、`attributes_json`、`source_updated_at` |
| **结构化** | 行数相同；键集合相同；每个取值都等于本次运行抓取到的那个唯一取值；id 形态合法且内部一致 | `vault_note.last_reconciled_at`；`vault_finding.id`、`.reconcile_run_id`、`.created_at`；`vault_note_alias.created_at`；`memory_relationships.id`、`.created_at`、`.updated_at` |

`mtime_ns` 是字节相等的，**仅仅**因为证明运行时带着 `fixed_mtimes=True`。写明这一点，免得日后有人不带它跑证明，然后得出「这个设计不确定性」的结论。

`vault_finding.id` 是派生出来的（`sha256(reconcile_run_id \0 code \0 vault_relpath)`），本来会是字节相等的，只是它的 `reconcile_run_id` 输入按设计是每次运行都不同；因此归入结构化。

### 证明的断言

证明由七个具名测试函数构成。每条 fixture 路径都带 `fixed_mtimes=True`，并在比较状态之前断言固定 mtime 这一前置条件。

1. **重复重建的确定性。** 先布置一次增量改名，然后跑两次 `rebuild --apply`。字节相等的组完全相同；结构化的组行数相同，而每一个被填充的结构化列都发生变化。这刻意**不是** `reconcile ≡ rebuild`：ADR-006 让 rebuild 不带别名，因此重建出的路径派生 key 可以合法地不同于保留了别名历史的增量改名 key。
2. **未变更的增量操作的确定性。** 在同样的布置改名之后，跑一次未变更的 `reconcile --apply` 并与之前的增量状态比较。字节相等的组完全相同，结构化的组刷新，包括保留下来的别名。
3. **顺序无关性。** 在另一个 `tmp_path` 中以 `creation_order="reverse"` 构建第二个 fixture vault，用同样的固定 mtime。针对一个全新数据库做 reconcile。断言它的字节相等导出与第一个相同，除去 vault 根路径。**这条断言正是能抓住对文件系统枚举顺序的依赖**；单靠重复运行的断言，在一个恰好枚举一致的系统上也会通过。
4. **原生隔离。** 先存入若干原生记忆。`rebuild --apply`。断言每一行原生 `memory_metadata` 与每一行非 `vault` 的关系行都未变，**用身份比较而不是用计数** —— 而计数恰恰在要紧的时候是含糊的。

`_assert_structural_group` 拒绝在结构化表为空时通过，并断言每一个被填充的结构化列在两次运行之间都发生变化。唯一有文档的例外是「仅重建」那次比较中的 `vault_note_alias`：ADR-006 要求 rebuild 移除别名，而「未变更的 reconcile」配对证明别名的时效性。

### 发现项词汇

这套词汇有三个轴。ADR-004 的 35 行只封闭了 **Obsidian Markdown 表面**。后来的九个代码是 **museloop 运维性的**结果：资源耗尽、对 museloop 派生取值的校验，以及身份决策。U6 又加了第三个、**召回运维性的**轴，它的基数放不进一行 `vault_finding`：它可能没有运行 id、也没有单一的笔记路径，因此用按 vault 键控的计数器。

`test/services/vault/test_findings.py` 断言每一个 `FindingCode` 在 `src/` 下都有一个活的发出点。`key_collision` 在 ADR 表里出现了两次（自撰形态与派生形态），但直到 U5-B 之前一直没被发出，那里一条 reconcile 冲突规则覆盖了这两种形态。

**其余单元的表面启发式。** 把运维者的问题写成一个句子，然后验证所提议的表面能否回答它，再去分配一个计数器或报告字段。这能避免在该用速率的地方给一个裸计数，或在该用量级的地方给一个速率。

## 并发测试

`test/services/vault/test_concurrent_edits.py`，多个线程对同一个 `MemoryService` 与同一个 `tmp_path` vault，参照 `test/services/test_memory_durability_and_concurrent.py`。

1. **两个写者，同一条受管笔记。** 断言没有丢失更新（两条都在，或其中一个以冲突错误明显失败）、没有交错的字节、恰好一行 `vault_note`，以及 vault 内没有 `.tmp` 或 `.lock` 残留。
2. **写者对带外编辑。** 断言冲突检查会触发，且写入被拒绝并给出点明补救办法的专属错误，而不是覆盖。
3. **reconcile 对写者。** 断言最终的 `vault_note.content_sha256` 与磁盘上的文件匹配 —— 绝不是某个中间状态的哈希。
4. **两次 reconcile。** 断言第二次合并到前一次或以相同结果完成；没有重复的 `vault_note` 行，也没有重复的边。

## 本功能会触发的既有守卫测试

| 守卫 | 被什么触发 | 必须的动作 |
| --- | --- | --- |
| `test/test_command_catalog_matches_click.py` | U11 的五个 CLI 叶子 | 更新 `tui/src/catalog.rs`：`CommandId`、`COMMAND_COUNT` +5（合并 `main` 后从 70 到 75）、`DISPLAY_ORDER`、两处穷尽匹配、模块文档注释中的计数 —— 同一个 pull request 内完成。绝对数字是个移动靶：本分支开启期间 `main` 加了 `museloop workflow approve`，所以只有 +5 这个增量属于本分支 |
| **`test/test_skill_packaging_parity.py`** | U8 的 `forget()` 措辞变更与 U12 的 vault 小节 | 经由 `python scripts/sync_skills.py` 编辑；`skills/museloop-memory/SKILL.md` 与 `src/museloop/skills/museloop-memory/SKILL.md` 必须在 `filecmp.cmp` 下保持逐字节相同 |
| `test/test_fixtures_no_personal_pii.py` | 工厂，只要有任何地址不是 `@example.com` | 只用 `user@example.com` |
| `test/clients/test_memory_relationships_migration.py` | U5，如果它改了 `_backfill_legacy_related_keys` | 不要改那个函数；它的源码文本在第 119 行被哈希。把 `vault` 加进 `VALID_ORIGINS` 不会碰它 |
| 既有的 `memory_metadata` 测试 | **U2 的表重建** | 重建必须保留每一行与每一个索引；跑完整的 `test/services/test_memory_*` 与 `test/clients/` 集合，并把失败身份与基线做 diff |
| **lint / heal / graph 子系统里的一次本地红是本地环境的假象** | U5 正好落在那片区域 | **`main` 上 `6c890ca` 的 CI 连续三次运行都是绿的。** 有一台开发机在同一个 commit 上显示 20 个失败，而且这组失败**依赖调用方式**（那四个文件单独跑出 25 个，完整跑出 18 个）—— 那种规模上的顺序依赖不是真实代码缺陷的样子，而且其中两个失败是时间戳渲染测试，与时区或库版本差异相符。所以：**按环境问题诊断，绝不在一个 vault PR 里修它。** U5 的 PR 必须显示与基线相同的失败集合加上它自己的新通过项，而且要用与基线**相同的调用方式**测量 |
| `scripts/validate_markdown_links.py` | U12 的文档，一旦提交 | 每条相对链接与标题锚点都必须能解析 |
| `uv run mypy src/` | 每个单元 | 新模块完整标注 |
| `cargo clippy --locked --all-targets -- -D warnings` | U11 | 目录编辑要 clippy 干净；`--all-targets` 也会 lint 测试代码 |

## 验证命令

所有命令都从工作树根目录 `/Users/fanhongy/Project/museloop-wt-644` 运行。

### 在全新工作树中的一次性准备

```bash
uv sync --all-extras --dev
```

`--all-extras` 不是可选项。一个没有带它构建的全新工作树，其虚拟环境会缺少 `agui` 与 `otel` 这两个 extra，于是大约六十个 AG-UI 与 OpenTelemetry 测试会因缺依赖而失败 —— 这读起来像是代码树里 whatever 改动造成的大规模回归。`--dev` 与 `--group dev` 等价；CI 用的是 `--dev`。

**在改动任何代码之前先取基线**，并记录失败的测试**身份**而不是数量。两条规则让基线可用而不是误导人：

- **把调用方式与身份一起记录。** 失败集合依赖调用方式 —— 那四个 lint 与 graph 文件单独跑出 25 个失败、放进完整跑里出 18 个 —— 所以用一种方式取的基线去和另一种方式跑出的结果比较，会制造出幽灵回归。两边都用与 CI 完全一致的调用方式。
- **裁判是 CI，不是这台机器。** `main` 上 `6c890ca` 的 CI 连续三次运行都是绿的，所以该 commit 上的任何本地红都是**本地环境的假象**：去诊断它，不要在 vault pull request 里修它。观察到的那两个失败是时间戳渲染测试
  （`TestT3DetectedAtVisible::test_cli_json_uses_iso8601_z_suffix`、
  `test_cli_table_renders_detected_at`），与时区或 Click 版本差异相符，而不是逻辑坏了。注意异常类型本身永远排除不掉环境因素 —— 时区或库版本不匹配同样会表现为 `AssertionError`、`TypeError` 或 `KeyError`，与逻辑 bug 一样。

这是**给 U5 的闸门，不是建议**：记录身份与命令，并要求 PR 显示相同的失败集合加上它自己的新通过项。

```bash
uv run pytest test/ \
  --ignore=test/providers/test_kiro_cli_integration.py \
  --ignore=test/e2e \
  -m "not e2e" \
  -q 2>&1 | tee /tmp/baseline.txt
```

之后任何失败都通过把失败测试身份与这个文件做 diff 来归因。而计数恰恰在要紧的时候是含糊的 —— 新的通过与新的失败加起来会是一个误导性的总数。这一点对 U2 最重要，因为它要重写一张共享表。

### CI 的确切单元测试调用方式

逐字复自 `.github/workflows/ci.yml`。不要替换成裸的 `uv run pytest test/`：那会带上 `test/e2e` 与 `test/providers/test_kiro_cli_integration.py`，而 CI 刻意忽略这两者，它们会挂住或需要真实 provider。

```bash
uv run pytest test/ \
  --ignore=test/providers/test_kiro_cli_integration.py \
  --ignore=test/e2e \
  -m "not e2e" \
  --cov=src/museloop \
  --cov-report=xml \
  --cov-report=term-missing \
  -v
```

### 聚焦的开发循环

`pyproject.toml` 的 `addopts` 已经提供了 `--cov=src --cov-report=term-missing
-m 'not e2e'`，因此收窄后的路径会自动继承它们。

```bash
uv run pytest test/services/vault -q
uv run pytest test/services/vault/test_rebuild_determinism.py -q
uv run pytest test/services/vault/test_vault_memory_builder.py -q
uv run pytest test/services/vault/test_curator_recall_gate.py -q
uv run pytest test/services/vault/test_native_maintenance_guards.py -q
uv run pytest test/clients/test_vault_schema_migration.py -q
uv run pytest test/graph/providers/test_memory_provider_vault.py -q
uv run pytest test/cli/commands/test_memory_vault.py -q
```

### 需要显式运行的守卫测试

```bash
uv run pytest test/test_command_catalog_matches_click.py -q
uv run pytest test/test_skill_packaging_parity.py -q
uv run pytest test/test_fixtures_no_personal_pii.py -q
uv run pytest test/clients/test_memory_relationships_migration.py -q
uv run pytest test/services/test_memory_service.py test/services/test_bm25_search.py \
  test/services/test_memory_reconciliation.py \
  test/services/test_memory_durability_and_concurrent.py \
  test/services/test_memory_service_phase2.py -q
python scripts/sync_skills.py && git diff --stat   # must be empty after a skill edit
```

### 代码质量，完全按 CI 的跑法

```bash
uv run black --check src/ test/
uv run isort --check-only src/ test/
uv run mypy src/
uv run python scripts/validate_markdown_links.py
```

### Rust TUI，只在 U11 需要

```bash
cd tui
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
cargo test --locked
```

### 手工验证，只在 fixture vault 上做

绝不在个人 vault 上做。用工厂构建一个一次性 vault，把一个临时目录指向一个一次性的 `MUSELOOP_HOME_DIR`，好让任何东西都不碰真实的 `~/.aws/museloop`，然后跑：

```bash
export MUSELOOP_HOME_DIR=$(mktemp -d)
# write the fixture settings.json into $MUSELOOP_HOME_DIR/settings.json first
museloop memory vault status
museloop memory vault scan --dry-run
museloop memory vault reconcile            # dry run by default; prints the plan
museloop memory vault reconcile --apply
museloop memory vault status --format json
museloop memory list --scan-all
museloop memory vault rebuild --apply
museloop memory vault status --format json   # must match the previous status output
```

最后两行是确定性证明的手工形式：一次重建必须让 `status` 报告的内容与之前完全一致。
