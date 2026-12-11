# ADR-004：受支持的 Markdown 与 Obsidian 边界

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

**Issue:** [#644](https://github.com/musey168/museloop/issues/644)
**Status:** 提议中。**修订 3**——新增索引期的密钥行（裁决 R5 与 R14）。修订 2 新增了四行（硬链接、根逃逸、非 UTF-8、派生键冲突），并明确回答了字符集的问题。
**Decision owner:** 该 issue 的开放问题"受支持的边界——别名、嵌入、标题链接、附件、重复标题与插件元数据——必须被文档化"
**Related:** [design.md](design.md)、[adr-001-typed-relationship-representation.md](adr-001-typed-relationship-representation.md)、[adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)

---

## 背景

Obsidian 的 Markdown 方言及其插件生态，远比任何首发版本的解析器所应尝试的规模大得多。
AC6 设定了标准："可解析的 wikilink 以图关系出现，格式错误或有歧义的链接被报告，而不是
被静默地错误解析。"关键词是*报告*。首发版本允许不支持某个构造；不允许去猜。

issue 所点名的具体构造——别名、嵌入、标题链接、附件、重复标题、插件元数据——各自以
不同方式失败：

- **别名**是合法的解析输入，绝不能成为身份
- **嵌入**（`![[Note]]`）在问：被索引的内容是谁的字节
- **标题链接**（`[[Note#Heading]]`）指向一个 museloop 没有模型的子笔记锚点
- **附件**不是散文，不得被索引或成为一条边
- **重复标题**是 Obsidian 常见的状况，它让裸 basename 链接真正地有歧义
- **插件元数据**（Dataview 行内字段、Templater 语法、Kanban 看板、Excalidraw 载荷）是
  museloop 必须保留而不解释的语法

## 决策

**每个构造都被精确归类为三个桶之一——支持、降级并伴随一个发现项、或拒绝并伴随一个
发现项。每个触及解析、扫描或 reconcile 的非受支持构造，都会发出一个带类型的发现项
代码，该代码浮现于 `museloop memory vault status --format json`。那些永远不会到达
这些阶段的候选项过滤器——`http(s)` Markdown 链接、`.canvas` 文件，以及始终被排除的
路径——被有意地拒绝而不产生发现项，因为 museloop 不把它们当作笔记或链接解析的输入。**

归类是数据，而非分散的条件分支：它以如下唯一的一张表住在 `vault/findings.py` 里，
因此解析器、链接解析器、状态视图与文档无法彼此漂移。

### 边界表

| 构造 | 归类 | 行为 | 发现项代码 |
| --- | --- | --- | --- |
| `[[Note]]` | 支持 | `relates_to` 边，`origin = "vault"` | — |
| `[[Note\|Display]]` | 支持 | 同样的边；展示文本被丢弃 | — |
| `[[folder/Note]]` | 支持 | 路径限定匹配，优先于 basename 匹配 | — |
| `[[Note#Heading]]` | 降级 | 笔记级的边；标题以 `{"fragment": "Heading"}` 记录在 `attributes_json` 中；不解析到区块 | `heading_fragment_ignored`（info） |
| `[[Note#^blockid]]` | 拒绝 | 无边 | `block_reference_unsupported`（info） |
| `![[Note]]` 嵌入 | 降级 | 带 `{"embed": true}` 的 `relates_to` 边；被嵌入的正文**不**内联进索引内容 | `embed_not_inlined`（info） |
| `![[image.png]]` 以及任何没有匹配到笔记候选项的非 `.md` 嵌入 | 拒绝 | 无边，不索引。附件分类只在笔记候选项匹配之后才运行，因此一个名为 `Node.js Notes.md` 的真实笔记仍可解析。 | `attachment_ignored`（info） |
| `aliases:` frontmatter | 支持，仅用于解析 | 作为链接解析的输入读取；**绝不**用作身份，绝不作为 museloop 键 | — |
| 一个别名在同一作用域内匹配到两个笔记 | 拒绝 | 无边 | `alias_ambiguous`（warn） |
| 重复的笔记 basename | 拒绝 | 一个裸 `[[Basename]]` 若有多于一个候选项则不产生边；路径限定的链接仍可解析 | `link_ambiguous`（warn） |
| 同一作用域内重复的 `museloop.key` | 拒绝，两个笔记皆是 | 两者都隔离，都不索引 | `key_collision`（error） |
| 指向不在任何已映射文件夹、或位于被排除路径中的笔记的链接 | 拒绝 | 无边 | `link_excluded`（info） |
| 指向不存在笔记的链接 | 拒绝 | 无边 | `link_dangling`（info） |
| 目标是以 `.md` 结尾的相对路径的行内 Markdown 链接 | 支持 | 当作指向该相对路径的 wikilink 处理 | — |
| 指向 `http(s)://` 的 Markdown 链接 | 拒绝 | 无边，永不抓取 | — |
| 格式错误的 YAML frontmatter | 拒绝 | 笔记被隔离；正文不索引 | `frontmatter_malformed`（error） |
| 使用 YAML 锚点或别名的 frontmatter | 拒绝 | 笔记在展开之前被隔离 | `frontmatter_unsafe`（error） |
| 超过字节上限的 frontmatter | 拒绝 | 笔记被隔离 | `frontmatter_too_large`（error） |
| `museloop` 块中的非法值 | 拒绝 | 笔记被隔离；绝不强制转换为默认值 | `invalid_museloop_block`（error） |
| 未通过 `^[a-z0-9-]{1,60}$` 的 `museloop.key` | 拒绝 | 笔记被隔离 | `key_invalid`（error） |
| 超过 `max_note_bytes` 的笔记 | 拒绝 | 不索引 | `note_too_large`（warn） |
| Dataview 行内字段 `field:: value` | 不解释 | 留在正文中；作为散文索引；在受管重写时逐字节保留 | — |
| Templater、Kanban 及类似的正文插件语法 | 不解释 | 同上 | — |
| `*.excalidraw.md`，或携带 `excalidraw-plugin` 的 frontmatter | 拒绝 | 不索引 | `plugin_format_excluded`（info） |
| `.canvas` 文件 | 拒绝 | 不是 `.md` 文件；永不作为候选项 | — |
| `.obsidian/`、`.trash/`、`.git/`、`_museloop-*` | 拒绝 | 永不扫描；不可配置 | — |
| 根之下的任何符号链接路径组件 | 拒绝 | 不索引 | `symlink_refused`（error） |
| 同步冲突文件名（`*.sync-conflict-*`、`*conflicted copy*`、`*.icloud`、`.~lock.*`） | 拒绝 | 永不作为候选项；这包括 Dropbox 的名字，比如 `A (conflicted copy 2024).md` | `sync_artifact_skipped`（info） |
| 在大小写不敏感的文件系统上，仅大小写不同的两个路径 | 拒绝，两者皆是 | 两者都隔离 | `path_case_collision`（error） |
| `st_nlink > 1` 的候选项（硬链接） | 拒绝，除非映射设置了 `allow_hardlinks` | 不索引 | `hardlink_refused`（warn） |
| 无法解析到 vault 根之下的 `memory_metadata.file_path` | 在接收端拒绝 | 行被跳过，召回继续。扫描与 reconcile 记录一条发现行；U6 记录一个召回侧计数器 | `path_escapes_root`（warn） |
| 字节不是合法 UTF-8 的笔记 | 拒绝 | 隔离，绝不有损解码 | `note_not_utf8`（error） |
| 在 reconcile 时，笔记 frontmatter 或正文匹配了某个 `secret_gate` 模式 | 在 `secret_gate: "reject"`（**默认**）下拒绝；在 `"warn"` 下仅报告 | `reject` 会隔离；`warn` 会索引并记录该发现项。**该发现项在两种模式下都会被报告**——模式改变的是笔记是否被索引，绝不改变运维者是否被告知。该发现项只携带匹配的**模式名**，绝不携带匹配到的字节 | `secret_detected`（`reject` 下为 error，`warn` 下为 warn） |
| 两个不同路径产生同一个派生键 | 拒绝，两者皆是 | 两者都隔离；`detail` 标记 `derived` 以区别于作者写下的重复 | `key_collision`（error） |
| 在稳定性检查期间大小或 mtime 发生变化的笔记 | 推迟 | 本次运行跳过；先前的行保持原样 | `unstable_skipped`（warn） |
| 正文 wikilink 超过 1000 个 | 降级 | 保留前 1000 个链接 | `link_limit_exceeded`（warn） |
| 超大或含控制字符的链接目标 | 拒绝 | 无边 | `link_target_invalid`（warn） |
| 超过聚合扫描字节预算 | 推迟 | 剩余候选项被跳过 | `byte_budget_exceeded`（warn） |
| 超过配置的笔记数量上限 | 推迟 | 剩余候选项被跳过 | `note_limit_exceeded`（warn） |
| 缺失的映射文件夹 | 推迟 | 映射被跳过 | `mapping_folder_missing`（warn） |
| 不可读的映射文件夹 | 推迟 | 映射被跳过 | `mapping_folder_unreadable`（warn） |
| 其它方面合法的 UTF-8 笔记文本中含有 NUL 字节 | 拒绝 | 笔记被隔离 | `note_contains_nul`（error） |
| 重复的 `museloop.links` 条目解析到同一个 target/type，但 status、confidence 或 authored origin 不同 | 对该元组拒绝 | 不投影任何行；YAML 列表顺序无法选出一个赢家 | `museloop_link_conflict`（warn） |
| 同一个 source/type 投影出超过 64 条边 | 降级 | 先保留规范条目，再按目标排序保留仅正文条目 | `edge_limit_exceeded`（warn） |
| 一个不同的身份替换了同一路径上被排除的笔记 | 作为新笔记接受 | 替换者可以索引；原身份无论之后出现在哪里都保持被排除 | 无 |

### 使该表一般化的规则

1. **拒绝而不是猜。** 每个有歧义的情形都不产生边，而不是选一条边。
   `link_ambiguous` 和 `alias_ambiguous` 是首发版本最想取第一个匹配的两处；两者都是
   拒绝。
2. **身份绝不从展示名推断。** 别名和标题文本只影响解析，别的什么都不影响。这正是
   当用户重命名一个展示别名时，能让 [ADR-006](adr-006-identity-and-change-detection.md)
   的身份故事保持稳定的原因。
3. **不解释不等于不保留。** 插件正文语法作为散文被索引，并由受管笔记写入器逐字节
   重新发出。一个往返测试断言：一个含有 Dataview 行内字段、注释和异常 frontmatter
   键序的笔记，在一次仅改 `museloop` 块的重写之后逐字节不变。
4. **发现项有严重级别，严重级别有含义。** `info` 是预期之中、正常的（一个能用的
   vault 里有一条悬空链接不算缺陷）。`warn` 意味着一个笔记部分不可用。`error` 意味着
   该笔记被隔离。`status` 按代码报告计数，让用户看到"412 info, 3 warn, 0 error"
   并按比例行动。
5. **被拒绝的笔记是被隔离，而不是被静默省略。** `vault_note.status = 'quarantined'`
   保留一行，使该笔记在 `status` 中可见，也让之后的 reconcile 能清除它。一个被省略的
   笔记会与一个不存在的笔记无法区分。**被隔离的笔记绝不投影进图**，因为 `Node.label`
   是键，而一个从路径派生的键编码了文件夹结构，所以发布它的节点会暴露一个被有意
   设定为不可召回的笔记的结构与标题。见 [design.md](design.md) 中的图暴露规则。
6. **永不联网。** 一个 `http(s)://` 链接永远不会被抓取，也永远不会成为一条边。明确
   声明这一点，是因为链接解析器恰恰是有人日后会想把它变得"乐于助人"的那个组件。
7. **没有基于字符集的笔记路径拒绝，所以没有 `path_charset_refused` 行。** 修订 1
   通过为笔记路径指定 `safe_join_under_base` 而暗示了这样一行，其逐段
   `\A[A-Za-z0-9._-]+\Z` 检查会拒绝一个名为 `museloop Design` 或 `Références` 的
   文件夹——也就是大多数真实的 vault——而规则 5 将因此有义务为那次拒绝给出一个发现项
   代码。修订 2 移除了成因而不是增加代码：笔记路径由 `os.path.realpath` 加一个正向
   的 `startswith(root + os.sep)` 守卫，就地钉在每个文件系统接收端旁边，这不需要对
   字符做任何假设。唯一存留的字符集规则只适用于 `managed_folder`，且是一个**配置
   加载错误**、而非逐笔记的发现项，因为它涉及的是 museloop 创建的一个文件夹，而不是
   用户编写的笔记。存留的逐笔记*路径*拒绝是 `symlink_refused`、`hardlink_refused`、
   `path_escapes_root` 和 `path_case_collision`，都在上表中成行。
8. **一个只有恶意或损坏输入才能触发的拒绝，仍然要成行。** `path_escapes_root` 无法
   从一个格式良好的 vault 中产生——它需要一个被投毒或过期的 `memory_metadata` 行——
   而它仍然成行，因为替代方案是一个其触发不可见的守卫。它的"牙齿测试"在
   [test-strategy.md](test-strategy.md) 中被点名。

   发现项词汇表有三个维度、三个对应的承载面。Markdown 构造与 reconcile 运行结果
   是 `vault_finding` 行，键到一个笔记和一次运行。召回运行结果是 vault 键控的计数器：
   一次召回没有 run id，也可能没有单一路径可挂到一行。U6 拥有读侧的
   `path_escapes_root` 结果，并把记在召回运行的计数器面上，而 `scan.py` 继续把扫描与
   reconcile 的发生记为发现项。这防止一个不可见的读侧守卫被误当作"默认使用
   `vault_finding`"的理由。
9. **`secret_detected` 是唯一一个由启发式、而非解析结果驱动的拒绝，而这改变了该行
   必须承诺的东西。** 本表中的其他每一个拒绝都是可判定的：一个符号链接要么是、要么
   不是，YAML 要么能解析、要么不能。`scan_for_secrets` 是一个有序的、由十二个正则
   组成的拒绝列表（`aws_access_key`、`aws_secret_access_key`、`pem_private_key`、
   `anthropic_api_key`、`openai_api_key`、`github_fine_grained_pat`、`github_pat`、
   `gitlab_pat`、`slack_token`、`jwt`、`bearer_token`、`secret_assignment`；撰写时为
   六个），其中一个是 `(?i)(?:password|passwd|secret|pwd)\s*[:=]\s*\S{6,}`——所以一份
   把 `password: hunter2` 当作示例引用的 runbook、或一份关于凭证处理的设计笔记，都会
   命中。**在一个知识 vault 里，那是普通内容，不是错误，而正是这一具体误报类别，
   证明了逃生舱口的正当性**，而不是把它当作一种削弱。由此有三个后果。

   第一，严重级别是**取决于映射的**而非固定的，本表中没有其他行如此：`reject`
   （出厂默认）下为 `error` 并隔离，`"warn"` 下为 `warn` 并被索引。因此
   `findings.py` 必须把这一个代码的严重级别建模为配置的函数，而非常量。

   第二，**发现项在两种模式下都会被报告**（裁决 R14）。模式治理索引，而绝不治理披露。
   一个静默索引了含密钥笔记的 `warn` 映射，会是两种设计中最糟糕的组合——`warn` 的
   暴露，加上默认之所以被选择正是为了避开的盲目。

   第三，发现项必须指明**模式**，而绝不是匹配内容，好让
   `museloop memory vault status` 的输出仍安全到能粘贴进 issue——与
   `scan_for_secrets` 自己的 docstring 对其调用者施加的内容无关规则一致。

   **被否决的替代方案**（裁决 R14），之所以记录，是因为这一行的形态是一个保密性
   决策，而非解析决策：

   - **总是隔离，不提供覆盖。** 最简单的规则、最强的保证，但它会让一个记录了凭证
     处理的 vault 部分不可召回，且除了编辑用户自己的笔记之外没有受支持的补救——
     而非目标禁止 museloop 那样做，那对一个 vault 所有者也是不合理的要求。
   - **默认 `warn`、`reject` 选择加入。** 颠倒了 AC10 最初被标记的理由。不安全的
     姿态绝不能成为你未读文档就得到的东西。
   - **按模式设置置信策略**——对高置信模式（`aws_access_key`、`pem_private_key`）
     总是隔离，对宽松的 `password:` 正则只警告。这是最精确的答案，也是**自然的未来
     精化方向**，被明确推迟而非驳回。它要求按置信度对全部十二个模式分类、并随后
     维护那份分类，这使得分类本身成为一个安全相关的评审面——一笔值得日后连带
     "哪些模式实际误发"的证据一起付出的成本，而现在不值得去猜。

## 后果

**正面。**

- AC6 由构造满足，也能由测试满足：对表中每一行都有一个 fixture 笔记和一条针对发现项
  代码的断言。
- 该边界是可发布的。整张表逐字进入用户文档，因此用户无需读代码就能预测 museloop 会
  如何对待他们的 vault。
- 由于该表是一个模块里的数据，日后为一个构造增加支持是改一行加一条解析器分支，而
  文档从同一来源重新生成。
- 带代码的隔离把"museloop 忽略了我的笔记"从客服问题变成一条命令就能回答的事。

**负面，且被接受。**

- **降级的标题链接可能出乎意料。** 一个写了 `[[Design#Read path]]`、意指某个具体
  章节的用户，得到的是笔记级的边。片段被保留在边属性里，好让之后的版本能解析它，
  而 `info` 发现项让这次降级可见。
- **嵌入不是内容。** 一个主要由 `![[…]]` 转写来拼成笔记的用户，会发现它被索引的正文
  近乎为空。这是有意的：内联会引发一个归属问题（这些是谁的字节？）、一个无界的
  传递展开风险，以及 BM25 的重复问题——同一段文本会被打两次分。已文档化，并配一个
  `status` 计数使其可度量。
- **歧义在图里产生沉默。** 两个名为 `Design.md` 的笔记意味着该作用域里每个裸
  `[[Design]]` 都不产生任何边。发现项点名候选项，而补救办法——加上 `museloop.key`，
  或改用路径限定的链接——在发现项的帮助文本里。选中一个候选项会更糟：它会一半时候
  是错的，且永远不可见。
- **这张表很长。** 这是该准则的代价。一张短表意味着某处有未文档化的行为。

## 被否决的替代方案

### A. 尽力解析——取第一个匹配，忽略无法解析的东西

否决。它直接违反 AC6 的"被报告而不是被静默地错误解析"。它的失效模式是可选中最糟的：
一条看起来正确、处在一个人类信任的图里、却指向错误笔记的边。不把图与 vault 手工
比对，就无法察觉这种静默误解析。

### B. 仅严格模式——拒绝任何含有不受支持构造的笔记

否决。它在实践中无法满足 AC3。真实的 vault 里大多笔记都含有嵌入、附件和插件语法，
所以严格解析器会隔离真实 vault 的大部分，让既有知识不可召回——正是该 issue 存在是为了
解决的那个问题。三桶分类之所以存在，是为了让一个含有一个不受支持构造的笔记仍能贡献
它的散文。

### C. 把解析委托给一个兼容 Obsidian 的库或一个 Obsidian 插件

否决。要求一个 Obsidian 插件是一条明确的非目标。一个第三方的 Obsidian 方言库会是
不受信任输入路径上的一个新依赖，自带其解析边界与拒绝服务姿态，而实际需要的构造只是
一个有界 frontmatter 解析（`python-frontmatter`，已是直接依赖）加一个 wikilink 正则。
它还会把边界的定义交给别人的发布节奏，而边界恰恰是 AC6 要求 museloop 去文档化的东西。

### D. 把 Dataview 行内字段解释为结构化元数据

否决。它是最像众望所归的选项，也是最昂贵的：`field:: value` 没有封闭词汇表，所以解释
它意味着从不信任输入接受任意键进入 museloop 的元数据模型，并且它把分类学 token 塞进
BM25 所排序的正文文本里。把它们保留为散文不花任何成本，也不丢失任何
`museloop.links` 尚未表达的东西。

## 安全与合规影响

- **该边界是一条拒绝服务边界。** `frontmatter_too_large`、`frontmatter_unsafe`、
  `note_too_large` 和 `museloop.links` 上限的存在，是为了让单个精心构造或损坏的笔记
  无法在一次 reconcile 期间耗尽内存或 CPU。YAML 锚点与别名拒绝专门针对展开炸弹；
  本仓库已经发布过一次 YAML 拒绝服务修复，所以这一类问题是活的而非理论的。
- **拒绝符号链接组件是一项限制控制。** 一个指向 vault 之外文件的符号链接笔记，否则
  会让一个被映射的文件夹读取任意的文件系统内容，同时看起来像一条 vault 笔记。复用了
  `memory_reconciliation._first_symlink_component`。
- **排除始终被排除的路径是有意不可配置的。** `.obsidian/` 存放 Obsidian 自己的配置与
  插件数据；`.trash/` 存放用户删除的笔记。一个被误编辑的配置绝不能把其中任何一个拉进
  语料。
- **`path_case_collision` 防止一个跨平台保密缺陷。** 在大小写不敏感的文件系统上，
  `Private.md` 与 `private.md` 是同一个文件；在大小写敏感的上面则是两个。静默地对相对
  路径做大小写折叠，会在 Linux 上合并两个不同的笔记，可能把敏感度不同的材料统一起来。
  相反，两者都被隔离。
- **`link_excluded` 封堵了一条排除绕过。** 没有它，一个被排除的笔记仍可能作为边的目标
  出现在图里，把它的存在与名字泄露给任何能读图的人。拒绝该边让排除成为彻底的。
- **链接解析器不访问网络**，移除了一个外泄路径：一个含有指向攻击者控制 URL 的链接的
  精心构造笔记，无法让 museloop 发出一个"该笔记已被读取"的请求信号。
- **发现项是内容无关的。** 一个发现项携带一个代码、一个严重级别、vault 相对路径和有界
  计数——绝不是笔记字节，绝不是某个匹配到的 secret-gate 模式的内容。这与关系服务已经
  强制执行的内容无关报告规则一致，因此 `museloop memory vault status` 的输出可以安全
  地粘贴进 issue。
