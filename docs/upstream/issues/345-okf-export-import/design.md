# 设计：museloop 记忆的开放知识格式（OKF）导出/导入

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** #345
**实现方式：** 已合并的 PR #384（`1ab0ea9`）
**状态：** 已实现的历史设计记录
**范围：** 记录保留在源码注释中的设计与实现决策，编号为 D1-D7。后续工作项在本文末尾带状态标注。

---

## 摘要

PR #384 增加了 `museloop memory export --format okf` 和
`museloop memory import --format okf`，让 museloop 的
基于 wiki 的记忆可以发布成一整个普通目录的 OKF v0.1 markdown 文件
（对 git/Obsidian/同步友好），也可以从这样的目录再导入回来。该特性构建在一层小型的
`MemoryArchiveBackend` 抽象基类 + 注册表之上（这是项目既定的
可扩展性模式），因此那份搁置中的 museloop 原生 tar.gz 格式（分支
`docs/memory-import-export`，不在 main 上）以后可以作为第二个后端接进来，
而不需要动 CLI 或服务层。

导出被当作一条**解密边界**：每个主题正文在离开 museloop 存储之前都要经过
密钥门禁，而导出私有 `session`/`agent` 作用域需要一个显式的 `--include-private` 标志
（导出严格按作用域进行）。导入始终需要一个显式的 `--target-scope`，并把每一行都
走一遍 `MemoryService.store()`，这样 SQLite 元数据、`index.md` 和文件锁都保持一致。

导出是确定性的、幂等的（文件名稳定、frontmatter 键序稳定、
可直接比较渲染后的字节），这让后续的 `museloop memory sync <dir>`
命令（维护者诉求，不在本文范围内）成为同一个写入器之上的一个薄循环。

---

## 实现对账

实现遵循 D1-D7，并交付了归档后端注册表、OKF
目录与确定性 tar 导出、目录导入、CLI 命令，以及
只读的 `GET /memory/export` API。它也解决了设计中的三个开放
问题：

1. 一个包只包含一个作用域。`manifest.md` 把该作用域（以及存在时的 `scope_id`）
   记为人类可读的溯源信息；导入会忽略它，并要求
   一个显式的目标作用域。
2. `MemoryService.store()` 增加了建议中的可选 `occurred_at`
   参数，并实现了 D5 的排序规则和未来时间戳钳制。
3. 保留路径 `history/` 下的文件仍然没有 frontmatter，也不
   被当作 OKF 主题。

有一处已实现的偏离值得挑明：每次导出，包括空导出，都同时包含 `index.md` **和** `manifest.md`。
原来的 D7 简写说空包只有 `index.md`。清单是 D4 的生成式镜像警告和 D5 的溯源决策
所要求的，而且测试锁定了已实现的「两个文件的空包」这一形态。

---

## 背景

### PR #384 之前已存在的东西

- **内容存储：** `MEMORY_BASE_DIR` 下的 wiki markdown 文件
  （`~/.aws/museloop/memory/<container>/wiki/<scope>[/<scope_id>]/<key>.md`），
  由 `MemoryService`（`services/memory_service.py`）写入并加锁。
- **主题文件形态**（由 `store()` 产生）：

  ```markdown
  # <key>
  <!-- id: <uuid> | scope: <scope> | type: <memory_type> | tags: <csv> -->

  ## 2026-07-01T12:00:00Z
  <entry content>

  ## 2026-07-02T09:30:00Z
  <newer entry content>

  ## See Also
  - [other-key](../<scope_id>/other-key.md)
  ```

  `<!-- id | scope | type | tags -->` 注释是元数据头；
  `## <ISO-timestamp>` 各节以追加方式累积（被推迟的 LLM 编译器
  以后可能重写整篇文章，同时保留头部和 `## See Also`）。
- **索引：** 每个容器的 `wiki/index.md`，条目行形如
  `- [key](scope/key.md) — type:X tags:Y ~Ntok updated:Z`，由 `_parse_index` 解析。
- **元数据镜像：** SQLite 的 `MemoryMetadataModel` 行（key、scope、scope_id、
  file_path、tags、provenance、`access_count`、`related_keys`、编译时间戳）。
  SQLite 是派生但对交叉引用而言权威；wiki 文件才是内容的事实来源。
- **校验器：** `MemoryService._sanitize_key`（小写 slug、削减到基名、
  防路径穿越）、`get_wiki_path`（基目录包含性检查），以及共享
  路径校验器 `clients/tmux.py::_resolve_and_validate_working_directory`
  （realpath + 绝对路径守卫 + 被封禁系统目录的 frozenset）——项目规则要求
  所有用户提供的路径都走它。
- **密钥门禁：** `services/secret_gate.py::scan_for_secrets()`——纯函数、有序的
  具名正则拒绝列表，返回第一个命中的模式**名称**（或 None）。
  目前用于给 `federated` 写入设门禁。
- **CLI：** `cli/commands/memory.py`——`list/show/delete/clear/lint/compact/heal`。
  **已核实：** 这些命令直接实例化 `MemoryService()`；它们**不**
  走 HTTP API。服务端有一份 list/show/delete/clear 的 REST 镜像
  （issue #286，`api/main.py`）供 Web UI 使用，但 CLI 的模式是
  直接调用服务。导出/导入遵循 CLI 的实际模式（见 D6）。
- **在这项工作之前不存在任何形式的导出/导入。**

### 搁置分支上已存在的东西（`docs/memory-import-export`）

