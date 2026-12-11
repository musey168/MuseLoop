# ADR-001：类型化关系与生命周期元数据的规范表示

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#644](https://github.com/musey168/museloop/issues/644)
**Status：** Proposed。**在第 3 次修订中未变**——没有任何裁定触及它。第 2 次修订加入了读写字符集的不对称，以及派生键与图暴露的耦合。
**Decision owner：** 批准该 issue 开放问题「需要选定规范化的 museloop 命名空间表示」的人
**Related：** [design.md](design.md)、[adr-003-read-and-write-surface.md](adr-003-read-and-write-surface.md)、[adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)

---

## 背景

标准的 Obsidian wikilink `[[Other Note]]` 只携带一个目标，仅此而已。它无法表达
museloop 已发布的关系存储（`src/museloop/services/memory_relationship_service.py`）
所建模的任何一项：

- 无类型关联之外的边**类型**——`contradiction` 和 `supersedes` 与 `relates_to` 一起
  位于第 47 行的 `VALID_TYPES` 中
- **状态**——第 48 行的 `VALID_STATUSES` 是 `active`、`proposal`、`rejected`、
  `superseded`、`deleted`，其中 `rejected` 和 `deleted` 在 `CURATION_TERMINAL_STATUSES`
  中被当作操作者终态
- **置信度**——一个经过校验的 `[0, 1]` 区间内的实数，或 `NULL` 表示没有证据，
  该服务明确拒绝把它强制成零
- **来源**——第 55 行的 `VALID_ORIGINS` 区分 `compiler`、`wiki_lint`、`human`、
  `legacy_related_keys` 和 `external_import`
- 独立于笔记文件名的**稳定身份**

该 issue 的所有权模型说，金库 Markdown 是权威的，而「一份有文档说明的 museloop 命名空间
frontmatter 模式或受管 sidecar 是权威的」正是针对这些元数据，把选择留空。这个选择决定了
人编辑什么、什么能在重建后存活，以及 museloop 被允许写什么。

两个硬约束划定了答案的边界。非目标：不对任意已有的金库笔记做不受限的写入。AC8：正常的
记忆操作绝不修改未受管的金库笔记。所以无论规范的归属在哪里，museloop 只能为受管文件夹
里的笔记*写入*它。

第三个约束来自人：Obsidian 在它的 Properties 视图中原生渲染和编辑 YAML frontmatter。
笔记文件之外的东西，对金库的主人来说都是不可见的——除非他额外装点什么——而「要求安装
一个 Obsidian 插件」是明写的非目标。

## 决策

**笔记内部一个保留的顶层 YAML frontmatter 键 `museloop` 就是规范表示。不存在 sidecar
文件。边的作者身份是源端本地的：一条边只有存在于其源笔记的 frontmatter 中，才算规范。**

### 模式

```yaml
---
title: Memory Design                 # user-owned, preserved byte-for-byte
tags: [design, memory]               # user-owned, preserved; read for museloop tags
aliases:                             # user-owned, preserved; read for link resolution
  - Memory Design
museloop:
  key: obsidian-memory-design        # canonical museloop key, ^[a-z0-9-]{1,60}$
  type: project                      # MemoryType: user|feedback|project|reference
  managed: true                      # museloop may rewrite this note
  created: 2026-08-01T09:12:00Z      # optional; else derived, see ADR-006
  links:
    - to: retrieval-path             # a museloop.key, or "[[Note]]" resolved like any wikilink
      type: contradiction            # VALID_TYPES
      status: proposal               # VALID_STATUSES, default active
      confidence: 0.8                # optional; omitted means no evidence, never 0
      origin: human                  # VALID_ORIGINS, default human
---
```

### 规则

1. **`museloop` 是 museloop 唯一会写的键。** 其他每个顶层 frontmatter 键都属于用户：
   会被解析、按原顺序保留，并在受管笔记重写时逐字节重新输出。`tags` 和 `aliases` 是
   *被读取*的（tags 供 `normalize_memory_tags` 使用，aliases 供链接解析使用），从不被
   改写。
2. **取值对照已发布的封闭分类法校验。** `museloop.links[].type`、`.status` 和
   `.origin` 会与 `memory_relationship_service.py` 中的 `VALID_TYPES`、
   `VALID_STATUSES` 和 `VALID_ORIGINS` 比对——是导入而非重新声明，所以这些词汇表不会
   漂移。`confidence` 走同一套 `[0, 1]` 校验。非法取值会以 `invalid_museloop_block`
   发现项隔离该笔记；绝不被强制成默认值。
