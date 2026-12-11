# ADR-007：vault 源的配置界面

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

**Issue：** [#644](https://github.com/musey168/museloop/issues/644)
**状态：** 提议中。**第 3 版，2026-10-21 修订**（#644 AC10：规则 16 改为「脱敏并注入」并支持按发现项豁免；规则 20 废止）—— `secret_gate` 同时管辖索引期行为与写入（裁定 R5 与 R14）。第 2 版修改了路径校验规则以及 binding 的 scope_id 处理。
**决策归属：** issue 的「Proposed Solution」——「配置一个 vault 根目录、文件夹到 scope 的映射、排除项，以及一个受管写入目录」
**相关：** [design.md](design.md)、[adr-002-vault-cardinality.md](adr-002-vault-cardinality.md)、[adr-003-read-and-write-surface.md](adr-003-read-and-write-surface.md)、[adr-005-index-vs-injection-policies.md](adr-005-index-vs-injection-policies.md)

---

## 背景

配置就是安全边界。映射目录、排除项与 `index` 设置决定了该功能当前可以读取和索引哪些笔记；`inject` 把合格的已索引内容路由进 agent 的自动上下文，而显式召回仍是另一条独立的访问路径。该功能可以写入什么、每条笔记落在哪个 scope，也都在这里决定。校验一旦薄弱，其他所有控制就都只是理论上的。

museloop 只有一个配置文件和一条优先级链，由 issue #357 在 `services/config_service.py` 中确立：`CLI flag > MUSELOOP_* env var > config file > built-in default`，作用在 `~/.aws/museloop/settings.json` 上。`MUSELOOPConfig` 是一个带类型的 pydantic schema，按关注点分节；`MemoryConfig` 是其中之一。`settings_service.get_memory_settings()`（第 287 行）叠加默认值、持久化的 `memory` 对象与 `MUSELOOP_MEMORY_*` 环境变量覆盖层，而 `set_memory_setting()`（第 520 行）有一份封闭的键白名单。

有两条既有惯例约束着答案。第一，`get_memory_settings()` 会做 `result.update(saved)`，因此 `memory` 下一个不认识的嵌套键会原样透传 —— 也就是说，加一个嵌套对象不会破坏读取方。第二，`_validate_project_id_override`（`memory_service.py:111`）确立了用户自供配置的本仓库风格：**拒绝，绝不静默清洗**，因为「对用户显式提供的配置值做静默清洗会掩盖拼写错误、埋掉契约」。

`config_service.NetworkConfig` 与 `AuthConfig` 都写明它们的 `settings.json` 取值尚未生效、只读环境变量。vault 配置绝不能加入这一类 —— 只有环境变量能设置的路径，就是运维人员无法在文件里复核的路径。

## 第 2 版的修改

| 修改 | 驱动因素 |
| --- | --- |
| **路径校验按用途拆分。** 映射的 `folder` 会做形状与包含性校验，但**不**做字符白名单校验，因为 `validate_path_component` 的 `_SAFE_PATH_COMPONENT_RE = \A[A-Za-z0-9._-]+\Z`（`path_validation.py:138`）会拒绝名为 `museloop Design` 或 `Références` 的目录，那会让这个功能在真实 vault 上于配置加载时直接失败。`managed_folder` **是**做字符集校验的，因为它会喂给写入路径上的 `safe_join_under_base` | F4，定向修复 D1 |
| `ScopeBinding` 通过**项目别名表**解析 `scope_id`，配置里也补上了指引与 `status` 警告，这样身份漂移就不会悄无声息地产生两份副本 | F13 |
| 新增键：`max_recall_body_chars`（F15）、`allow_hardlinks`（T5-gap） | F15、T5-gap |
| 修正文档目标：`docs/settings.md` 与 `docs/configuration.md` **已经存在**，是编辑而非新建 | F10 修正 |

## 决策

**vault 配置位于 `~/.aws/museloop/settings.json` 的 `memory.vault` 之下，由 `services/vault/config.py` 中的一个 pydantic 模型校验，通过新的 `settings_service.get_vault_config()` 读取，并以 `config_service.MemoryConfig.vault` 的形式暴露，使 `museloop config get memory.vault` 可用。只存在一个环境变量 `MUSELOOP_MEMORY_VAULT_ENABLED`，而且它只作为「禁用开关」被承认。**

### 结构

```json
{
  "memory": {
    "enabled": true,
    "vault": {
      "enabled": false,
      "max_recall_body_chars": 4096,
      "vaults": [
        {
          "id": "primary",
          "root": "~/Vaults/Fixture",
          "managed_folder": "museloop",
          "exclude": ["Private/**", "Daily/**", "**/*.excalidraw.md"],
          "max_note_bytes": 262144,
          "max_notes": 20000,
          "max_frontmatter_bytes": 16384,
          "mappings": [
            {
              "folder": "Projects/museloop Design",
              "scope": "project",
              "scope_id": "github-com-musey168-museloop",
              "index": true,
              "inject": false,
              "writable": true,
              "secret_gate": "reject",
              "allow_hardlinks": false
            },
            {
              "folder": "Références",
              "scope": "global",
              "index": true,
              "inject": false,
              "writable": false
            }
          ]
        }
      ]
    }
  }
}
```

这个示例刻意包含一个带空格的目录和一个带非 ASCII 字符的目录。在第 1 版的规则下，这两者都会在配置加载时被拒绝。

### 校验规则，全部在加载时向关闭方向失败

每条规则都会抛出带违规键名的错误。没有一条是清洗后继续。

1. `enabled: true` 配 `vaults: []` 是错误，不是静默的空操作。
2. `len(vaults) > 1` 是错误，并点明首个版本的限制（[adr-002-vault-cardinality.md](adr-002-vault-cardinality.md)）。
3. `id` 匹配 `^[a-z0-9][a-z0-9-]{0,31}$`。它是命名空间键，绝不是路径段。
4. `root` 经过 `resolve_and_validate_path(root, allow_create=False)`：`~` 展开、符号链接解析一次、套用 `BLOCKED_SYSTEM_DIRECTORIES`，非目录或不存在的 root 会失败。
5. `root` 不得等于、包含于、或被包含于 `MEMORY_BASE_DIR` 或 `MUSELOOP_HOME_DIR`。重叠会让原生存储与 vault 变成同一批字节 —— 也就是 issue 明令禁止的「两份可写副本」结果 —— 还会让 reconcile 把 museloop 自己的 wiki 当成用户笔记。这项检查沿已有父路径用 `_same_path` 遍历比较，在两条路径都能 stat 时比较 `(st_dev, st_ino)`，只有不能 stat 时才回退到 NFC 规范化并折叠大小写的文本比较。
6. `root` 不得是用户主目录本身，也不得解析到 `graph_export_root()` 之下。后者堵住了「Obsidian 图导出的输出目录同时又是读取源」这个闭环，让单向投影不会被误当成权威内容。主目录禁令是与解析后的 home 路径直接比较；图导出重叠则使用规则 5 的 `_same_path` 遍历。
7. **`mappings[].folder` —— 校验形状与包含性，不做字符白名单。** 每个都是相对 POSIX 路径。拒绝：绝对路径、任何 `..` 段、任何 NUL 字节、任何空段，以及结尾的分隔符。接受：空格、撇号、逗号、括号、与号和非 ASCII —— 因为真实 vault 目录里就有这些。包含性是在使用时证明的，而不是在配置时：`scan.py` 与 `reader.py` 计算 `os.path.realpath`，并在**每个文件系统落地点的紧邻处**内联施加一个正向的 `startswith(root_real + os.sep)` 守卫，也就是 `_metadata_recall:2218` 那种写法。这就是 D1 的修正：第 1 版在这里规定 `safe_join_under_base(root, *segments)`，而它逐段的 `\A[A-Za-z0-9._-]+\Z` 检查会拒绝上面示例里的两个映射；持有一个禁止合法输入域的严格原语毫无意义。
8. **`managed_folder` —— 形状、包含性，*以及*字符集。** 除了规则 7 之外，每一段都必须通过 `validate_path_component`，因为写入路径会用 `safe_join_under_base(root, *managed_folder_segments, f"{key}.md")` 组装目标，而该原语会逐段按字符集校验。这种不对称是刻意且狭窄的：museloop 读取用户命名的目录，只写入一个 museloop 约束了名字的目录。想要一个叫 `museloop Notes` 的受管目录的用户，会在配置加载时被告知从 `[A-Za-z0-9._-]` 里挑一个名字 —— 这对一个由 museloop 创建的目录只是一次性代价，不是对他们既有 vault 的限制。
9. **任何映射目录都不能是另一个的前缀。** 重叠会让一条笔记有两个 scope。这是相对映射的文本比较：两条路径先归一化，再由 `_is_path_prefix` 做 NFC 规范化并折叠大小写；它不使用文件系统 inode 身份。
10. `managed_folder` 必须恰好落在某一个映射之内，且该映射必须是 `writable: true`。首个版本里，其他任何映射都不得设 `writable: true`。
11. `mappings[].scope` 限定为 `global`、`project` 和 `agent`。`federated` 与 `session` 被拒绝（已裁定，裁定 R4）—— 见下面的安全性部分。
12. `scope_id` 对 `project` 和 `agent` 是必填的，必须匹配随包发布的 `MemoryScopeId` 模式 `^[a-zA-Z0-9._-]{1,128}$`，且不能全部由点组成。它对 `global` 是禁止的，后者按契约解析为 `None`。
13. 两个映射不得解析到同一个 `(scope, scope_id)`。
14. `exclude` 模式使用大小写折叠的 `fnmatch` 语义匹配相对 vault 的路径，而不是 POSIX glob 语义。以 `**/` 开头的模式同样匹配 vault 根目录（所以 `**/*.excalidraw.md` 同时排除根层级和嵌套的匹配），而普通 `fnmatch` 在那里会要求一个分隔符。大小写折叠是刻意的：多排除是安全失败，少排除则是机密性失败。带绝对路径前缀、反斜杠、`.` 路径段或 `..` 路径段的模式被拒绝。字符内容除此之外不受限制，理由与规则 7 相同。
15. `index: false` 配 `inject: true` 是错误（[adr-005-index-vs-injection-policies.md](adr-005-index-vs-injection-policies.md)）。
16. `secret_gate` 是**逐 mapping** 的，取值为 `"reject"`（默认）或 `"warn"`，并且**同时管辖写入路径与索引期**（裁定 R5 与 R14）。`reject` 拒绝含密钥的写入，并在 reconcile 时隔离含密钥的笔记；`warn` 记录 `secret_detected` 发现项，不拒绝也不隔离。一个键、一个含义、两个执行点 —— 没有第三个取值也没有第二个键，因此两个边界不会各自漂移。
    缺失的 `secret_gate` 解析为 `reject`，因此**`warn` 只能通过运维人员的刻意操作抵达**：它必须被写进那个映射，而且只作用于那个映射。没有全局覆盖，也没有办法一次性给整个 vault 设值，这是有意为之 —— 密钥处理风险在一个 vault 内部并不均一，而逐 mapping 的形状正好匹配运维人员当初选择 scope 时的粒度。
    **两种模式下发现项都会被报告。** 模式决定是否索引，绝不决定是否披露。
    `reject` 是随包发布的默认值，所以安全姿态是你不读文档也能得到的那一个；而 `warn` 之所以存在，是因为十二个模式（写下这段时是六个）之一是
    `(?i)(?:password|passwd|secret|pwd)\s*[:=]\s*\S{6,}`，而**关于**凭据处理的笔记在知识 vault 里就是普通内容。
    **关于那一对值得特别处理的组合：`secret_gate: "warn"` 搭配 `inject: true` 是配置加载时的警告，而不是错误。** 这个组合是本 schema 中暴露面最大的配置 —— 一条被闸门标记为凭据形态、却被照样索引、并被自动注入到 agent 提示词的笔记。它被允许是因为它*是自洽的*，不像规则 15 的 `inject: true` 配 `index: false` 那样是矛盾且硬错误；而它绝不静默，因为警告会在加载时触发，`status` 会在它持续存在期间一直点名它。完整推理见规则 20。
    **2026-10-21 修订（#644 AC10）：** `warn` 现在意味着「脱敏并注入」。笔记照常索引、照常可召回，但每一处匹配都会在读取收口点（`reader.py::load_candidate`）被替换为 `[REDACTED:<pattern_name>]`，然后文本才会通过注入或召回抵达任何 agent。原始字节只有通过笔记自身 frontmatter 中一条按发现项的豁免才能放行，即 `museloop.secret_ok: [{pattern: <name>, sha256: <hex of the matched span>}]`；布尔值条目或仅写模式的条目属于无效 `museloop` 块。`museloop.secret_ok` 由解析器校验（最多 64 个对象的列表、恰好那两个成员、已知的模式名、64 位小写十六进制），并且像 `museloop.links` 一样在受管重写后保留。豁免以 `secret_accepted` 发现项以及 `status` 中的形式被报告；无效的豁免则为 `secret_acceptance_unmatched`。`reject` 保持不变，且在其之下不承认任何豁免。上一段的警告已废止，见规则 20。
17. `allow_hardlinks` 是布尔值，默认 `false`。
18. `max_note_bytes`、`max_notes`、`max_frontmatter_bytes` 和 `max_recall_body_chars` 是带文档默认值与有限发布上限的正整数：`1,048,576`、`100,000`、`65,536` 与 `65,536`。配置无法关闭拒绝服务防护或召回正文预算。
19. U1 总是排除的路径 —— `.obsidian/`、`.trash/`、`.git/`、`_museloop-*` —— 是不可变的配置数据；U4 在候选遍历期间套用这份数据。它们是无条件的，既不能通过 `exclude` 表达，也不能被 `exclude` 移除。
20. **`secret_gate: "warn"` 搭配 `inject: true` 是配置加载时的警告，而不是错误，并且在 `status` 中被永久点名。** 这一对是 schema 中暴露面最大的组合：一条被闸门标记为凭据形态、却被照样索引、并在无人阅读的情况下自动注入到 agent 提示词的笔记。
    这里给出「警告而非拒绝」的理由，因为这个选择两个方向都说得通。规则 15 已经把 `inject: true` 配 `index: false` 定为硬**错误**，所以在这里拒绝某个组合并非没有先例 —— 但那个组合是**不连贯的**（你无法注入没有被索引的东西），而这一种是**连贯的**：运维人员完全可能合法地想要一个整理过的 `Reference/` 目录，它记录凭据处理方式，并且就该出现在每个提示词里。拒绝它会变成 museloop 推翻一次有文档、有意、逐 mapping 的选择，这与拒绝一个矛盾是不同的动作。因此本设计允许它，同时让它无法被误触达：配置加载时一条具名警告，以及在它持续存在期间 `museloop memory vault status` 里的一行。
    实现者不该漏掉的一点细化：`status` 已经会分别警告「可注入的映射」和「密钥发现项」。对于同时具备两者的映射，这两者必须作为**一条点名该映射的合并行**发出，而不是两行需要运维人员自行关联的输出。这条警告的全部价值就在于这个组合是作为一个单一事实可见的。
    **2026-10-21 废止（#644 AC10）。** 这条警告之所以触发，是因为 `warn` 会把原始匹配转发给模型；现在不会了。每一次面向模型的读取都在收口点被脱敏，因此这个组合本身不再带来暴露；而对一个安全配置常驻警告，正是那种「点掉就过」的形状（70% 的 Chrome SSL 警告被点掉了；真正有帮助的是有主见的设计，而不是文字）。`warn` + `inject` 不再有加载警告，也不再有 status 行。现在被报告的是那个真正承载暴露的东西：每一条按发现项的豁免，作为 `secret_accepted` 发现项以及 `status.secret_acceptances`。`VaultConfig.warnings` 保留，作为未来配置观察的通道。

### scope_id 稳定性指引（F13）

`ScopeBinding` 以原始 `scope_id` 作为键是个漏洞。`resolve_project_id`（`memory_service.py:210`）会回退到 `sha256(realpath(cwd))[:12]`，而 `_get_search_dirs` 已经通过把已记录的 `cwd_hash` 别名目录纳入考虑来补偿（第 2523-2546 行）。如果某个项目 id 发生漂移 —— 目录被改名或移动 —— 一个幼稚的 binding 会返回 `NativeBinding`，而 `store()` 会不报任何错地写入原生 wiki：一个逻辑 scope 出现两份副本，且是悄无声息抵达的 —— 这正是一条明文写出的非目标。

三处改动，其中只有第一处是代码规则，另两处是界面：

1. `binding.resolve()` 在匹配映射**之前**，通过项目别名表（`get_project_id_by_alias`）把 `scope_id` 规范化。这修掉了真正的漂移场景，因为别名本身正是由 `resolve_project_id` 记录的。
2. `status` 会对任何 `scope_id` 匹配不到已知项目 id 或别名的映射（**孤儿映射**）发出警告，也会对任何从 cwd 哈希而非从固定值或 git 推导出来的、已映射的 `project` `scope_id` 发出警告。
3. 当存在某个 `project` scope 的 vault 映射、而解析出的 `scope_id` 不在被映射的那些之中时，对 `project` scope 的原生写入会发出具名警告，并产生一个 `status` 可见的 `unmapped_project_write` 计数器。它**不是**硬错误：第二个正当地原生的项目与漂移过的 id 无法区分，拒绝会破坏普通的多项目使用。消除沉默正是满足这条非目标的地方。随包发布的计数器只是进程内状态，因此另一个独立的 CLI `status` 进程无法把它作为持久计数呈现。U8 负责写入路径的调用点，以及是否要做持久记录的决定。

**这是文档建议，不是规则：** 带 `scope: project` 的映射应当固定 `memory.project_id`（或依赖一个 git remote），因为 cwd 哈希身份在目录改名后会失效。这一条要写进 `docs/obsidian-vault.md` 的映射示例旁边。

### 环境变量策略

`MUSELOOP_MEMORY_VAULT_ENABLED` 被加入 `config_service.ENV_REGISTRY`，映射到 `memory.vault.enabled`。注册表的优先级是环境变量高于文件，所以原则上这个变量可以把值设成 `true` —— 但文件里没有 `vaults` 条目时它是惰性的，而 `vaults` 条目只能来自文件。因此这个不对称是真实的：这个环境变量能在文件开启的地方把它**关掉**，却不能在文件什么都没配的地方把它打开。作为预期行为记录在案。

**没有任何路径、映射、排除项或 scope 可以由环境变量设置。** 环境变量是进程内的、无法复核的，而且任何能启动 museloop 的东西都能设置它；一个能新增映射的变量，就能把 museloop 指向任意目录并给它指派一个 scope。

### 写配置

`set_memory_setting()` 的封闭白名单不新增任何 vault 键。`memory.vault` 是一个带跨字段不变式的嵌套对象（规则 9、10、13、15），单键设置接口无法校验。首个版本采用直接编辑文件的方式，以 `museloop memory vault status` 作为校验器：它加载配置、按键报告每一个校验错误，在配置有效之前不报告任何其他内容。

### 文档目标

三个文件都已存在，是编辑而非新建 —— 这修正了评审中的一处说法：

- `docs/configuration.md` —— 环境变量表中第 266-276 行处加一行 `MUSELOOP_MEMORY_VAULT_ENABLED`。
- `docs/settings.md` —— `memory.vault` 块以及上面每一个键。
- `docs/memory.md` —— `vault` 关系的起点，以及指向新的 `docs/obsidian-vault.md` 的指针。

## 影响

**正面。**

- 一个文件、一条优先级链，沿用 #357 确立的惯例。
- 每条规则都在加载时向关闭方向失败，因此无效配置意味着该功能是关闭的，而不是部分开启。
- 跨字段不变式在所有相关字段都可见的地方校验，因此其他 ADR 所依赖的性质 —— 一条笔记一个 scope、一个写入目标、不存在「注入但未索引」 —— 在任何笔记被读取之前就成立。
- **这个功能现在能在真实 vault 上工作了。** 规则 7 与规则 8 是「一个校验得很优雅的设计」和「一个能被配置到真人真正建的目录上」之间的差别。
- 别名感知的 binding 加上不再沉默的分歧报告，在不破坏多项目使用的前提下堵上了漂移这个漏洞。

**负面，但接受。**

- **一个配置模型里有两套路径校验制度** —— 读映射不查字符集，受管目录查字符集。评审者一定会问为什么。规则 8 就地把理由说清楚了，安全性部分又复述一遍：读路径的约束性是在落地点用 realpath 包含性证明的，不需要任何字符集假设，而 `safe_join_under_base` 按其构造就需要一个。
- **读路径的包含性是在使用时证明的，而不是加载时**，所以一个最终会违反约束性的映射只会由 `scan`/`status` 报告，而不会在配置加载时报告。缓解手段是：`museloop memory vault scan --dry-run` 是文档规定的第一步。
- **手工编辑 JSON 是个糟糕的编写体验**，一个多余的逗号就会让整个功能失效。缓解手段是：`status` 按键报告校验错误，并随包提供一份完整的带注释示例。
- **首个版本没有 CLI 设置接口**，所以脚本化安装必须自行模板化该文件。
- **这个环境变量的不对称在读到之前会让人意外。**
- **限制可映射的 scope 会挡住某个人。** 已由 R4 裁定。
- **规则 5 会拒绝某种用户会尝试的配置** —— 把 vault 放进 `~/.aws/museloop/` 里。错误信息必须解释为什么，而不只是拒绝。
- **`unmapped_project_write` 是警告而不是拒绝**，所以一份执意写错的配置仍可能为一个逻辑项目产出两个存储。非目标针对的是沉默，而沉默已被消除；拒绝会破坏合法场景。

## 被否决的替代方案

### A. 在 `MUSELOOPConfig` 里新增一个顶层 `knowledge` 或 `vault` 节

否决。vault 是一个记忆内容后端：受 `memory.enabled` 门控，由 `MemoryService` 提供服务，被索引进 `memory_metadata`，受记忆 scope 模型约束。设一个平级节会把它与管辖它的开关割裂开来，并诱使未来的读者假定它独立于 `memory.enabled` —— 那是一个真实的 bug，因为这个检查是两个注入入口的第一行。

### B. 单独一个文件，例如 `vault.json`

否决。issue #357 的目的就是把两个配置界面合并成一个；`LEGACY_CONFIG_FILE` 只在迁移时读一次然后就弃用了。再加第三个文件只会让审计链更碎。

### C. 走 `NetworkConfig` 与 `AuthConfig` 那套环境变量驱动的配置

否决。那两个把自己的「仅环境变量」状态描述为渐进迁移的限制，而不是值得照抄的模型。对路径和 scope 映射来说，它实际上是不安全的：一个 `MUSELOOP_MEMORY_VAULT_ROOT` 会让任何能启动 museloop 的东西提名一个目录作为知识源。之所以只收一个启用标志变量，正是因为禁用开关在运维上很有价值，而且只会减少暴露。

### D. 在仓库里做逐项目配置，例如 `.museloop/vault.json`

首个版本否决。它很有吸引力 —— 映射是项目知识，而 `scope_id` 本来就是项目身份 —— 同时也是一条提权路径：克隆进来的仓库里的一个文件，能让那个仓库在 checkout 后的第一次 agent 运行时就声明 museloop 可以读取和注入用户 vault 的哪些目录。如果以后想要，安全的形态是一个*请求*映射的仓库文件，加上一次交互式审批并记录在用户级设置里。

### E. 把 vault 配置与派生状态一起存在 SQLite 里

否决。配置不是派生状态，而 `rebuild` 会删除派生状态。把配置放在一张维护命令会清空的表里是个坑，而且它会把安全边界放到运维人员既不能用文本编辑器复核、也无法纳入版本控制的地方。

### F. 映射目录继续用 `safe_join_under_base`，并要求用户改目录名

否决，这里点名是因为这正是第 1 版隐含的立场。它会以「要求用户先把 `Projects/museloop Design` 和 `Références` 改名」为代价，换取一个统一的原语 —— 也就是把 vault 重新组织一遍当成一个「前提是你已有那个 vault」的功能的先决条件。它也没有换来真正的安全性：防止越界的是落地点处的 realpath 包含性，字符白名单只是它的代理，不是替代品。

### G. 在加载时把非 ASCII 目录名规范化为 ASCII 形式

否决。它能让 `safe_join_under_base` 原地保留，同时引入了同一目录两个名字之间的映射 —— 于是每个发现项、每行 `status` 输出和每个 `vault_relpath` 都得挑一个，而 Unicode 规范化形式的差异（macOS 的 NFD 与 Linux 的 NFC）会让这个变换依赖平台。那是一个确定性隐患（[adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)），却换不来任何安全性收益。

## 安全与合规影响

- **配置就是边界，因此它在加载时向关闭方向失败**，沿用 `_validate_project_id_override` 中的本仓库风格。
- **读的约束性不依赖字符白名单。** 防止越界的性质是 `os.path.realpath` 之后、在同一个函数里、紧贴文件系统落地点施加的一个正向 `startswith(root + os.sep)`。对于真正要紧的威胁（逃出 root 而言），这严格强于字符集检查，而且它不限制输入域。字符集检查被原样保留在需要它的那个原语所在之处 —— 写入路径。
- **写入路径按设计比读取路径更窄。** museloop 读取用户命名的目录，只写入一个 museloop 约束了名字的目录，因此 museloop 能够创建的路径集合，是它能够读取的路径集合的一个严格且有字符集边界的子集。
- **`federated` 不可映射**，因为它是机器范围共享层，其写入路径已经会跑 `scan_for_secrets` 并拒绝凭据（`store()`，第 702 行）。把一个云同步的目录映射到它上面，会让一个「按设计就是共享」的层变成可以从一个会复制到其他设备、甚至可能复制到别人那里的目录读取。
- **`session` 不可映射**，因为 AC2 明确警告过短生命周期 scope 被写入被广泛共享或同步的目录，而 session scope 按定义就是临时的。
- **`root` 的重叠规则防止权限混淆。** 规则 5 让原生存储与 vault 保持彼此分明，谁也不能被重新解释成对方；规则 6 让图导出根目录保持分明，使生成的投影不会变成权威来源。
- **没有任何路径可由环境变量设置**，因此 museloop 可读取的目录集合由一个运维人员能复核、能 diff、能纳入版本的文件固定下来。
- **上限不可关闭**，因此 [adr-004-supported-markdown-boundary.md](adr-004-supported-markdown-boundary.md) 里的拒绝服务防护和召回正文预算无法被配置掉。
- **互不重叠的映射与「一个 scope 一个位置」让既有的授权模型保持可靠**，因为 `scope_write_allowed` 与关系服务的同 scope 不变式都假定一条笔记恰好有一个 scope。
- **别名感知的 binding 是一项安全修复，而不是易用性改进。** 配置的 scope_id 与解析出的 scope_id 之间若沉默地分叉，就会为一个逻辑 scope 产生两个存储，这意味着一个以为某 scope 由 vault 支撑 —— 因而受该映射的 `inject` 与 `secret_gate` 设置约束 —— 的运维人员，可能被一个两者都不受约束的原生存储服务。
- **合规评审有单一凭据。** 「museloop 可以读什么、可以往哪写、什么可以被路由进 agent 的自动上下文？」由一个 JSON 对象回答，并以 `museloop memory vault status` 作为机器可校验的确认：该对象有效，且只有预期的映射是可注入的。自动注入并不构成机密性保证：显式召回与直接访问 vault 仍是独立路径，而面向 provider 的自动注入可能对凭据形态的子串做脱敏，却不会重写来源。
