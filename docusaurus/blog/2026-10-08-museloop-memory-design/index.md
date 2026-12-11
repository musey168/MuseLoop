---
title: "museloop 记忆如何帮你和你的智能体保持上下文"
authors: [fanhongy]
tags: [deep-dive]
description: museloop 如何为智能体提供一层跨会话、跨模型、跨 CLI provider 的共享记忆。
---

在智能体式上下文工程里，智能体怎么用记忆在很多方面都起了决定作用。它能帮你提高代码质量、更省
token，也能在长会话或会话交接之间保持一致性。

记忆不只是把上一个会话的结论或摘要交给下一个会话。museloop 记忆保存的是能让下一个任务更快的
结论。它比对话记录多得多：项目决策、用户偏好、可复用的说明、文档里的发现、工作流经验，都
可以放进去。

做出来的更接近一份限定范围的项目 wiki，而不是对话记录归档。museloop 记忆的本体就是人看得懂的
markdown 文件。检索跑在一个由 SQLite 数据库支撑的索引上，另有知识图谱呈现记忆节点之间的关系，
在 museloop 界面和 Obsidian 里都能看。

museloop 给每个受支持的智能体同一套记忆工具。一个智能体用某个 CLI provider 记住一件事，换一个
provider 之后还能召回。记忆归 museloop 所有，不属于某个特定模型或 CLI，所以上下文（以及代码
质量）能跨交接活下来。