一份 museloop 原生 tar.gz 包的设计：全保真归档（作用域、scope_id、
溯源信息，含 SQLite 元数据），并带有一份成文的 tar 威胁模型
（gzip 压缩比上限、解压后大小上限、单文件上限、路径穿越拒绝）。它是
被搁置而不是被否决——本设计为它保留了 `museloop` 这个格式名，并定义了
它将来接入的接口。

### #345 中记录下来的维护者（haofei）诉求

1. `museloop memory sync <dir>`——让一个 OKF 目录持续保持镜像（后续项）。
2. 让 OKF 目录能被 Obsidian web clipper / museloop 看板消费，形成实时的
   知识图谱视图（后续项）。
3. 关于图归属的澄清——存在一个镜像时，知识图谱归谁所有（D4）。

---

## 格式映射（museloop ⇄ OKF v0.1）

| museloop wiki 构造 | OKF v0.1 构造 | 方向 / 说明 |
|---|---|---|
| `<key>.md` 文件名（已净化的 slug） | `<key>.md` 文件名 | 两个方向都成立；key 通过 `_sanitize_key` 已满足 OKF 的文件名规则 |
| `# <key>` H1 | `title` frontmatter（正文中也保留为 H1） | 导出；导入时 `title` 只是信息性的——key 来自文件名 |
| `<!-- id: … \| scope: … \| type: … \| tags: … -->` 头部注释 | YAML frontmatter：`type`（必填）、`tags`（列表） | 导出时重写；导入时由 frontmatter 合成 |
| `type`（museloop 的 `MemoryType`：user/feedback/project/reference） | `type` frontmatter（OKF §9 要求） | 两个方向 1:1；未知的 OKF 类型在导入时映射为 `reference`（已文档化的强制转换） |
| `tags: a,b,c`（csv） | `tags: [a, b, c]`（YAML 列表） | 两个方向都成立 |
| 最新的 `## <ISO-ts>` 节正文 | 主题正文（frontmatter 之下） | 导出：只取最新一节；**`timestamp` frontmatter = 该最新节的 ISO 时间戳**（它与它所描述的正文配对） |
| 更旧的 `## <ISO-ts>` 各节 | 每个主题一个 `history/<key>.md` 历史文件 | 导出，且只在带 `--include-history` 时；关于 log.md 与 history/ 的取舍见 D2 |
| 首次条目的时间戳（主题创建时间） | `created` frontmatter（museloop 额外输出的键） | 仅导出；多一个字段，以免创建时间与 `timestamp` 混淆。导入时按 D5 保留 `timestamp`；`created` 是信息性的（容忍未知键的导入器会忽略它，我们的也是） |
| 最新内容的开头约 1 句 | `description` frontmatter（推荐） | 仅导出，派生而来；导入时丢弃（正文才是权威） |
| `## See Also` 链接 | `## See Also` 链接，路径按包内相对形式规范化 | **在 PR 1 中仅导出（导入时有损）。** `store()` 没有 related-keys 参数，而 `## See Also` 块是 SQLite `related_keys` 的投影（D4）——导入会在 `store()` 之前从正文里剥掉这个块，并在报告里统计被丢弃的链接。`related_keys` 的摄取是设计好的后续项（见 D5） |
| `wiki/index.md`（`- [key](path) — type:… tags:… ~Ntok updated:…`） | `index.md`（`* [Title](url) - description`，无 frontmatter） | 导出：按 OKF 的行形式重新生成；导入：忽略（主题才是权威） |
| `scope`、`scope_id` | —（丢弃） | **导出有损。** OKF 不带作用域；导入需要显式的 `--target-scope` |
| SQLite 溯源（`source_provider`、`source_terminal_id`）、`access_count`、`related_keys` 原始单元、编译时间戳 | —（丢弃） | **导出有损。** 全保真是 `museloop` 格式的职责 |
| `id`（uuid） | —（丢弃） | 导入时由 `store()` 铸造新的 uuid |

包中的保留文件名：`index.md`、`manifest.md`（多作用域说明、开放
问题）、`history/` 下的任何东西。其他所有 `*.md` 都必须能解析为一个 OKF
主题（符合 OKF §9）。

---

## 架构

### 模块布局

```
src/museloop/services/memory_archive/
    __init__.py        # registry: register_backend(name, cls), get_backend(name)
    base.py            # MemoryArchiveBackend ABC + ExportReport/ImportReport dataclasses
    okf.py             # OkfArchiveBackend — first implementation
    # museloop.py           # future: museloop-native tar.gz backend (parked branch)
```

常量（新名字，按强制规则全在 `constants.py` 里）：
`MEMORY_ARCHIVE_DEFAULT_FORMAT = "okf"`，以及——为将来的 `museloop` tar
后端保留的——`MEMORY_ARCHIVE_MAX_DECOMPRESSED_BYTES`、`MEMORY_ARCHIVE_MAX_FILE_BYTES`、
`MEMORY_ARCHIVE_MAX_GZIP_RATIO`。

### 这个抽象基类

```python
class MemoryArchiveBackend(ABC):
    """One import/export format for the museloop memory store."""

    format_name: str  # registry key, e.g. "okf"

    @abstractmethod
    def export_bundle(
        self, scope: str, scope_id: Optional[str], dest: Path,
        include_history: bool, redact: bool, prune: bool = False,
    ) -> ExportReport: ...

    @abstractmethod
    def import_bundle(
        self, src: Path, target_scope: str,
        conflict_policy: str, dry_run: bool,
        terminal_context: Optional[dict] = None,
    ) -> ImportReport: ...
```