3. **边在其源端撰写。** 一条从笔记 A 指向笔记 B 的 `contradiction` 住在 A 的
   `museloop.links` 里。B 的 frontmatter 不受影响。这正是让该模式兼容 AC8 的原因：
   只有源笔记受管时 museloop 才会写入一条边。
4. **museloop 关于未受管笔记派生的边是派生状态，不是规范状态。** 编译器或 `wiki_lint`
   在两条未受管笔记之间推断出的边只存在于 `memory_relationships` 中，带上产出者的
   `origin`，并在下次对账时重建。如果人希望它成为规范的，就自己在 Obsidian 里把它加到
   源笔记的 `museloop` 块中。这是那条非目标的直接后果，不是模式里的缺口，这里是明说
   而不是暗示。
5. **正文里的普通 wikilink 仍然是规范的 `relates_to` 边**，与该 issue 的所有权模型
   所说完全一致，只是以新的 `origin = "vault"` 投影。`museloop.links` 是追加的：
   它表达正文链接表达不了的东西，而且从不压制正文链接。
6. **解析有界且安全。** Frontmatter 在解析前先按字节封顶，用安全的加载器解析，如果
   使用了 YAML 锚点或别名（`&`/`*` 节点语法）就直接拒绝。`museloop.links` 的数量以
   `MAX_EDGES_PER_MUTATION`（64，已经是该服务的上限）为界，所以单条笔记不能超过一次
   变更应有的边数。
7. **`museloop` 的取值是数据，永远不是指令。** 任何 `museloop` 字段都不会被插值进
   提示词。只有封闭分类法的取值、经过校验的键、经过校验的时间戳和有界数值才会到达
   任何下游消费方。

### 这要求做的枚举器改动

加入 `origin = "vault"` 会触及三处，全都是 grep 找出来的，在这里一并列出以免遗漏：

- `src/museloop/services/memory_relationship_service.py:55`——
  `VALID_ORIGINS`
- `src/museloop/clients/database.py:169`——`MemoryRelationshipModel.origin` 上那段
  枚举注释
- `docs/memory.md:301`——文档里列出的来源清单

它**不应**触及 `database.py` 里的 `_backfill_legacy_related_keys`，因为那里的源文本
被 `test/clients/test_memory_relationships_migration.py:119` 处的漂移守卫计算哈希。
这里不引入新的 `EdgeType`，所以 `museloop_mcp_apps/src/graph/types.ts:13`
（`EdgeTypeValue`）和 web 侧的图测试都不受影响。

## 后果

**正面。**

- 人只编辑一个文件。Obsidian 的 Properties 视图原生渲染 `museloop`；没有插件、没有
  隐藏目录、没有需要同步的第二个文件。
- 一个文件意味着一次解析和一个 `content_sha256`，这正是让确定性重建可行（ADR-006）
  的原因。sidecar 需要它自己的哈希、它自己的过期规则，以及两者不一致时该怎么处理的
  规则。
- 笔记自带身份，所以在 Obsidian 重命名之后它能存活，完全不需要任何 museloop 状态
  ——这是 ADR-006 保证的最强形式。
- 金库上的 `git diff` 会把边的改动和促成它的内容改动并排显示。sidecar 会把这件事
  拆到两个文件里。
- 通过导入复用已发布的分类法，所以 frontmatter 词汇表和 SQLite 词汇表不会分叉。

**负面，并且被接受。**

- **不对称。** museloop 无法记录源为未受管笔记的规范边。派生边照常工作，也照样投影
  进图里；它们只是不具规范性，并且会在重建时重新派生。这是 AC8 的直接代价，在任何
  笔记内表示下都无法避免。
- **Frontmatter 是查询路径上的不可信输入。** 缓解手段有字节上限、安全加载器、
  锚点/别名拒绝、封闭分类法校验以及「绝不入提示词」规则——但它确实是一块新的解析
  面，也正因如此单元 `vault-parse` 被标记为安全敏感。
- **手工把 `museloop` 改坏的用户会隔离自己的笔记。** 这是故意的：另一个选择是去猜
  作用域或类型，而作用域是一条安全边界。`museloop memory vault status` 会指出笔记
  和发现项代码，让修复显而易见。
- **Frontmatter 合并很琐碎。** 在一次重写里保留任意用户键、注释和顺序，比整体替换
  一个文件要难。尤其是注释，`python-frontmatter` 无法在「解析再重新输出」的循环里
  保留它们。缓解办法：写入器除了 `museloop` 块之外，逐字重新输出原始 frontmatter
  的**文本区域**，而不是把整个映射经 YAML 往返一遍。一个往返测试断言：一条带注释、
  不寻常键序和插件内联字段的笔记，在只改 `museloop` 的重写之后逐字节一致。

## 被否决的备选方案

### A. 受管 sidecar 文件，例如 `<managed>/.museloop/edges/<note_uid>.yaml`