这篇文章讲这层共享记忆怎么工作。命令和配置见[最初的 museloop 记忆参考文档](https://github.com/musey168/museloop/blob/main/docs/memory.md)。

{/* truncate */}

下面讲的都是对照 museloop `v2.5.1` 验证过的。

## 为什么记忆归 museloop

museloop 为所有智能体（不区分 harness / CLI provider）保留同一层记忆，并明确这一层必须保证什么。

### 每个智能体共用一层 MCP 记忆

museloop 暴露三个核心 MCP 操作：

- `memory_store` 保存或更新一条事实。
- `memory_recall` 检索已存的事实。
- `memory_forget` 删除一条事实。

这些操作在 Kiro CLI、Claude Code、Codex 以及其它 museloop 智能体上完全一致。provider 可以换，
模型可以换，记忆 API 和作用域规则不变。

museloop 会在调用 provider 之前先解析作用域。这样每个智能体在各作用域下看到的都一致：
project、session、global、agent 和 federated 记忆。访问仍然受作用域和调用方策略约束。

museloop 非要自己持有这层记忆，原因就在这里。依赖某个 provider 私有的记忆功能，知识就会碎成
一个个彼此隔离的存储；museloop 用一个 API 守住一个存储。

![跨智能体与跨会话的一层 museloop 记忆](./shared-memory-layer.svg)

### 这个设计必须做到什么

这层共享记忆有五个目标：

1. **统一。** 每个 museloop 智能体用的是同一套 MCP 操作和作用域规则。
2. **可读。** 不装专门的数据库工具，人也能查看记忆。
3. **可检索。** 智能体不用通读整个存储就能找到一条事实。
4. **有边界。** 一条会话笔记不会变成全局规则。
5. **可恢复。** 半截写入能被发现，也能被修好。

提示词还有硬性体积上限，museloop 必须挑出一小撮有用的记忆，不可能把整个存储都塞进去。

## museloop 怎么存记忆

museloop 把记忆留在本地，把内容和元数据分开，并让每一次写入都可恢复。下面几节讲记忆存在哪、
什么会触发一次保存、写入按什么顺序来，以及写了一半时怎么补救。

### 默认就存本地

museloop 默认把记忆放在本机。markdown 文件放在 museloop 主目录下存内容，museloop 的 SQLite
数据库存元数据和生命周期状态。BM25 检索在 museloop 进程内跑，直接读本地的 markdown 文件。

放本地的好处是实打实的：记忆链路里没有云服务，文件始终在你手里，读取也快。自己打开文件就能
看清智能体到底能召回什么。

第一次写入和 BM25 检索都不需要 LLM。museloop 之后可以调用 LLM 整理已有主题，这一步是可选的。

分布式部署的 museloop 可以用远程记忆。设置 `MUSELOOP_MEMORY_API_URL`，同样一组存储、召回、
遗忘和上下文操作就会转到一台持有记忆的 museloop 服务上。MCP 契约不变，变的只是存储的位置。

### 内容放 Markdown，元数据交给 SQLite

museloop 用两个本地存储：

![museloop 记忆如何划分内容、元数据与检索](./memory-storage-architecture.svg)

Markdown 存真正的记忆正文。每个主题有一个稳定的 key，key 既标识主题，也成为文件名的的一部分。

文件头记录记忆 ID、作用域、类型和标签，带时间戳的小节记录每条观察是什么时候加进去的。智能体
更新同一个 key 时，museloop 是在那个主题后面追加一个新的带时间戳的小节，不会拿同样的 key 和
作用域再建一条记忆。主题文件长这样：

```markdown
# build-tooling
<!-- id: 7c1e9f20-... | scope: project | type: knowledge | tags: build,ci -->

### 2026-09-14T08:12:03Z
Run `make build` before every push; CI rejects an unbuilt tree.

### 2026-09-16T11:40:55Z
The build step now also regenerates the Rust bindings, so a stale
`target/` no longer breaks the wheel.
```

`# <key>` 这一行和 `<!-- id | scope | type | tags -->` 注释是文件头；每个 `### <timestamp>` 块是
一条观察。更新是追加一个新的日期小节，不会改写上面的内容。

SQLite 记的是用于过滤、排序和生命周期规则的数据，包括作用域 ID、时间戳、访问次数、来源、
token 估算和关系状态。内容检索仍然是 BM25 在 Markdown 上做的，SQLite 不替代它。museloop 怎么
从 SQLite 元数据里按新到旧列出一个作用域的主题，看下面这段[代码](https://github.com/musey168/museloop/blob/95a0975cc119caa2cfde4b2138721c7046369f0e/src/museloop/services/memory_service.py#L1848-L1858)：

```python
q = db.query(MemoryMetadataModel).filter(
    MemoryMetadataModel.scope == scope,
    MemoryMetadataModel.source_kind == source_kind,
)
if scope_id is not None:
    q = q.filter(MemoryMetadataModel.scope_id == scope_id)
else:
    q = q.filter(MemoryMetadataModel.scope_id.is_(None))
rows = q.order_by(MemoryMetadataModel.updated_at.desc()).limit(200).all()
```

Markdown 和 SQLite 对同一份记忆的表示方式不一样：

| 数据 | 事实来源 |
| --- | --- |
| 主题正文和带时间戳的历史 | Markdown |
| 检索元数据和使用计数 | SQLite |
| 关系状态和人的决定（比如一条被否决的链接） | SQLite |
| 给人看的索引 | 从上面两个存储生成 |
| `## See Also` 相关主题链接 | 从关系状态生成 |

`See Also` 是主题文件里真实存在的一节。museloop 在 `## See Also` 标题下写普通的 Markdown 链接，
指向相关的记忆主题。它是 SQLite 关系状态的可读视图，不是第二个事实来源。

SQLite 里的部分数据可以从 Markdown 重建，有些不行。比如一条被否决的关系，那是人的决定，必须留在
SQLite 里。

### 什么会触发 museloop 保存记忆

museloop 默认不会把每段对话都存下来。智能体调用 `memory_store` 时才会存一条记忆。用户直接提
要求也能触发，比如「记住这个项目用 Python 3.12」。

智能体的指令允许时，它也能在干活过程中顺手存一条可复用的事实。需要显式开启的学习环，在主管
记录下验证过的结果并发起复盘之后，可以存下一条经验。它不会在会话结束时自动跑。

museloop 目前没有通用的对话自动采集环节。这样可以避免把每条消息、每次猜测、每处密钥都变成
长期记忆。

### 先保存，再整理

museloop 智能体调用 `memory_store`，记忆服务随后走一条固定的写入路径：

![museloop 先存记忆，之后再整理](./memory-store-write-path.svg)

第一条路径是确定的，因为它跑的是固定代码，不是模型输出。museloop 锁住主题，按已知的追加格式
写入，再用一次原子替换把文件发布出去。每次写入走的都是同一套规则。

共享的 Markdown 索引有自己的一把锁，避免两个主题把彼此的索引更新弄丢。

**Compile 模式**控制的就是那个可选的第二步，有两个档位：

- `append` —— museloop 只会追加新的带时间戳小节，任何环节都不涉及 LLM，文件保持成一份纯追加
  日志。
- `llm`（默认）—— museloop 照样先写成同样格式的追加小节，然后排一个后台编译任务，由它调用
  LLM 合并重复条目、关联相关主题。

所以不管 compile 模式设成什么，写入路径本身都不会调用 LLM。*调用* `memory_store` 的智能体当然
可以是 LLM，但记下这条观察是固定代码，不是模型自己决定什么该持久化。LLM 只在事后、且只在
`llm` 模式下再进来，用于整理已有主题，这次编译排在首次保存之后。

编译器在发布结果前会检查有没有更新的写入。主题变了，museloop 就丢掉这份已经过时的结果。LLM 慢
或者失败，都不会把已保存的观察弄丢。

这条规则很硬，而且是故意的：先把观察存下来，结构以后再收拾。LLM 只碰第二步，还得你打开开关
才会碰。

### 半截写入是看得见的

museloop 不会把文件系统写入和 SQLite 提交放进同一个事务，它们是各自独立的持久化域：SQLite 靠
自己的预写日志提交，markdown 文件则先写临时文件、再原子改名到位。两者之间没有共同的提交或
回滚。文件已经改名到位之后 SQLite 提交才失败的话，没有任何机制会自动把这些文件改回去。
museloop 直接承认这个缺口，不装作它不存在。

主题文件和 Markdown 索引先写，SQLite 元数据后写。SQLite 写入失败时，museloop 抛出
`MemoryPartialWriteError`。这个错误会列出 key、作用域、作用域 ID、文件路径和已完成的阶段，并
指明该执行哪条修复命令（`museloop memory repair --apply`）。

这样调用方就知道哪些部分已经安全了。重试同一次写入可能会多出一条重复记录。

museloop 能把缺的元数据补回来。对账会扫描主题文件、校验它们，把缺失的行或索引条目重建出来。
它绝不会拿 SQLite 去反推主题正文。

### 作用域告诉 museloop 记忆在哪儿有效

一条记忆这样定义：

```text
(key, scope, scope_id)
```

key 指名主题，scope 说明这条事实在哪儿适用，需要时 scope ID 再指出具体的项目、会话或智能体。

| 作用域 | 适用范围 | 保留期限 |
| --- | --- | --- |
| `session` | 一次运行 | 14 天 |
| `project` | 一个仓库 | 90 天 |
| `global` | 所有项目 | 永久 |
| `agent` | 一个智能体配置档案 | 永久 |
| `federated` | 一台机器上的所有项目 | 永久 |

保留期限跟各作用域预期的存活时间一致。会话记忆是临时的，所以最先过期。项目记忆留得久一些，
因为项目决策常常跨很多会话还有用。global、agent、federated 记忆本来就是要跨项目或跨会话用的，
因此不过期。清理在 `museloop-server` 启动时执行，不是持续扫的。

控制保留期的不只是作用域。`user` 和 `feedback` 这两种记忆类型无论在哪个作用域都不过期，所以存在
`project` 作用域里的 `feedback` 经验过了 90 天也还在。

`federated` 作用域是全机共享的，所以它对凭证设了门槛：内容命中已知密钥模式的 federated 写入
会在落盘前被拒掉，日志里只记命中的模式名，绝不记内容。这跟 museloop 对远程 URL 和 Obsidian
导出已有的凭证处理是一个路子。

project、session、agent 三个作用域需要一个身份标识。解析不出来时，museloop 直接拒绝这次写入，
绝不退到更宽的作用域去。

项目身份按这个顺序确定：

1. 显式给出的项目 ID。
2. 规范化后的 Git remote。
3. `sha256(realpath(cwd))[:12]`。

基于 Git 的 ID 能扛住正常的 checkout 目录变动。museloop 还会为旧存储记一份路径哈希别名。它不
保存原始 remote URL，因为里面可能带凭证。

作用域和类型是两回事。作用域说明事实在哪儿适用，类型说明它是项目笔记、用户偏好、纠正，还是
参考。

## 智能体怎么用记忆

存下记忆只是一半。下面几节讲 museloop 怎么挑内容进提示词、怎么让工作流重放保持可复现、怎么
管住关系图，以及怎么把验证过的工作变成可复用的经验。

### 只把有用的记忆放进提示词

museloop 有两条取用路径。

**自动注入**给智能体一小份起始内容，依次检查 session、project、global 记忆。每个作用域最多
十条，各有各的字数上限，一个作用域没用完的额度不会匀给另一个。

每条用户消息开始时，每个 provider 收到的都是同一个 `<museloop-memory>` 内容块，里面包着一份按
作用域排序的短清单：

```text
<museloop-memory>
## Context from museloop Memory
- [project] python-version: This project targets Python 3.12.
- [project] test-runner: Run the suite with `pytest -q`; CI blocks on it.
- [project] api-auth [related]: Endpoints under /v1 require a bearer token.
- [global] commit-style: Use Conventional Commits; keep subjects under 72 chars.
</museloop-memory>
```

每一行都是 `- [scope] key: content`，`[related]` 标记表示这条是靠某种类型化关系带进来的，不是
直接选中的。内置的 provider 插件还会把这个块写进该 provider 会读的那个文件：

- Claude Code: `.claude/CLAUDE.md`
- Codex: `AGENTS.md`
- Kiro CLI: `.kiro/steering/museloop-memory.md`

文件路径因 provider 而异，记忆的挑选规则和作用域规则不变。注入是启动时的一份快照，不是每轮
对话都实时更新。

**显式召回**的检索范围超出这份快照，支持元数据检索、BM25 和混合检索。混合检索先给元数据命中的
结果，剩下的位置由 BM25 填。结果可以按时间、热度或综合分排序。

召回成功可能会让 `access_count` 加一。计数器更新失败不会挡住这次读取。

### 让工作流重放保持一致

[museloop 工作流](https://github.com/musey168/museloop/issues/583)是另一个特性，它跑的是可重复
执行的多步骤任务。记忆对工作流很关键，因为召回一条事实就可能改变结果。

假设某个工作流今天读到一条项目规则，明天这条规则变了。重放时不该把旧的工作流输入和新规则
混在一起。

museloop 为一次工作流运行只解析一次记忆，把脱敏且限长的副本存进运行清单（一个 JSON 文件，
记录这次工作流是怎么启动的）。首次运行和之后的每次重放，用的都是同一份字节。

museloop 会先把内容块存下来，再交给终端使用。存失败就让这次运行在无记忆的情况下继续，这比用
一份无法复现的上下文安全。

### 把关系当受管的数据

museloop 把关系存成**带类型的边**，不会每次读取都让模型去重建这张图。

带类型指每条链接都带一个关系类型，说明它属于哪种链接。一条边就是两个记忆主题之间存下来的链接
（主题 A → 主题 B）。每条边记着类型、来源、状态和源更新时间，还可以带上置信度、权重和证据。

产出方只能替换自己那部分边。编译结果动不了人加的边。被否决和被删除的边在重算之后依然保留。

源记忆变了，museloop 就把对应的边标成过期。过期的边需要重算，读它本身不会改变它。

museloop 有两个提升动作。关系提升是接受一条被提出来的边，指令提升是把一条经验复制进智能体
配置档案。

### 需要显式开启的学习环怎么跑

museloop 不会从每段对话里学习，学习要显式开启。环里的每一步都由主管发起。

![museloop 由主管引导的学习环](./learning-loop.svg)

整个流程有五步。图中前四步构成主管环；召回（第 5 步）发生得更晚，所以图里把它画成环外单独的
一步。

1. 主管在验证之后记录一条结果。记录里有成功与否、可选的分数和简短的不顺备注，没有对话记录。
2. 主管把工作交给复盘者。这一步不会在会话结束时自动发生。
3. 复盘者读结果、核对已有经验。它的提示词要求给出一条简短可复用的经验和一个 `Applies when:`
   触发条件。这些提示词规则并不能证明这条经验是对的。
4. `store_lesson` 把经验以 `feedback` 类型写进执行者的 `agent` 作用域。要写进别的智能体的作用域，
   调用方需要 `store_lesson` 这项能力。
5. 执行者之后再召回这条经验。召回可能会让 `access_count` 加一。默认累计三次召回后，操作者就可以
   审查一份提升计划。

没被提升过的智能体经验需要显式召回。目前自动注入只覆盖 session、project 和 global 记忆。

提升会把经验复制到配置档案的 `## Learned Patterns` 块里，不会删掉原始记忆。操作者应该像审任何
一次系统提示词改动那样审它。

## 用好 museloop 记忆

这层记忆有运行成本，也有可移植性的选择，靠上它之前值得掂量一下。下面几节讲这些取舍，以及把
记忆搬到 museloop 之外或在外面查看的办法。

### 成本与节省

好的记忆靠省掉重复劳动回本：智能体少做一次代码搜索、少读一份文档、少查一次网、少来问你一轮，
省下的是工具调用、token 和时间。

记忆也有代价：

- 半截写入之后，Markdown 和 SQLite 需要做一次对账。
- BM25 可能漏掉换了说法的同一条事实。
- 长会话里自动注入的内容可能变旧。
- 存下来的事实可能是错的。
- 注入的经验越多，占的提示词空间越大。

真正该问的问题很直接：存下来并核对一次结论，是不是比每次运行都重新找一遍更省。

### 在 museloop 之外移动和查看记忆

在写入路径之外，museloop 提供三种查看记忆的方式：搬运主题内容、在外部仓库里看关系，以及在
museloop 界面里实时浏览。

**OKF 导出与导入**搬运可移植的主题内容。导出时会检查内容里有没有凭证模式，导入时需要操作者
选择目标作用域。OKF 不保留作用域 ID、UUID、使用计数、来源和关系决定。它是迁移格式，不是完整
备份。

**Obsidian 图导出**生成一个用来浏览的仓库。每个节点写成一篇 markdown 笔记，带 YAML 元数据、
一个 H1 标题，关系用 `[[wikilinks]]` 表示。这份导出是单向的，museloop 不会把外部改动读回来。

![在 Obsidian 里以图的形式浏览 museloop 记忆笔记](./obsidian-graph-view.svg)

**museloop 界面的知识图谱**直接实时渲染同一批关系，不用先导出。它通过 `GET /graph/{provider}`
读取当前图，在浏览器里展示记忆节点和它们带类型的边，不离开 museloop、不开第二个工具就能看图。

![Obsidian 单向导出与标准仓库结构的对比](./obsidian-memory-architecture.svg)

[Obsidian 仓库集成](https://github.com/musey168/museloop/blob/main/docs/obsidian-vault.md)又加了
一种模式。映射过的仓库目录会成为某个作用域的标准 markdown 来源，没映射的作用域仍然用自带的
wiki。SQLite、BM25 和图状态都变成可以从仓库笔记重建的视图。

museloop 只在一个托管目录里写入，其它映射目录都是只读来源。目前发布的版本没有文件监听。外部
改动需要对账之后，索引和关系才是最新的。

## 小结

museloop 记忆靠留住可复用的结论来减少重复劳动，而不是把每段对话都归档。每个受支持的智能体用的
是同一套 MCP 工具和由 museloop 掌握的作用域规则。Markdown 让内容保持可读，SQLite 跟踪元数据和
关系状态。有上限的注入、显式召回、保留期限、修复能力和工作流重放，让这些知识在跨会话、跨模型、
跨 CLI provider 时依然有用且可控。

## 关于作者

Stan Fan（`fanhongy`）是 AWS 的解决方案架构师。他和团队一起做智能体系统和开发者工具，
特别关注智能体怎么在跨会话、跨模型、跨工具的情况下稳定地积累和复用上下文，
而不是把记忆变成一份没有上限的对话记录。