`ExportReport`：若干计数（exported、skipped_secret、redacted、pruned、unchanged、
links_dropped），外加逐主题的跳过原因，且只携带**模式名称**。没有
`skipped_private` 计数——导出严格按作用域进行，所以私有作用域
是在标志位层面设门禁的（整个命令报错，D5），而不是逐主题跳过。
`ImportReport`：若干计数（imported、skipped_conflict、replaced、merged、rejected、
see_also_dropped、bodies_escaped、timestamps_clamped）、逐文件的解析/校验
错误、**解析出的目标作用域和 scope_id**（对于 `--scope project`，即按 cwd
解析出的项目 id——D5），以及 `dry_run` 标志。

后端会收到一个 `MemoryService` 实例（构造注入），并且只使用它的
公开/已校验接口：读取时，按容器索引遍历 `_parse_index`，
再通过 `_parse_wiki_file` 读取每个主题文件——**不用** `recall()`，因为它的 `limit`
参数会限制结果数量（默认 10），而它的排序在这里毫无意义；
导出器必须枚举该作用域的每个主题，而这正是索引遍历能做到的。写入走
`store()`/`forget()`；校验走 `_sanitize_key`/`get_wiki_path`。
后端绝不直接写 wiki 文件。

### 注册表

与 `backends/registry.py`（TerminalBackend）和 provider 管理器形态相同：
一个模块级字典，在导入时通过 `register_backend("okf",
OkfArchiveBackend)` 填充。`get_backend(name)` 在名字未知时抛出 `ValueError`，
CLI 把它映射为 `click.ClickException`，API 把它映射为 HTTP 400。

---

## 决策（精简版 ADR）

### D1 —— 共享后端接口：`MemoryArchiveBackend` 抽象基类 + 注册表

- **背景。** 路线图上有两种归档格式：OKF（本 issue）和
  搁置中的 museloop 原生 tar.gz（`docs/memory-import-export`）。项目有一条硬性的
  强制规则：可扩展性通过抽象基类 + 注册表实现（`BaseProvider`、
  `TerminalBackend`、`MuseloopPlugin`）——绝不对类型名做 if/else。
- **决策。** 在 `services/memory_archive/base.py` 中定义 `MemoryArchiveBackend`
  （方法为上面的 `export_bundle`、`import_bundle`），按格式名注册。
  OKF 作为第一个后端交付（`okf`）；搁置的 tar.gz 格式以后注册为 `museloop`。
  一个 CLI 开关选择后端：
  `museloop memory export|import --format {okf,museloop}`。
- **后果。** 第一个 PR 的脚手架略多（为了一个实现就要抽象基类 + 注册表 +
  报告数据类）。换来的是：`museloop` 后端作为纯增量落地；CLI/API/服务代码从第一天起
  就与格式无关；安全姿态（密钥门禁、作用域规则）要么住在共享接口里，
  要么就是一份明确的按后端契约，而不是每种格式各造一套。
- **否决：现在就写独立的 `okf_export.py` 模块，以后再统一。** 今天更省事，
  但「以后统一」意味着等 `museloop` 到来时要重构一个已经交付的 CLI 接口，
  而且它直接违背了已确认的「抽象基类 + 注册表」规则。迁移成本
  无论哪种方式都只付一次；先付它可以保住这条规则。

### D2 —— 包的形态：一整个 markdown 目录

- **背景。** 主要消费方是 git 仓库、Obsidian 库、Notion
  导入器和文件同步工具——它们全都想要散落的 markdown 文件，而不是一个
  归档包。OKF v0.1 本身就规定的是「目录中的文件」。
- **决策。** 导出包是一个**普通目录**：
  - 每个主题 → `<key>.md`（沿用现有的已净化 key 作为文件名），带 YAML
    frontmatter。`type` 必填；`title`、`description`、`tags`、`timestamp`、
    `created` 在可推导时输出。museloop 的头部注释按映射表重写为
    frontmatter。
  - **最新的** `## <ISO-ts>` 节成为正文。更旧的节折叠进
    **`history/<key>.md`**（每个主题一个历史文件，原样保留带时间戳的各节），
    且只在带 `--include-history` 时输出。
    *为什么用 `history/` 而不是每个主题追加式的一个 `log.md`：* 单个 `log.md`
    把每个主题的历史交织进一个文件，这会破坏逐主题的
    字节比较幂等性（D3——一个主题变化就会重写整个共享
    日志），扩展性也差，还会污染图视图。`history/` 子目录
    作为保留路径被排除在 OKF §9 符合性检查之外，
    让比较保持逐主题，也让 Obsidian 用户可以直接无视这一个文件夹。
  - `index.md` 按 OKF 的行形式重新生成：`* [Title](key.md) - description`，
    无 frontmatter。museloop 的 `~Ntok`/`updated:` 标注被丢弃。
  - `manifest.md` 总是输出，包括空作用域。它记录
    格式、作用域、可选的 scope_id，以及 D4 的只读镜像警告。它没有
    frontmatter，导入把它当作保留的溯源信息，绝不当作路由权威。
  - `## See Also` 链接在**导出**时透传并做路径规范化：museloop 的
    `../<scope_id>/<key>.md` 相对形式被改写为包内相对的
    `<key>.md`。目标 key 不在包内的链接（例如指向一个
    因密钥被跳过的主题）会保留为纯文本而非链接，并在报告中
    统计。（导入方向：See-Also 在 PR 1 中有损——见 D5。）
  - **按作用域的包布局。** 对 `global`、`project` 和 `federated` 导出，
    所有主题都落在一个扁平目录里（一个作用域、一个 scope_id——不会
    冲突）。对 `session`/`agent` 导出（只有带
    `--include-private` 才能到达，D5），两个不同的 scope_id 可能持有同一个 key，
    所以扁平目录会冲突；这些作用域会导出到每个 scope_id 一个子目录：
    `<scope_id>/<key>.md`，其中 `index.md` 的链接指向这些
    子目录。`history/` 采用同样的嵌套。
  - `scope`、`scope_id`、溯源信息、`access_count`、uuid 都被**丢弃**——
    导出有意是有损的（在映射表中有文档）；全保真
    是 `museloop` 格式的职责。
  - `-o out.tar.gz` 是一个可选的便利项：同一个目录写入器先写进
    一个临时目录，然后打包成 tar。没有单独的归档代码路径。
