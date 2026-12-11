# Obsidian 金库

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

museloop 可以扫描一个配置好的 Obsidian 金库，并在一个受管文件夹里维护由 museloop
撰写的笔记。本指南覆盖已提交的配置、维护命令、写入安全和当前限制。它不要求 Obsidian
应用处于运行状态。

> 本版本只支持一个配置好的金库。完整的 `settings.json` 参考见
> [配置](configuration.md)。

## 配置金库

在 `settings.json` 里加一个 `memory.vault` 对象。把这个示例里的每一处路径和标识符都
换成你自己环境的值；下面的路径都是占位符。

```json
{
  "memory": {
    "vault": {
      "enabled": true,
      "max_recall_body_chars": 4096,
      "vaults": [
        {
          "id": "knowledge-vault",
          "root": "/path/to/your-vault",
          "managed_folder": "_museloop",
          "exclude": ["Private/**"],
          "max_note_bytes": 262144,
          "max_notes": 20000,
          "max_frontmatter_bytes": 16384,
          "mappings": [
            {
              "folder": "_museloop",
              "scope": "global",
              "index": true,
              "writable": true,
              "secret_gate": "reject"
            },
            {
              "folder": "Projects/example-project",
              "scope": "project",
              "scope_id": "example-project",
              "index": true,
              "allow_hardlinks": false
            },
            {
              "folder": "Agents/example-agent",
              "scope": "agent",
              "scope_id": "example-agent",
              "index": true
            }
          ]
        }
      ]
    }
  }
}
```

`root` 必须是一个已存在的绝对金库目录。`id` 使用小写字母、数字和连字符。映射文件夹是
相对于金库的 POSIX 路径。它们可以映射到一个 `global`、`project` 或 `agent` 作用域；
`project` 和 `agent` 映射要求有 `scope_id`，而 `global` 不能有。一个作用域只能被映射
一次。

`managed_folder` 是金库里由 museloop 拥有的文件夹。它必须正好落在一个可写映射之内，
而且那个映射是唯一可写的映射。启用配置之前先创建这个文件夹。

### 扫描选择与上限

`exclude` 里放额外的相对 glob 模式。museloop 始终还会排除 `.obsidian/`、`.trash/`、
`.git/` 以及 `_museloop-*` 路径。排除规则会让文件不成为扫描候选；它并不授予 museloop
往别处写的权限。以斜杠结尾的模式会匹配目录及其内容。例如 `Mapped/Private/` 匹配金库
根下的那个目录，`**/Drafts*/` 匹配任意深度上名为 Drafts 或以 Drafts 开头的目录。
同名前缀的 Markdown 文件，只要它的父目录没有命中排除规则，仍然是候选。

校验通过的上限是：

| 配置项 | 默认值 | 最大值 |
| --- | ---: | ---: |
| `max_note_bytes` | 262144 | 1048576 |
| `max_notes` | 20000 | 100000 |
| `max_frontmatter_bytes` | 16384 | 65536 |
| `max_recall_body_chars` | 4096 | 65536 |

