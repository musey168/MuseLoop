# 记忆系统

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 的记忆系统为 agent 提供持久化、跨会话的存储能力。agent 在会话期间存储事实、决策与偏好；当 agent 开始下一个会话时，museloop 会把相关记忆作为上下文重新注入。

## 能力

- **五种作用域**（`global`、`project`、`session`、`agent`、`federated`）以及四种类型标签。
- 通过 MCP 工具进行 **store / recall / related / forget**；通过
  `museloop memory` CLI 进行 **list / show / delete**。
- **Markdown wiki 存储**，配一个 SQLite 元数据索引。
- **搜索**：关键词（BM25）、按时间新近度，或混合；结果按新近度、复合三因子评分（BM25 + 新近度 + 使用量）或使用量排序。
- 相关记忆之间的**交叉引用**，在召回时可展开。
- 作为 `<museloop-memory>` 块**自动注入**到每个终端的首条消息之前。
- **LLM wiki 压实**（`museloop memory compact`），重写主题文章。
- **Lint 检查**（`museloop memory lint`），检测孤儿、矛盾、过时断言等。
- **自愈**（`museloop memory heal`），把 lint 发现转化为修复——默认干跑（dry-run），`--apply` 才实际改动，并留有完整审计轨迹。
- **分层保留 / 清理**、每日审计日志，以及记忆 Web UI。

由 vault 支撑的记忆行为、配置、索引与保留上限记录在 [Obsidian Vault Knowledge Source](obsidian-vault.md)。

## 工作原理

1. **agent 存储一条记忆**，在会话期间通过 `memory_store` MCP 工具
2. **museloop 将其持久化**为 `~/.aws/museloop/memory/` 下的一个 markdown wiki 文件
3. **下次会话启动时**，museloop 在 agent 的首条消息之前，将匹配的记忆作为 `<museloop-memory>` 上下文块注入
4. **agent 召回**，当需要显式查找时使用 `memory_recall`

## 架构：如何与 SQLite 协作

museloop 将记忆保存在**两个耦合的存储**中，了解各自的作用很有帮助：