- **后果。** OKF 的往返按设计是有损的（作用域必须
  在导入时重新提供；除非用过 `--include-history`，否则历史会折叠）。
  这个目录可以被每个目标工具零解包直接消费。
- **否决：归档优先（以 tar.gz 为主产物）。** 归档对真正的消费方
  （git diff、Obsidian、同步）来说是敌对的，会把
  整个 tar 威胁模型变成*强制*的攻击面而不是可选的，
  而且与搁置的 `museloop` 格式的领域重复。tar 包
  仍以一个包装开关的形式保留。

### D3 —— 确定性与面向同步

- **背景。** 维护者诉求 #1 是将来的 `museloop memory sync <dir>`，它让一个
  OKF 目录持续保持最新。只有导出是幂等的，同步才便宜；
  否则每次运行都会重写每个文件，git/Obsidian 的抖动
  永无止境。
- **决策。** 导出是**幂等的**：
  - 稳定的文件名——沿用现有的已净化 key，不变。
  - 稳定的 frontmatter——固定的键序（`type`、`title`、`description`、`tags`、
    `timestamp`、`created`）、确定性的 YAML 序列化（不依赖字典顺序）、
    LF 行尾、单个结尾换行。
  - 通过直接字节比较做变更检测：把渲染出的
    `<key>.md` 内容编码为 UTF-8，与 `path.read_bytes()` 比较；完全
    相等 → 跳过（报告为 `unchanged`）。不计算内容哈希。文件内容里
    不嵌入任何 mtime 或导出运行时间戳（未变更的主题没有任何
    逐次运行会变化的东西）。
  - `--prune`：存在于目标目录但已不在 museloop 作用域中的
    主题会被删除（保留路径 `index.md`、`manifest.md`、`history/`
    按同一条规则处理，依据是它们的来源主题）。默认关闭——
    在用户提供的目录里删文件是破坏性操作。
  - `index.md` 从最终的主题集合重新生成，所以它是所导出主题的纯函数，
  同时也是稳定的。
- **后果。** 什么都没变时，重新导出到同一目录是空操作
  （第二次运行重写零个文件——有个测试断言这一点，D7）。`sync`
  变成「循环：用 `--prune` 导出」加一个 watch 触发器——设计在
  后续项里，**不**在本 PR 里。
- **否决：每次导出都做朴素的完整重写。** 写入器更简单，
  但会让每次导出都变成一次完整的 git diff / 完整的 Obsidian 重建索引，
  并且断掉那条轻量同步的后续路径（同步本来就需要自己的差异比较器——
  差异比较器属于写入器，只应写一次）。

### D4 —— 图归属：museloop 服务端是唯一事实来源

- **背景（维护者诉求 #3）。** 一旦 Obsidian 库里存在一个 OKF 镜像，
  用户*可以*在那里编辑它。一个有关联的知识图谱有两个可写副本，
  就需要 museloop 并不具备的冲突解决、编辑溯源和合并语义。
- **决策。** **museloop 服务端拥有知识图谱**——wiki 主题、它们的
  元数据，以及 See-Also 边集（SQLite `related_keys` 是权威；
  渲染出的 `## See Also` 块是它的投影）。OKF 导出/同步
  产生一个供 Obsidian/Notion/看板使用的**只读镜像**。导入的存在
  是为了**迁移和摄取**（把外部 OKF 语料*搬进* museloop，或
  在机器之间搬移），而不是为了往返镜像中所做的编辑。
  面向用户的文档和生成的 `manifest.md` 都说明了这一点；导出
  报告载荷只包含操作计数器和跳过原因。
- **后果。** 在镜像中所做的编辑会被下一次带 `--prune`/内容重写的导出
  覆盖。这是成文的契约，不是数据丢失。
  看板和 clipper 得到一个一致的图，因为写者只有一个。
- **否决：双向编辑。** 至少需要：frontmatter 中的逐主题编辑
  溯源（谁/何时/基础哈希）、museloop 侧与镜像侧并发编辑的
  三方合并或 CRDT 语义、冲突 UI，以及在*入站*路径上
  等价于逐文件完整导入的密钥门禁。全部推迟；
  如果有朝一日要做，它会建立在本设计的导入路径加上
  frontmatter 里的一个基础哈希字段之上。

### D5 —— 安全模型

