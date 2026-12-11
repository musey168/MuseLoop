# ADR-002：首个发布版本只支持一个 vault，但 schema 从第一天起就是复数形式

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#644](https://github.com/musey168/museloop/issues/644)
**状态：** 已提出。**在第 3 次修订中未改动** —— 没有任何裁决触及它。第 2 次修订用「一个收敛根」而非「一个 `safe_join_under_base` 基准」重述了基数论证。
**决策归属：** 该 issue 的开放问题「决定首个发布版本支持一个 vault 还是多个 vault」
**相关文档：** [design.md](design.md)、[adr-006-identity-and-change-detection.md](adr-006-identity-and-change-detection.md)、[adr-007-configuration-surface.md](adr-007-configuration-surface.md)

---

## 背景

该 issue 的「Proposed Solution」写的是「配置一个 vault 根目录」，而「Risks and Open
Questions」则问首个发布版本支持一个还是多个 vault。用户完全可能不止有一个 —— 一个工作
vault 加一个个人 vault，或者一个共享团队 vault 外加私人笔记 —— 所以问题在于现在是否就
为此做设计。

这个答案会改变代码里的什么：

- **路径收敛。** 只有一个根时，读路径的包含性断言恰好只有一个可对照的根 ——
  `os.path.realpath` 之后在每个文件系统落地处旁边内联做一次正向
  `startswith(root + os.sep)` —— 写路径也恰好只有一个 `safe_join_under_base` 基准。
  有多个根时两者各有 N 个，而且每次包含性检查都得先判断某个路径适用哪个根。选错根
  就是一次路径穿越漏洞，而单根设计根本表达不出这种情形。（第 2 次修订：读路径刻意
  **不**使用 `safe_join_under_base`，因为它逐段的 `\A[A-Za-z0-9._-]+\Z` 字符集会把普通
  的 vault 目录名拒掉 —— 见
  [adr-007-configuration-surface.md](adr-007-configuration-surface.md) 规则 7。基数论证不受
  影响：它讲的是存在多少个根，而不是用哪个原语来证明包含关系。）
- **链接解析。** wiki 链接按笔记名在一个作用域内解析。两个 vault 里都有 `Design.md`
  且映射到同一作用域时，每个裸 `[[Design]]` 都是有歧义的，而这种歧义对编辑其中任一
  vault 的人都是不可见的。
- **身份命名空间。** `note_uid` 与 `museloop_key` 的唯一性需要一个命名空间。如果它是
  `(scope, scope_id, museloop_key)`，那么映射到同一作用域的两个 vault 就会碰撞。如果它
  包含 vault 标识符，schema 就需要一个这样的字段。
- **对账的加锁与报告。** 一个 vault 意味着一次运行、一份报告、一把锁。多个则意味着按
  vault 分次的运行、部分失败的语义，以及一个必须给每个计数都归因的状态视图。

危险的结果是：先发布一个单数的标量 `vault_root`，然后在第二个 vault 到来时不得不做
schema 迁移、`vault_id` 回填，以及重写收敛层。

## 决策

**首个发布版本恰好支持一个 vault。配置 schema 以及每一张派生表从第一天起都带 `vault_id`。配置多于一个 vault 是加载期校验错误，错误信息中会点明首个发布版本的这一限制。**

具体而言：

- `memory.vault.vaults` 是一个 vault 规格的**列表**。每一项都有一个必填的 `id`
  （经过校验的 slug，作为命名空间键使用，不是路径）。
- `len(vaults) > 1` 会让配置加载失败，错误为
  `"multiple vaults are not supported in this release; configure exactly one"`。
  `len(vaults) == 0` 且 `enabled: true` 同样失败，而不是悄悄表现得像被禁用了一样。
- `vault_note`、`vault_finding` 和 `vault_note_alias` 都带 `vault_id NOT
  NULL`，且它们的唯一约束包含它：
  `(vault_id, scope, scope_id, museloop_key)` 与 `(vault_id, vault_relpath)`。
- `note_uid` 由一个摘要派生，其输入以 `vault_id` 开头（见
  [ADR-006](adr-006-identity-and-change-detection.md)），因此 uid 已经带命名空间。
- `ScopeBinding` 带上解析出的 `vault_id` 和根目录，这样每次路径组合都明确写出自己的
  基准，而不是去读某个模块级单例。
- 日后放宽到多 vault，只需删掉长度检查，再加上 `links.py` 里的跨 vault 歧义处理。
  不是数据迁移。