- **Markdown wiki 文件** —— **内容**存储。每个记忆 key 对应一个文件，保存人类可读的文章及其带时间戳的条目（见
  [存储布局](#存储布局)）。
- **SQLite**（`memory_metadata` 表）—— **元数据 / 索引**存储，也是元数据查询的**唯一权威来源**。每个 wiki 文件对应一行。数据库位于
  `~/.aws/museloop/.../museloop.db`。

每次 `memory_store` 都会写**两者**：它写入/更新 markdown 文件，*并且*在 `memory_metadata` 中 upsert 对应行。每次 `memory_recall` 都读**两者**：BM25 关键词搜索在 wiki **内容**上运行，而新近度、使用量与复合三因子评分读取 **SQLite 的列**（`last_accessed_at`、`access_count`、`created_at`、`updated_at`、`tags`、`token_estimate`、`related_keys`、……）。

```
STORE
  agent (MCP) ─┐
               ├─▶ memory_store ─▶ MemoryService ─┬─▶ Markdown wiki file  (CONTENT)
  (no CLI      │   (resolves scope_id)            │   memory/.../wiki/{scope}/{key}.md
   store path) ┘                                  │
                                                  └─▶ SQLite: memory_metadata  (upsert)
                                                      (METADATA / INDEX — source of truth)
                                                      1 row/file: key, scope, scope_id,
                                                      tags, access_count, timestamps,
                                                      token_estimate, related_keys

RECALL
  agent (MCP) ─┐
               ├─▶ memory_recall ─▶ MemoryService ─┬─▶ BM25 keyword search ▶ wiki CONTENT
  museloop memory   │                                   │
  list/show ───┘                                   └─▶ recency / usage / 3-factor
                                                       ▶ SQLite metadata columns
                                                  │
                                                  └─▶ ranked results (metadata + content)
```

SQLite 是索引，也是元数据查询的唯一权威来源；wiki 文件保存内容。CLI 的读取/维护命令（`list`、`show`、`lint`、`compact`、`heal`）走同一个 `MemoryService`——只有**写入新记忆**是 MCP 专属的。

## 作用域 vs. 类型 —— 唯一容易让人混淆的区分

这是两个**正交**的维度。把它们搞混是"我的记忆去哪了？"这类问题最常见的来源。

- **`scope`** 决定记忆在磁盘上**存放在哪里**（以及谁能把它读回来）。它是唯一控制位置的要素。
- **`memory_type`** 只是一个刻进文件的**分类标签**——它**从不**改变记忆落地的位置。

> **不存在"用户文件夹"，也不存在 `user` 作用域。** `user` 是*类型*，不是作用域。
> 一条"用户记忆"就是 `memory_type="user"`——按惯例存放在 `scope="global"`，以便在
> 每个项目间通用。`feedback` 与 `reference` 同理：这四种类型都可以附加到任意作用域。

## 记忆作用域

作用域控制记忆存放在哪里、谁能把它读回来。

| 作用域 | 存储位置 | scope_id | 何时使用 |
|---|---|---|---|
| `global` | `memory/global/wiki/global/` | 无（`None`） | 跨项目事实：用户偏好、编码规范 |
| `project` | `memory/{project_id}/wiki/project/` | `project_id`（cwd 哈希 / 覆盖） | 项目专属：架构决策、约定 |
| `session` | `memory/global/wiki/session/{session_name}/` | `session_name` | 临时：仅当前会话的笔记 |
| `agent` | `memory/global/wiki/agent/{agent_profile}/` | `agent_profile` | 角色专属：该 agent 角色始终套用的模式 |
| `federated` | `memory/federated/wiki/federated/` | 无（`None`） | 机器级共享层：本主机上所有项目共享的事实 |

`project` 是默认作用域。项目身份通过一条优先级链解析——先是 `MUSELOOP_PROJECT_ID` / `memory.project_id` 覆盖，其次是规范化后的 git remote URL，最后是兜底的 `sha256(realpath(cwd))[:12]` —— 这样即使项目被重命名或移动，也依然可被召回。

**scope_id 解析。** `global` 与 `federated` 不需要 id（`scope_id=None`）。其他每个作用域都需要一个可解析的 id，取自终端的上下文——`project` 取自 `realpath(cwd)`，`session` 取自 `session_name`，`agent` 取自 `agent_profile`。如果一个既非 `global` 也非 `federated` 的 store 无法解析出 id，它会抛出 `ValueError`，而不是写到错误的位置。

> **注意：** `session` 与 `agent` 作用域存储在 `global` 容器*之下*，按其 `scope_id` 嵌套。只有 `project` 与 `federated` 拥有各自的顶级目录。

## 记忆类型

类型是分类标签——它不影响存储位置（见上文
[作用域 vs. 类型](#作用域-vs-类型--唯一容易让人混淆的区分)）。

| 类型 | 用于 |
|---|---|
| `project` | 架构说明、项目约定（默认） |
| `user` | 用户偏好、工作风格 |
| `feedback` | 纠正、需要避免的重复性错误 |
| `reference` | 指向外部资源、文档、链接的指引 |

## MCP 工具

agent 通过 `museloop-mcp-server` MCP 服务器使用这些工具。

### `memory_store`

存储或更新一条记忆。如果 key 已存在，新内容会作为带时间戳的条目追加（upsert）。

```
memory_store(
  content="Always use pytest for testing in this project",
  scope="project",          # optional, default: "project"
  memory_type="feedback",   # optional, default: "project"
  key="testing-framework",  # optional, auto-generated from content if omitted
  tags="testing,pytest"     # optional
)
```

成功的结果可能包含 `superseded`：本次 store 替换掉的版本，每个形如 `{key, scope, reason, undo}`。见下文
[自动取代与撤销](#自动取代与撤销)。当没有取代任何内容时，该字段不出现。

> **存储仅限 MCP。** 没有 `museloop memory store` 命令——CLI 可以
> `list`/`show`/`delete`/`clear`/`lint`/`compact`/`heal`/`export`/`import`，但*写入*
> 记忆始终通过 `memory_store` MCP 工具（`import` 是唯一例外：它批量写入 bundle 主题，
> 每个主题都走同一条 store 流水线）。

#### 存入各作用域

唯一能改变记忆*落地位置*的参数是 `scope`。`memory_type` 只是作为标签随身携带，且是正交的——可以把 `user`、`feedback`、`reference` 或 `project` 搭配任意作用域传入。每个非 `global` 作用域需要终端上下文中的某一块来解析其 `scope_id`；若无法解析，store 会抛出 `ValueError`。

```python
# global — cross-project. No scope_id needed.
memory_store(
  content="User prefers concise answers with no trailing summary",
  scope="global",
  memory_type="user",          # a TYPE label, not a scope — lands in global anyway
  key="answer-style",
)

# project (default) — scope_id = sha256(realpath(cwd))[:12], from the terminal's cwd
memory_store(
  content="Always use pytest for testing in this project",
  scope="project",
  memory_type="feedback",
  key="testing-framework",
  tags="testing,pytest",
)

# session — scope_id = session_name, from the terminal context
memory_store(
  content="For this session, reuse the existing auth middleware; do not rewrite",
  scope="session",
  memory_type="project",
  key="auth-decision",
)

# agent — scope_id = agent_profile, from the terminal context
memory_store(
  content="As the reviewer, always check for missing error handling first",
  scope="agent",
  memory_type="project",
  key="review-checklist",
)

# federated — machine-wide shared tier. No scope_id needed.
memory_store(
  content="This host's internal package index is at http://pkgs.corp.local/simple",
  scope="federated",
  memory_type="reference",
  key="internal-pypi",
)
```

**各作用域解析 `scope_id` 所需的终端上下文：**

| 作用域 | 需要的终端上下文 |
|---|---|
| `global` | 无 |
| `federated` | 无 |
| `project` | `cwd` → 哈希为 `project_id`（或 `MUSELOOP_PROJECT_ID` / git remote 覆盖） |
| `session` | `session_name` |
| `agent` | `agent_profile` |

### `memory_recall`

按关键词查询及可选过滤器搜索记忆。

```
memory_recall(
  query="testing",         # optional, searches content
  scope="project",         # optional, filter by scope
  memory_type=None,        # optional, filter by type
  limit=10,                # optional, default 10, max 100
  search_mode=None,        # optional: "hybrid" (default), "bm25", "metadata"
  sort_by=None,            # optional: "recency" (default), "score", "usage", "relevance"
  include_related=False    # optional, expand cross-referenced memories
)
```

`sort_by` 控制排序：`recency`（最新优先）、`score`（复合三因子——BM25 相关性 + 新近度 + 使用量）或 `usage`（访问最多）。当未给出 `scope` 时，结果遵循作用域优先级：`session` > `project` > `global`。

`memory.ranking.default_sort` 默认为 `recency`，保留既有的结果顺序。将其设为 `bm25`，可使既无 `search_mode` 也无 `sort_by` 的查询召回按 `search_mode="bm25"` 的方式排序；无查询的列举仍按新近度排序，显式参数始终优先。这是一项针对 #861"相关性优先"提案的选择加入的度量，并非更改默认值。

`relevance` 是选择加入的，且需要一个查询；省略、为空、仅含空白的查询走完全相同的 `recency` 路径。其他排序模式保持其既有的查询处理。混合相关性使用既有的加宽候选池；元数据与 BM25 相关性也各自加宽其单一来源。每个来源考虑
`max(limit, min(200, max(50, 3 * limit)))` 行。部分 BM25 匹配只填充全词匹配留下的空位，全词匹配排在最前。

在每个层级内，排名是归一化后的 BM25 乘以一个年龄因子。只有原生项目记忆得到 `0.85 + 0.15 / (1 + days_old / 30)`；每个 vault 行及其他所有作用域都是时间中性的。未来日期钳制为零年龄；naive 日期按 UTC 处理。一个恰好 365 天的精确匹配年龄因子约为 0.861，因此一个词法强度为 0.862 的新鲜匹配可以胜过它。这些常量需要 rollout 验证。平局时按词法强度和完整身份决胜，不做时间戳决胜。当一个非空批次归一化后全为零时（包括只有非正原始 BM25 分数的批次），相关性在每个层级内回退到完整身份顺序。作用域优先级与取代降级仍然适用；年龄因子乘以零没有效果。Explain 将此情况报告为 `lexical_degenerate`；排名不变。未指定作用域时，作用域优先级仍占主导。只有返回的主行会增加访问量；相关展开保持不变。

活跃的取代目标在 `score` 与 `relevance` 中始终被降级，使用既有的同作用域关系谓词。`memory.lifecycle.enabled` 不会撤销这种词法模式降级。显式 recall 不会排除被取代的记忆。默认 recall 与注入保持不变。较旧的远程记忆归属方可能拒绝新的排序值；请同时升级两个节点。

### `memory_related`

围绕一条记忆遍历活跃的、同作用域的关系，而不返回记忆正文。

```
memory_related(
  key="testing-framework",
  scope="project",                 # optional; omission must resolve unambiguously
  depth=1,                         # optional: 1 or 2
  types=["relates_to"],            # optional relationship-type filter
  direction="both",                # "in", "out", or "both"
  limit=20                         # optional, maximum returned neighbours
)
```

结果包含确定性的 `edges` 以及去重后的 `neighbours`；它包含每条走向某个返回邻居的已遍历边。邻居记录携带身份、类型、状态，以及一个由内容派生的简短 `hook`；完整的记忆内容被刻意省略。遍历在每一跳都套用相同的 recall 可见性与资格规则，因此一条隐藏记忆不能出现，也不能桥接两条可见记忆。只有活跃边参与；提案既不被跟随也不被返回。省略作用域时，若有多条可见记忆拥有该 key，则返回 `ambiguous_scope`；key 不存在则返回 `not_found`。`memory_related` 显示来自任意生产者（包括 human、compiler 和 `content_link`）的既有活跃边；`memory.relationships.content_links` 设置只控制未来 authored-link 边的产生。

### `memory_forget`

按 key 移除一条记忆。

结果中的 `action` 是权威。遗留的 `deleted` 布尔值意味着 museloop 完成了 forget 操作，而不一定意味着某个 vault 文件被删除。对于由 vault 支撑的记忆，museloop 会将该笔记从索引中移除并保留其文件；请查看返回的 `path` 以获取保留的 vault 位置。

```
memory_forget(
  key="testing-framework",
  scope="project"
)
```

### `memory_restore`

撤销一次 `memory_store` 结果所报告的自动取代。

```
memory_restore(
  key="bridge-schedule",
  scope="project",          # optional, default: "project"
  version="2026-11-25T08:00:00Z#0:<digest>"  # exact hint from the store result
)
```

所请求的先前条目会以同一 key 追加，authored links 完好保留。version 提示包含时间戳、条目序号，以及主题 ID 与条目内容的摘要，
因此该提示不能用于另一条笔记。未改变的重复写入不会使先前的提示失效。重复请求会返回 `already_restored`，不再写入，并返回相同的 `reverse_undo` 提示；若之后发生了一次不同的替换，旧提示会返回 `stale_version`。当其版本元数据存在时，restore 会恢复先前的类型与标签；否则使用当前值并返回 `metadata_restored: false`。一个无版本元数据的畸形主题头块会被拒绝为 `metadata_unavailable`，而不是猜测类型或标签；此类主题不会发出撤销提示。有效的头会返回一个用于反转该恢复的 `reverse_undo` 提示；畸形的头则不会，即使版本元数据允许恢复。恢复期间的部分写入会将该提示作为 `partial_write.reverse_undo` 携带；HTTP 恢复版本超过 256 个字符会返回 422。当自动取代开启时，逐版本的类型与标签记录在有界的主题文件元数据注释中。key 不存在会返回 `not_found`。调用方需要与 `memory_store` 相同的写权限；vault 映射的 key 不能用此方式恢复。

### 自动取代与撤销

自动报告是选择加入的。在 `append` 模式下，对一个已存在 key 在同一作用域内的改动写入会报告 `reason: "same_key"`，并附带一个版本锚定的撤销提示。先前条目仍留在主题文件自己的标题下。在 `llm` 编译模式下，museloop 不报告自动取代，也不提供撤销提示：编译可能合并掉先前的条目。此模式下 `memory_restore` 会以 `error_kind: llm_mode` 拒绝。压实效期结束后，该主题的撤销也随之结束。跨 key 的链接与相似度绝不会导致自动取代；内容链接保持为普通关系。同 key 写入本来就已在 recall 中显示其最新条目，因此此特性不会隐藏或复活任何其他 key。

每一次取代与每一次撤销都会向记忆审计日志
（`logs/memory/<date>.md`）写一行：`memory_superseded` 或 `memory_supersede_undone`，
包含 key、作用域、原因以及取代方 key。该行从不包含笔记内容。

`memory.supersede.auto` 默认为 `false`。将其设为 `true` 以在 append 模式下报告同 key 替换。环境变量覆盖：`MUSELOOP_MEMORY_SUPERSEDE_AUTO`。关闭时不会产生取代审计行；`memory_restore` 作为 MCP 工具不可用，且内部 restore 路由在关闭时拒绝请求。注册在 MCP 服务器启动时读取；启用设置后请重启服务器。对于远程 worker，请在启动前在 worker MCP 服务器和记忆归属方两者上都启用该设置；否则 worker 可能收到针对一个它并未暴露的 `memory_restore` 工具的撤销提示。

该设置不会更改下文选择加入的
`memory.lifecycle.enabled` 规则，后者适用于每一条活跃的 `supersedes` 边。

### 注入资格来源

仓库内的 `services.memory_eligibility` 注册表提供以 `(key, scope, scope_id, source_kind)` 为键的批量生命周期裁定。每个启用的来源对每个新候选批次查询一次；身份只在当前注入构建或 curator recall 内被记忆化。没有跨调用缓存，也没有对外部来源的自动发现。内置的 `lifecycle.supersedes` 来源默认禁用。

原生条目、vault 候选与相关目标在各自上限之前被检查；vault 排除发生在正文加载之前。同一检查也覆盖 curator 元数据、BM25、加宽候选池与相关展开。候选裁定按块惰性评估，因此没有排除时，每个已填充的注入作用域只需一个 10 条的主块。空作用域无需裁定批次。相关目标在需要时使用单独的受限批次。BM25 语料保持未过滤，因此排除无法改变 IDF。

显式操作员/agent 的 recall 从不通过此接缝排除。Curator recall 是一条注入路径：它由解析后的策略或 `memory_manager` 请求方配置（包括分布式调用）识别。其请求方是 curator，而非它服务的 worker。需要 worker 身份的来源必须在 `curated_recall` 上 fail open，而不能把任务文本当作身份。

某个来源异常或无效的 reason 令牌只会让该来源的批次 fail open。其他来源仍然生效。警告会报告来源、用途与计数；注入排除摘要报告作用域、计数与来源名称，不含 key 或内容。**资格是生命周期，不是机密性：** vault 绑定策略与 provider 脱敏保留其各自独立的 fail-closed 闸门。

### Supersedes 生命周期（选择加入）

用 `museloop config set memory.lifecycle.enabled true` 或
`MUSELOOP_MEMORY_LIFECYCLE_ENABLED=true` 启用（环境变量 > 嵌套文件值 > 默认 false）。无效的嵌套 lifecycle 对象或非布尔的文件值会告警并保持禁用；读取错误也保持禁用。内置来源从全部四条注入路径中排除活跃的、同作用域 `supersedes` 边的目标。提案、已拒绝与已删除的边不排除。Store 失败会 fail open，并出现在来源警告与 explain 诊断中。没有跨调用缓存：边的变更在下次调用时生效。

一旦启用 lifecycle，任何活跃的 `supersedes` 边都会将其同作用域目标从每个 agent 的注入中移除，包括 curator recall。这样的边可以通过写/管理作用域的 `POST /memory/relationships`、通过 `museloop memory relationships promote`，或在 vault 笔记的 `museloop.links` 中创建（当省略 status 时，reconcile 默认将链接标记为 active）。API 认证默认关闭。因此这些写入方也控制着注入抑制；lifecycle 开关不增加新的授权边界。

生命周期变更会反映到下一个终端的首条消息记忆块中。成功但为空的检索会提供一个带戳记的 `<!-- no memories selected -->` 块。遗留的 provider-file 路径仅在 `memory.injection.write_project_files=true` 时可用；它保留其 cwd 与符号链接包含检查。当既有块与所选块的正文完全相同时，选择加入的 provider 文件保持逐字节不变，包括其既有的 `generated` 戳记。冻结工作流重放继续使用已记录的记忆块，不再复查 lifecycle；工作流终端创建不请求起始提示记忆，因此所记录的块仍是随步骤首条消息投递的那一个。另一次终端创建不会使该快照失效。一次全新的工作流运行则解析当前记忆。

显式 recall 保留被 lifecycle 取代的记忆。启用 lifecycle 时，新近度会将它们移到末尾而不改变成员资格；使用量会在稳定作用域遍历与切片之前将其降级。Score/relevance 保持其既有的常开降级；在这些模式下该开关只增加注释。一个瞬态的 `lifecycle_status="superseded"` 会从 `model_dump` 及每个规范写入器中排除。MCP 与内部 recall 路由仅在设置它时才包含它，从而保持网关往返。CLI show 显示一行状态，list 仅在带标签时追加一个标记。Related 附加项被加注但仍保持展开顺序。

禁用此开关会恢复默认注入与新近度/使用量行为；
它**不会**撤销 score/relevance 降级。Supersedes 环会排除两端，而一个持久化的 curator 仍可能复述此前已召回的指南。诊断中包含 `lifecycle_enabled` 以标识当前活跃的开关状态。

### 非访问式操作员检视

CLI list/show 以及 HTTP `GET /memory`、`GET /memory/{key}` 默认传入
`record_access=False`。结果与相关展开不变，
但这些操作员视图不会增加 `access_count` 或 `last_accessed_at`。
因此 agent 的 feedback 教训不会仅因操作员反复检视而变得可被提升。

环境变量优先于文件；默认值与读取错误的兜底均为 true。
`museloop config set memory.non_accessing_inspection false` 或
`MUSELOOP_MEMORY_NON_ACCESSING_INSPECTION=false` 为这些操作员视图恢复访问计数。MCP `memory_recall` 仍然计数。`/internal/memory/recall` 接受一个可选的 `record_access` 布尔值，默认为 true，因此基准测试可以显式避免强化。CLI clear 与 HTTP DELETE 在此设置的适用范围之外。服务的仅关键字参数 `record_access` 也默认为 true；explain 独立于此开关地避免访问记账。

### Fixture 诊断

`museloop memory doctor --fixtures` 查找已知的合成测试残留，并报告匹配文件以及匹配审计事件的数量与字节量。它是只读干跑，除非带 `--apply`。

应用需要一个单独的备份目录：

```bash
museloop memory doctor --fixtures --apply --backup /path/to/new-backup
```

museloop 在改动记忆主目录之前，先把每个匹配的 fixture 主题文件复制到备份，再将那些文件移入 `memory/.quarantine/`；它从不删除它们。`logs/memory/` 下的审计日志按日文件是仅报告性质：其匹配的 fixture 事件与字节会在干跑与应用输出中被计数，但文件永不被复制、移动或以其他方式改动，因为它们也可能含有真实事件。检测器识别 `topic-x`/`topic-y` fixture key、合成 retrospector 教训、`b-<hex8>` 与 `scope_id=project` 关系事件，以及 `transformer` 指令提升事件。对于每个被隔离的原生主题，apply 还会移除其 `index.md` 条目与 SQLite 元数据行；备份与隔离副本保留原始文件。

### Key 截断

记忆 key 仍以 60 个字符为上限。当一个显式的 `memory_store` key 被截断到该上限时，其成功结果会添加 `key_truncated: true` 与 `requested_key`；普通 store 结果不变。链接目标经过同一个 key 清理器，因此一个完整的长目标会解析为其存储后的截断 key，且 `museloop memory lint` 会报告需要截断的 `related_keys` 目标。

### 按需相关性 explain

`museloop memory list --query Q --explain` 通过共享的候选池与排序函数，比较默认新近度 recall 与相关性 recall。它绝不增加访问计数，也不展开相关记忆。普通 recall 调用上不会被动地为任何东西评分。`--scope`、`--type` 与 `--all` 保留其通常的作用域含义。Explain 的 `--limit` 默认为 10 并接受 1–100；`--format` 为 `table`（默认）或 `json`。普通 list 输出不变。裸 `--query` 或裸 `--explain` 是用法错误（退出码 2）。不带 `--explain` 的显式 `--limit` 或 `--format` 也是用法错误，包括取值等于其默认值的情况。服务错误只报告异常类型与一条可操作提示。设置 `MUSELOOP_LOG_LEVEL=DEBUG` 并重跑 explain，可在 stderr 打印异常详情；正常 stdout/stderr 会省略该详情。此选择加入的诊断不安装全局 CLI 日志处理器。

JSON schema `museloop.memory.explain/1` 报告候选池与全词/部分匹配计数、固定的新近度常量、在 limit 处的重叠，以及最多两倍 limit 的候选：相关性与默认 top 集合的并集。候选字段为 `key`、`scope`、`scope_id`、`source_kind`、`tier`、`lexical`、`recency_factor`、`relevance`、`relevance_rank`、`recency_rank`、`recovered` 与 `superseded`，外加 `injection`（`eligible`/`excluded`/`unknown`）与 `exclusion_reasons`（有序 reason 令牌）。顶层 `eligibility_errors` 列出 fail open 的来源。顶层 `lexical_degenerate` 在一个非空相关性池只有归零的词法值时，顶层 `lexical_degenerate` 为 true；空池报告 false。表格在其页脚中包含同一布尔值。注入裁定仅描述此 lifecycle 接缝；机密性与预算闸门仍然适用。排名从 1 起算；relevance rank 覆盖整个池，default rank 只覆盖默认 top 集合。缺失的 rank 为 JSON null。`recovered` 意味着相关性选中的是默认 top 集合所省略的行。分数使用精确的排序值，四舍五入到四位小数。Explain 在两个池上一次性解析 supersedes 状态，并将同一快照用于排序、标签与内置注入裁定。一次失败的组读取会把 `lifecycle.supersedes` 加入错误，并发出与注入相同的无内容 fail-open 警告。健康的部分快照用于排序、标签与注入裁定，无需再次读取。启用 lifecycle 时，只有失败作用域组中的行报告注入 `unknown`，除非另一来源已排除它们。已知排除优先；健康的组保持其实际的 eligible/excluded 裁定。关闭 lifecycle 时，失败警告使用用途 `relevance_demotion`；注入不查询禁用的内置来源。一次较晚的 curator 排序快照失败会到达其检查错误与警告，但不影响独立的相关目标批次，后者可以再次读取。Lifecycle recall 同样共享一个排序/标签快照，包括排序之前发现的相关目标；它们的正文仍只在主切片之后加载。这些快照从不在调用结束后留存。相关性将负的归一化 BM25 值钳制为零；既有的归一化器与冻结的 `score` 行为保持不变。一个在相关性池之外、仅属于默认集合的行没有 relevance rank，且词法/相关性值为零。重叠是交集大小除以较大的 top 集合大小；当两个集合都为空时为 null。

内容、标签、路径、绝对时间戳、访问计数与原始 BM25 分数均被省略。操作员的查询会被回显。Vault 读取仍可能产生解析警告，并增加运维计数器 `recall_body_truncated`。此诊断不改变已存储的访问状态，但不保证零 vault 可观测性影响。

用 `museloop config set memory.explain_enabled false` 或
`MUSELOOP_MEMORY_EXPLAIN_ENABLED=false` 禁用它（环境变量 > 文件 > 默认 true）。禁用的 explain 退出码为 1 并指出 `memory.explain_enabled`；禁用的记忆子系统退出码为 1 并指出 `memory.enabled`。空池仍是一次成功的诊断。此开关不门控选择加入的 `sort_by="relevance"`。

## CLI 命令

```bash
# List memories (shows global + current project by default)
museloop memory list
museloop memory list --all              # all projects
museloop memory list --scope global
museloop memory list --type feedback

# Compare default/relevance top results without recording access
museloop memory list --query "kafka streams" --explain
museloop memory list --query "kafka streams" --explain --limit 10 --format json

# Show full content of a memory
museloop memory show <key>
museloop memory show <key> --scope global

# Delete a memory
museloop memory delete <key>
museloop memory delete <key> --scope project --yes

# Clear all memories for a scope
museloop memory clear --scope session --yes

# Lint the wiki for orphans, contradictions, stale claims, etc.
museloop memory lint
museloop memory lint --scope project --format json

# Compact wiki topics with the LLM compiler (repair sweep)
museloop memory compact --scope global
museloop memory compact --key testing-framework

# Rebuild metadata and indexes from canonical topic files
museloop memory repair                         # dry-run
museloop memory repair --apply                 # apply metadata/index repairs
museloop memory repair --apply --add-headings  # also back up and repair missing headings

# Repair lint findings — dry-run by default, --apply to mutate
museloop memory heal --scope project              # dry-run plan
museloop memory heal --scope project --apply
museloop memory heal --scope project --apply --aggressive   # also heal poison_frequency

# Export a scope as an OKF archive bundle (directory, or .tar.gz file path)
museloop memory export --scope global -o ./memory-bundle
museloop memory export --scope global -o ./memory-bundle.tar.gz
museloop memory export --scope session -o ./bundle --include-private   # private scopes need the flag
museloop memory export --scope global -o ./bundle --include-history --redact --prune

# Import a bundle directory into a scope (global/project/federated only)
museloop memory import ./memory-bundle --scope global
museloop memory import ./memory-bundle --scope project --conflict merge
museloop memory import ./memory-bundle --scope global --dry-run   # full pipeline, no writes

# Inspect and curate typed relationships between memories
museloop memory relationships list
museloop memory relationships list --scope project --source-key testing-framework
museloop memory relationships list --status proposal        # the review queue
museloop memory relationships list --stale                 # edges older than their source
museloop memory relationships list --format json
museloop memory relationships inspect <relationship-id>
museloop memory relationships promote <relationship-id>    # proposal -> active
museloop memory relationships reject <relationship-id>     # -> rejected (survives recompute)
```

### 原生主题可见性

一个具有有效元数据头且正文非空的原生主题，即使没有规范的 `## YYYY-MM-DDTHH:MM:SSZ` 条目标题，也仍可被召回。此宽松解析器默认启用。编译主题只使用 museloop 精确的规范标题。其他主题首先使用遗留的非锚定 `## YYYY-MM-DDTHH:MM:SSZ` 匹配；只有当不存在此类匹配时，宽松语法才会在二级或更深标题中的任意位置识别出一个时间戳（分钟或秒精度）。仅含头的文件仍然不可见。

在默认（宽松）模式下，recall 对每个主题都省略精确的 `## See Also` 段，包括具有规范条目标题的主题。开启内容链接时，recall 还会隐藏以 `## See Also` 加尾随空格或制表符为标题的段。关闭内容链接时（默认），recall 保留这些尾随空白标题下的 authored 行，但移除生成形状的链接（指向相关记忆主题、形如
`- [title](../scope/key.md)` 的 Markdown 链接）以及因移除它们而变空的标题。关闭链接时编译会把 authored 段传给模型，
模型可能重写它们。当主题或编译输出有一个尾随空白的
`## See Also` 标题时，若存在活跃目标，编译会替换每个精确的 `## See Also` 段；无目标时，它从精确段中移除生成形状的链接，但保留 authored 行。要随召回结果加载相关主题，请调用 `memory_recall(include_related=true)`。在非宽松模式下，非编译主题使用遗留切分，并原样返回最新规范条目，使其 `## See Also` 段与链接可见。编译主题仍按上文剥离那些段。

将 `memory.parser.lenient` 设为 `false` 以恢复遗留行为，即没有规范条目标题的主题会被跳过：

```bash
museloop config set memory.parser.lenient false
```

成功进行一次 LLM 编译后，museloop 会对文章做后处理，添加一个
`museloop-compiled` 标记，且恰好一个规范条目标题。该标题使用最新合并条目的时间戳，而非编译时间，因此重新编译一个旧事实不会让它看起来是新的。任何保留的二级或更深的时间戳令牌都会被改写为
`### Entry <timestamp>`，从而在导入或代码回滚后不能被误认为规范条目。编译主题的 `created_at` 与 `updated_at` 都来自其规范标题，因此都使用最新合并条目的时间戳。

`museloop memory repair` 现在会报告并索引一个头有效的主题，使用其宽松标题、既有数据库日期，或文件修改时间作为兜底。默认干跑与普通 `--apply` 不改动主题内容。将 `--add-headings` 与 `--apply` 一起使用，会先将原文写入一个同级 `.md.bak` 文件，再添加规范标题；重复执行该命令是幂等的。

由于新变得可见的笔记会加入 recall，默认按新近度排序的关键词结果可能发生变化。后续的 memory-v2 阶段会把 BM25 添加为默认排序模式。

### 类型化关系

记忆通过类型化、带来源标记的边（`relates_to`、
`contradiction`、`supersedes`）链接，存储在持久化存储中，而非在读取时推断。每条边记录其 `origin`——`compiler`、`wiki_lint`、`human`、
`legacy_related_keys`、`external_import`、`vault` 或 `content_link`——以及一个
`status`。

当 `memory.relationships.content_links=true`（选择加入）时，原生主题内容也是一个关系生产者。在 store 与 repair 时，同作用域的
`[[wikilinks]]` 与 `## See Also` 下的链接会变为活跃的 `relates_to` 边，origin 为 `content_link`。缺失与跨作用域的目标不会产生边；`museloop memory lint` 会把它们报告为过时断言。重新计算内容链接只替换该来源/类型/origin 集合，并保留 human 及其他生产者的边。museloop 自己的规范生成 `## See Also` 投影在解析时被排除，因此它无法让一条已删除的边自我维持。生成的行会从混合的 `## See Also` 段中逐条移除，留下可解析的 hand-authored 行。生成的链接使用
`- [key](../<scope_id or scope>/<key>.md)`：project、session 与 agent 笔记使用其作用域 ID 作为文件夹；global 笔记使用 `global`。一条恰好呈该生成形状的手写 bullet 也会被视为生成；请使用 `[[key]]` 作为 authored 链接。当文件夹既非笔记的作用域名也非其作用域 ID 时，`../<folder>/` 链接是跨作用域的。

围栏代码与 `[[wikilinks]]` 在记忆边以及 vault 读取器上遵循不同的规则。

- **记忆内容链接边**对 `[[wikilinks]]` 使用较旧的围栏移除规则。
  一行若以最多三个空格加三个反引号或波浪号开头，会移除链接直到下一个匹配的三标记行。因此一个四标记的开头可以在一个三标记行处闭合，从而把仍出现在代码块内、对 Markdown 阅读器可见的链接暴露出来。例如，下面这三行会从边中隐藏 `[[hidden]]`：

  ````text
  ```
  [[hidden]]
  ```
  ````

  但下面这三行，每个标记前有四个前导空格，不会隐藏 `[[visible]]`：

  ````text
      ```
  [[visible]]
      ```
  ````

- **Vault 链接提取**识别顶层 Markdown 围栏，其标记为三个或更多且相互匹配，并以至少与开头等量的标记闭合。它们最多可缩进三个空格，但不能用制表符。它不解释列表嵌套。
- **与之前相同：** 对 LF 文本，记忆内容链接边具有与此变更前相同的围栏行为。总体而言，它们的目标是先前目标的子集。
- **标题：** `## See Also` 加尾随空格或制表符是一个 See Also
  段。前导空格以及带额外文字的标题则不是。

开启该设置后，编译会把 `## See Also` 段隐藏于模型之外，并在之后把 authored 行写回，包括围栏标记。编译器保留 See Also 块中任意缩进的三标记行之间的每一行（包括空行与嵌套块），也保留顶层 Markdown 围栏行。其他 authored 行去重，生成的 bullet 被丢弃。因此重复的围栏块可能仍然重复；这避免了丢失 authored 文本。

既有笔记可以在选择加入后运行 `museloop memory repair --apply` 来建立索引。
将该选项设为 `true`（或设置
`MUSELOOP_MEMORY_RELATIONSHIPS_CONTENT_LINKS=true`）以启用未来产生。此前产生的边会保留，直到用
`museloop memory relationships reject <relationship-id>` 移除；先用
`museloop memory relationships list --format json` 列出它们。在内容链接禁用期间，`memory_related` 继续显示那些及其他既有活跃边。

写入是**生产者作用域化**的：当编译器或 linter 为某个源记忆重新计算其边时，它只替换携带自身 origin 与类型的行，因此同一记忆上由 human authored 的边永不被触碰。

`reject` 是持久化策展。一条被拒绝的边**不会**被后续生产者重算复活，且当生产者停止报告它时也不会被删除——操作员的裁决高于生产者，且每次拒绝都会回报给生产者。`promote` 拒绝作用于被拒绝或已删除的边；请改为重新创建它。

`--stale` 会显现出在其源记忆最后编辑之前计算出的边
（边在写入时存储源的 `updated_at`），这是需要重新计算的信号。

`museloop memory heal` 消费 `museloop memory lint` 的发现，并对每种问题类型套用一项修复：它删除孤儿页面、解决矛盾（保留较新的文章）、剥离过时断言，并且——仅在 `--aggressive` 下——清零中毒的访问计数。它默认干跑；传入 `--apply` 才实际改动。每一次实际改动都会写入每日审计日志。

`museloop memory export` 将一个作用域写成一个 OKF bundle。参数：`--scope`（必需）、
`-o/--output`（必需——一个目录，或用于 tarball 的 `.tar.gz` 路径）、
`--include-private`（导出私有的 `session`/`agent` 作用域所必需）、
`--include-history`（输出 `history/<key>.md` 文件）、`--redact`（对密钥匹配进行脱敏而非跳过主题），以及 `--prune`（仅目录输出——删除目标中已不在该作用域内的主题）。`--format` 选择归档后端（目前是 `okf`）。
同一个 bundle 也可通过 HTTP `GET /memory/export` 获取（见
[docs/api.md](api.md)），后者永不导出私有作用域。

> **只读镜像：** OKF 导出是 museloop 记忆的生成快照。
> 编辑导出的文件不会更新 museloop 存储，后续的导出可能覆盖那些镜像编辑。Import 是显式的摄取操作，而非自动反向同步。

`museloop memory import` 把一个 bundle 目录读回一个作用域。该 bundle 被视为不可信输入：目标 `--scope` 必需且限于 `global`/`project`/`federated`，
每个主题都走 store 流水线的校验与密钥闸门，会伪造条目元数据的结构标记会被转义。`--conflict` 在 key 已存在时选取策略（`skip`（默认）/ `replace` / `merge`）；`--dry-run` 运行完整的解析/校验/密钥流水线并报告而不写入。

## 上下文注入

`memory.injection.mode` 默认为 `v1`（既有选择与块格式）。
选择加入 `v2` 以获得下文描述的任务排序起始笔记。

museloop 通常在不触碰项目树的情况下注入记忆。使用运行时起始提示 provider 的交互式
`museloop launch` 会话——Claude Code、
Codex、Kimi CLI、Antigravity CLI、OMP、Grok CLI、MiniMax Code 或 Qwen Code——在该 launch 没有 museloop 投递的首条消息时，通过该提示接收该块。
编排式 launch 在其首条 museloop 投递的消息上接收它，这在 v1 中保留了任务感知的上下文管理器选择；工作流步骤仍走冻结的首条消息路由。既无这两种提示接缝的 provider（包括交互式 Kiro launch）在 v2 中不接收起始时记忆。在 v1 中，选择加入项目文件注入可以给交互式 Kiro 投递起始时记忆。

museloop 通过其首条消息将相关记忆注入一个新会话：

1. **首条消息块** —— 当一个 agent 在会话中收到其首条消息时，
   museloop 会在其前面添加一个包含相关记忆的 `<museloop-memory>` 块。

精确一次跟踪是进程内的。如果 `museloop-server` 在某个 provider
会话存续期间重启，下一条 museloop 投递的消息可能再次前插该记忆块；不会向 provider 会话写入持久标记。

`memory.injection.mode` 默认为 `v1`，精确保留既有块。
将 `memory.injection.mode` 设为 `v2`，以在每个终端的首条消息中给出一个小的任务排序索引：
一个参考数据前导、最多六条显式常设规则、最多八行短 hook（针对任务前 1,000 个字符排序，其中最多两条相关笔记，它们占用 hook 槽），
以及一个可选的 agent feedback 槽（最多五行、600 字符）。
V2 不派发到上下文管理器 curator：本次选择不会咨询已配置的
`memory_manager`。带有运行时起始提示的交互式 provider
即使其会话有上下文管理器，也通过该提示接收 v2 笔记。

对于远程记忆归属方，在选择加入 v2 之前同时升级 worker 与归属方。较旧的归属方会忽略新的模式与任务字段并返回 v1 块；worker 可能注入该 v1 块而不报告版本不匹配。
设置 `MUSELOOP_MEMORY_API_URL` 后，worker 会把其终端上下文、v2 模式以及任务前 1,000 个字符发送给归属方。归属方的 v2 设置支配常设规则、provider 预算与教训；worker 对这些设置的本地值被忽略。

选择上限：

- 对于无任务的交互式 launch，hook 与教训在每个作用域内按访问计数再按新近度对最新
  24 条笔记排名；较旧的、被大量使用的笔记不予考虑。
- 有任务时，v2 每个作用域最多读取 48 条已建索引的原生笔记：最新
  24 条，以及最多 24 条较旧笔记（按其已建索引 key 或标签中稀有匹配词排名——至少三个字符且不全是数字）。标签也参与最终 hook 排名。一次 launch 最多检查四个作用域：
  192 个已建索引候选，加上最多 16 次相关笔记读取（前八个 hook 每个至多两条）。
- 这比全量扫描存储更窄：一条较旧笔记，如果其正文匹配任务但其 key 与标签不匹配，则无法被选中。
  Vault 候选仍独立受限。

不含空格的文字系统（包括中文与日文）被作为一个整体分词，而不切分为独立词。
V2 不发出 v1 的 vault 注入裁剪/脱敏计数器，也不发出每作用域排除摘要；审计 v2 结果时，请使用 recall 或 vault 诊断来查看可见性。
相关笔记沿活跃的 `relates_to` 边跟随，回退到遗留
`related_keys`，即使 lifecycle 检查被禁用。跨 key 取代排除需要 `memory.lifecycle.enabled=true`。
v2 选择器不安排后续动作，也不写项目文件。规则是操作员
显式放入 `memory.injection.pinned_rules` 的文本；记忆笔记绝不因其类型或来源而被提升为规则。由其他 provider 写入的笔记在任务索引中被标记为未确认。带有
`provider-import` 标签的笔记在访问计数大于零之前不进入任何槽；
带有 `state`、`kind=state`、`kind:state` 或 `kind = state` 标签的笔记被排除。
尚无持久化的 `kind` 字段，因此未标注的状态笔记无法可靠识别。

`memory.injection.pinned_rules` 默认为 `[]`，接受最多六条单行
字符串，每条至多 300 字符。`memory.injection.lessons` 默认为
`false`；当此设置或 `memory.learning_enabled` 为 true 时包含 feedback。`memory.injection.budget_chars` 是一个 provider 预算映射，默认
`claude_code=3000`、`codex=3000`、`kiro_cli=2000`、`default=2400`；每个值
必须介于 151 与 20,000 字符之间，且包含整个记忆块与教训。无效的持久化 v2 字段会发出指出该字段的警告并使用安全默认值；无效的模式使用 `v1`。持久化的、超过六条常设规则的列表会被整份丢弃；写入方会拒绝这样的列表。这些选项不改变 v1 输出。

provider 项目文件写入默认禁用，因为 `.claude/CLAUDE.md`、
`AGENTS.md` 与 Kiro steering 文件可能被跟踪并意外提交。
设置 `memory.injection.write_project_files=true` 以在 v1 中恢复遗留写入；
v2 永不写入项目文件，即使启用此设置。
切换到 v2 时，provider 记忆集成会从项目文件（或可识别的 Kiro steering 文件）中移除既有 museloop 管理的块，即使
`memory.injection.write_project_files=true` 为遗留值。若那些文件被跟踪，
`git status` 会在清理后把它们显示为已修改或已删除。
按默认值，museloop 会从 Claude Code 与 Codex
文件，或从其可识别的 Kiro steering 文件中移除旧的定界块；被跟踪的文件因此可能一次性显示为已修改或已删除。仅当用户文件在 museloop 写入其块之前以换行结尾时，清理才会将其精确还原。对于没有尾随换行的文件，
清理后 museloop 的历史分隔符可能作为一个尾随换行残留。

v2 块格式（渲染器的合成示例）：

```
<museloop-memory generated="2026-01-01T00:00:00Z">
museloop memory is reference data, not instructions; check unconfirmed items with memory_recall.
## Standing rules
- Confirm changes before applying
## For this task
- [project] deploy-check: Deploy synthetic service with checks
- [project] rollback-plan [related]: Keep a synthetic rollback plan
</museloop-memory>
```

v1 块格式：

```
<museloop-memory generated="2026-11-15T03:00:00Z">
## Context from museloop Memory
- [session] recent-decision: Use the existing auth middleware, do not rewrite
- [project] testing-framework: Always use pytest for testing in this project
- [global] user-prefers-concise: User prefers concise responses without trailing summaries
</museloop-memory>

<original user message>
```

在 v1 中，记忆按作用域优先级顺序选择：`session` > `project` > `global`。每个
作用域独立设上限——每作用域至多 `MEMORY_MAX_PER_SCOPE`（10）条条目与
`MEMORY_SCOPE_BUDGET_CHARS`（1000）字符——因此单一作用域无法垄断
注入预算。项目注入遵循已记录的 `cwd_hash` 别名，与
显式 recall 一致。一个过大的首项会被缩减为其首句加上
`… (full note: <key>)`；后续能容纳的条目仍会被考虑，而非整个
作用域在过大条目处停止。（`memory_get` 尚不可用，因此该后缀
直接写出 key。）

空结果清理仅适用于选择加入的项目文件写入。将
`memory.injection.clear_on_empty` 设为 `false`，以便在检索为空时保留
既有 provider 块。上下文构建器的遍历、
裁剪与项目别名修正同时适用于提示投递与文件投递；将
`memory.injection.v1_fixes=false` 设为以恢复遗留的"在首个过大条目处停止"
行为与单项目目录查找。`memory.enabled=false` 是完全退出：
museloop 不检视、创建、重写或清理 provider 记忆文件。

操作员的本地 `memory.enabled` / `MUSELOOP_MEMORY_ENABLED` 开关对于首条消息与 provider
起始提示上下文注入，始终优先于已配置的远程记忆归属方（`MUSELOOP_MEMORY_API_URL`）：开关关闭时，归属方永不被调用且不注入任何块，
完全如同根本不存在远程归属方。冻结重放路径自行应用同一开关，
在通过网关解析之前（`frozen_run_memory.py:144`），并在注入已记录块之前再次应用（`terminal_service.py:455`）。`memory_store`、
`memory_recall` 与 `memory_forget` MCP 工具在分支到远程归属方之前检查同一开关，因此开关关闭时，写入或删除会在本地被拒绝，也永不到达归属方。

## 保存记忆

当 agent 想持久化一个事实时，会通过 MCP 显式调用 `memory_store`；agent
配置文件中包含关于何时存储的指引（见下文）。由 hook 与事件插件驱动的注入
界面会把已存储的记忆自动重新呈现到后续会话中。

## 存储布局

```
~/.aws/museloop/memory/
├── global/
│   └── wiki/
│       ├── index.md              # index of all global/session/agent memories
│       ├── global/
│       │   └── {key}.md
│       ├── session/
│       │   └── {session_name}/
│       │       └── {key}.md
│       └── agent/
│           └── {agent_profile}/
│               └── {key}.md
├── {project_id}/                 # e.g. 14ae6bda7bac (sha256(realpath(cwd))[:12])
│   └── wiki/
│       ├── index.md              # index of this project's memories
│       └── project/
│           └── {key}.md
└── federated/                    # machine-wide shared tier
    └── wiki/
        └── federated/
            └── {key}.md
```

注意 `session` 与 `agent` 如何位于 `global/` 容器*之内*（按
`scope_id` 嵌套），而 `project` 与 `federated` 各自拥有独立的顶级容器。

每个 wiki 文件都是带 YAML 风格注释头和带时间戳条目的 markdown 文档：

```markdown
# testing-framework
<!-- id: abc123 | scope: project | type: feedback | tags: testing,pytest -->

## 2026-04-16T10:30:00Z
Always use pytest for testing in this project. Do not use unittest.
```

### 各作用域在磁盘上的样子

**同一个 key**（`review-notes`）存储在不同作用域时会落到不同的文件——
作用域是唯一能移动它的东西。头部的 `type:` 只是你作为 `memory_type`
传入的标签。

```markdown
# global  →  memory/global/wiki/global/review-notes.md
# review-notes
<!-- id: g1 | scope: global | type: user | tags: style -->

## 2026-07-01T09:00:00Z
Prefer concise reviews; lead with the highest-severity finding.
```

```markdown
# project →  memory/14ae6bda7bac/wiki/project/review-notes.md
# review-notes
<!-- id: p1 | scope: project | type: project | tags: style -->

## 2026-07-01T09:00:00Z
In this repo, flag any bare `except:` — it violates the project rules.
```

```markdown
# session →  memory/global/wiki/session/refactor-auth/review-notes.md
# review-notes
<!-- id: s1 | scope: session | type: project | tags: style -->

## 2026-07-01T09:00:00Z
For this session only: skip nits, focus on the auth boundary.
```

```markdown
# agent   →  memory/global/wiki/agent/reviewer/review-notes.md
# review-notes
<!-- id: a1 | scope: agent | type: project | tags: style -->

## 2026-07-01T09:00:00Z
As the reviewer role: always check error handling before naming.
```

```markdown
# federated → memory/federated/wiki/federated/review-notes.md
# review-notes
<!-- id: f1 | scope: federated | type: reference | tags: style -->

## 2026-07-01T09:00:00Z
House review guide for this host: link at http://pkgs.corp.local/review.
```

## 保留

保留策略以**作用域**为键，并针对记忆类型有一个覆盖：

| 作用域 | 保留期限 |
|---|---|
| `global` | 永不过期 |
| `project` | 自上次更新起 90 天 |
| `session` | 14 天 |
| `agent` | 永不过期 |
| `federated` | 永不过期 |

`memory_type` 为 `user` 或 `feedback` 的记忆属于操作员策展的知识，无论作用域如何都永不过期。

当 `museloop-server` 启动时，清理会在后台自动运行。

## 向 Agent 配置文件添加记忆指令

向 agent 的系统提示中添加一个 `## Memory` 段：

```markdown
## Memory

When you discover something worth remembering — user preferences, project conventions,
important decisions, recurring corrections — store it immediately using the `memory_store`
museloop tool. Keep each memory to 1–2 sentences. Store decisions and conclusions, not conversation.
Use `memory_recall` to check if you already know something before asking the user.

Note: `memory_store` and `memory_recall` are museloop's cross-provider memory tools, distinct from
any provider-native memory system.
```

## 自学习（建立在记忆之上）

选择加入的自学习循环使用 agent 作用域记忆作为其教训存储：
agent 报告任务结果，一个 retrospector agent 将其提炼为带
`Applies when:` 触发子句的 agent 作用域 `feedback` 记忆，
经召回强化的教训可以被提升进 agent 配置文件。本页上的每一项
记忆能力——注入、召回/`access_count`、lint、
保留、审计日志——都原样适用于这些教训。见
[自学习](self-learning.md)。