导出和导入以相反的方向跨越记忆存储的信任边界；
每个方向各有明确的控制。（精简版 ADR：这里所有条目的背景都是
项目已确认的安全规则——复用共享校验器、不做临时性的路径
校验、密钥处理只用模式名称。）

**导出 = 解密边界。**
- 每个主题正文（包括 `--include-history` 时的历史节）在写入之前都要
  经过 `secret_gate.scan_for_secrets()`。
- 默认策略：**拒绝该主题，继续导出**。`ExportReport`
  列出主题 key 和匹配到的**模式名称**（例如
  `aws_access_key`）——绝不列出匹配到的字节，这与 `store()` 里
  federated 写入的日志规则一致。
- `--redact`：不是跳过，而是把每处匹配替换为
  `[REDACTED:<pattern_name>]` 并导出该主题（计为 `redacted`）。
  **这需要在 `secret_gate.py` 里新增一个公开函数**——已核实：
  `scan_for_secrets()` 只返回*第一个*匹配模式的*名称*
  （没有匹配片段，也没有后续匹配），而 `_SECRET_PATTERNS` 是私有的，
  所以在不动私有成员的前提下无法在现有接口上构建脱敏。
  在 `scan_for_secrets()` 旁边加上 `redact_secrets(content) -> tuple[str, list[str]]`（脱敏后的
  文本、每个命中模式的名称），并保持该模块纯函数/无 I/O 的契约；`scan_for_secrets()` 保持不变。
- **作用域隐私：** 导出严格**按作用域**进行（一个包一个作用域，
  开放问题 1），所以私有作用域的处理是标志位级别的门禁，而不是
  逐主题跳过：`--scope session` 或 `--scope agent` 在未传
  `--include-private` 时会**报错**。这些作用域保存的是每会话 /
  每 agent profile 的工作状态，本来就不该离开这台机器；
  global/project/federated 才是可共享的层级。（因此 `ExportReport` 里没有
  `skipped_private` 计数器——任何东西都不会因为隐私而被悄悄
  跳过；命令要么运行，要么拒绝。）
- *被否决的替代方案：* 全导出并给出警告。字节已经落盘
  （甚至可能已经提交/同步）之后再警告，不构成边界。

**导入 = 不可信输入。**
- `--target-scope` 是**必需的**——OKF 不带作用域，默认一个
  会悄悄把记忆归错文件。允许的目标：`global`、`project`、`federated`。
  **导入到 `agent` 作用域被彻底禁止**，`session` 作用域
  同样不提供（CLI 无法解析出有意义的 session_name，而
  批量写入另一个 agent 或会话的私有层级，恰恰是 `store()` 的守卫
  要防的那种跨作用域污染）。作用域绝不会被
  从包内容自动推断。
  *被否决的替代方案——从包的 `manifest.md` 推断作用域：* 清单
  是由产出这个包的人写的、供人阅读的溯源信息；信任它来决定作用域
  等于把一个不可信输入文件变成一个授权输入（一个包可以自我声明
  `federated`，从而绕过操作者的意图）。显式的 `--scope` 把路由决策
  留在操作者手里。
- **`--scope project` 绑定到 CLI 的 cwd。** 项目 scope_id 由
  `resolve_project_id()`（环境/设置覆盖 → 规范化的 git remote →
  cwd 哈希兜底）从 CLI 所在的目录解析出来——包对此没有发言权。
  由于这个绑定是隐式的、很容易搞错（从错误的检出目录导入会让每个
  主题都归错文件），`ImportReport`——**包括 `--dry-run` 输出——必须
  回显解析出的项目 id**（以及一般情况下的 scope_id），
  好让操作者在写入前后核对目的地。