## 后果

**正面。**

- 首个发布版本只有一个收敛根，所以路径穿越的故事尽可能简单，`vault-scan` 单元的安全
  评审只需要检查一条不变式，而不是 N 条。
- 裸 wiki 链接在构造上就没有歧义；首个发布版本里 `links.py` 唯一要处理的歧义是同一
  vault 内的重名文件，这是 Obsidian 的真实场景，已在
  [ADR-004](adr-004-supported-markdown-boundary.md) 中显式处理。
- 没有迁移债。每一行派生数据都已带命名空间，所以第二个 vault 只是校验上的改动。
- 错误信息是诚实的。有两个 vault 的用户在配置加载时就被告知这个限制，而不是等着发现
  只有其中一个会出现在召回结果里。

**负面，但已接受。**

- 有两个 vault 的用户在首个发布版本必须选一个，或者把想让 museloop 看到的目录合并进
  选定的那一个。Obsidian 的 vault 就是目录，所以这是一个真实的不便，不是无关痛痒的小事。
- `vault_id` 出现在每一行数据和每一个 uid 输入里，却始终只承载一个值，所以没读过这份
  ADR 的评审者会觉得这一列是冗余的。缓解方式是在该列上加一条指向此处的注释。
- 一个拒绝复数的复数键名多少有点出人意料。缓解方式是明确的错误文案，以及在
  `docs/memory.md` 里把这个形状记作「今天是一个元素的列表」。

## 被否决的备选方案

### A. 单数标量 `memory.vault.root`

否决。它是首个发布版本最小的表面，也是未来最大的成本：第二个 vault 会迫使做设置 schema
变更（还要给旧标量配一个向后兼容的读取器）、在三张表上加 `vault_id` 列并回填、修改
`note_uid` 的派生方式 —— 这会让每个已有 uid 失效，进而让每个以 `origin = "vault"` 为
键的边失效 —— 以及把收敛层从一个基准重写成多个基准。现在避免这一切的代价只是一个
必填的 `id` 字段和一处长度检查。

### B. 首个发布版本就完整支持多 vault

否决。它会把设计中最难做对的部分成倍放大，而对应的需求尚未被证明。具体来说它需要：N 个
收敛基准，外加一个本身就有穿越风险的基准选择步骤；一套跨 vault 的链接歧义策略；按
vault 分次、带部分失败语义的对账运行，以及一个合并后的状态视图；还要决定两个 vault
能否映射到同一 `(scope, scope_id)` —— 如果允许，就会破坏整个设计赖以成立的「每个作用域
恰好一个内容后端」不变式；如果不允许，就又多出一条需要规定和测试的校验规则。这些
单独看都不难；合在一起大约会让 `vault-config` 与 `vault-scan` 两个单元的安全敏感面翻倍。

### C. 一个 vault，但允许第二个**只读** vault

否决。听起来像个廉价的折中，其实不是：在本设计中只读不是 vault 的属性，而是映射的属性
（`writable: false`），而第二个 vault 会把整份收敛、歧义和命名空间的账单带过来，无论
有没有东西往里写。它还造出一个两层的心智模型，却没有任何对应的用户需求。

## 安全与合规影响

- **收敛简单本身就是一项安全属性，不只是实现上的便利。** 单一根意味着不存在「选根
  步骤」——那个步骤可能选错根，从而拿一个路径本不属于的基准去验证它。这一点对读路径
  内联的 `startswith(root + os.sep)` 守卫和写路径的 `safe_join_under_base` 完全一样适用。
  这正是基数决策之所以与安全相关的原因。
- **爆炸半径可控。** 只配置一个 vault 意味着 museloop 只可能读取一棵配置好的目录树。
  评审配置的操作员只需要考虑一个根，这在 vault 存有机密材料时尤其重要。
- **带命名空间的身份日后能防止跨来源混淆。** 因为 `vault_id` 从第一天起就在 uid 摘要和
  每一条唯一约束里，日后出现的第二个 vault 无法把两篇不同的笔记悄悄合并成同一条
  museloop 记忆 —— 而如果两个 vault 的机密等级不同，那正是最难察觉、危害最大的失败
  模式。
- **明确拒绝优于部分可用。** 配置了两个 vault 时让配置加载失败，是 fail-closed 的选择。
  悄悄使用第一项会让操作员以为第二个、可能更敏感的 vault 也在范围内 —— 或者更糟，
  以为它**不**在范围内，而后续版本又悄悄把它纳了进来。