否决。它会造出第二个可能与它所描述的笔记不一致的文件，这正是该 issue 自己的非目标
清单里说的双副本隐患。它在 Obsidian 里不可见，所以人无法在不离开自己工具的情况下
整理一条 `proposal` 边或一个置信度取值——而「要求安装一个 Obsidian 插件」是非目标，
所以也没有被认可的呈现方式。按路径做键会在重命名后留下孤儿；按 uid 做键则变得人类
找不到。它确实换来一件真实的东西——可以记录一条关于未受管笔记的规范边而不去写它
——而这正是本 ADR 放弃的唯一优势。这个取舍被接受，是因为这类边可以派生、可以重建，
而失去同步的 sidecar 既检测不到也修不好。

### B. 每个映射文件夹一份关系索引笔记，例如 `_museloop-links.md`

否决。文件夹里的每一次边写入都在争抢同一个文件，所以并发的 Obsidian 编辑和
museloop 写入会不断冲突，而那一个文件的云同步冲突副本会一次性丢掉整个文件夹的边。
这是已经存在于笔记正文和 SQLite 中的信息的第三份副本。

### C. 正文内嵌语法，例如一个 Dataview 内联字段 `contradicts:: [[Other]]`

否决。它依赖某个特定社区插件的语法，而本设计明确拒绝解释这种语法（ADR-004）。
它还把结构化元数据放进 BM25 会索引的散文里，用分类法词元污染排序。

### D. 类型化边只留在 SQLite，并完全视为派生状态

作为*规范*答案被否决，尽管它仍然是关于未受管笔记的边的实际行为。作为一般规则它违反
所有权模型：人工整理的 `proposal` 边或手工设置的置信度，会在下一次
`museloop memory vault rebuild` 时被摧毁，因为重建会删除并重新派生所有
`origin = "vault"` 的行。人工整理必须住在某个规范的地方，而在金库优先的设计里，
那就意味着住在金库里。

## 安全与合规影响

- **新的不可信解析面。** 金库 frontmatter 是在 museloop 之外撰写的，也可能从另一台
  机器同步过来。控制手段：解析前字节封顶、安全加载器、拒绝 YAML 锚点和别名（本仓库
  已经发布过一处 YAML 拒绝服务修复，所以展开炸弹是一类确实存在的风险）、有界的
  `museloop.links` 长度，以及「非法即隔离」而不是「强制成默认值」。
- **提示词注入。** 笔记的正文是智能体可能读到的散文，它的 frontmatter 是元数据。
  任何 `museloop` 取值都不会被插值进提示词，而每一个到达消费方的取值要么来自封闭
  分类法，要么是经过校验的 slug，要么是经过校验的时间戳，要么是有界数值。笔记的
  *正文*是否可以自动进入智能体上下文，是另一条策略，在
  [adr-005-index-vs-injection-policies.md](adr-005-index-vs-injection-policies.md) 里
  决定。
- **保密性。** 该模式没有新增任何可能把秘密带出金库的字段。发现项和审计事件只携带
  代码、计数和相对路径，符合关系服务的 `NFR-1.7` 已经在执行的不含内容规则。
- **写入影响半径。** 因为只有 `museloop` 键会被改写，而且只在受管笔记里，所以写入器
  出 bug 时最坏的情况是 museloop 自己创建的文件里 `museloop` 块被写坏。一个测试会
  植入一个包含路径穿越字符的构造 `museloop.key`，并断言该键被既有的 `_sanitize_key`
  字符集拒绝，而不是变成一条路径。注意这里依赖的不对称：金库笔记的**路径**由内联的
  `realpath` 加 `startswith` 守卫做读取方向限制，且没有字符集限制（这样真实文件夹名
  也能用），而成为**写入**目标的 `museloop.key` 在构造上就是 `[a-z0-9-]`——所以写入
  面始终是读取面的严格子集。见
  [adr-007-configuration-surface.md](adr-007-configuration-surface.md) 的规则 7 和 8。
- **派生键的可读性是一种激励，不是缺陷。** 没有 `museloop.key` 的笔记会得到一个
  从路径派生、带稳定摘要后缀的键
  （[adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)），
  它刻意比撰写出来的键更不美观。因为 `Node.label` 就是这个键，从路径派生的键也编码了
  文件夹结构，这正是图投影只能为召回已经够得着的笔记发布键的原因——见 [design.md](design.md)
  里的图暴露规则。
- **可审计性。** 因为规范记录是用户自己版本控制或同步的金库里的一个文本文件，一条边的
  历史可以由人用他们已有的工具检查——这比只有 museloop 能读的数据库里的一行有更强的
  合规说服力。