- **校验器复用（强制规则——不重新实现）：**
  - 键：文件名主干 → `MemoryService._sanitize_key`；主干无法
    原样通过净化器往返的文件会被拒绝（与
    `_parse_related_keys` 适用的规则相同），而不是被悄悄改名。
  - 目的地包含性：所有写入都走 `store()`，它通过
    `get_wiki_path` 解析路径（基目录包含性 + 路径穿越检查）。
  - 用户提供的 `src`（导入）和 `dest`（导出）路径：用
    `clients/tmux.py::_resolve_and_validate_working_directory` 里的共享校验器验证。
    **已核实的约束：** 那个函数是 `TmuxClient` 的私有方法，
    只校验*目录*，并且要求路径已经存在——这些都
    不适合归档目标（导出 dest 可能还不存在；`-o
    out.tar.gz` 是文件）。按强制规则（复用，不要重实现），
    本 PR **把它抽取到一个共享模块**（例如
    `utils/path_validation.py::resolve_and_validate_path`），契约稍作调整：
    realpath 规范化 + 绝对路径守卫 + 同一份
    被封禁系统目录 frozenset，在目标尚不存在时应用于**最近的存在祖先**；
    导出目的地用 `allow_create=True`（校验后 mkdir）；
    `-o out.tar.gz` 目标用 `allow_file=True`。`TmuxClient` 委托给抽取出的函数，
    并沿用它更严格的「必须已存在」设置，因此 tmux 行为
  不变（有个回归测试断言这一点）。
  - **导入主题中的 See-Also 链接：在 PR 1 中仅导出（导入时有损）。**
    已核实：`store()` 没有 related-keys 参数，而
    `## See Also` 块只由编译流水线写出，它是 SQLite `related_keys` 的
    投影——按 D4 那是权威的边存储。因此，把这个块
    通过 `store()` 往返无法以正文透传的方式实现；
    更糟的是，把这个块留在正文里会在条目节内嵌一段过期的
    `## See Also`。PR 1 的行为：在调用 `store()` 之前，从导入的
    正文中解析并**剥掉**任何 `## See Also` 块，并在报告中
    统计被丢弃的链接（`see_also_dropped`）。这与本设计的有损说法
    一致（作用域、溯源信息和 uuid 已经被丢弃）。*设计好的
    后续项（不在 PR 1）：* 一个导入后的元数据步骤，从被剥掉的
    块中收集有效的同包 key（净化器往返 +
    存在于包内的检查），并在所有主题存储完成后通过
    `_upsert_metadata` 写入 SQLite `related_keys`，让编译
    流水线重新以原生方式渲染该块。推迟的原因是它会写入一个
    导入路径否则从不碰的元数据列，并且需要自己的
    排序/校验测试。
  - **正文针对结构伪造的净化。** `store()` 会把
    导入的正文追加到一个 `## <ts>` 标题之下，因此一个含有
    自己的 `## 2026-01-01T00:00:00Z` 行或 `<!-- id: … | scope: … -->`
    注释的不可信正文，会为之后的每个读者伪造条目边界和元数据头
    （`_parse_wiki_file` 把*最后一个* `## <ISO-ts>` 匹配当作最新条目；
    头部改写的正则匹配第一个头部
    注释）。**决策：在导入时转义。** 任何匹配
    时间戳节正则（`^## \d{4}-…Z$`）或头部注释
    正则的正文行都会加上一个零宽安全的转义前缀（渲染为
    `\## …`／注释掉的标记），该文件会记入报告
    （`bodies_escaped`）；该主题仍然会被导入。曾考虑过并否决
    拒绝整个文件——合法笔记里引用 museloop 自身格式的内容
    （关于 museloop 的文档！）会变得无法导入。对这个风险
    默默接受则被彻底否决：这正是 D5 存在的
    不可信输入边界。
- **Tar 输入（将来，在导入接受 `museloop` 或 `-o` 产出的 tar 包时）：**
  照搬搁置分支的威胁模型——gzip 压缩比上限、
  解压后总大小上限、单文件大小上限、成员路径穿越
  拒绝（不允许绝对路径、不允许 `..`、不允许符号链接/硬链接）。这些上限放在
  `constants.py` 里。第一个 PR 只接受**目录**，所以这一条
  只是文档说明，尚未实现。
- **冲突策略**（`--conflict`，默认 `skip`）：
  - `skip`——同 key、同目标作用域的已有主题胜出；该文件计为
    `skipped_conflict`。
  - `replace`——先 `forget()` 再 `store()`（新 uuid、全新的单条目文章）。
  - `merge`——对已有 key 调用 `store()`；它的 upsert 语义会把
    导入的正文追加为一个新的带时间戳的 `## <ts>` 节（正是今天
    重新 store 一次的效果）。
  - `--dry-run` 会跑完整的解析/校验/密钥流水线，并产出
    `ImportReport`，而不调用 `store()`。
- **写入一律走 `MemoryService.store()`，绝不裸写文件。** 这
  让 SQLite 元数据、`index.md` 重新生成、逐主题 flock，以及
  跨作用域写入守卫都留在唯一一条已经实现了它们的代码路径上。
  **已实现的解法：** `store()` 增加了可选的
  `occurred_at: Optional[datetime]` 参数，用于 `## <ts>` 节标题
  以及主题为新时的 `created_at`。这样就避免了在写入之后
  再修补文件和元数据。

  **`occurred_at` 的排序规则（正确性必需，不是可选项）。**
  `store()` 的契约是只追加：新的 `## <ts>` 节总是落在
  最后，而每个读者（`_parse_wiki_file`）都把**最后一个**时间戳当作
  `updated_at`、把最后一节当作当前内容。如果一次 merge 导入
  提供的 `occurred_at` 比已有主题的最新节*更早*，
  天真的追加会产出一个节时间戳
  乱序的文件——更糟的是，它的「最新」内容成了最旧的那条。
  **决策：钳制。** 当 `occurred_at` < 已有主题的最新
  节时间戳（或 `>` now，针对时钟偏移的包）时，`store()` 用
  `now()` 作为 `## <ts>` 节标题，而原始的 OKF 时间戳会
  作为条目的第一行记录在正文内
  （`_Originally recorded: <ISO-ts>_`），这样溯源得以保留，同时不破坏
  排序。未来时间戳的钳制（`occurred_at` > now）同样适用于新主题，
  而不只是 merge；只有顺序正确、非未来的时间戳才会
  被原样使用。除此之外，新主题和顺序正确的 merge 都原样使用 `occurred_at`。
  `ImportReport` 会统计被钳制的条目（`timestamps_clamped`）。
  *被否决的替代方案——按时间戳顺序插入该节：* 这样能
  保持文件按时间排序，但需要在 `store()` 内部重写文件的节
  结构，那会破坏它的追加契约，与被推迟的 LLM 编译器的
  `expected_content` 令牌产生竞态，并改变每个现有调用方的最新条目
  语义。重排历史是编译器的事，不是 `store()` 的事。
- 当目标作用域是 `federated` 时，导入还会对入站正文运行
  `scan_for_secrets()`（与 `store()` 现有的 federated 门禁保持一致——
  反正我们会调用 `store()`，它也会触发；归档层只是把它报告为
  逐文件拒绝，而不是中止整个导入）。

### D6 —— 接口面