前三个属于金库条目。`max_recall_body_chars` 属于外层的 `memory.vault` 对象。它在运行
时的召回行为见[召回与注入](#召回与注入)。

每条映射的 `allow_hardlinks` 默认是 `false`。硬链接笔记在扫描期间默认会被拒绝。只有
当这种共享是有意为之时才把它设为 `true`。

### 自动注入

`inject: false` 决定合格且已索引的内容是否**只**被路由进自动智能体上下文。它不是
保密控制：映射文件夹、`exclude` 和 `index` 设置决定的是 museloop 当前能读和能索引
什么，而显式召回、以及任何能读取金库或调用本地 API 的途径，都是各自独立的访问路径。
所以智能体可以拉到 museloop 不会推给它自动上下文的内容。

注入上限适用于以 `memory_manager` 身份发起的、由 museloop 代理的金库读取。作用域为
agent 的映射只会返回给被明确认定为非 curator 的请求方；身份不明的请求（包括没有终端
的普通 CLI 召回）一律拒绝。这些上限约束不了直接读取金库文件、或另起一个身份的智能体。
因此作用域为 `agent` 的金库映射，对无法解析出终端的普通 CLI 召回不返回任何内容，
而更早的版本会返回它的笔记。

## 召回与注入

金库召回走一条受限的读取路径。只有被成功对账过的索引中已有的笔记才合格；被隔离、
被排除和不支持的笔记都不会返回，即使还留有旧的派生元数据。当 museloop 无法安全打开
或解码某个笔记的当前文件时，已索引的笔记也可能查不出结果。解决某个发现项或改动金库
内容之后，请运行 `museloop memory vault reconcile --apply`。

`index: false` 的映射仍是权威后端。该映射是刻意惰性的：召回、注入和受管写入都
不可用，museloop 也绝不会退回到保留的原生副本。可接受的后果是：`index: false` 的
映射作用域没有任何记忆内容。`museloop memory vault status` 会列出每个惰性映射及其
残留的投影行数；下一次应用式对账会把这些行收回。

召回会在 `index_freshness` 字段里返回 `fresh` 或 `stale` 状态。museloop 会把当前
文件大小和修改时间与对账时记录的值做比较。`stale` 并不扣留笔记：这个版本没有
watcher，也没有隐式对账，所以 museloop 会提供可安全读取的当前内容并标记它为 stale。
对账一次金库即可刷新它的派生元数据和关系。仅靠对账不会解除被密钥闸门隔离的笔记；
请先移除或修改匹配的内容再重新对账。

`max_recall_body_chars` 默认为 4096 个字符。更长的笔记正文会被裁剪，并带上可见的
`[Content truncated for recall]` 标记，召回结果也会记录它被截断了。这是有损的；当
完整正文重要时，请到金库里查看笔记。它与自动注入所用的、更紧的上下文预算是两回事。
除此之外，显式召回会原样返回可读的源内容；凭据形状的脱敏只作用于面向 provider 的
自动金库注入。

自动注入总是应用注入策略；这条路径上的调用方不能豁免它。如上所述，`inject: false`
的映射会被跳过，确定性构建器只按 session、project、global 的顺序考虑作用域。每个
作用域各自独立地受十条目和它的上下文字符预算份额（最多 1000 字符）限制；没用完的
空间不会被重新分配。相关条目只有在主条目之后才加入，并且一次上下文构建总共上限为
五条。所以一条可召回的笔记可能不在智能体提示词里，原因是它的映射不可注入、它的
作用域是 agent，或者它在按作用域或相关条目的预算决策中被淘汰。金库状态会报告注入
预算的影响，但不记录笔记内容。在把任何基于金库的行加入面向 provider 的自动上下文
之前，museloop 会无条件地用命名的脱敏标记替换凭据形状的子串。这同样覆盖上次对账
之后才加入的凭据。显式召回仍然原样返回，源笔记也绝不会被改写。
金库状态只暴露不含内容的
`injection_redaction.memories_redacted` 和
`injection_redaction.pattern_matches` 计数器。

当同一会话的记忆 curator 可用时，museloop 可以使用它返回的上下文块。任何 curator
失败、忙碌状态、超时、provider 不可用或响应不可用，都会回退到确定性构建器，因此注入
不会阻塞 worker。该回退可能产生与 curator 不同的选择结果，但它不会绕过注入策略。

### 密钥处理

每条映射都有一个 `secret_gate`：

- `reject` 是默认值。含密钥的笔记在索引时被隔离并上报。
- `warn` 会索引这条笔记，同时仍然上报密钥发现项；在笔记文本到达智能体之前（无论是
  自动注入还是显式召回），每一个凭据形状的片段都会被替换成 `[REDACTED:<pattern_name>]`。
  笔记本身绝不会被改动。

脱敏是按扫描读到的笔记正文原样执行的，包括开头的 `# Heading`——召回只是事后为展示
而移除它。这一点很关键，因为 `bearer_token` 和 `secret_assignment` 会跨行匹配，所以
一个以关键词结尾、值在下一行的标题算一次匹配。标记替换掉那个换行之后，值的剩余部分
就并入标题行，随标题一起被移除，于是召回显示的内容可能比笔记实际持有的更少。接受
打印出来的指纹就等于把这个换行还回去。

模式匹配刻意保守。一篇讲凭据处理的笔记完全可能合法地命中凭据形状的模式，例如一份
引用了 `password: example-value` 的操作手册。要让某一次特定匹配原样通过，就在那条笔记
的 frontmatter 里加一条按发现项的接受声明，绑定模式名和精确匹配片段的 SHA-256：

```yaml
---
museloop:
  key: deploy-runbook
  secret_ok:
    - pattern: secret_assignment
      sha256: 3f1a…  # sha256 of the matched span, from `vault scan --fingerprints`
---
```

运行 `museloop memory vault scan --fingerprints` 可以打印每条笔记中每个匹配的模式名
和哈希；什么都不存储。一条接受声明只在 `warn` 映射上、且只在片段仍然匹配时有效：
一旦改了那个值，或者笔记里出现同形状的新凭据，就会退回脱敏。`secret_ok: true` 或
缺少 `sha256` 的条目属于非法 `museloop` 块，会导致笔记被隔离。每一条被接受的声明都会
作为 `secret_accepted` 发现项上报，并出现在 `museloop memory vault status` 的
`secret_acceptances` 下；什么也没匹配的、或位于 `reject` 映射上的声明，会被上报为
`secret_acceptance_unmatched`。召回计数器 `secret_redaction.*` 和
`secret_acceptance.spans_passed` 统计的是被脱敏的加载次数和原样提供的片段数。

以赋值形式写出的凭据，比如 `GITHUB_TOKEN=ghp_…` 或 `Authorization: Bearer ghp_…`，
会命中两次：一次是值上的厂商模式，一次是包住它的 `bearer_token`（或
`secret_assignment`）。`--fingerprints` 会打印这两行，里面那行标着 `inside=bearer_token`，
必须两者都被接受，值才会原样提供。指纹不会因为你接受了什么而变化：它们来自对该笔记
的一次不接受任何声明的扫描，声明是套在这个结果上的。只接受里面那一对，外层匹配就
仍然是脱敏的，并会报 `secret_acceptance_unmatched` 指明还缺哪个指纹。`secret_accepted`
和 `spans_passed` 只统计智能体真正收到的片段。片段内部的行尾不影响它的指纹，所以用
CRLF 保存的笔记和用 LF 保存的笔记会得到同样的值。

对于受管写入，闸门会在发布前检查撰写的正文和 museloop 生成的 `museloop` 元数据。
保留的用户 frontmatter 不由这道闸门扫描或改写；当其中含有凭据形状的文本时，请直接
审阅并修改那段 frontmatter。

`MUSELOOP_MEMORY_VAULT_ENABLED` 只能关闭文件里定义的金库配置。把它设成假值可以为
某个进程关掉配置好的金库。它无法启用一个不存在或被文件禁用的金库，也没有环境变量能
配置金库路径、映射或作用域。

## 维护命令

所有金库操作都是本地 CLI 命令。没有用于重新扫描或修改金库的 MCP 工具。

```text
museloop memory vault status [--format table|json]
museloop memory vault scan [--dry-run] [--fingerprints]
museloop memory vault reconcile [--apply] [--format table|json]
museloop memory vault rebuild --apply
museloop memory vault migrate --scope {global|project|agent} [--scope-id ID] [--apply] [--delete-source] [--confirm-delete-source]
museloop memory repair [--apply] [--receipt RECEIPT_ID]
```

`status` 报告派生的金库投影和配置警告。它的 `process_local_unmapped_project_writes`
字段明确是进程本地的；一个新的 CLI 进程无法把它当成持久计数。
它还会报告生效中的和不一致的迁移收据数量。收据警告只给出收据标识和不含内容的
原因码。

对每条 `index: false` 的映射，`status` 还会打印一行 `inert`，说明召回、注入和写入都
是关闭的，并给出等待对账的残留投影行数。

每个发现项代码的含义和后果，见权威的
[ADR-004 边界表](issues/644-obsidian-vault-knowledge-source/adr-004-supported-markdown-boundary.md#边界表)。
例如 `invalid_museloop_block` 表示笔记里含有非法的 `museloop` 元数据；这条笔记会被
隔离，而不是被强行改成默认值。

`scan` 是只读的。`--dry-run` 是为评审流程而接受的，但扫描无论带不带这个标志，都不会
写文件或派生行。

`reconcile` 默认只是规划派生状态的更新。加上 `--apply` 才会写入那份投影。

`rebuild` 必须带 `--apply`。它会删除并重新派生金库相关的状态；金库访问计数按设计
会重置。

`migrate` 把一个原生记忆作用域复制进受管文件夹，并记录一份持久收据。保留的原生副本
进入休眠状态，只有实际复制进 `museloop.links` 的类型化关系会被标记为被取代。迁移
在没有 `--apply` 时是 dry-run。`--delete-source` 保留它自己的破坏性行为，并且额外要求
同时给出 `--apply` 和 `--confirm-delete-source`；缺任何一个，命令都会在迁移前拒绝执行。

收据把精确保留的原生快照与受管笔记身份绑定。它公布的哈希是一条不可变的迁移基线，
用来防止重跑覆盖后来的规范化编辑；museloop 的正常追加和人工编辑都不会改写这条基线，
也不会让原生副本重新生效。

### 按收据回滚

回滚是显式的，且限定在某一份收据内。它绝不删除或改写规范金库笔记。先把该笔记保留
下来并让它退出金库管辖，比如把它移到映射之外的归档文件夹。如果回滚后必须让保留的
原生副本重新提供服务，还要改配置，使这份收据对应的精确作用域不再被映射：重新指向
或移除该作用域的映射，或者关掉金库。归档或排除该笔记、或把它的映射设为
`index: false`，都不会解除作用域绑定，因此原生副本仍然是隐藏的。然后运行：

```text
museloop memory vault reconcile --apply
museloop memory repair --receipt RECEIPT_ID
museloop memory repair --apply --receipt RECEIPT_ID
museloop memory vault status
```

第一条 repair 命令是 dry-run。apply 命令会预检保留的原生快照和这份收据记录的每一条
边，然后在单个事务里恢复所有记录的先前状态，并把收据标记为已回滚。任何源或边缺失、
发生漂移，都会导致零改动和未解决的退出；收据保持生效。不带 `--receipt` 的 repair
会报告不含内容的收据不一致，但绝不恢复任何边，也没有「全部恢复」或 `--undo` 模式。
因此，当所有原生修复都能解决时，语料修复可能一边报告收据漂移一边以 0 退出；而按
`--receipt` 限定范围的回滚如果预检失败，则保持未解决并以 1 退出。

回滚不会清除遗忘/排除的决定，不会启用 `index: false` 的映射，不会改配置，也不会让
原本不合格的原生记忆变得可见。只有在当前没有任何金库映射能解析出该原生身份的作用域、
且没有独立策略挡住它时，原生召回才会恢复。迁移前的 `proposal` 边会回到 `proposal`，
绝不会回到笼统的 `active` 状态。归档的笔记和之后所有人工编辑在 Obsidian 里始终可读。

已回滚的收据还会阻止同一个金库、作用域和键被悄悄再次迁移。dry-run 和 apply 都会
报告 `receipt_not_active`，并保持原生副本、金库内容、收据和关系不变。要把内容重新
放回金库管辖之下，请换一个身份（键、作用域或金库），或者在确认确实不再需要之后用
`museloop memory forget KEY --target native` 显式遗忘原生副本，然后照常把内容存进
金库。没有强制或重置收据的标志。

存在以下有损源字段时，迁移会按名字报告：

- `access_count`
- `last_accessed_at`
- `last_compiled_at`
- `source_provider`
- `source_terminal_id`
- `related_keys`
- `append_only_section_history`

类型化的原生关系用 `museloop.links` 表示。超过 64 条类型化链接就装不进受管笔记的上限，
会被报告为额外的有损 `museloop.links` 情况，而不是被悄悄截断。

## 写入安全

museloop 只写 `managed_folder` 下的笔记。它绝不改写或删除未受管的金库笔记。

对受管笔记，museloop 把用户 frontmatter 当作文本保留：除了它自己拥有的顶层
`museloop` 块之外，用户拥有的每个 frontmatter 字节都会原样重新输出。写入器可以在
新的受管笔记上补种 `tags` 和 `created`，但笔记已有用户值时不会覆盖这两个键。

museloop 在受管文件夹内部暂存替换内容，并在同一文件系统上原子发布。一条非空的
受管笔记，如果它的 frontmatter 无法被识别，那是冲突，不是重写它的许可。请先解决该
笔记，再运行 `museloop memory vault reconcile --apply` 后重试。

保留策略可能移除某个基于金库的作用域里 museloop 的原生副本，但它绝不删除金库文件。
所以一条基于金库的记忆，其存活时间可以超过原生作用域的保留期，直到它的金库笔记
被其所有者改动或移除。

这个版本的写入器协调的是 museloop 的写入器，而不是 Obsidian 或某个同步客户端。
「Obsidian 开着并正在写入」在这个版本里不构成保证。避免在受管写入进行中的同时做
手工编辑；如果上报了冲突，请再对账一次。

## 已知限制

**在这个版本里，作用域为 agent 的映射只支持召回。** 它们对匹配的智能体配置仍然可用
于显式记忆召回，但 museloop 的确定性注入构建器只考虑 session、project 和 global
作用域。金库状态会为每个作用域为 agent 的映射报告这一限制。把 agent 作用域加入注入
会改变现有的按作用域预算分配，所以刻意推迟。

图投影没有请求方的终端身份。因此它会略去作用域为 agent 的金库笔记，并在元数据里
报告该图是局部的，而不是发布一个同一个未知请求方根本无法召回的拓扑。

在一次没有歧义的纯重命名中，museloop 可以保留身份。在一个对账窗口里既重命名又编辑、
且没有撰写 `museloop.key` 时，会被上报而不是被猜测。当跨这些编辑保持稳定身份很重要
时，请补上撰写好的 `museloop.key`。

`museloop memory vault adopt` 推迟到第二个版本。这个版本里 museloop 不会把已有的
未受管笔记变成受管笔记。

在 `memory.lifecycle.enabled=true` 时，同作用域中生效的被取代目标会被排除在注入之外。
关系行没有 `source_kind`，所以在某个作用域变成基于金库之前创建的原生来源边，会作用
到作用域、作用域 ID 和键都相同的金库笔记上。规范笔记字段不受影响。

当 `memory.lifecycle.enabled=true` 时，金库中生效的 `supersedes` 类型 `museloop.links`
会抑制每个智能体注入中的同作用域目标，包括 curator 召回。对账默认在省略状态时把一条
链接标记为生效。写入/管理接口 `POST /memory/relationships` 和
`museloop memory relationships promote` 可以制造同样的抑制效果；API 鉴权默认关闭。

生命周期变更不会撤回已经写进 `<cwd>/.claude/CLAUDE.md`、`<cwd>/AGENTS.md` 或 Kiro 的
`<cwd>/.kiro/steering/museloop-memory.md` 的记忆块。每个文件只在该 cwd 中创建对应
provider 的终端时才刷新：`claude_code` 写 `.claude/CLAUDE.md`，`codex` 写 `AGENTS.md`，
`kiro_cli` 写 `.kiro/steering/museloop-memory.md`。记忆块必须非空且写入成功。空检索
和刷新失败都会让旧块留在原处。Kiro 在校验 cwd 和目标之后会整体替换它自己拥有的
steering 文件；Claude Code 和 Codex 则替换带分隔标记的块。cwd 缺失或校验失败同样会让
Kiro 现有的文件保持不变。冻结的 workflow 回放会保留它们记录的块，即使之后又创建了
另一个终端也不做生命周期复查；新的运行则解析当前记忆。