- **背景。** 项目规则说 HTTP API 是 MCP 的唯一集成
  接口；任务书问的是记忆 CLI 是否也照此办理。**已核实：**
  `cli/commands/memory.py` 为每个现有命令构造 `MemoryService()` 并直接调用；
  `api/main.py`（issue #286）里的 HTTP 镜像是为 Web UI 存在的，不是为 CLI。
  因此 CLI 导出/导入应当遵循的模式
  是**直接调用 MemoryService**，与它的同类命令一致。
- **决策。**
  - CLI：
    ```
    museloop memory export --format okf --scope <s> [-o DIR|FILE.tar.gz]
                      [--include-private] [--include-history] [--redact] [--prune]
    museloop memory import --format okf --scope <s> PATH
                      [--conflict skip|replace|merge] [--dry-run]
    ```
    （导入时的 `--scope` 就是必需的 `--target-scope`；沿用 `--scope` 这个
    标志名能让 CLI 与每个同类命令保持一致。导入时的
    选项：按 D5 只有 `global|project|federated`。）
  - HTTP：`GET /memory/export?format=okf&scope=<s>` 返回一个 **tar 流**
    （`application/gzip`），由同一个目录写入器写进临时目录后打包——一个
    为看板 / clipper 后续项准备的只读 GET 接口面。错误按项目规则在
    边界上映射为 `HTTPException`。**POST 导入 API 被
    推迟**（后续项）：在服务端接受上传的归档，会把
    整个 tar 威胁模型在没有任何现实消费方的情况下拉进第一个 PR。
  - 服务：`MemoryService.export_memories(fmt, …)` / `import_memories(fmt, …)`
    是薄委托层——从注册表解析后端，注入 `self`，
    然后调用它。`MemoryService` 里没有任何格式逻辑。
- **后果。** 一个写入器同时服务 CLI 目录导出、CLI tar 导出和
  HTTP 流。CLI 与它的同类命令保持一致（直接调服务），
  API 接口面也与 #286 的只读镜像理念保持一致。
- **否决：让 CLI 走 HTTP API。** 这样确实能照字面遵守
  「单一接口面」规则，但会违背其他每个 `museloop memory` 命令
  已被核实的既定模式，并让一次纯粹本地的文件系统操作
  也要求有一个运行中的 `museloop-server`。

### D7 —— 测试计划

（作为决策锁定，以便测试与实现同一次提交
交付，按团队规则用 pytest。CI 门禁：`uv run black --check src/ test/` 加 isort 必须
在 PR 之前是干净的。）

| # | 测试 | 断言 |
|---|---|---|
| 1 | 往返，global + project 作用域 | 导出 → 每个非保留的 `*.md` 都能解析出非空 `type` 的 YAML frontmatter（符合 OKF §9）→ 在显式 `--scope` 下导入到一个**全新的 `MEMORY_BASE_DIR`**（tmp_path + 注入的 base_dir）→ 主题可通过 `recall`/`museloop memory list` 召回且内容一致 |
| 2 | 密钥门禁回归 | 含有一个植入的 `AKIA…` 密钥的主题：默认导出**跳过**它；`ExportReport` 携带 `aws_access_key`（模式名称）且**报告和日志的任何地方都没有内容字节**；`--redact` 导出时带上 `[REDACTED:aws_access_key]` |
| 3 | 私有作用域门禁 | `export --scope session` / `--scope agent` 不带 `--include-private` 时报错（整个命令，什么都没写）；带上该标志则成功，主题按 scope_id 嵌套（D2 布局） |
| 4 | 幂等重新导出 | 第二次导出到同一目录重写**零**个文件（字节/mtime 断言）；删掉一个 museloop 主题后，`--prune` 恰好删掉那个文件 |
| 5 | 冲突策略矩阵 | 已有 key × {skip, replace, merge} × {dry_run 开/关}：skip 让文件和 SQLite 保持不动；replace 产出全新的单条目文章；merge 追加一个新的 `## <ts>` 节；dry_run 在报告所有结果的同时不做任何改动 |
| 6 | 路径穿越攻击导入夹具 | 含有 `../evil.md` 式名字的包，以及一个主干无法通过净化器往返的主题：以报告条目的形式被拒绝；含有一个跳出包的 See-Also 链接像其他链接一样被剥掉（测试 11）；`MEMORY_BASE_DIR` 之外什么都没写 |
| 7 | 容忍未知 frontmatter 键 | 带有额外 OKF/Obsidian 键（`aliases`、`cssclass` 等）的主题干净导入；未知键被忽略，不是错误 |
| 8 | 缺少必需的 `type` | 没有 `type` 的 frontmatter → 逐文件拒绝（进报告），导入继续 |
| 9 | 存储路径完整性 | 导入的主题有 SQLite 元数据行和 `index.md` 条目（证明写入确实走了 `store()`） |
| 10 | 时间戳保留 + 钳制 | 新主题导入：`## <ts>` 标题和 `created_at` 反映 OKF 的 `timestamp` frontmatter（按映射表的最新节语义）；`timestamp` 早于已有最新节的 merge 导入：标题钳制到 now()，原始时间戳出现在条目正文中，`timestamps_clamped` 被计数（D5 排序规则） |
| 11 | 导入时剥掉 See-Also | 含 `## See Also` 块的导入主题：该块不在存储的正文里，链接计为 `see_also_dropped`，没有写入 `related_keys` |
| 12 | 正文伪造被转义 | 含有假的 `## <ISO-ts>` 行和假的 `<!-- id: … -->` 头的导入正文：按 D5 转义这些行，`_parse_wiki_file` 仍把真实条目标为最新，`bodies_escaped` 被计数 |
| 13 | 报告回显解析出的作用域 | `import --scope project --dry-run` 的输出包含 `resolve_project_id` 解析出的项目 id（D5） |
| 14 | 校验器抽取回归 | 抽取出的共享路径校验器：tmux 工作目录行为不变（必须已存在、封禁目录被拒）；归档模式接受尚不存在的导出 dest（最近祖先校验）以及 `-o out.tar.gz` 文件目标 |

另外：`get_backend("nope")` 抛出的 `ValueError` 会呈现为 CLI 错误 / HTTP 400；
导出空作用域会产生一个有效的空包，其中包含 `index.md` 和
`manifest.md`。

- **后果。** 这套测试把 D5 的安全决策（门禁、转义、钳制、
  作用域回显）锁成回归测试，代价是第一个 PR 的测试面更大
  （为一个后端约 14 个测试区域）。
- **否决：在后续 PR 里补测试。** 这违反团队已确认的
  同一次提交测试规则，而且安全边界行为（测试 2、6、12）
  恰恰是那些绝不能未经验证就交付的部分。

---

## 安全章节（给评审者的 D5 摘要）

- 出站：对每个正文做 secret_gate 扫描；默认跳过，`--redact` 为显式
  开启（通过 `secret_gate.py` 里新增的 `redact_secrets()`）；
  报告/日志里只有模式名称；`--scope session|agent` 不带 `--include-private` 时报错。
- 入站：显式的目标作用域（只有 global/project/federated；agent 被禁止；
  project 绑定到 `resolve_project_id(cwd)` 并在报告中回显）；
  文件名主干的净化器往返；正文结构伪造（假的 `## <ts>`／
  头部注释）在导入时被转义；`## See Also` 块被剥掉
  （PR 1 中仅导出）；所有写入走 `store()`（通过
  `get_wiki_path` 做包含性控制、flock、SQLite+索引一致性、federated 门禁）；
  从 `clients/tmux.py` 抽取共享路径校验器用于 `src`/`dest`；tar
  加固为将来的 tar 输入路径做了文档说明，PR 1 中只支持目录。
- 没有新的长期状态，没有凭证，没有网络。HTTP 接口面是
  只读 GET。

---

## PR #384 之后的后续项状态

1. **已推迟：`museloop memory sync <dir>`**（haofei 诉求 #1）。已实现的
   导出器仍然适合那条轻量循环：
   ```
   museloop memory sync --format okf --scope <s> DIR
                   [--interval 60s | --once] [--prune] [--redact]
   ```
   `--once` = 一次导出流程（等价于 `export --prune`）；`--interval`
   按定时器重跑（或者以后通过事件总线在记忆写入事件上重跑）。
   按 D4，sync 将是只导出的。没有实现 `museloop memory sync` 命令。
2. **在 issue #348 下通过多个已合并的 PR 单独完成**——#402
   （`84d79ff`，契约与注册表）、#416（`98443e3`，providers）、#424
   （`67f8e4b`，API 与三个文件落点）和 #442（`d7c1cd0`，Sigma 渲染器、
   Web 视图和缓存）：museloop 现在有了带类型的 `GraphView`、记忆 provider、Web
   Memory 标签页图、MCP Apps Sigma 渲染器，以及 OKF/Obsidian/GraphML 图
   落点。这完成了「可查看」这个结果，但没有实现持续的
   OKF 目录同步；见
   [`../../knowledge-graph-viewing.md`](../../knowledge-graph-viewing.md)。
3. **已推迟：POST `/memory/import` API。** 这需要 tar 威胁模型的
   实现（上限放在 `constants.py`）以及一个面向变更端点的鉴权方案。
   已实现的 HTTP 接口面仍然是只读导出。
4. **有意为之的非目标：双向编辑。** 在 D4 中被否决；导出的
   文件是生成的镜像，不是第二个可写存储。
5. **已推迟：`museloop` 归档后端。** 搁置的 `docs/memory-import-export`
   工作仍可能成为第二个注册表条目；目前只注册了 `okf`。
6. **已推迟：导入时的 See-Also 摄取。** 一个导入后的元数据步骤
   （在 D5 中设计）会从被剥掉的 `## See Also` 块中收集有效的同包 key，
   并通过 `_upsert_metadata` 写入 SQLite `related_keys`，让编译流水线
   重新渲染该块。已实现的导入器仍然只是剥掉并报告这些链接。

---

## 已解决的实现问题

1. **多作用域合并包：** 不行。一个包代表一个作用域，因为 OKF
   没有作用域字段，而合并后的包若不
   发明逐文件的 scope 元数据就无法重新导入（那会成为 museloop 的扩展，
   从而违背使用标准格式的意义）。一个顶层 `manifest.md`（保留名）
   记录这个包是从哪个作用域/scope_id 导出的，纯粹作为
   人类可读的溯源信息——导入绝不信它来决定作用域
   （D5）。想要「全部内容」的用户可以对每个作用域各导一次，
   放进同级的目录里。
2. **时间戳保留：** 实现使用
   `store(occurred_at=...)`；不使用写入后的修补。
3. **历史 frontmatter：** 历史文件位于保留路径 `history/` 下且没有 frontmatter，
   并被排除在 OKF 主题符合性检查之外。
