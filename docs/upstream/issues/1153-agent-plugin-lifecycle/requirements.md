# 需求文档

> 本文为上游归档快照，仅供追溯参考；当前实现以 docs/规格-v1.md 与 docs/功能规格-P0.md 为准。

> **功能（Feature）：** `museloop-agent-plugin-lifecycle`
> **记录问题的 Issue：** [musey168/museloop#1153](https://github.com/musey168/museloop/issues/1153) · **父级追踪 Issue：** [#1154](https://github.com/musey168/museloop/issues/1154) · **同级 Issue：** [#1152](https://github.com/musey168/museloop/issues/1152)（`--keep-committed-pin`）。
> **基线：** `2731179845f9bd332a22e72fa44cc55345561c99`，既是本 worktree 的 `HEAD`，也是 `upstream/main`（2026-11-01 快进，`P-66`）。上一个基线 `00611d119ce6e8c8a940929f4f59c58e34a8ea2e` **正是** #1121 的合并提交；此后的两个提交未触及本文引用的任何路径。#1121 的后续工作在 **#1168** 中追踪。
> **状态：已决，非待决。** 用户于 2026-10-30 选择在不等待维护者答复的情况下推进 #1153。所有决定及其授权来源见 [`## 已决事项与仍未解决的问题`](#已决事项与仍未解决的问题)。**下文没有任何一项决定是维护者的答复**，也不应被当作维护者答复呈现。
> **本文有意重新审视 #573 的决策 D4。** D4 把 museloop 的 agent-plugin 编写类 skill 记为超出范围。本次决定是**按 D4 已被推翻来推进**，并在 pull request 正文中开宗明义说明——[`## 与 #573 决策 D4 的关系`](#与-573-决策-d4-的关系) 即该段落的原文出处。**需求 14 依然有效**，因此维护者在评审时仍可以整体否决；这正是它存在的意义。
> **进入 pull request 的内容：** 本文档与 [`design.md`](design.md)，以及代码。**不进入 pull request 的内容：** `tasks.md`、`research.md`、`blog-outline.md` 以及各轮评审文件，它们保持未跟踪状态。这对引用方式的影响见 [`## 出处与证据来源`](#出处与证据来源)——`research.md` 的引用是工作记录的交叉参照，不是评审者能顺藤摸瓜找到的东西。
> **来源：** `research.md`（318 行，`kiro-researcher`），是本文所记录各项测量的事实依据。
> **已评审：** 六轮。`review-1.md`、`review-2.md` 和 `review-6.md` 记录了其中三轮；第 3–5 轮记录在工作状态文件中。三份文件都在 pull request 之外。第 6 轮唯一的阻塞性发现 **R6-B-1** 已被采纳。在某一轮通过之前不写任何代码。

## 本文的范围

四项交付物：

1. **`Creator_Skill`**——`museloop-agent-plugin-creator`，用于从零编写一个 Agent Plugins 1.0.0 包。
2. **`Audit_Skill`**——`museloop-agent-plugin-audit`，用于依据内置（vendored）schema 与 Agent Skills 各项限制审计一个已有包。
3. **`Dogfood_Package`**——一个同时携带上述两个 skill 的 Agent Plugins 1.0.0 包，由 museloop 自家的构建器构建，并**由它自己携带的 skill 审计**。
4. ~~**`Blog_Post`**~~——**从本次 pull request 中推迟**（**OQ-8**–**OQ-10**、**OQ-14**）。需求 12 保留为「带理由的推迟」；`blog-outline.md` 留在磁盘上但不受跟踪。

**`Blog_Post` 的内容结构写在 `blog-outline.md` 里，不在本文。** 本文只规定它的机械可校验属性（需求 12）。

### 章程偏离：只对审计这一半做自举验证（OQ-17 已取消）

依 `review-2.md` 中 **F-5** 残留项的要求，明确记录给用户，而不是留作隐含前提。

章程的第二个目标把**两个**新 skill 都列为自举验证对象。**`Audit_Skill` 会在 museloop 自家的包上运行**——需求 8.10 与 `tasks.md` T6 用它审计 `Dogfood_Package` 并记录结论，因此这一半由一条带退出状态的命令所证明。

**`Creator_Skill` 按决定不在外部包上做自举验证。** **OQ-17** 曾选择拿它去对一个外部包做自举验证；**用户于 2026-11-02 取消了这一点**（`decisions-oq17-n11.md`（用户的决策记录，保留在仓库之外；其 "Update 2026-11-02" 一节））。没有规划任何外部工作，本次 pull request 也不承诺或排期任何外部工作。**因此该偏离依然成立**，且需求 15 禁止把它标记为已解决。

**没有为了糊弄过去而虚构任务**，另有两条可行路径都被否决：

- 声称这个包是它所携带的 skill「产出的」或「由其指导」。`review-1.md` 的 **F-5** 抓住了前一种说法属于过度声称，后一种则是同一个错误——`review-2.md` 确认否决「由其指导」是对的，因为没有任何任务能让它成立。
- 增加一个任务，仅用 `Creator_Skill` 编一个一次性的包，目的只是「做过自举验证」。那是在为一项声称制造证据，而不是挣来证据，而且那个产物不会有任何使用者。

### 验收标准的种类

`review-1.md` 的 **N-3** 指出，有些标准读起来像命令，实际只能靠阅读来核验。下面的每一条验收标准都属于以下两类之一：

- **机械类**——一条带确切预期输出的命令。这是默认形态，不额外标注。
- **[review-checked]**——文档的某种属性，只能由读者核验。显式标注，以免它冒充门禁。

### 本文不能确立的内容

- `museloop plugin validate` 是否**放行**一个违反 Agent Skills **名称**限制（正则与 64 字符上限）的 skill，目前仍是**依据 `models/skill.py:6-19` 推断的，未经运行验证**。**两条长度限制现已实测（OBSERVED）**（`P-6`）：`tasks.md` T3 发现一个 2000 字符的 description 和一个 600 行的正文都被放行，`"loadable": true`、`"findings": []`，退出码 0。没有需求依赖那部分残余推断。
- `museloop-skill-creator` / `museloop-skill-audit` 的来源未知（`P-14`）。
- Agent Plugins 规范的**正文**没有被读过；只读了内置 schema 的字节和 museloop 的代码。没有任何需求把规范章节号当作依据引用，**OQ-2** 正因此仍未关闭。

<a id="relationship-to-573-decision-d4"></a>

## 与 #573 决策 D4 的关系

**有一条已记录的维护者决策说，本文规定的东西不是他们想要的。** 先原样陈述，因为评审者几分钟内就会找到它。

`docs/issues/573-agent-plugins/design.md:151`，并在 `:862` 与 `:1172` 重复：

> 一个新的 `museloop-agent-plugin` 编写类 skill 在此处**属于范围之外**；生态中的 `migrate-agent-plugin` skill 已经覆盖了编写工作，而 museloop 对其做自举验证（**D4**）。

D4 是有意为之、三处记录、并且是 #573 范围边界的承重项。重新审视它的理由**恰恰只有两条**（需求 14.5），且不超出 `research.md` 与仓库本身能支撑的范围。

### 理由一——D4 所指的那个 skill 没有从零开始的触发条件

原文照录，`test/agent_plugins/fixtures/canonical-example/skills/migrate-agent-plugin/SKILL.md:3`——**这是一段受保护的引用。不要把其中的客户端名称改掉。** 它是第三方产物，列举的是*一个工具支持哪些客户端*，而不是声称有哪个 agent 在此编写或评审过工作，且具有约束力的署名指令明确把它排除在外（`review-1.md`，`## Attribution directive`）。为满足命名规则而修改一段引用，正是 **F-1** 与 **N-A** 存在的意义所要捕捉的那类证据完整性失败，而且会让整个 D4 论证都建立在一段被篡改的引文之上：

> `description: Migrate an existing Claude, Copilot, Codex, Cursor, Kiro, VS Code, or other client-specific agent plugin to the portable Agent Plugins v1 structure while preserving platform-specific hooks, agents, commands, LSP, UI, and marketplace behavior. Use when auditing, converting, or modernizing an agent plugin.`

以及它在 `:11` 的正文：

> 在不过早移除其当前客户端所需行为的前提下，把一个已有插件转换为 Agent Plugins v1 的可移植核心。

**每一个触发条件都预设了一个已有的、面向特定客户端的插件。**「Migrate an existing …」「Convert an existing …」「auditing, converting, or modernizing」。没有 `create`，没有 `scaffold`，没有 `new`。所以 D4 的前提——该 skill「已经覆盖了编写」——对于从零编写并不成立（`P-3`）。

**这是上下文，不是第三条理由：** museloop 仅把它作为测试夹具携带；它不在 `SHIPPED_SKILLS` 里，也不在任何 `PackageConfig` 里（`P-57`）。之所以把它归入理由一的上下文而非独立论据，是因为它**重述了 D4 的前提而不是驳倒它**。D4 从未声称 museloop 随包发布该 skill——`573/design.md:1172` 把外部的 `agent-plugins-example` 包列为文档化路径，而 D4 所说的「museloop 对其做自举验证」指的是那个一致性夹具。本节早前的一个版本被要求以「未随包发布」这一点开头；`review-1.md` 的 **N-2** 驳回了这种写法，评审的主管批注也记录了原因。

**残余限制，只说一次。** 其正文在 `:15` 把规范正文让位于规范（"Use the current Agent Plugins specification as the normative source"），而那段规范正文没有被读过（`research.md:300`）。因此规范本身是否定义了从零编写，仍然未知。**OQ-2** 承载这一点；它收窄了理由，但没有终结它。

### 理由二——museloop 随包发布的任何产物都没有机械地强制三项限制

这条理由不依赖理由一，且是有证据支撑的那一半。它**比早前版本所声称的更窄**，因为 `review-1.md` 的 **F-1** 表明早前的措辞可以用本文自己引用的那个夹具来反驳。

museloop 的包校验只检查 skill 的 `name` 与 `description` 非空，以及目录名等于 frontmatter 的 `name`（`P-4`）。它**不**检查 Agent Skills 的名称正则、1024 字符的 description 上限或 500 行的正文上限（`P-5`）。

**D4 所指的那个 skill 实际覆盖了什么——按对我方不利的方式陈述。** 它自带的 `references/validation-checklist.md` 以人工方式覆盖命名：`:13` 检查 `name` 是否「satisfies the v1 length and character rules」（用于清单），`:22` 检查「the frontmatter `name` matches the directory name and Agent Skills naming rules」（`P-58`）。它的 description 也声称了一个审计触发条件。所以「没有任何已有 skill 做审计」这句话会是假的。

**真正仍未被覆盖的部分，这才是理由所在：**

| 限制 | museloop 随包发布的任何产物会强制它吗？ | 在 D4 那个 skill 的检查清单里？ |
|---|---|---|
| Agent Skills **名称正则** | 否（`P-5`） | 有，但是作为人工勾选项（`P-58`） |
| description ≤ **1024** 字符 | 否（`P-5`） | **完全没有提到**（`P-58`） |
| 正文 ≤ **500** 行 | 否（`P-5`） | **完全没有提到**（`P-58`） |

该清单是**30 个人工勾选项**，是给人勾的散文，而不是一种被强制执行的检查（`P-58`）。而真实 skill 最可能超出的两条限制——那些以字符数和行数计量、而不是靠肉眼判断的限制——在清单里根本不出现。

所以理由是：**museloop 随包发布的任何产物，都没有机械地强制 1024 字符的 description 上限、500 行的正文上限或名称正则。** 这些限制只存在于 `validate_skills.py`（未受仓库跟踪，`P-7`、`P-11`）以及 harness-oss 校验器中，而后者无法指向一个 museloop 包（`P-8`）。

### 由此得出什么

**OQ-1 分成两半，把两半混为一谈正是提案开始显得像既成事实的方式。** **OQ-1a** 是*用户*的问题——现在就推进，还是等到维护者答复？——并且它**已决：推进。** **OQ-1b** 是*维护者*的问题——推翻、收窄，还是维持 D4？——并且它**未决**。它的三种结果都仍然可能发生，pull request 必须读起来像一份维护者可以否决的提案：

| OQ-1b 的结果 | 后果 |
|---|---|
| D4 被推翻 | 完整实现。 |
| D4 被**收窄**为仅限编写 | 实现 `Audit_Skill` 与 `Dogfood_Package`（`Blog_Post` 无论如何都已从本次 pull request 推迟）；依需求 14.2 放弃 `Creator_Skill`，该条点明了每一处随之变化的验收标准与计数。 |
| D4 维持不变 | **pull request 以未合并状态撤回**，记录为「因维护者决策而未合并」（需求 14.1）。工作存在过，但它不落地。 |

一份连自身被否决都无法想象的规范就是营销文案。需求 14 让这一份保持诚实。

<a id="provenance"></a>

## 出处与证据来源

每项事实主张一行。`research.md:N` 定位它在研究记录中的位置；右栏是一手证据。

**`research.md` 不在 pull request 中，这改变了这些引用的读法。** pull request 携带 `requirements.md`、`design.md` 以及代码；`tasks.md`、`research.md`、`blog-outline.md` 和各轮评审文件保持**未跟踪、未提交**。因此形如 `research.md:N` 的引用指向的是**评审者并不拥有的工作记录**，把它呈现为可以顺藤摸瓜的东西，正是 `P-9` 被修正的同一种「有引用之形、无引用之实」的缺陷。

因此规则如下：

- **当某一行引用了仓库内路径**——本目录树中的 `.py`、`.json`、`.md`、`.toml` 或 `.yml` 文件——**该路径就是引用本身。** 其旁的 `research.md:N` 是指向工作记录的交叉参照，对我们有用，评审者可以忽略。
- **当 `research.md` 或仓库之外的产物是*唯一*证据时**，该行属于工作记录主张，评审者无法从 pull request 核验。这些行是：**P-6、P-7、P-8、P-9、P-10、P-13、P-14、P-31、P-32、P-34、P-35、P-36、P-37、P-38、P-41、P-56、P-64**，**P-17 的后半段**（#1121 的红灯阶段输出，存在于一份规划产物中），以及 **P-54**。其中若干行（**P-32**、**P-35**、**P-37**、**P-38**）还额外依赖只存在于已安装 skills 仓库中、任何仓库之外的脚本。**早前的一个版本只列了十一行，漏了八行**；这份列表比看上去更长，因为本特性的许多测量都是在并不随包发布的产物上做的。
- **没有任何验收标准的*通过与否*取决于仅存在于工作记录的行。** 早前的措辞说「没有任何标准依赖」这样的行，而那是**假的**：需求 5 的理由引用了 P-38 的实测数字，需求 13 的范围排除项点名了一个不在仓库里的脚本。准确的表述更窄——一条标准可以*引用*这类行作为理由，但**没有任何标准的判定取决于它。** 凡曾出现在标准正文里的数字都已移入理由部分，而那两处点名了缺失脚本的排除项现已标为 `[review-checked]`。

**`research.md` 行号引用是如何核对的——之所以写明，是因为连续两轮都发现它们发生了漂移，这是模式而非偶然。** `research.md` 是另一个工作位的活文档，所以指向它的行号是本文任何一行中最脆弱的部分。第 4 轮依 `review-1.md` 的 **N-5** 修正了十六处一手引用；随后 `review-2.md` 的 **N-C** 又在同一批行中发现约十八处*次级*引用仍然是错的，包括一些不在第一批清单里的。本次修订全部修正，方法是打印被引用的那一行并阅读它，而不是信任先前的编号。

两项持久措施，因为再改一次数字也挡不住第三轮：

1. **主张文本才是真正的锚点。** 每一行都完整陈述其主张，所以读者即使发现行号过时，也能靠措辞找到主张。把行号当作便利手段，把引用的主张当作真正的引用。
2. **把文件长度记录为廉价的版本标记。** 这些引用是在 `research.md` 为 **318 行**（2026-10-29）时核对的。如果 `wc -l research.md` 不再输出 318，就假定行号可能已经移动，改用主张文本重新定位。事实是该文件在其所有者编辑期间确实被动过——它的长度没有变，所以引用依然成立，但那是运气而非设计的属性。

| # | 主张 | 标签 | 证据 |
|---|---|---|---|
| P-1 | #573 的 D4 把 museloop 的 agent-plugin 编写类 skill 记为超出范围，改为采用 `migrate-agent-plugin`。 | **已观测（OBSERVED）** | `573/design.md:151`，并在 `:862`、`:1172` 重复（`research.md:153`）。 |
| P-2 | `migrate-agent-plugin` 在本仓库中仅作为测试夹具存在。 | **已观测（OBSERVED）** | `test/agent_plugins/fixtures/canonical-example/skills/migrate-agent-plugin/SKILL.md`，其 `NOTICE` 标注上游为 `5f3f5084…`（`research.md:153`）。 |
| P-3 | 它的 description 与正文**没有从零开始的触发条件**：每一个触发条件都预设了一个已有插件。 | **已观测（直接）（OBSERVED direct）** | `…/migrate-agent-plugin/SKILL.md:3` 与 `:11`，上文已完整引用。依 **N-2** 从「已观测（窄口径）（OBSERVED narrow）」升级。 |
| P-4 | museloop 的 skill 检查只强制 `name`/`description` 非空以及目录 == frontmatter 的 `name`。无效的 skill 会被**跳过，而非致命**。 | **已观测（OBSERVED）** | `validation.py:580` → `utils/skills.py:66-69`，`models/skill.py:6-19`（`research.md:130-131`）。 |
| P-5 | museloop 的 skill 检查**不**强制名称正则、1024 字符的 description 上限或 500 行的正文上限。 | **已观测（OBSERVED）** | `models/skill.py:6-19` 只有那两个非空字段（`research.md:134`）。 |
| P-6 | `museloop plugin validate` **放行**一个 `description` 为 2000 字符的 skill 和一个正文 600 行的 skill：`"loadable": true`、`"findings": []`，退出码 0。名称正则与 64 字符的名称上限**未经测试**，仍依据 `models/skill.py:6-19` 推断。 | **两项长度限制为已观测（运行，`tasks.md` T3，2026-11-01）（OBSERVED run）；名称限制为推断（INFERRED）** | `t3-overlimit-experiment.md` 的 Verdict 一节与 "What this does and does not settle" 一节。此前依据 `research.md:134, 301` 为推断。 |
| P-7 | 这些限制只存在于 `validate_skills.py`（未受仓库跟踪）和 harness-oss 校验器中。 | **已观测（OBSERVED）** | `research.md:134`；清单见 `research.md:46-48`。 |
| P-8 | `harness-oss/tools/validate-plugin.py` 把自己的 `ROOT` 写死并忽略 argv，因此无法校验一个 museloop 包。 | **已观测（OBSERVED）** | `validate-plugin.py:25`；`grep -n "sys.argv\|argparse"` 退出码 1（`research.md:172-174`）。 |
| P-9 | #1121 的审计简报声称该校验器曾在 museloop 的包上运行过；该主张没有支撑。 | **已观测（OBSERVED）** | 分成两半，证据分量不同。**可核验的那半：** `validate-plugin.py:25`，其中 `ROOT = Path(__file__).resolve().parent.parent`，而 `grep -n "sys.argv\|argparse"` 退出码 1——所以该脚本无法校验一个指向给它的包（`research.md:295-296`）。这就是 `P-8`，它单独成立。**被转述的那半：** #1121 的审计简报确实断言过这样一次运行。**依署名指令隐去文件名**，该指令禁止披露外部评审者；该简报位于 `.agents/plans/pr1121/`，且**用户可以取用**，由用户确认该断言。**理由已修正：** 本行早前的一个版本论证说，省略文件名没有代价，因为「无论哪种情况读者都打不开」。这是错的——`research.md:254-291` 通篇引用那个目录，所以该产物*确实*可由用户触达。诚实的表述是：出于合规隐去文件名，同时给出路径，使该主张仍可被确认，而不是说这条引用毫无价值。 |
| P-10 | harness-oss 的 schema 字节与 museloop 内置副本逐字节相同，但它对这些字节不做任何 JSON Schema 校验——它手写了一份允许清单并比较属性集合。 | **已观测（OBSERVED）** | `cmp` 退出码 0；`validate-plugin.py:31-35,112-120`（`research.md:175-177`）。 |
| P-11 | `museloop-skill-creator` 和 `museloop-skill-audit` 在任何可达 ref 上都未被仓库跟踪。 | **已观测（OBSERVED）** | `git log --all --oneline -- '*museloop-skill-*'` 无输出，退出码 0；`find … -maxdepth 5` 无输出，退出码 0（`research.md:102, 106-107, 111`）。我自己执行的 `find . -type d -name 'museloop-skill-*'` 退出码 0，零结果。 |
| P-12 | `upstream/main` 上已有一个测试，防范路由到并不存在的 `museloop-skill-creator`。 | **已观测（OBSERVED）** | `test/test_museloop_contributing_skill_accuracy.py:534-559`，docstring 在 `:537`（`research.md:103-105`）。 |
| P-13 | 两个源 skill 的正文都调用 `python skills/museloop-skill-creator/scripts/…`，该路径在本仓库中不存在。 | **已观测（OBSERVED）** | creator `:40,128,175,183`；audit `:54,57,130,173`（`research.md:76`）。 |
| P-14 | 两个源 skill 的来源不明；共同的 mtime 是唯一的线索。 | **未验证（UNVERIFIED）** | `research.md:106, 299`。 |
| P-15 | `agent-plugin/` 恰好存放两个包，均由 `scripts/build_agent_plugin.py` 生成。**`museloop-contributor` 现在携带三个 skill**——`museloop-provider`、`museloop-plugin` 和 `museloop-contributing`——关键字增加了 "contributing" 与 "ci"。 | **已观测（在 `00611d11` 读取）（OBSERVED）** | `build_agent_plugin.py:188` 处 `PACKAGES = [OPERATOR, CONTRIBUTOR]`；`CONTRIBUTOR` 块读自 `:162-186`，其中 `museloop-contributing` 在 `:179` 带有注释 "Added once PR #448 merged (#1120)"。**#1121 改变的是这个块的内容，而不只是它的位置**，因此早前版本对 `museloop-contributor` 的「两个 skill」描述已经过时。`docs/agent-plugins.md:493` 列出了这三个。 |
| P-16 | 这些包**提交了逐字节相同的 skill 副本**，包括 `references/`——`agent-plugin/` 下有 **26** 个受跟踪文件，其中 **14** 个在 `skills/` 路径下，分布在 **7** 个 `SKILL.md` 文件中（`museloop` 中 4 个，**`museloop-contributor` 中 3 个**）。 | **已观测（运行，在 `00611d11` 重新测量）（OBSERVED）** | `git ls-files agent-plugin/ \| wc -l` → `26`；`… \| grep -c 'skills/'` → `14`；`… \| grep 'SKILL.md'` 列出七个。**之所以重新测量，是因为 #1121 向 contributor 包增加了 `museloop-contributing`**；早前版本在 `556726a4` 上记录的是 23 和 11，那些数字是过时，而非当时有错。与 `research.md:140-144` 相互印证。**修正了我早前「那里没有提交任何 skill 文件」的说法，那是 `-maxdepth 3` 造成的假象。** |
| P-17 | 漂移守卫把提交的字节与一次全新构建对比，在 skill 副本陈旧时失败。 | **已观测（OBSERVED）** | `build_agent_plugin.py:731-866`、`:765-769`；#1121 的红灯阶段记录了 `CONTENT DIFFERS … skills/museloop-contributing/SKILL.md`、`exit=2`（`research.md:280`）。 |
| P-18 | 一个 skill 必须先存在于仓库的 `skills/` 下，包才能携带它，否则构建抛出 `BuildError`。 | **已观测（OBSERVED）** | `build_agent_plugin.py:666-674`（`research.md:144`）。 |
| P-19 | 新 skill 若未加入 `SHIPPED_SKILLS` 就不会进入 wheel；当前的 14 个目录均已列出。 | **已观测（OBSERVED）** | `scripts/sync_skills.py:44-59`（`research.md:109-111`）。 |
| P-20 | 对 `SHIPPED_SKILLS` 条目的**重命名**还需要在 `cli/commands/init.py` 中加 `SKILL_RENAMES`；单纯新增则不需要。 | **已观测（OBSERVED）** | `scripts/sync_skills.py:36-43`（`research.md:111`）。 |
| P-21 | **#1121 已合并**，提交为 `00611d119ce6e8c8a940929f4f59c58e34a8ea2e`，它在 2026-10-30 时既是本 worktree 的 `HEAD` 也是 `upstream/main`；此后基线已快进到 `27311798`（`P-66`）。它的后续工作在 **#1168** 中追踪。 | **已观测（运行）（OBSERVED）** | `git log --oneline -1` → `00611d11 docs(skills): encode the #1119 lessons in contributor skills and the museloop-contributor plugin (#1121)`；`git rev-parse HEAD` = `git rev-parse upstream/main` = `00611d11…`。**取代了早前的一行**，那一行把 #1121 记为在 head `a64bbc76` 上仍未合并，并把其对 `CONTRIBUTOR` 块的改动当作 OQ-7 某个选项的冲突代价。**冲突由合并化解，而不是通过抹去决策历史来化解**——OQ-7 是基于叙述理由决定的，而被消解的代价记录于此，以便该决策的推理仍然可读。 |
| P-22 | `CODEBASE.md:53` 按名字列出了这两个包，因此增加第三个包就要求修改该处。 | **已观测（直接）（OBSERVED direct）** | 我自己的 `grep -n` 退出码 0：该行内容为 `` `agent-plugin/` | museloop's own Agent Plugins 1.0.0 packages (`museloop`, `museloop-contributor`), generated and checked by `make check-agent-plugin` ``。 |
| P-23 | 必需的清单键只有 `$schema` 和 `name`，且 schema 是封闭的（`additionalProperties: false`）。**museloop 并非把所有未知键都视为 FATAL：**未知的**顶层**键是 **WARNING**，`manifest.unknown_field`（§5.2）；该键被忽略，包仍可加载，退出码 0。嵌套在对象中的未知键，例如 `author.twitter`，是 **FATAL**，`manifest.invalid`，退出码 1。**2026-11-01 已修正（`P-72`）。**早前版本称「未知键即 FATAL」，而本行所引的夹具与此矛盾。 | **已观测（运行与阅读）（OBSERVED）** | `plugin.schema.json:63`、`:64`；夹具 `test/agent_plugins/fixtures/corpus/manifest-unknown-field/`，其预期见 `test/agent_plugins/fixtures/corpus/cases.json:61-69`：「unknown top-level manifest field → non-fatal, reported, ignored」；`src/museloop/agent_plugins/validation.py` 中的 `_apply_manifest_tolerances`（`:462` 起，在 `:288` 被调用）。`research.md:128` 重复了早前的错误。 |
| P-24 | `name` 必须匹配 `^(?!.*(?:--\|\.\.))[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$`，长度 1–64 字符。 | **已观测（OBSERVED）** | `plugin.schema.json:12-18`（`research.md:126`）。 |
| P-25 | README、CHANGELOG 和 LICENSE **不是**任一内置 schema 的必需项；museloop 的构建器仍会生成它们。 | **已观测（OBSERVED）** | `build_agent_plugin.py:92, 239, 593, 623`（`research.md:132`）。 |
| P-26 | 内置 schema 是 museloop 唯一的校验对象；禁止在加载时去拉取。 | **已观测（OBSERVED）** | `PIN.json:6,7,13,18`，上游 `b78a4f16…`（`research.md:115-117`）。 |
| P-27 | `/plugins*` 入口面与 `museloop plugin` CLI 默认关闭，位于 `MUSELOOP_AGENT_PLUGINS_ENABLED` 之后。该值会被**去除空白并转为小写**，因此 `TRUE` 和 ` yes ` 都能生效。 | **已观测（直接）（OBSERVED direct）** | `agent_plugins/gate.py:33` `_TRUTHY = ("1","true","yes")` 与 `:42` `os.environ.get(ENV_VAR,"").strip().lower() in _TRUTHY`；`cli/commands/agent_plugin.py:142,154-158`；`api/main.py:3548,3617,3666,3711,3742`（`research.md:163-167`）。归一化处理依 **N-4** 加入。 |
| P-28 | 门禁关闭时，`museloop plugin validate ./agent-plugin/museloop` 以 **1** 退出并给出拒绝说明，且**不输出 JSON**。 | **已观测（阅读：`cli/commands/agent_plugin.py:154-158`）（OBSERVED）** | 门禁关闭时的**退出码 1** 是运行过的（`research.md:168, 192`），在文本模式下。**不输出 JSON** 那一半没有运行：它是读出来的，因为组回调在执行任何子命令之前抛出 `ClickException`，所以 stdout 为空。依 `review-2.md` 的 **N-B** 重新标注，它记录了评审者自己第 3 轮的措辞导致了早前那条 `OBSERVED (run)` 标签。 |
| P-29 | 门禁打开时，同一命令以 **0** 退出；一个 FATAL 夹具以 **1** 退出。在 `--json` 下，stdout 可解析且带有 `loadable` 键。 | **已观测（阅读：`cli/commands/agent_plugin.py:259-270`）（OBSERVED）** | 干净包的运行已被观测，退出码 0 / 退出码 1（`research.md:189-191`）——但 `--json` 的运行是在**干净**包上做的，所以「FATAL 发现仍会输出可解析的 JSON」是读出来的，不是运行出来的：`validate --json` 先在 `:258-259` 打印报告，然后才在 `:269-270` 抛出 `SystemExit(1)`。`tasks.md` T3 现在用 `--json` 运行 FATAL 夹具以补上这一点。依 **N-B** 重新标注。 |
| P-30a | `build_agent_plugin.py --check` 目前以 **0** 退出。 | **已观测（运行）（OBSERVED）** | `Makefile:46-47`，CI `ci.yml:100-101`（`research.md:187`）。 |
| P-30b | 同级开关 `--skip-publish-check`、`--require-bounded-client`、`--require-current-pin` **确实存在**；但都未运行过。 | **已观测（阅读，未运行）（OBSERVED read）** | `build_agent_plugin.py:988, 997, 1007`。依 **N-6** 从一行标注错误的 `OBSERVED (run)` 中拆分出来；`research.md` 没有提到这些开关。 |
| P-31 | `sync_skills.py --check` 以 0 退出并输出 "OK: 14 shipped skills are in sync."。 | **已观测（运行）（OBSERVED）** | `research.md:193`。 |
| P-32 | `validate_skills.py skills/` 以 0 退出，"14 passed, 0 failed"；打包副本 "6 passed"；三个源 skill "3 passed"。 | **已观测（运行）（OBSERVED）** | `research.md:194-196`。 |
| P-33 | `validate_markdown_links.py` 以 0 退出，且 `docs/issues/` **没有**被排除在外。 | **已观测（运行）（OBSERVED）** | `research.md:199`；排除清单读自 `src/museloop/utils/markdown_links.py:19-33`——`docs/issues` 不在其中，`docusaurus/blog` 在其中。 |
| P-34 | 定向 pytest 以 0 退出，"169 passed in 147.36s"。 | **已观测（运行）（OBSERVED）** | `research.md:200`。 |
| P-35 | `run_trigger_evals.py --all skills/` **崩溃**，退出码 1，在 `agui-author` 的列表形态 evals 上于 `:186` 抛出 `AttributeError`。 | **已观测（运行）（OBSERVED）** | `research.md:198`；两种形态见 `research.md:91-99`。 |
| P-36 | 触发 evals 是关键词启发式（0.35 重叠 + 0.25 Jaccard + 0.20 正文 + 0.20 bigram，阈值 0.192/top-2 或 0.36），**不是**真实激活，而且负向边界在打分前会被剥除。 | **已观测（OBSERVED）** | `run_trigger_evals.py:232, 295-307, 152`（`research.md:87`）；未找到 provider 层的激活测试（`research.md:302`）。 |
| P-37 | `run_trigger_evals.py` 声明了 `httpx>=0.27` 但只导入标准库。 | **已观测（OBSERVED）** | `:3`、`:29-30`（`research.md:87`）。 |
| P-38 | 已安装的 `museloop-skill-creator` 自己的触发 evals **失败**，7/10，退出码 1，伴有误触发，包括 "write a Discord plugin…"。测量是在 `$S` 中做的，不是在 `skills/` 中。 | **已观测（运行）（OBSERVED）** | `research.md:197`。 |
| P-39 | `museloop-plugin` 的 description 与 agent-plugin 编写类措辞重叠。**bigram** "agent plugin" 不存在，但词元 "agent" 和 "plugin" 都出现了（经由 "museloop"）。 | **已观测（OBSERVED）** | `skills/museloop-plugin/SKILL.md:3`（443 字符）与 `$S/museloop-plugin/SKILL.md:3`（535 字符）（`research.md:34-40`）。词元限定依 **N-10** 加入。 |
| P-40 | #573 的 **M4** 已记录 `museloop-plugin` 的 description「will now compete for activation against agent-plugin requests」，并提议将其重命名为 `museloop-event-plugin`。M4 仍未决。 | **已观测（OBSERVED）** | `573/design.md:144-149`（`research.md:41`）。 |
| P-41 | 两个源 skill 的 description 都把 "plugins" 排除为负向边界，因此演进它们就意味着反转这一边界。 | **已观测（OBSERVED）** | `research.md:70-71`；description 见 `research.md:60-66`。 |
| P-42 | `docusaurus.config.ts:64-66` 设置了 `onInlineAuthors: 'throw'`、`onInlineTags: 'throw'` **以及** `onUntruncatedBlogPosts: 'throw'`，因此截断标记是必需的。 | **已观测（OBSERVED）** | `research.md:205`。 |
| P-43 | 在用的截断标记是 **MDX** 形式 `{/* truncate */}`。 | **已观测（直接）（OBSERVED direct）** | 六篇博客全部如此：`2026-08-26…:18`、`2026-09-07…:10`、`2026-09-16…:10`、`2026-10-08…:29`、`2026-10-11…:27`、`2026-10-12…:21`（`grep`，退出码 0）。`research.md:205` 说 `<!-- truncate -->`；那是不对的——**OQ-11**，仅供参考。 |
| P-44 | `authors.yml` 没有 `plauzy` 键。已有条目干脆不写 `title`，而不是留空。 | **已观测（直接）（OBSERVED direct）** | `docusaurus/blog/authors.yml:44-99`；`haofeif`…`yinsong1986` 等条目都没有 `title` 键。依 **N-15** 细化。 |
| P-45 | `tags.yml` 的键为 `tutorial, deep-dive, orchestration-patterns, providers, mcp, case-study, community, physical-ai`。 | **已观测（直接）（OBSERVED direct）** | `tags.yml:8-43`。 |
| P-46 | 博客采用目录形式 `docusaurus/blog/YYYY-MM-DD-slug/index.md`。六篇中有**五篇**的 front matter 为 `title, authors, tags, description`；`2026-08-26-welcome-to-the-museloop-blog/index.md:2` 还额外带有 `slug:`。 | **已观测（直接）（OBSERVED direct）** | 我逐篇读取了全部六篇的 front matter。**依 N-7 修正**——早前那一行称六篇「恰好」四个键，与我自己第 1 轮的数据相矛盾。 |
| P-47 | Docusaurus 构建**没有**被研究环节运行过。 | **未验证（UNVERIFIED）** | `research.md:205, 303`。 |
| P-48 | `docusaurus/blog` 被排除在仓库链接校验器之外，改由构建时的 `onBrokenLinks: 'throw'` 覆盖。 | **已观测（直接）（OBSERVED direct）** | `markdown_links.py:25-28`；`docusaurus.config.ts:20`。 |
| P-49 | `pyproject.toml` 对新 skill **不是**义务：`artifacts` 有四条 glob，没有一条匹配 `skills/`，且镜像受 git 跟踪。 | **已观测（直接）（OBSERVED direct）** | `pyproject.toml:351-375`；`git check-ignore` 退出码 1；原则陈述于 `test/test_hatch_artifacts_guard.py:33-37`。 |
| P-50 | 向 `artifacts` 添加 `skills/**` 条目会**导致 CI 失败**。 | **已观测（直接）（OBSERVED direct）** | `test_artifacts_entries_are_all_guarded`，`test/test_hatch_artifacts_guard.py:123-128`。 |
| P-51 | M1 的状态在文件之间不一致。 | **已观测（OBSERVED）** | `research.md:154`。 |
| P-52 | **已不再成立：#1121 修好了。** `build_agent_plugin.py:38-40` 现在读作 "`museloop-contributing` ships in the contributor package. It was held back while PR #448 was a draft; **#448 merged, and adding it was the one allowlist line this design promised (#1120)**"，而 `:179` 读作 "Added once PR #448 merged (#1120)."。 | **已观测（运行）（OBSERVED）** | 在 `00611d11` 上执行 `grep -n '#448' scripts/build_agent_plugin.py`。**早前一行把这些注释记为陈旧，并有两项需求把修正它们列为超出范围；两者如今都已无实际意义**，并如此写明。之所以记录而非删除，是因为读过早前版本的评审者否则会去找一个已不存在的缺陷。 |
| P-53 | 两个已提交的包都固定在 `2.5.3`，而 `pyproject.toml` 是 `2.5.4`；这个滞后是刻意的。 | **已观测（OBSERVED）** | `docs/agent-plugins.md:11-23`；`--check` 输出（`research.md:142`）。 |
| P-54 | 一个真实的非 museloop Agent Plugin（`revive-oss-pr`）是通过 museloop 自己的投影，以符号链接形式装入 skills 仓库的。 | **已观测（OBSERVED）** | `ls -la $S`（`research.md:179`）。 |
| P-55 | 目前使用两种 `evals.json` 形态：对象形态和列表形态。 | **已观测（OBSERVED）** | `research.md:92-95`。 |
| P-56 | 源 audit skill 的 evals 引用了三个并不存在的产物。 | **已观测（OBSERVED）** | `evals.json:18, 42, 33`（`research.md:98-99`）。 |
| **P-57** | `migrate-agent-plugin` 在 `573/design.md` 和 `test/agent_plugins/` 之外**无处出现**。不在 `scripts/`、`skills/`、`src/`、`agent-plugin/`、`docs/agent-plugins.md`、`cli/commands/init.py`，也不在已安装仓库中。 | **已观测（运行）（OBSERVED）** | 四条命令，全部由我执行。**（1）** 对 `*.py,*.md,*.json,*.yml,*.ts` 执行 `grep -rn`，**排除** `.git/`、`node_modules/`、`test/` 和本规范目录 → 3 处命中，全在 `573/design.md:151,862,1172`。**（2）** 执行 `grep -rl`，**包含** `test/` → 命中仅限于该夹具加上 `test/agent_plugins/{test_cli,test_conformance_corpus,test_installer,test_validation}.py`，都是夹具消费方，**没有一处**是 `SHIPPED_SKILLS`、打包、wheel 一致性或允许清单测试。**（3）** `find . -type d -name migrate-agent-plugin -not -path './test/*'` → 无输出，退出码 0。**（4）** `find "$MUSELOOP_HOME" -maxdepth 4 -name '*migrate-agent-plugin*'`，其中 `$MUSELOOP_HOME` 是 museloop 的状态目录 `~/.aws/museloop`（用 `find`，绝不用 `grep -r`，因为那棵树里有名为管道的东西，`grep -r` 会卡住）→ 无输出，退出码 0。**分类规则，在运行之前就定好：**消费 canonical-example 夹具的测试不算证伪；命中 `SHIPPED_SKILLS`、打包、wheel 一致性或允许清单的预期才算证伪，那样的命中会撤回该主张而非限定它。没有找到第二类命中。主管此前对 `scripts/`、`skills/` 和 `docs/agent-plugins.md` 做过一次更窄的检查（终端 `9feec10a`），结论一致。 |
| **P-58** | D4 所指那个 skill 的 `references/validation-checklist.md` 以**人工方式**覆盖命名，且**既未**提及 1024 字符限制，**也未**提及 500 行限制。 | **已观测（运行）（OBSERVED）** | `:13` "`name` satisfies the v1 length and character rules"（manifest 一节）；`:22` "the frontmatter `name` matches the directory name and Agent Skills naming rules"；`:23` 的 description 说明检查什么、何时检查。**两次 grep，均在 2026-10-29 重跑**，因为 `review-2.md` 的 **N-A** 抓到一次报错命令。`grep -n '1024\|500\|regex'` → **0 处匹配，退出码 1**：文件中任何地方都没有出现数字上限，也没有出现 "regex"。`grep -n '1024\|500\|regex\|charac\|length'` → **1 处匹配，`:13`，退出码 0**：该清单以散文方式谈论「length and character rules」，却从未给出数字。`grep -c '^- \[ \]'` → **30** 个人工勾选项。**本行早前的一个版本把窄模式的输出当成了宽模式的输出**——输出是真实的，但属于一条我没有记下来的命令。由 `review-1.md` 的 **F-1** 发现；命令均为我自己的。 |
| **P-59** | museloop 的安装器会**投影**这个夹具的 skill 进仓库与 skill 目录，因此沿 D4 文档化路径走的用户可以通过 `museloop plugin add` 得到它。「不存在激活竞争」只在**默认**安装下成立。 | **已观测（OBSERVED）** | `test_installer.py:82-83`、`test_conformance_corpus.py:144`（`review-1.md` 的 **N-1**）。 |
| **P-60** | #573 需求 23.5 要求安装器把 canonical example 的 skill 交付给**至少一个 provider**；23.4 要求把该夹具作为已知良好的正例。 | **已观测（直接）（OBSERVED direct）** | `573/requirements.md:416`（23.4）与 `:417`（23.5），由 `grep -n 'canonical example Agent Plugin'` 定位，退出码 0。这是一个测试期的**交付**面，不涉及获取，因此早前一份从发布面推导出的清单漏掉了它。**引用历史，予以记录是因为本行的目的正是「被引用的行可以被信任」：**早前一个版本说 `:418-419`。该编号是主管（终端 `9feec10a`）作为独立核验结果转达给我的；它是从一个 14 行的 `sed` 窗口里读出来的，而不是 grep 出来的，因此是错的。所引的*文本*则一直是对的。`review-2.md` 的 **N-C** 抓到了它，主管的核验一节记录了来源。 |
| **P-61** | canonical example 携带其 skill **以及一个 `references/` 目录**：`client-extensions.md`、`migration-guide.md`、`validation-checklist.md`。 | **已观测（运行）（OBSERVED）** | `git ls-files test/agent_plugins/fixtures/canonical-example/skills/migrate-agent-plugin/` → 4 个文件，退出码 0。首次由主管观测到（终端 `9feec10a`），由我重跑。这是 **OQ-13** 的证据。 |
| **P-62** | `gh-pages.yml` 对 `docusaurus/**` 在 **`pull_request`** 上构建文档站点，因此门禁 9 即使从未在本地运行，也在合并前由 CI 强制。 | **已观测（直接）（OBSERVED direct）** | `gh-pages.yml:30` `pull_request:`，paths 在 `:31-38`，`npm run build` 在 `:69`。 |
| **P-63** | 真实流水线的安装冒烟测试是 `test/agent_plugins/test_packages.py:309` 处的 `TestPackagesInstallThroughTheRealPipeline`，**在 `27311798` 上**；在 `fa2240ef` 上它位于 `:345`（`P-77`）。本行其余行号同样以 `27311798` 为准。它在 `:312` 处**只**对 `OPERATOR_DIR` 与 `CONTRIBUTOR_DIR` 参数化，`test_both_packages_install_side_by_side` 在 `:336` 断言已安装集合等于 `{"museloop", "museloop-contributor"}`。 | **已观测（直接）（OBSERVED direct）** | 读自 `:305-345`。因此第三个包永远不会被该测试套件安装（**N-13**）。 |
| **P-65** | `GENERATIVE_UI` 不是 AG-UI 1.0 的事件类型。 | **未验证——建议，非一手来源（UNVERIFIED — advice）** | 经主管从一次 devops 评审转述而来。**未引用 AG-UI 规范**，本特性没有读过该规范。需求 16.2 的禁止条款不依赖它。记录在此，是为了让该主张在被引用之前不会被提升为事实。 |
| **P-64** | 本机群在 **`workflow_outcomes`** 表中记录结果。开工之初该表**全表 0 行**，如今为工作流 `agent-plugin-lifecycle-spec` 持有四行：`9124f65c`、`821e3521`、`c79a4f5a`、`fa67120e`。 | **已观测（主管，终端 `9feec10a`）（OBSERVED）** | 主管自己的 `report_outcome` 调用，2026-10-29。我重读了该表，确认有四行具有该 `workflow_name`；**这些行属于主管**，不属于我，且表名是 `workflow_outcomes`，不是 `outcomes`。 |
| **P-66** | **基线于 2026-11-01 快进到 `2731179845f9bd332a22e72fa44cc55345561c99`。** 两个新提交是 `5892e8e3`（#1170，Kiro 身份头）与 `27311798`（#1176，一次 `joserfc` 升级）。**两者都没有触及本规范引用的任何路径**，因此没有引用发生位移。两个提交都不是 plauzy 的，所以需求 12.13 的数字在新基线上仍是 **19 中的 16**。 | **已观测（运行）（OBSERVED）** | `git merge --ff-only upstream/main`，退出码 0。`git diff --name-only 00611d11 27311798 -- scripts Makefile .github agent-plugin skills test/agent_plugins docs/agent-plugins.md CODEBASE.md pyproject.toml` 无输出，退出码 0。该提交区间改动的每个路径都在四份规范文件中 grep 过：命中的只有某个**包自身**生成的 `CHANGELOG.md` 以及受跟踪的 `uv.lock`，均无行号。`git log 27311798 --format='%an%x09%(trailers:key=Co-authored-by,valueonly)'` → 19 行 plauzy，其中 16 行带 Kiro trailer。 |
| **P-67** | **`agent-plugins-dogfood` CI 作业覆盖 `agent-plugin/museloop`，不覆盖其他包。** 该作业（`ci.yml:509-561`）运行 `npm run record`（`ci.yml:551`），即 `node record-dogfood-demo.mjs`（`tools/package.json:8`），后者驱动 `run.sh`。在此基线上，`run.sh` 只校验、添加和移除 `agent-plugin/museloop`（`:93-94`、`:114-115`、`:272-273`）。因此第三个包**由 `make check-agent-plugin` 在 CI 中把关**，但**没有在 CI 中做自举验证**。 | **已观测（直接，限定于该 sha）（OBSERVED direct）** | `grep -nE 'agent-plugin/\|museloop-contributor' examples/agent-plugins/agent-plugins-dogfood/run.sh` 只列出 `agent-plugin/museloop` 相关行。**未阅读：** `record-dogfood-demo.mjs`，它可能自带断言。这是对该 sha 下这个文件的断言，而不是对它历史的断言。 |
| **P-68** | **一旦第三个配置进入 `PACKAGES` 而其目录尚不存在，`committed_package_version()` 就会返回 `None`。** 它从 `PACKAGES` 中的**每一个**条目读取 `plugin.json`，在清单缺失或不可读、或各方不一致时返回 `None`（`build_agent_plugin.py:319-348`，缺文件在 `:338-341`，不一致在 `:346-347`）。调用方随后回退到 `pyproject.toml` 的版本，于是**每一个**包都报 `CONTENT DIFFERS`（`:329-333`、`:758`）。 | **已观测（运行）（OBSERVED）** | 仅在内存中，未写入任何文件：`committed_package_version()` → `'2.5.3'`；在向 `PACKAGES` 追加第三个 `PackageConfig` 而磁盘上无对应目录后 → `None`；`package_version()` → `2.5.4`。此后 `git status --short` 无变化。 |
| **P-69** | **`test/agent_plugins/test_packages.py` 在十处点名恰好两个包，而在第三个包存在时这十处依然全部通过，只是并未覆盖它。** 对 `[OPERATOR_DIR, CONTRIBUTOR_DIR]` 参数化的有：`:42`、`:50`、`:54`、`:67`、`:83`、`:312`。对 `(config, package_dir)` 组合参数化的有：`:216-219`。未参数化的双包断言有：`:223-225`（两个允许清单两两不相交，逐对比较）、`:227-234`（`--check` 点名 `museloop:` 与 `museloop-contributor:`），以及 `:326-340`（`test_both_packages_install_side_by_side`，其 `:328` 的循环遍历两个目录，`:336` 断言已安装集合等于 `{"museloop", "museloop-contributor"}`）。 | **已观测（直接）（OBSERVED direct）** | `grep -nE 'parametrize\|OPERATOR_DIR, CONTRIBUTOR_DIR\|museloop-contributor' test/agent_plugins/test_packages.py`，并逐处阅读。**修正了**早前「六处参数化位置」的说法，它漏掉了 `:216-219` 的 `(config, package_dir)` 位置，也漏掉了检查点清单中的 `:312`。**另有两处位于本文件之外**，由第 6 轮评审发现（**N-9**），并在 `27311798` 上阅读：`test/test_agent_plugin_pin_boundedness.py:484-493`（`test_packages_disagreeing_is_unknowable` 只写入 `museloop` 与 `museloop-contributor`，因此有了第三个配置时它通过是因为缺了一个清单，而不是因为两个清单不一致），以及 `test/test_agent_plugins_docs.py:139-164`（`test_package_skill_lists_match_the_build_configuration` 遍历 `PACKAGES`，所以它从 T5 起变红，直到 T7 记录该包为止）。 |
| **P-70** | **三个发布路径问题都有答案，且都不需要动作。**（1）`publish-to-pypi.yml` 的 `regenerate-agent-plugin` 作业（`:503`）运行构建器，而构建器遍历 `PACKAGES`，因此第三个包会被重新生成，无需改动工作流。（2）`--require-bounded-client`（`:532`）是全局决定的：`ships_mcp = any(config.ships_mcp for config in PACKAGES)`（`build_agent_plugin.py:875`，在 `:876` 和 `:891` 使用），所以一个没有 `mcp.json` 的包既不会触发它，也不会绕过它。（3）`--require-current-pin`（`publish-to-pypi.yml:572`；开关在 `build_agent_plugin.py:1007-1015`）对**从未**以 `2.5.3` 发布过的包**不**构成缺陷：清单里的 `version` 含义是「该包固定到哪个 museloop 发布版」，生成的 CHANGELOG 也这么写（"This package is pinned to museloop v2.5.3"，`agent-plugin/museloop-contributor/CHANGELOG.md:12`），而发布作业一次就重新固定所有包。 | **已观测（直接）（OBSERVED direct）** | 在此基线上阅读；`scripts/` 与 `.github/` 自 `00611d11` 起未变（`P-66`）。已发布的 2.5.4 sdist 是否能通过 `verify_bounded_client` **未知**，需要一次无人授权的联网运行。 |
| **P-71** | **在本机做出的签名提交，其 `%G?` 为 `G`。** 用户的 git 配置使用 SSH 签名（`gpg.format=ssh`、`user.signingkey=~/.ssh/id_ed25519.pub`、`commit.gpgsign=true`），并对照 allowed-signers 文件校验（`gpg.ssh.allowedSignersFile`）。上游同一作者的提交报 `E`，因为它们是本机无法校验的 squash 合并。 | **已观测（运行，2026-11-01）（OBSERVED）** | 在本 worktree 的一次一次性 `git clone --shared` 中，从不在 worktree 本身操作：`git commit -S` 带两个 trailer，退出码 0；`git log -1 --format='%G? %GS %an %ae'` → `G 4451274+plauzy@users.noreply.github.com plauzy 4451274+plauzy@users.noreply.github.com`；`git verify-commit HEAD` → `Good "git" signature for 4451274+plauzy@users.noreply.github.com with ED25519 key SHA256:<redacted>`，退出码 0。该克隆事后已删除。`git log 27311798 --author=plauzy --format=%G?` → 所读的每个上游提交都是 `E`。 |
| **P-72** | **更正：在 museloop 中，未知的清单键并非总是 FATAL。** 未知顶层键会给出 WARNING `manifest.unknown_field`（§5.2），并在 schema 校验前被剥除，因此包仍可加载，命令以 0 退出。嵌套在对象中的未知键会触达封闭的子 schema，给出 FATAL `manifest.invalid`，退出码 1。由 T1 实施者发现，随后由作者工作位重新核验。**需求 1.4、`P-23`、T1 的描述与 T5 的缺陷 7 此前说法相反，现已更正；`research.md:128` 仍这么写且未被修改（需求 13.7）。** | **已观测（运行与阅读，2026-11-01）（OBSERVED）** | 阅读：`_apply_manifest_tolerances`，`src/museloop/agent_plugins/validation.py:462` 起，其 docstring 写明 "an unrecognized top-level field (§5.2) — reported, ignored, plugin still loads"，在 `:288` 处于 `_schema_findings` 之前被调用；`test/agent_plugins/fixtures/corpus/cases.json:61-69`。运行：`MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate ./test/agent_plugins/fixtures/corpus/manifest-unknown-field --json` → `"loadable": true`，一条 finding `warning` `manifest.unknown_field` "Unrecognized top-level manifest field 'hooks' was ignored; the plugin still loaded"，退出码 **0**。一个清单含 `"author": {"name": "x", "twitter": "@x"}` 的临时包 → `"loadable": false`，`fatal` `manifest.invalid` "author: Additional properties are not allowed ('twitter' was unexpected)"，退出码 **1**。 |
| **P-73** | **全新的 `MUSELOOP_HOME_DIR` 不会在 `museloop plugin validate` 之后保持为空。** 会出现三个空目录：`fifos/`、`logs/` 和 `logs/terminal/`，且其中没有文件。成因**推断为** museloop 的启动期目录创建，但**未被追踪**。 | **效果为已观测（运行）（OBSERVED）；成因为推断（INFERRED）** | `t3-overlimit-experiment.md` 第 9 节；在 `P-72` 运行期间由作者工作位复现，其全新的 `MUSELOOP_HOME_DIR` 中有 `./fifos ./logs ./logs/terminal`。 |
| **P-74** | **`Audit_Skill` 在 `skills/museloop-agent-plugin-audit/schemas/1.0.0/` 捆绑了与内置副本逐字节相同的 schema**（`plugin.schema.json`、`mcp.schema.json`）。若某个捆绑文件的哈希与其内嵌的 pin 不符，或它在自己之上找到的 museloop `PIN.json` 记录了不同哈希，其校验器**拒绝运行，退出码 2。** **后果：** T4 的 wheel 镜像与 T5 的包各自又携带了一份这些字节，因为两者都整体复制 skill 目录。 | **已观测（阅读与比较）（OBSERVED）** | 两个捆绑文件与 `src/museloop/schemas/agent_plugins/1.0.0/` 做 `cmp` → 相同。`skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py`：内嵌 pin 在 `:54-61`，`PIN.json` 搜索路径在 `:63-65` 与 `_find_museloop_pin` 在 `:113-121`，`load_schemas` 中的拒绝在 `:124-150`，`AuditError` → `main` 中 `return 2` 在 `:420-426`。`scripts/sync_skills.py` 的 `sync()` 与 `build_package` 的 `copytree` 都会复制 skill 目录中的每个文件。 |
| **P-75** | **`museloop plugin validate` 的两种坏路径情形都会输出可解析的 JSON**，因此两者都不是需求 4.8 所说的那个未经核验的「第三种退出码为 1 的情形」。不存在的路径与普通文件都会给出 `"loadable": false` 与 `plugin.root_invalid`，退出码 1。其他抛出的路径未经核验。 | **已观测（运行，2026-11-01）（OBSERVED）** | 由 T2 实施者报告，作者工作位重跑：`MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate /nonexistent/museloop-apl-x --json` → 退出码 1，可解析，`loadable False`，codes `['plugin.root_invalid']`；对 `mktemp` 得到的普通文件执行同样命令 → 结果一致。 |
| **P-76** | **捆绑校验器对 museloop 定级为 WARNING 的发现也会退出 1。** 在 `manifest-unknown-field` 上它打印 `WARNING  manifest.unknown_field [plugin.json]: top-level key 'hooks' is outside the closed schema; museloop ignores it and loads the package, another client may reject it` 与 `summary: 0 fatal, 0 skipped, 0 limit, 1 warning, 1 advisory; exit 1`，而 `museloop plugin validate` 对同一夹具退出 0（`P-72`）。这遵循 T2 的退出契约（1 = 有发现），并不是对该发现有分歧。 | **已观测（运行，2026-11-01）（OBSERVED）** | `uv run --quiet --script skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py ./test/agent_plugins/fixtures/corpus/manifest-unknown-field` → 退出码 1，输出如引。 |
| **P-77** | **T5（`fa2240ef`）扩充该文件后，`TestPackagesInstallThroughTheRealPipeline` 从 `test/agent_plugins/test_packages.py:309` 移到 `:345`。** **已更新：** `P-63`、`design.md` 中的安装冒烟测试段落、T5 的双包位置清单，以及 T6 的描述与验收标准，各自现在同时标明两个位置及其提交。**保持历史原样：** `P-63`、`P-69` 与需求 8.11 中每一个点名 T5 编辑过的位置行号；它们仍固定在 `27311798`，即 T5 发现它们时的版本。 | **已观测（运行，2026-11-01）（OBSERVED）** | `git show fa2240ef:test/agent_plugins/test_packages.py \| grep -n 'class TestPackagesInstallThroughTheRealPipeline'` → `345:`；在 `HEAD` 上同样 → `345:`。由 T6 发现，并在其 `audit-report.md` 中报告。 |
| **P-78** | **已发布的逐词元「未限定 plugin」检查在正确限定的散文中永远不可能通过。** 它按空白切分文本，于是「agent plugin」的限定词与名词落到了不同的词元上。在 T7 的提交 `a2953880` 上运行，它拒绝了 "agent plugins,"、"an agent plugin"，以及反引号内 `museloop plugin validate` 的 `plugin`。**已在**需求 10.5 与 T7 的验收标准中**替换为**仓库自己的短语级规则（`_UNQUALIFIED_PLUGIN`，`test/agent_plugins/test_naming_migration.py:74`，以及 `_prose_of` 在 `:60-70` 的剥除）。 | **已观测（运行，2026-11-01）（OBSERVED）** | T7 的报告。替换后的检查以发布形态在 zsh 与 bash 下运行，在 `a2953880` 上退出码为 **0**。在一次性提交中，它对植入的 "This plugin is planted…" 句子退出码 **1**，对把 "An agent plugin" 与裸露的 "plugins" 混在一行的情况退出码 **1**，对仅有限定的散文退出码 **0**，对一个跨行折行的行内代码段与链接退出码 **0**。**它的初稿按行剥除代码与链接，从而误报了 T7 自己的 `museloop plugin validate` 代码段——该代码段在 `docs/agent-plugins.md` 中跨行折行**（在 `a2953880` 上退出码 1）。现在它按 `_prose_of` 的顺序剥除整段文本并保留换行，与发布的代码块一致。记录于 `STATUS.md` 的 "Wave 4 note"。 |

## 需求

### 需求 1：`Creator_Skill`——从零编写一个 Agent Plugin

**用户故事：** 作为一名被要求把若干 skill 打包成可移植 Agent Plugin 的贡献者，我需要一个 skill 带我从一个空目录走到一个 museloop 自家校验器判定为可加载的包，这样我就不必从 `plugin.schema.json` 和 `build_agent_plugin.py` 里逆向推导清单规则。

#### 验收标准

1. THE `Creator_Skill` SHALL 命名为 `museloop-agent-plugin-creator`，SHALL 位于 `skills/museloop-agent-plugin-creator/`，其 frontmatter 的 `name` SHALL 等于该目录名。
2. THE `Creator_Skill` frontmatter SHALL 声明 `name` 与 `description`，其 `description` SHALL 至多 1024 字符。
3. THE `Creator_Skill` 正文 SHALL 至多 500 行，按结尾 `---` 之后的文本去空白后计。
4. THE `Creator_Skill` SHALL 说明必需的清单键只有 `$schema` 与 `name`；SHALL 说明 schema 是封闭的以及 museloop 如何对待 schema 之外的键：未知的**顶层**键会作为 WARNING（`manifest.unknown_field`）被报告并**忽略**，包仍会加载；而嵌套在对象中的未知键，例如 `author.twitter`，是 FATAL（`manifest.invalid`）；SHALL NOT 声称每个未知键都是 FATAL（2026-11-01 更正，`P-72`）；并 SHALL 说明 `name` 的模式及其 1–64 字符边界。**[review-checked]**
5. THE `Creator_Skill` SHALL 说明 `README.md`、`CHANGELOG.md` 与 `LICENSE` **并非**内置 schema 的必需项，同时指出 museloop 的构建器会为 museloop 自家的包生成它们。**[review-checked]**
6. THE `Creator_Skill` SHALL 说明 `skills/` 目录是可选的，且其每个直接子目录就是一个 Agent Skill，只有一层。**[review-checked]**
7. THE `Creator_Skill` SHALL 说明 museloop 是针对记录在 `PIN.json` 中的**内置** schema 字节进行校验，绝不在加载时拉取 schema。**[review-checked]**
8. WHERE `Creator_Skill` 指示读者运行 `museloop plugin validate`，THE `Creator_Skill` SHALL 说明必须把 `MUSELOOP_AGENT_PLUGINS_ENABLED` 设为真值，该值在与 `1`、`true`、`yes` 比较前会被去除空白并转为小写，并且门禁未设置时该命令以退出码 1 结束且**不输出 JSON**，而不是给出一致性结论。
9. THE `Creator_Skill` SHALL NOT 指示读者运行任何在本仓库中不存在的路径下的脚本。
10. THE `Creator_Skill` SHALL 满足三项 Agent Skills 限制——名称正则、description ≤ 1024 字符、正文 ≤ 500 行——并且**`Audit_Skill` 的捆绑校验器 SHALL 报告它通过**。这些限制 SHALL 仍可直接度量，因此本条在捆绑校验器存在之前就可测试，且不依赖任何在全新克隆中缺失的脚本。

**可追溯性：** P-23、P-24、P-25、P-26、P-27、P-28、P-13；验收标准 10 依 `review-1.md` 的 **F-3** 重写，它表明早前措辞使本条无法从仓库中检验。这正是 **OQ-1b** 可能删除的那条需求。由属性 P2、P5、P6 检验。

---

### 需求 2：`Audit_Skill`——针对 museloop 所发布的任何产物都不强制那些限制来做审计

**用户故事：** 作为一名被要求判断候选 Agent Plugin 是否合规的评审者，我需要一个 skill 来机械检查 museloop 加载器所跳过的规则，这样通过了 `museloop plugin validate` 的包就不会被误认为满足 Agent Skills 的各项限制。

#### 验收标准

1. THE `Audit_Skill` SHALL 命名为 `museloop-agent-plugin-audit`，SHALL 位于 `skills/museloop-agent-plugin-audit/`，其 frontmatter 的 `name` SHALL 等于该目录名。
2. THE `Audit_Skill` frontmatter 的 `description` SHALL 至多 1024 字符，其正文 SHALL 至多 500 行。
3. THE `Audit_Skill` SHALL 明确说明：museloop 的包校验只检查 skill 的 `name` 与 `description` 非空以及目录名等于 `name`，并且**museloop 随包发布的任何产物都没有机械地强制** Agent Skills 的名称正则、1024 字符的 description 上限或 500 行的正文上限。**[review-checked]**
4. THE `Audit_Skill` SHALL 对被审计包中的每个 skill **机械地**检查：名称正则、64 字符的名称上限、目录名等于 `name`、1024 字符的 description 上限，以及 500 行的正文上限。
5. THE `Audit_Skill` SHALL 按严重程度对每条发现分类，并 SHALL 区分「会让包无法加载」的发现与不会的发现。**[review-checked]**
6. THE `Audit_Skill` SHALL 针对内置 schema 字节（而非拉取的 schema）报告需求 1 验收标准 4 所述的清单检查。**[review-checked]**
7. THE `Audit_Skill` SHALL NOT 声称 museloop 会拒绝违反 Agent Skills 限制的 skill。WHERE 它描述 museloop 对超限 skill 的行为，IT SHALL 把该行为标注为依据 `models/skill.py` 推断而来、未经观测，UNLESS `tasks.md` T3 已经把它敲定，此时 SHALL 引用 T3 的结果。**T3 已经就两条长度限制敲定了它**（`P-6`，OBSERVED）：对此，`Audit_Skill` SHALL 引用 T3 的结果；而对 T3 未测试的名称正则与 64 字符上限，它 SHALL 仍把该行为标注为推断。
8. THE `Audit_Skill` SHALL NOT 引用仓库之外的产物，也 SHALL NOT 引用该 skill 自身并不生成的基线报告或外部 CLI。
9. THE `Audit_Skill` SHALL 以与需求 1 验收标准 10 相同的条件满足三项 Agent Skills 限制，**包括通过它自己的捆绑校验器**——一个无法校验携带它的 skill 的校验器不配叫校验器。
10. IF **OQ-1b** 的结论是放弃 `Creator_Skill`，THEN THE `Audit_Skill` SHALL 仍可实现，本条需求除删除其对 `Creator_Skill` 的交叉引用外无需任何改动。
11. THE `Audit_Skill` SHALL NOT 声称没有任何已有 skill 在审计 Agent Plugin。WHERE 它描述既有工作，IT SHALL 记录：D4 所指那个 skill 的 `references/validation-checklist.md` 以人工勾选框的方式覆盖命名，且既未提及 1024 字符限制，也未提及 500 行限制。**[review-checked]**
12. THE `Audit_Skill` SHALL 输出一条 **advisory（建议级）**发现，把清单声明的 `description` 与发现到的 skill 名字并列列出，让读者可以判断二者是否对应。该发现 SHALL 为 advisory，绝不为 fatal，且 THE `Audit_Skill` SHALL NOT 声称自己能**检测** description 与 skill 集合之间的语义不匹配——那是关于含义的判断，而一条断言「能检测」的验收标准将没有任何能让它失败的输入。

**可追溯性：** P-4、P-5、P-6、P-7、P-56、P-58；验收标准 4 与 11 依 `review-1.md` 的 **F-1** 收窄；验收标准 12 依第 4 轮的 **B-6** 新增，由 `tasks.md` T2 承载。验收标准 11 与 12 在第 6 轮之前（**N-1**）是按 12、11 的顺序写的；现已按数字排序，编号不变。这是其缺口在 D4 前提下依然存续的那一半，因此有验收标准 10。由属性 P2、P6 检验。

---

### 需求 3：与 `museloop-plugin`、事件插件系统及 `migrate-agent-plugin` 的激活边界

**用户故事：** 作为一名为收到的请求挑选 skill 的 agent，我希望 agent-plugin、event-plugin 与迁移类 skill 的触发面彼此不相交，这样「打包一个 Agent Plugin」的请求就不会加载关于 `museloop-server` 事件观察者的 skill，也不会加载关于迁移客户端专用插件的 skill。

#### 验收标准

1. THE `Creator_Skill` 与 `Audit_Skill` 的 description SHALL 各自包含一条明确点名事件插件系统的负向边界。
2. THE `Creator_Skill` 与 `Audit_Skill` 的 description SHALL 各自使用至少一个在 `museloop-plugin` 的两份 description 中都不出现的词——来自 `plugin.json`、`mcp.json` 或 `manifest`。SHALL NOT 依赖 `agent plugin` 这一短语来达成此目的，因为 "agent" 与 "plugin" 两个词元在 `museloop-plugin` 的 description 中都出现，只有该 bigram 不出现。
3. THE `Creator_Skill` 与 `Audit_Skill` SHALL NOT 在其 `description` 中使用未限定的 "plugin"，并 SHALL 在正文中限定每一处出现。**[review-checked]**
4. THE `Creator_Skill` 与 `Audit_Skill` SHALL NOT 沿用源 skill 那个排除 "plugins" 的负向边界，因为本特性要反转它。
5. WHERE #573 的决策 **M4** 尚未解决，THE `Creator_Skill` 与 `Audit_Skill` SHALL 以事件插件 skill 的**当前**名字 `museloop-plugin` 指称它，并 SHALL NOT 假定所提议的重命名。**[review-checked]**
6. WHEN 触发 evals 的启发式按 skill 运行时，THE 结果 SHALL 记录测量时所在的目录名，并 SHALL 被描述为关键词排序度量，而不是「任一 skill 会在 provider 中激活」的证据。
7. THE `Creator_Skill` 与 `Audit_Skill` 的 eval 文件 SHALL 各自至少包含一条取自 event-plugin 措辞的「不应触发」查询。
8. THE `Creator_Skill` 的 description SHALL 包含一条排除「迁移已有客户端专用插件」的负向边界，点名 `migrate-agent-plugin`；而 THE `Audit_Skill` SHALL 把自身限定为审计既有 v1 包的一致性与限制，NOT 为「为迁移做准备而做的审计」。
9. THE specification SHALL 记录这第三条边界属于**预防性而非补救性**，并 SHALL 记录限定说明：museloop 的安装器**确实**会把那个 skill 投影进仓库与目录，因此沿 D4 文档化路径走的用户可以通过 `museloop plugin add` 得到它；「不存在激活竞争」只在默认安装下成立。**[review-checked]**
10. THE specification SHALL 记录**没有任何门禁能检查验收标准 8**：触发 evals 的启发式只会把一个 skill 与被扫描目录中已有的 skill 排序比较，而 `test/` 下的夹具永远不在 `skills/` 里。因此验收标准 8 只能通过阅读两份 description 来**[review-checked]**。**[review-checked]**

**可追溯性：** P-39、P-40、P-41、P-36、P-59、P-60；验收标准 8–10 依 `review-1.md` 的 **N-1** 新增，验收标准 2 依 **N-10** 收窄。**OQ-3** 承载对 M4 的依赖。由属性 P1、P6 检验。

---

### 需求 4：捆绑校验器及其依赖姿态

**用户故事：** 作为一名在一台可能没有启用 museloop 插件入口面的机器上审计包的人，我想确切知道审计依赖什么，这样审计就不会因为某个环境变量没设而悄悄变成空操作。

#### 验收标准

1. THE `Audit_Skill` SHALL 携带一个**固定到 `PIN.json` schema 哈希的捆绑校验器**，并 SHALL 在 `MUSELOOP_AGENT_PLUGINS_ENABLED` 已设置时**同时**运行 `museloop plugin validate --json`（**OQ-4**，已决：方案 C）。IT SHALL 点名两者并说明各自对 museloop 安装的依赖。**[review-checked]**
2. WHERE `Audit_Skill` 包装 `museloop plugin validate`，THE `Audit_Skill` SHALL 说明 `MUSELOOP_AGENT_PLUGINS_ENABLED` 是前置条件，该值在比较前会被去除空白并转为小写，且门禁未设置时会以退出码 1 结束、没有 JSON、也没有一致性结论。
3. 捆绑校验器的**位置参数 SHALL 是一个 Agent Plugin 包根目录**——一个包含 `plugin.json` 的目录。裸露的 skills 目录 SHALL **只能**通过 `--skills-dir` 传入。**这一点很关键，因为本仓库中的 `skills/` 并不是包根目录：**它含有 `skills/plugin.json`，那是一份惰性的原型清单，`name: museloop-skills` 且**没有 `$schema`**，会被以包根为目标的校验器拒绝。WHERE 必须跨 `skills/` 检查三项 Agent Skills 限制，THAT 是一种**独立的 skills 目录模式**，specification SHALL 说明每个门禁调用的是哪种模式。THAT 模式 SHALL 是 `--skills-dir <dir>`：`<dir>` 下每个**直接子目录**若含有 `SKILL.md` 即为一个 skill；`<dir>` 顶层的 `plugin.json` 以及任何不含 `SKILL.md` 的子目录（例如 `skills/vendor/`）SHALL 被忽略，且脚本 SHALL 说明它会忽略它们。
4. WHERE `Audit_Skill` 捆绑了自己的检查脚本，THE 脚本 SHALL 携带 PEP 723 内联依赖块，且只声明脚本实际导入的依赖。
5. WHERE `Audit_Skill` 捆绑了自己的检查脚本，THE 脚本 SHALL 针对由 `PIN.json` 标识的内置 schema 字节进行校验，并 SHALL NOT 通过网络拉取 schema。
6. THE `Audit_Skill` SHALL NOT 依赖 `harness-oss/tools/validate-plugin.py`，因为它把自身根目录写死并忽略其参数。
7. THE `Audit_Skill` SHALL 对它点名的任何校验器，区分「按 JSON Schema 校验清单」与「把手写允许清单与 schema 的属性集合作比较」。**[review-checked]**
8. THE `Audit_Skill` SHALL **机械地**区分「门禁未设置的退出」与「FATAL 发现的退出」，而不是靠散文区分：在 `--json` 下，FATAL 发现仍会输出带有 `loadable` 键的可解析 JSON，而门禁未设置则输出拒绝文本且没有 JSON。判别依据 SHALL 是「stdout 能否解析为 JSON」，而不是退出状态，因为两种情形退出码都是 1。**WHERE 存在第三种退出码为 1 的情形，THE `Audit_Skill` SHALL NOT 把「没有 JSON」当作门禁未设置的证据。** `validate_plugin` 是否会在路径非法时抛出——产生退出码 1、没有 JSON、也没有拒绝文本——此前未经核验（`review-2.md` 的 **N-B**）。**现在已被观测部分关闭**（`P-75`）：不存在的路径与普通文件路径各自都会产生可解析的 JSON，含 `"loadable": false` 与 `plugin.root_invalid`，退出码 1，因此两者都不是第三种情形。**其他抛出路径仍未核验。** 在此之前，「没有 JSON」只能区分「不是 FATAL 发现」，不能区分更细的原因，而包装器 SHALL 报告它看到或没看到的拒绝文本，而不是从文本缺失推断原因。**相关的退出差异是设计使然，并非与 museloop 有分歧**（`P-76`）：捆绑校验器对任何发现都退出 **1**，包括 museloop 定级为 WARNING 的那一条，因此在 `manifest-unknown-field` 上它退出 1，而 `museloop plugin validate` 退出 0。两者报告的是同一个发现；校验器的退出契约（0 干净，1 有发现，其他 = 审计失败，`tasks.md` T2）把 WARNING 也算作发现。
9. WHERE `Audit_Skill` 捆绑了一个脚本，THAT 脚本 SHALL 取代未被仓库跟踪的 `validate_skills.py`，成为需求 11 中点名的那个门禁，一旦它存在。

**可追溯性：** P-8、P-9、P-10、P-26、P-27、P-28、P-29、P-37；验收标准 8 依 `review-1.md` 的 **N-4** 改为机械判定，验收标准 9 依 **F-3** 新增。验收标准 5–9 原本编号为 4–8，直到第 6 轮（**N-1**）发现重复的 "4."；验收标准 3 的 skills 目录模式是在第 6 轮的 **R6-B-1** 之后才被规定的。**OQ-4** 在这些方案中做出选择。由属性 P5 检验。

---

### 需求 5：Evals 格式，以及对触发 evals 能证明什么的诚实表述

**用户故事：** 作为一名新增 eval 文件的贡献者，我想让必需的形态被写明、CI 入口被选定，这样我的新增不会让 eval 运行器崩溃，也想让运行器的输出按它实际测量的东西来描述。

#### 验收标准

1. THE `Creator_Skill` 与 `Audit_Skill` SHALL 各自携带一份 **对象形态**的 `evals/evals.json`，含 `skill_name`、`trigger_evals[]`（元素为 `{query, should_trigger}`）与 `evals[]`。
2. THE eval 文件 SHALL 各自至少包含五条应触发查询与至少五条不应触发查询。
3. THE specification SHALL NOT 把 `run_trigger_evals.py --all` 作为门禁，因为该调用会在已有的列表形态 `agui-author` eval 文件上崩溃。
4. WHERE 触发 evals 被作为检查运行，THEY SHALL 以 `--skill <name>` 按 skill 分别调用。
5. WHEN 本特性产出的任何文档报告触发 evals 结果，THE 报告 SHALL 把它描述为针对某一个目录内 skill 的关键词排序启发式，并 SHALL NOT 把它描述为在 provider 中激活的证据。**[review-checked]**
6. THE specification SHALL NOT 要求修复 `run_trigger_evals.py`，并 SHALL 记录该崩溃与未被使用的 `httpx` 依赖都是既有问题、属于范围之外。**[review-checked]**
7. WHERE 本特性产出的文档陈述某个触发 evals 分数，THE 文档 SHALL 说明测量该分数时所在的目录。**[review-checked]**
8. THE specification SHALL NOT 把某个数值化的触发 evals 分数设为通过阈值，因为没有任何验收标准能够强制一个取决于同目录还有哪些 skill 的分数。

**关于验收标准 8 的理由，不属于本条的一部分：** 已安装的 `museloop-skill-creator` 在它自己的仓库中得分 7/10（`P-38`）。该数字是针对一个不在本仓库中的脚本的工作记录测量，因此只能算上下文——它此前被写进了验收标准正文，使一条标准看上去依赖评审者无法触达的证据。

**可追溯性：** P-35、P-36、P-37、P-38、P-55；验收标准 8 依 `review-1.md` 的 **N-3** 新增，它发现在 `design.md` 中断言了一个没有任何标准支撑的基线。**OQ-5** 可能改变验收标准 1 或 6。由属性 P6 检验。

---

### 需求 6：两个 skill 都是全新新增，没有重命名路径

**用户故事：** 作为一名升级安装的维护者，我想确保这次变更不会在仓库里留下某个 skill 的两份副本，这样就没有哪个退役步骤被悄悄欠下。

#### 验收标准

1. THE `Creator_Skill` 与 `Audit_Skill` SHALL 是 `skills/` 下的**新**目录，specification SHALL NOT 把其中任何一个描述为对 `museloop-skill-creator` 或 `museloop-skill-audit` 的重命名、移动或取代。
2. THE specification SHALL 记录 `museloop-skill-creator` 与 `museloop-skill-audit` 在任何可达 ref 上都未被仓库跟踪，只存在于已安装的仓库中，并 SHALL 把它们仅当作设计输入。**[review-checked]**
3. THE change SHALL NOT 向 `cli/commands/init.py` 中的 `SKILL_RENAMES` 添加任何条目。
4. THE change SHALL NOT 从任何已安装仓库中移除或重命名 `museloop-skill-creator` 或 `museloop-skill-audit`。
5. THE specification SHALL 记录两个源 skill 的来源不明，SHALL NOT 把它们归属于本仓库、某个已合并的 pull request 或某个已识别的上游。**[review-checked]**
6. WHERE specification 引用源 skill 的某种行为，IT SHALL 引用已安装的那份副本，并 SHALL 标注其未被仓库跟踪。**[review-checked]**
7. THE `Creator_Skill` 与 `Audit_Skill` SHALL NOT 引用路径 `skills/museloop-skill-creator/scripts/…`，该路径在本仓库中并不存在，且已有一个 `upstream/main` 测试在防范它。
8. WHERE 需求 11 把已安装的 `validate_skills.py` 命名为引导门禁，THAT 引用 SHALL 带上未被仓库跟踪与来源不明的说明，且 SHALL NOT 出现在任一新 skill 的正文中。需求 6 的「仅作设计输入」约束约束的是 skill 的**内容**；它并不禁止人在自己的机器上运行某个脚本来检查一项限制。

**可追溯性：** P-11、P-12、P-13、P-14、P-20；验收标准 8 依 `review-1.md` 的 **F-3** 新增，它发现了本条需求与门禁阶梯之间的矛盾。由属性 P7 检验。

---

### 需求 7：Wheel 发布与镜像一致性

**用户故事：** 作为一名维护者，我想一个新 skill 要么被装进 wheel、要么被刻意排除在 wheel 之外，并且生成的镜像在两种情况下都保持一致，这样打包守卫就不会在合并后失败。

#### 验收标准

1. THE `Creator_Skill` 与 `Audit_Skill` **SHALL** 被加入 `scripts/sync_skills.py` 的 `SHIPPED_SKILLS`（**OQ-6**，已决），因此完整的义务阶梯适用。
2. WHEN 一个 skill 被加入 `SHIPPED_SKILLS`，THE `src/museloop/skills/` 下生成的镜像 SHALL 通过运行 `python scripts/sync_skills.py` 重新生成。
3. WHEN 变更后运行 `scripts/sync_skills.py --check`，IT SHALL 以 0 退出，并报告的已发布 skill 数量等于此前数量加上新增 skill 的数量。
4. WHEN 变更后运行 skill 打包一致性测试，IT SHALL 通过。
5. THE change SHALL NOT 修改 `pyproject.toml`。
6. THE change SHALL NOT 向 `[tool.hatch.build] artifacts` 添加 `skills/**` 条目，因为每个条目都必须有对应的 wheel 内容守卫，未受守卫的条目会导致 artifacts 守卫测试失败。
7. 「只随 Agent Plugin 发布」的替代方案**没有**被采用（**OQ-6**）。记录在此是因为其后果值得知晓：把这两个 skill 排除在 `SHIPPED_SKILLS` 之外，会让它们不出现在 wheel 中，`seed_default_skills()` 也拿不到。
8. WHERE 检查镜像是否存在，IT SHALL 用文件系统命令而不是 `git ls-files`。**OQ-16 现在允许实现阶段提交，而本条不受影响**，因为该检查是在任务**执行期间**运行的，任何提交都在其后——所以验收标准运行时镜像仍未被暂存。使这条标准成为必要的推理因此在移除了其原始理由的决定之后依然成立。

**可追溯性：** P-19、P-31、P-49、P-50；验收标准 8 依 `review-1.md` 的 **F-2** 新增，它发现了一个永远不可能通过的 `git ls-files` 检查。**OQ-6** 在验收标准 1 与 7 之间做出选择。由属性 P3 检验。

---

### 需求 8：`Dogfood_Package` 的位置与清单一致性

**用户故事：** 作为博客文章的读者，我想承载这些 skill 的包是由 museloop 自家构建器构建、并由它自己携带的 skill 审计过的，这样「自举验证」的说法就是一个被演示过的事实，而不是一句描述。

#### 验收标准

1. THE `Dogfood_Package` SHALL 由 `scripts/build_agent_plugin.py` 产出，并 SHALL 位于 `agent-plugin/` 之下。
2. THE `Dogfood_Package` 的清单 SHALL 声明 `$schema`，取值为内置的 1.0.0 `plugin.schema.json` 标识符，并声明一个匹配 schema 模式、长度在 1–64 字符之内的 `name`。
3. THE `Dogfood_Package` 的清单 SHALL NOT 含有 schema 属性集之外的键。
4. THE `Dogfood_Package` SHALL 在其 skill 中包含 `Creator_Skill` 与 `Audit_Skill`。
5. WHERE `Dogfood_Package` 是**第三个** `PackageConfig`，THE `CODEBASE.md` 中 `agent-plugin/` 那一行 SHALL 在同一次变更中被更新。
6. THE `Dogfood_Package` SHALL 是**名为 `museloop-agent-plugin-lifecycle` 的第三个 `PackageConfig`**（**OQ-7**、**OQ-12**）。`museloop-contributor`-允许清单这一替代方案**没有**被采用；其在途冲突代价现已消失，因为 #1121 已合并（`P-21`），因此该决定基于叙述理由：包本身就是交付物。
7. THE `Dogfood_Package` SHALL NOT 被放在 `harness-oss` 仓库中。
8. WHEN 针对 `Dogfood_Package` 运行 `MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate`，IT SHALL 以 0 退出，并报告该包可加载且两个新 skill 都被点名。
9. WHEN 门禁未设置时运行同一命令，IT SHALL 以 1 退出且不输出 JSON；specification SHALL NOT 把该退出视为包的合规性失败。
10. THE `Audit_Skill` SHALL 针对 `Dogfood_Package` 运行并记录其发现，使这个包**由它自己携带的一个 skill 审计**。THE specification SHALL NOT 声称该包是「由」它自己的 skill「产出」的，因为它是由 `build_agent_plugin.py` 产出的。
11. WHERE 新增了第三个 `PackageConfig`，**`test/agent_plugins/test_packages.py` 中每一个点名恰好那两个既有包的位置 SHALL 都被扩展以覆盖它**（`P-69`）。这些位置在第三个包存在时都会通过却没有覆盖它，因此没有一个会自行失败：对 `[OPERATOR_DIR, CONTRIBUTOR_DIR]` 参数化的六处在 `:42`、`:50`、`:54`、`:67`、`:83` 和 `:312`；`(config, package_dir)` 参数化在 `:216-219`；两两不相交的断言在 `:223-225`；`--check` 的双包断言在 `:227-234`；以及 `:326-340` 的 `test_both_packages_install_side_by_side`，其 `:328` 的循环与 `:336` 的已安装集合相等断言 `{"museloop", "museloop-contributor"}` 都点名了两个包。**在本文件之外，另有两处行为相同：**`test/test_agent_plugin_pin_boundedness.py:484-493` 构造了一个双包不一致的夹具，在有第三个配置时它仍然通过，因为仅仅缺失第三个清单就会让 `committed_package_version()` 返回 `None`；它 SHALL 被扩展，使产生 `None` 的原因变为「不一致」，办法是让该夹具写出全部三份清单；`tasks.md` T5 负责该文件并承载这项修改（第 7 轮 **R7-B-1**）。`test/test_agent_plugins_docs.py:139-164` 读取 `PACKAGES` 并要求每个被打包的 skill 都在 `docs/agent-plugins.md` 中被点名，因此当 T5 加入第三个配置时它**变红**，并在 T7 记录它之前一直红着；这是预期的中间状态，不是缺陷（`tasks.md` 危险点 1）。**这，加上 `PACKAGES` 那一行数据与 `CODEBASE.md:53`，就是完整的修改清单。** 早前一个版本把这次变更描述为「一行数据加 `CODEBASE.md:53`」，并不完整。
12. THE specification 与 pull request SHALL NOT 声称 `Dogfood_Package` **「在 CI 中做了自举验证」**。它们**可以**做的声称是：它**由 `make check-agent-plugin` 在 CI 中把关**。CI 的自举作业通过 `run.sh` 只覆盖到 `agent-plugin/museloop`（`P-67`）。**是否扩展 `run.sh` 以覆盖第三个包，是一个悬而未决的用户问题**（见 [`## 已决事项与仍未解决的问题`](#已决事项与仍未解决的问题)）；本条需求不增加这类范围。
13. THE `Dogfood_Package` SHALL 首先**在保持的 pin `2.5.3` 上**构建，方式是进程内调用构建器 `build_package(config, committed_package_version(), PACKAGES_DIR)`，随后用 `make check-agent-plugin` 验证。IT SHALL NOT 用 `make agent-plugin` 构建，因为它会把**所有**包重写到 `pyproject.toml` 的 `2.5.4`，从而移动了 pin。`museloop-contributing` skill 的检查清单第 7 项（`skills/museloop-contributing/SKILL.md:233-242`）说贡献者的 pull request 不应移动 pin，而它给出的补救办法——重建后手工恢复版本串——正是进程内构建使之变得多余的那一步。**失败模式，已实测（`P-68`）：**一旦第三个配置进入 `PACKAGES` 而其目录尚不存在，`committed_package_version()` 会返回 **`None`**。把这个值传下去会写出一个没有有效版本的包，而 `--check` 中的回退逻辑随后会把**每一个**包都报为 `CONTENT DIFFERS`。因此构建步骤 SHALL 断言它传入的版本是 `2.5.3` 而非 `None`，取值方式是：在第三个配置被追加**之前**求值 `committed_package_version()`，或从那两份内容一致的既有清单中取值。构建之后，`committed_package_version()` SHALL 返回 `2.5.3`，这表明三个包彼此一致。

**此处记录的三个发布路径问题都有答案**（`P-67`、`P-70`），其中两个答案改变了本条需求可以声称什么：

1. **`publish-to-pypi.yml` 的 `regenerate-agent-plugin` 作业与 `--require-bounded-client`：**无需修改即可处理第三个包。该作业运行构建器，而构建器遍历 `PACKAGES`；MCP 门禁是全局的。**无需动作。**
2. **对从未以 `2.5.3` 发布过的包执行 `--require-current-pin`：**不是缺陷。清单里的 `version` 记录的是该包固定到哪个 museloop 发布版，而发布作业一次就重新固定所有包。**无需动作。**
3. **`agent-plugins-dogfood` CI 作业是否按名字列出各包？**实际上是的：`run.sh` 只点名 `agent-plugin/museloop`。**验收标准 12 正是其后果。**

尚未核验的部分：已发布的 2.5.4 sdist 是否能通过 `verify_bounded_client`，这决定了保持的 pin 何时可以移动，需要一次无人授权的联网运行；以及 `record-dogfood-demo.mjs` 自身的断言——只有在接受 CI 自举验证时才相关。

**可追溯性：** P-8、P-15、P-16、P-21、P-22、P-23、P-24、P-27、P-28、P-29、P-63、P-67、P-68、P-69、P-70；验收标准 10 新增且「由……产出」的说法被依 `review-1.md` 的 **F-5** 软化，验收标准 11 依 **N-13** 新增并在第 5 轮后扩展到每一个双包位置；验收标准 12 与 13 依据发布路径的发现新增。**OQ-7** 在三种位置方案中做出选择。由属性 P4、P5 检验。

---

### 需求 9：包构建、已提交的 skill 副本与漂移守卫

**用户故事：** 作为一名合并这次变更的维护者，我想已提交的包字节与一次全新构建完全相等，这样包内陈旧的 skill 副本就无法进入 `main`。

#### 验收标准

1. THE `Creator_Skill` 与 `Audit_Skill` SHALL 在任何包引用它们之前，先存在于仓库的 `skills/` 下。
2. THE `Dogfood_Package` SHALL 为它所携带的每个 skill 提交一份逐字节相同的副本，包括任何 `references/` 子目录。
3. WHEN 变更后运行 `uv run python scripts/build_agent_plugin.py --check`，IT SHALL 以 0 退出。
4. THE change SHALL NOT 留下任何与 `skills/` 中权威来源不同的已提交包内 skill 副本。
5. 在 `Dogfood_Package` 中发现的 skill 集合 SHALL 等于其声明的允许清单。
6. THE `Dogfood_Package` SHALL 构建在构建器为已提交包所持有的那个版本上，specification SHALL NOT 把该固定版本与 `pyproject.toml` 版本之间的滞后视为缺陷。需求 8.13 给出了构建流程及其 `None` 失败模式。
7. WHEN 变更后运行 `uv run python scripts/vendor_agent_plugins_schemas.py --check`，IT SHALL 以 0 退出。
8. THE change SHALL NOT 修改内置 schema 字节或 `PIN.json`。

**可追溯性：** P-16、P-17、P-18、P-26、P-30a、P-53。由属性 P4 检验。

---

### 需求 10：文档义务

**用户故事：** 作为一名评审者，我想仓库自身维护规则点名的每一份权威文档都在同一次变更中被更新，这样合并后不会有任何文档与已发布的行为相矛盾。

#### 验收标准

1. WHERE 新增了第三个 `PackageConfig`，THE `CODEBASE.md` 中的 `agent-plugin/` 那一行 SHALL 被更新，以枚举新增的包。
2. THE `docs/skills.md` 文档 SHALL 被更新，以描述这两个新 skill。
3. THE `docs/agent-plugins.md` 文档 SHALL 在其「museloop 自有的包」一节以及「通过自举验证」一节中被更新。
4. THE change SHALL 保持每一条本地 Markdown 链接都可解析，且 `uv run python scripts/validate_markdown_links.py` SHALL 以 0 退出。
5. THE change SHALL NOT 把未限定的 "plugin" 引入它所触及的任何文档。THIS SHALL 以**短语级**方式、用仓库自己的规则来检查，即 `_UNQUALIFIED_PLUGIN`（`test/agent_plugins/test_naming_migration.py:74`，`(?<![\w-])(?<!agent )(?<!event )plugins?\b` 配合 `re.I`）。它在 `_prose_of` 所做的剥除（`:60-70`：去掉围栏代码、行内代码与链接）之后应用，并且统计的是**出现次数**而非行数，因此同一行上一次合规的出现无法掩盖同一次不合规的出现。当且仅当这次变更没有新增父提交中尚不存在的那类出现时，即为通过。可运行的形态是 `tasks.md` T7 的检查代码块。**早前一个措辞把文本按空白切成词元（`grep -o '\S*plugin\S*'`），而那种检查在正确散文上永远不可能通过**（`P-78`）：它无法接受带空格的 "agent plugin"，它会拒绝 "agent plugins," 与 "an agent plugin"，也会拒绝反引号内 `museloop plugin validate` 的那个词元。那个措辞已撤回。
6. THE change SHALL NOT 声称 #573 的决策 **M1** 已敲定。
7. THE change SHALL NOT 修正 `docs/agent-plugins.md` 中被拆分的严重程度表。本条过去还点名的那些陈旧的 #448 注释**现已不再陈旧**——#1121 已修正它们（`P-52`）——因此排除项的这一半已无实际意义，保留它只是为了不让读早前版本的评审者去追一个已不存在的缺陷。
8. **本规范目录内**的文档 SHALL 为它们从 `research.md` 继承来的每一项事实主张引用 `research.md`。THIS 义务 SHALL NOT 延伸到已发布的文档，例如 `docs/skills.md` 或 `docs/agent-plugins.md`，它们不得引用规范阶段的研究笔记。**[review-checked]**
9. **可执行内容 SHALL 只出现在围栏代码块中，绝不出现在 Markdown 表格单元格里。** THIS 适用于任何**意图被复制并运行**的命令、正则、glob 或模式；散文里对某个命令名或开关的*提及*不属于可执行内容，不受影响。

   **之所以记录理由，是因为这条规则看起来像风格而其实不是：**表格单元格要求把 `|` 转义为 `\|`，而本平台的 grep 把 `\|` 读作**字面竖线**而不是「或」——所以转义后的形态不是可运行的形态。在 BSD grep 2.6.0-FreeBSD 上实测：`echo a | grep -E 'a\|b'` 退出码为 **1**，而 `echo a | grep -E 'a|b'` 退出码为 **0**。以那种方式发布的范围检查既无法在有意外写入时失败，也无法在干净工作树上通过，而且**这个缺陷对评审是不可见的，因为逻辑是对的**——错的只是转录。

   **能捕捉这个问题的测试比推理判定式更粗糙：**按命令在源文件中的原样、在读者会粘贴进去的那种 shell 下运行它。从*渲染后*的页面复制并不是那个测试：渲染器会在表格单元格内把 `\|` 反转义，于是渲染出的文本能用，而源文件里的文本——也就是读者打开文件时复制到的内容——不能用。对逻辑的失败/通过分析无法察觉它，因为发布的文本并不是被推理的那段文本。

   WHERE 表格是恰当的呈现方式——比如门禁阶梯——THE 命令 SHALL 放在表格所引用的围栏代码块里，且该围栏代码块 SHALL 是权威版本。

**可追溯性：** P-22、P-33、P-51、P-52；验收标准 5 改为机械判定、验收标准 8 收窄范围，均依 `review-1.md` 的 **N-3**。由属性 P6 检验。

---

### 需求 11：左移门禁阶梯

**用户故事：** 作为一名实现本特性的贡献者，我想知道在评审之前究竟哪些命令会失败、并且每一条都被诚实地标注为已观测或未观测，这样我是从门禁而不是从维护者那里得知缺陷。

#### 验收标准

1. THE specification SHALL 定义一个门禁阶梯，其中每条命令都被标注为**已观测**（附退出状态）或**待执行（未观测）**。THE 阶梯 SHALL NOT 声称所有命令都运行过。
2. THE 阶梯 SHALL 包含 `build_agent_plugin.py --check`、`vendor_agent_plugins_schemas.py --check`、`sync_skills.py --check`、一项 skill 限制检查、`validate_markdown_links.py`、带 `-p no:cacheprovider` 的定向 agent-plugin pytest 选择，以及针对每个包的 `MUSELOOP_AGENT_PLUGINS_ENABLED=1 museloop plugin validate`。
3. THE 阶梯 SHALL NOT 包含 `harness-oss/tools/validate-plugin.py`。
4. THE 阶梯 SHALL NOT 包含 `run_trigger_evals.py --all`。
5. EVERY 调用 `museloop plugin validate` 的门禁 SHALL 在命令中内联设置 `MUSELOOP_AGENT_PLUGINS_ENABLED`，且 specification SHALL 说明门禁未设置会让该命令以退出码 1 结束且不评估合规性。
6. THE specification SHALL 包含一个阴性对照，演示 FATAL 发现会产生非零退出；以及一个门禁关闭对照，演示拒绝行为。THE 门禁关闭对照 SHALL 被描述为**演示**门禁关闭时的行为，NOT 作为捕获缺陷，因为它无论如何都会以 1 退出。
7. WHERE 某个门禁的结果被引作证据，THE 引用 SHALL 说明该命令及其退出状态。
8. THE specification SHALL NOT 声称某个门禁证明的东西超出其已观测行为所能支撑的范围。
9. THE skill 限制门禁 **SHALL 是 `Audit_Skill` 的捆绑校验器**（**OQ-4**，已决），它受仓库跟踪，且能在全新克隆上运行。已安装的 `validate_skills.py` **这一引导式框架已被废止**：它本来就是给这一件事准备的占位符，而可在仓库中复现的限制测量被并入捆绑校验器，不再作为独立门禁存在。THE specification SHALL NOT 列出一个其脚本不在仓库中的门禁。
10. WHERE 某个门禁未在本地运行但由持续集成强制，THE specification SHALL 如此说明并引用相应工作流。Docusaurus 构建就是这样一个门禁：`gh-pages.yml` 对 `docusaurus/**` 在 `pull_request` 上构建站点。

**可追溯性：** P-28、P-29、P-30a、P-30b、P-31、P-32、P-33、P-34、P-35、P-8、P-6、P-62；验收标准 1 依 `review-1.md` 的 **F-4** 修订，验收标准 6 依 **N-4** 更正，验收标准 9 依 **F-3** 新增，验收标准 10 依 **F-4** 新增。由属性 P5、P6 检验。

---

### 需求 12：`Blog_Post` 的机械合规性 —— **已推迟，未删除**

> **本次 pull request 不包含 `Blog_Post`**（**OQ-8**、**OQ-9**、**OQ-10**、**OQ-14** 已推迟）。保留本条需求而非删除，是为了让已在其上完成的工作不致丢失，而后续的单独文章计划将从 AG-UI 的工作中衍生出来。`tasks.md` **没有**博客任务，此处也没有任何验收标准处于关键路径上。
>
> **其中两部分现在依然有效。** 验收标准 14 治理的是**引用本身**而非博客，并且是 D4 论证中那段受保护引文的承重项。验收标准 12 关于禁止外部 agent 署名的条款，只是重述了具有约束力的署名指令，该指令适用于每一份文档，无论本次推迟与否。

**用户故事：** 作为发布这篇文章的人，我想把它那些会破坏构建的属性规定成检查项，这样 Docs 站点作业不会因为一个 front matter 细节而失败。

#### 验收标准

1. THE `Blog_Post` SHALL 位于 `docusaurus/blog/YYYY-MM-DD-<kebab-slug>/index.md`。
2. THE `Blog_Post` 的 front matter SHALL 按此顺序包含 `title`、`authors`、`tags` 与 `description`，且 SHALL NOT 含有该集合之外的键（那一篇既有文章所带的可选 `slug` 除外）。
3. THE `Blog_Post` SHALL 含有 **MDX** 形式的截断标记 `{/* truncate */}`。它 SHALL NOT 使用 HTML 注释形式，因为 MDX 会把后者渲染成可见文本。
4. 截断标记 SHALL 存在，因为站点配置在遇到未截断的博客文章时会抛错。
5. THE `Blog_Post` 的 `authors` SHALL 点名 `plauzy`，并 SHALL 在 `docusaurus/blog/authors.yml` 最后一条既有条目之后追加一条以 `plauzy` 为键的条目，设置 `name` 与 `socials.github`，并且**完全没有 `title` 键**，与既有条目的做法一致。
6. THE `Blog_Post` 的 `tags` SHALL 为 `[deep-dive, case-study]`，两者在 `docusaurus/blog/tags.yml` 中都已存在。
7. WHERE 新增了图表，IT SHALL 为 SVG。
8. WHEN 在 `docusaurus/` 下运行 `npm run build`，IT SHALL 成功。**这在本地尚未被观测**；它由 `gh-pages.yml` 在 `pull_request` 上于 CI 中强制。
9. THE `Blog_Post` SHALL 把 PR **#1121 描述为已合并**——它确实已合并，提交为 `00611d11`，也是本特性的基线。**早前一个版本禁止称其已合并**，在它仍开放时这是对的，而在它落地那一刻就颠倒了；这是文档中最后一处仍在流传的「#1121 未合并」说法。
10. THE `Blog_Post` 的内容结构 SHALL 由 `blog-outline.md` 管辖；本条需求 SHALL NOT 重复它。
11. `Blog_Post` 陈述的**每一个**计数 SHALL 恰好属于**四**种之一，而章程要求前两种：(a) **带分母的、注明日期的复述计数**，(b) **注明产出它的查询及其 `total_count` 的对账后计数**，例如已合并 pull request 的计数，(c) **注明来源的构成计数**——例如某个包的 skill 计数注明到其 `PackageConfig` 允许清单，或某个席位计数**按角色**注明——以及 (d) **某个门禁的逐字输出**。**不允许使用这四类之外的任何计数。** 这样做的目的是排除那些被用作工作量或规模度量的计数；该列表被做成**穷尽式**，而不是另加一条「不是工作量或规模的度量」作为独立判据，因为那句话是一种主观判断，而早前一个版本的写法使 `tasks.md` 中对齐的那条验收标准**比本条更严，却宣称自己不得更严**（`review-3.md` F-6 残留项）。穷尽式列表消除了主观判断，也让两条验收标准在文字上完全一致。**第 (c) 类 SHALL NOT 通过「按 provider 统计席位数」来满足，也不得引用 museloop 的 `terminals` 行。** 那种形式曾短暂被列为 (c) 的例子，现**予以撤回**，因为其背后的证据支撑的是一项署名指令所禁止的主张；构成计数必须能在不点名任何 agent 的情况下被引用。这里的许可 SHALL NOT 以 `blog-outline.md` 当前内容为依据，因为该文档正在重写；验收标准 10 把内容结构让渡给它，这与从其现有文本推导出一项许可是两回事。
12. THE `Blog_Post` 以及本特性产出的每一份文档 SHALL NOT 声称有 Kiro 之外的任何编程 agent 编写、评审或共同开发了本仓库中的任何东西。THIS SHALL 延伸到外部的 commit trailer、会话行，以及任何按 provider 描述机群席位的方式。被许可的叙事是**只有 kiro-cli 编写与 museloop 编排**。（具有约束力的署名指令，优先于章程的博客目标。）**[review-checked]**——没有任何门禁能检测署名主张，只有读者可以。
13. THE `Blog_Post` SHALL NOT 用**「完全由 kiro-cli 完成」**的主张来替换验收标准 12 所禁止的主张。WHERE 描述作者身份，IT SHALL 说明 Kiro trailer 显示了什么：在 **`00611d119ce6e8c8a940929f4f59c58e34a8ea2e`**（2026-10-30）上 plauzy 在 `main` 的提交中，**19 个里有 16 个**带 Kiro trailer，带日期，并给出复述命令以便读者复现而不是盲信该数字。**实测：**`git log 00611d11 --format='%an%x09%(trailers:key=Co-authored-by,valueonly)'`，退出码 0 → plauzy 有 **19** 行，其中 **16** 行带 Kiro trailer；整体共有 16 行不区分大小写的 "kiro"，因此 `main` 上每个带 Kiro trailer 的提交仍然都是他的。**THE 该数字 SHALL NOT 从早前版本硬编码而来。它在本特性期间变动过两次：**在 `9d029f9d` 上是 18 中的 15，在 `00611d11` 上是 **19 中的 16**——因为 `00611d11`（#1121）是 plauzy 的且**带有该 trailer**，而另外两个新提交不是他的。早前一个版本对本条的处理不止是陈述「18 中的 15」：它还**断言了一次对账**——声称该数字在两个 sha 上相同，因为两者之间唯一的提交不是作者的——而紧接着的下一个基线提交**证伪了它**，因为 `00611d11` *就是*作者的提交且带有该 trailer。**因此本条展示了自己存在的必要性，而不只是断言它：**下面的子句禁止在信任的基础上继承某个数字，「包括从本文继承而来的数字」，而本文随后确实继承了一个，并从它推理出一个被一次提交推翻的结论。这就是那个实例，它比没有实例的规则更有价值。AND 要求文章**在其发布所针对的那个 sha 上**重跑该命令这一要求 SHALL 依然成立，因为盲信继承而来的数字正是本条要防止的东西——包括从本文继承而来的数字。AND 该数字只有在该 trailer 确实被应用于 Kiro 会话共同编写了该提交的地方时才测量了它所声称的东西。指令第 1 项要求每个提交都恰好带两个 trailer，`plauzy` 与 `Kiro Agent`；如果该 trailer 是出于政策而非事实被套用，那么「19 中的 16」就不再是一项测量，而只是对政策的复述，读者也无法单从数字分辨二者。因此文章 SHALL 把该数字呈现为 *trailer 所记录的内容*，而不是关于每个提交如何产生的独立证据。
14. WHERE 某段对第三方产物的引用列举了客户端或产品名称，THAT 引用 SHALL **逐字**复现，并 SHALL NOT 被编辑以满足验收标准 12。把命名规则套用到引用上，会破坏它被引用时所支撑的证据。

**可追溯性：** P-42、P-43、P-44、P-45、P-46、P-47、P-48、P-62、P-21；验收标准 2 依 `review-1.md` 的 **N-7** 更正，验收标准 5 依 **N-15**、验收标准 8 依 **F-4**、验收标准 11 依 **F-6**（它发现 12.10 与 12.11 直接矛盾）。**OQ-8**、**OQ-9**、**OQ-11** 分别关系到验收标准 5、6 与 3。

---

### 需求 13：范围边界

**用户故事：** 作为一名评审者，我想这次变更刻意搁置的相邻问题被点名，这样我不会把一个未被触及的缺陷当成疏忽。

#### 验收标准

1. THE change SHALL NOT 修复 `run_trigger_evals.py` 在列表形态 eval 文件上的崩溃。**[review-checked]**——该脚本**不在本仓库中**，因此这里没有任何门禁能检测到对它的修改，这条排除项不可能以机械方式失败。
2. THE change SHALL NOT 从 `run_trigger_evals.py` 中移除未被使用的 `httpx` PEP 723 依赖。**[review-checked]**，理由与验收标准 1 相同。
3. THE change SHALL NOT 把 `harness-oss/tools/validate-plugin.py` 泛化以接受路径参数。
4. THE change SHALL NOT 实现 #573 的 **M4** 重命名。
5. THE change SHALL NOT 解决 #573 的 **M1** 分歧。
6. THE change SHALL NOT 改动那两个既有包的 skill 允许清单，**OQ-7** 下所选位置所需者除外。
7. THE change SHALL NOT 修改 `research.md`、`blog-outline.md` 或 `review-1.md`，它们归其他工作位所有。
8. 规范阶段 SHALL NOT 提交或推送。实现阶段 **SHALL 提交**（**OQ-16**，已决）：提交必须**签名**（`-S`），**作者**为 `plauzy`——即 `%an`/`%ae` 作者字段，**不是** trailer——并携带**恰好两个 `Co-authored-by:` trailer**。**可检验方式：** `upstream/main..HEAD` 中的**每一个**提交（而不只是最后一个）作者均为 `%an` = `plauzy` 且 `%ae` = `4451274+plauzy@users.noreply.github.com`；恰好有两个 `Co-authored-by` 值，其中**一个**是 `Kiro Agent <244629292+kiro-agent@users.noreply.github.com>`，**另一个是提交自己的作者**（`%an <%ae>`），因此重复的 Agent trailer 会导致失败；在**任意键名**下都**恰好有两行 trailer**（`%(trailers:unfold,only)`），因此另一个键名下的第三条 trailer，例如工具可能追加的会话链接，同样会失败（第 8 轮 **R8-N-1**）；提交**正文**中的署名仍属 **[review-checked]**；并且 `%G?` 为 **`G`**。**`G` 是实测值，不是假设**（`P-71`）：在本机用用户平时的配置（SSH 签名、allowed-signers 文件）做出的签名提交报告 `G`。上游经 squash 合并的提交报告 `E`，这就是早前一轮看到 `E` 的原因。空区间会失败，因此该检查不可能在有任何提交之前通过。只检查 `git log -1`（早前一个版本的做法）会让除最后一个提交外的每个提交都逃过检查（第 6 轮，**N-12**）。可运行的形态就是本条末尾的代码块。

   **而且强制要求该 trailer 并不等于形成了一次测量：**如果 `Kiro Agent` trailer 是出于政策而被套用，而不是因为确有 Kiro 会话共同编写了该提交，那么任何由它推导出的计数——包括需求 12.13 的**19 中的 16**——都只是对政策的复述，而非测量任何东西，读者也无法单从数字分辨二者。THE 该 trailer SHALL 在其为真时才被套用。实现阶段 **SHALL NOT 推送**。IT SHALL 停在「可以推送」为止；推送与 pull request 草稿由主管在用户批准后进行。**没有任何自动化步骤可以推送**，`tasks.md` 中也没有任何验收标准可以要求推送。

```bash
bash -euo pipefail <<'EOF'
TOP=$(git rev-parse --show-toplevel) || exit 2; cd "$TOP"
AGENT='Kiro Agent <244629292+kiro-agent@users.noreply.github.com>'
COMMITS=$(git rev-list upstream/main..HEAD)
test -n "$COMMITS" || { echo "no commits in upstream/main..HEAD" >&2; exit 1; }
for c in $COMMITS; do
  test "$(git log -1 --format='%G?' "$c")" = G || { echo "$c: signature is not G" >&2; exit 1; }
  test "$(git log -1 --format='%an' "$c")" = plauzy || { echo "$c: author name is not plauzy" >&2; exit 1; }
  test "$(git log -1 --format='%ae' "$c")" = 4451274+plauzy@users.noreply.github.com || { echo "$c: author email is not plauzy's" >&2; exit 1; }
  SELF=$(git log -1 --format='%an <%ae>' "$c")
  T=$(git log -1 --format='%(trailers:key=Co-authored-by,valueonly)' "$c" | sed '/^$/d')
  test "$(printf '%s\n' "$T" | wc -l | tr -d ' ')" = 2 || { echo "$c: not exactly two Co-authored-by values" >&2; exit 1; }
  test "$(printf '%s\n' "$T" | grep -cxF "$AGENT")" = 1 || { echo "$c: Kiro Agent trailer missing or duplicated" >&2; exit 1; }
  test "$(printf '%s\n' "$T" | grep -cxF "$SELF")" = 1 || { echo "$c: the other trailer is not the author" >&2; exit 1; }
  # Every trailer, under any key: exactly two lines, and no key but Co-authored-by.
  ALL=$(git log -1 --format='%(trailers:unfold,only)' "$c" | sed '/^$/d')
  test "$(printf '%s\n' "$ALL" | wc -l | tr -d ' ')" = 2 || { echo "$c: not exactly two trailer lines in total" >&2; exit 1; }
  if grep -qv '^Co-authored-by: ' <<<"$ALL"; then echo "$c: a trailer key other than Co-authored-by" >&2; exit 1; fi
done
echo "all commits in upstream/main..HEAD signed (G) by plauzy with exactly the two trailers"
EOF
```

9. THE change SHALL NOT 修正 `research.md` 末尾记录的 `docs/agent-plugins.md` 既有严重程度表缺陷。那里记录的第二个缺陷——陈旧的 #448 注释——已由 #1121 修复（`P-52`）。

**可追溯性：** P-35、P-37、P-8、P-40、P-51；验收标准 8 依 `review-1.md` 的 **F-2** 重新界定范围，其根因发现被升级为 **OQ-16**，而非在此处决定。

---

### 需求 14：若决策 D4 维持不变时的行为

**用户故事：** 作为一名记录了 D4 的维护者，我想这份规范说明如果我拒绝推翻它会发生什么，这样「拒绝」就是一个受支持的结局，而不是一场辩论。

#### 验收标准

1. IF **OQ-1b** 的结论是 **D4** 维持不变，THEN THE pull request SHALL **以未合并状态撤回**，该结果 SHALL 记录为**「因维护者决策而未合并」**，而不是一次失败。**[review-checked]**——**早前的措辞说「未实现」，而那在 OQ-1a 授权实现、并在任何维护者答复之前就签下提交的那一刻起就变得不可达。** 一条所述结果不可能发生的需求不是保障措施；可达的结果是不合并，这正是本条现在点明的。
2. IF **OQ-1b** 的结论是 **D4** 被收窄为仅限编写，THEN：需求 1 SHALL 被删除；需求 3、5、6、7 中每一处对 `Creator_Skill` 的引用 SHALL 作废；需求 8 的验收标准 4 SHALL 只要求 `Audit_Skill`；`tasks.md` T4 中的 `SHIPPED_SKILLS` 计数 SHALL 变为 **15** 而非 16，并配一条存在性断言；`tasks.md` T5 的包内容检查与需求 8 的验收标准 8 SHALL 点名一个 skill。需求 2 至 13 SHALL 除此之外依然有效。**[review-checked]**
3. THE specification SHALL NOT 把 D4 呈现为疏忽、遗漏，或是在如今信息齐备的情况下做出的决定。**[review-checked]**
4. THE pull request SHALL NOT 在 **OQ-1b** 仍开放时被**合并**。**[review-checked]**——继续实现正是 **OQ-1a** 所决定的，因此在此禁止实现会与本文所记录的决定相矛盾。不能先于维护者发生的，是**合并**。
5. WHERE 本规范主张重新审视 D4，IT SHALL **恰好**建立在**两条**理由之上：D4 所指 skill 中缺少从零开始的触发条件，以及 museloop 所发布的任何产物都缺少对三项 Agent Skills 限制的机械强制。那条「未随包发布」的观察 SHALL 作为理由一之下的上下文出现，SHALL NOT 被呈现为第三条理由，因为它重述了 D4 的前提而不是驳倒它。**[review-checked]**
6. THE specification SHALL 记录：无论 **OQ-1b** 如何解决编写问题，理由二都成立，并 SHALL 以其收窄后的形式陈述理由二：对 1024 字符上限、500 行上限与名称正则的**机械**强制，而不是笼统的审计，因为 D4 所指 skill 的检查清单已以人工方式覆盖命名。**[review-checked]**

**可追溯性：** P-1、P-2、P-3、P-4、P-5、P-7、P-58；验收标准 2 依 `review-1.md` 的 **N-9** 扩充，验收标准 5 依 **N-2** 恢复为两条理由，验收标准 6 依 **F-1** 收窄。

---

### 需求 15：`Creator_Skill` 不在外部包上做自举验证（OQ-17 已取消）

**用户故事：** 作为本规范的读者，我想知道 creator skill 是否被自举验证过，这样「自举验证」指的是一件发生过的事，而不是一个打算。

**OQ-17 由用户于 2026-11-02 取消**（`decisions-oq17-n11.md`（用户的决策记录，保留在仓库之外；其 "Update 2026-11-02" 一节））。该决策记录写道："Dogfooding the creator skill on harness-oss is **dropped**, not deferred. In the user's words: working on a package other than museloop spreads the effort too thin, and the blog should present the cumulative museloop work (MCP Apps, AG-UI, Agent Plugins). Taking up work in an empty external package defeats that purpose." 它继续写道："No harness-oss work is planned. #1200 must not promise it. The creator skill is simply not dogfooded on an external package. The audit skill is still exercised on museloop's own packages."

**这取代了什么。** 早前几个版本估算了在外部包上对 `Creator_Skill` 做自举验证的规模，并在 2026-11-01 把它从本次 pull request 中推迟出去。那些版本带着一张在该包中测得的事实表、一份规模估算、一条底线，以及支配该工作的九条验收标准。**这些全部被退役**，因为并不存在这项工作。这些验收标准没有被重新编号为新的义务；下面三条取代了它们。

#### 验收标准

1. THE `Creator_Skill` SHALL NOT 被描述为在外部包上做过自举验证，THE specification 与 pull request SHALL NOT 承诺、排期或暗示任何外部的自举验证工作。**没有规划任何外部工作**（OQ-17，已取消，用户，2026-11-02）。
2. THE 章程偏离 SHALL 成立，且 SHALL NOT 被标记为已解决：creator 这一半按决定不做自举验证，audit 这一半则在 museloop 自家的包上运行（需求 8.10）。
3. THE specification SHALL NOT 另换一个目标来声称 creator 这一半做了自举验证，除非该替换被记录为一项新决定并附其授权来源。

**可追溯性：** OQ-17，已于 2026-11-02 取消（`decisions-oq17-n11.md`（用户的决策记录，保留在仓库之外；其 "Update 2026-11-02" 一节））；章程的第二个目标；`review-1.md` 的 **F-5**，正是它否决了「由其指导」，因此本条要求一次自举验证要么真实存在，要么被声明为不存在。

---

### 需求 16：从 AG-UI 对账中承接下来的词汇约束

**用户故事：** 作为本特性所产出的一切内容的读者，我想它的词汇与代码实际做的事情一致，这样某个词就不会承诺仓库并不具备的能力。

**AG-UI 对账报告中没有任何 Agent Plugins 相关条目。** 其中没有任何内容触及包结构、清单、内置 schema、`PIN.json`、`museloop plugin validate`、功能开关或 skill 打包，因此**本特性没有任何需求发生变化**。它承接下来的是词汇，下面是面向未来的约束。我们的文档中目前有**一处**禁用形态：`research.md:241` 处逐字出现的 #436 标题，验收标准 3 为它开了例外。要点就是让它保持只有这一处。

#### 验收标准

1. WHERE 点名那份六组件允许清单，THE 文档 SHALL 说 **"controlled generative UI"**，绝不说裸露的 "generative UI"。术语 "A2UI" 与 "declarative" SHALL 留给 A2UI 本身。
2. THE 文档 SHALL NOT 声称允许清单内的输出「renders in any AG-UI-compatible client」，也不得声称它能在每一个基于第三方 UI 框架构建的客户端中渲染。该允许清单是一个**闸门**，而 A2UI 只是一个候选目标。**支撑这一点的「`GENERATIVE_UI` 不是 AG-UI 1.0 的事件类型」被作为 `P-65` 承接，尚未引用一手来源**——它是经一次 devops 评审进入本文的，那是建议而非规范。验收标准 2 仅凭「闸门与候选目标」的推理即成立；在 `P-65` 引用 AG-UI 规范之前，该事件类型主张 SHALL NOT 被陈述为事实。
3. WHERE 某段第三方产物的引用使用了验收标准 1 或 2 所禁用的词汇，THAT 引用 SHALL 依需求 12.14 **逐字**复现，SHALL NOT 被编辑以合规。**这样的例外只有一处，而且是被点名的，而不是被断言掉的：**`research.md:241` 复现了 PR **#436 的标题**，"feat(agui): AG-UI protocol adapter + **generative UI** (L1, default-off)"，这是一段逐字提交标题中的裸露 "generative UI"。**早前一个版本点名了第二处例外——`research.md` 中对某个已安装 skill 的 description 的引用，而它并不存在：**对 `research.md` 中每一种被验收标准 1、2、4 禁用的形态做检索，只找到 #436 的标题。"renders in any" 只出现在我们自己的禁止条款里。`research.md:288` 用 "declarative" 表达的是另一个意思，是关于某个 skill description 的一条 lint 发现；它既不是引用，也不是对 A2UI 的描述，而且 `research.md` 在 pull request 之外。
4. THE `Creator_Skill`、`Audit_Skill` 与学习步骤 SHALL NOT 使用第三方 UI 框架的产品语言：**"self-improving"**、**"AI coworkers"**、**"one checkpoint"**、**"governed"**。THIS 是现实风险而非理论风险，因为该产品的 "Automatic Learning … proposes each one as a skill. Every skill is a SKILL.md" 描述了与 `Creator_Skill` 相邻的行为，借用措辞会暗示本特性并不具备的共同设计。
5. AG-UI 的修复本身**属于范围之外**，SHALL NOT 在此规定。

**可追溯性：** AG-UI 对账报告，仅以词汇形式承接；需求 12.14 治理验收标准 3。

<a id="decisions-and-what-remains-open"></a>

## 已决事项与仍未解决的问题

**用户已决定在不等待维护者答复的情况下推进 #1153。** 下面的决定
已经敲定，因此本文读起来像一份计划而不是一份问卷。每个原始问题都保留其
`OQ-n` 编号，以便可追溯性矩阵仍能解析，也让维护者看出**什么被决定了，以及依据谁的授权**。
每一行标注为 *已决* 的授权来源都是用户，经主管于 2026-10-30 转达；它们都不是维护者的答复，
也不应被当作维护者答复呈现。

### 已决

| Id | 决定 | 授权来源 |
|---|---|---|
| **OQ-1a** | **按 D4 已被推翻来推进**——构建它、提交它、呈现它。**这是用户的问题，也是唯一被决定的那一半。** pull request 正文开宗明义说明本文重新审视了 #573 的 D4 以及原因；[`## 与 #573 决策 D4 的关系`](#与-573-决策-d4-的关系) 即该段落的原文出处。**OQ-1b（维护者的问题）仍然开放，并对合并构成闸门。** | 用户，2026-10-30 |
| **OQ-2** | 不构成阻塞。理由一仅凭该 skill 自身的触发条件即成立，无论规范正文是否读过；残余限制仍记录在 D4 一节中。 | 作者，未变 |
| **OQ-3** | 保留当前名称 **`museloop-plugin`**。M4 在上游仍未决；本规范不假定它会被重命名。 | 用户 |
| **OQ-4** | `Audit_Skill` 携带一个**固定到 `PIN.json` schema 哈希的捆绑校验器**，并且**同时**在 `MUSELOOP_AGENT_PLUGINS_ENABLED` 已设置时运行 `museloop plugin validate --json`。这是方案 C。它**废止了引导式门禁的框架**：捆绑校验器才是真正的闸门，而可在仓库中复现的限制测量被并入其中。 | 用户 |
| **OQ-5** | `evals.json` 采用**对象形态**。 | 用户，采纳建议 |
| **OQ-6** | **两个 skill 都加入 `SHIPPED_SKILLS`**，因此完整的义务阶梯适用：仓库根的 `skills/`、`scripts/sync_skills.py`、重新生成的镜像，以及 `test_skill_packaging_parity.py`。 | 用户 |
| **OQ-7** | 采用**第三个 `PackageConfig`**。`museloop-contributor` 路线上的代价已经消失——#1121 **已合并**——但该决定仍基于叙述理由：包本身就是交付物。 | 用户 |
| **OQ-12** | 包命名为 **`museloop-agent-plugin-lifecycle`**。它与本规范的目录和 issue #1153 一致，因此包、规范与 issue 共用同一个字符串——这正是推荐它的可追溯性论证。`CODEBASE.md` 的 `agent-plugin/` 那一行必须**准确**写出这个名字。 | 用户，采纳建议 |
| **OQ-13** | 为 `Audit_Skill` 配一个 **`references/` 目录**；`Creator_Skill` 可选。 | 用户，采纳建议 |
| **OQ-16** | **就是那些实现提交。** 已签名（`-S`），作者为 `plauzy`，带**恰好两个 trailer**（`plauzy`、`Kiro Agent`）。**它绝不推送。** 工作停在「可以推送」为止；推送与 pull request 草稿由主管在用户批准后进行。需求 7.8 与 13.8 相应重写——门槛不再是「不提交」，而是**提交可以，推送不行**。 | 用户 |
| **OQ-17** | **已取消。** `Creator_Skill` 不在外部包上做自举验证，也不规划任何外部工作（需求 15）。这取代了 2026-10-30「对它做自举验证」的决定与 2026-11-01「推迟它」的决定。 | 用户，2026-11-02 |

### 已推迟

| Id | 状态 |
|---|---|
| **OQ-8**、**OQ-9**、**OQ-10**、**OQ-14** | **已推迟——`Blog_Post` 不在本次 pull request 范围内。** 需求 12 被标记为带理由的推迟而非删除，从而其上已完成的工作得以留存；后续的文章计划将从 AG-UI 的工作中衍生。`blog-outline.md` 留在磁盘上，不受跟踪。**需求 12.14 依然有效**，因为它治理的是引用本身而非博客。 |
| **OQ-11** | 仅供参考，未变：`research.md` 给出的截断标记是 `<!-- truncate -->`；现有六篇文章用的是 `{/* truncate */}`。留给写文章的人。 |

### 确实仍未解决

| Id | 问题 | 状态 |
|---|---|---|
| **OQ-1b** | **维护者会推翻、收窄还是维持 #573 的决策 D4？** 这正是 D4 作者必须回答的问题，而**本文没有任何内容能敲定它。** **OQ-1a** 只决定了工作继续推进并被呈现。需求 14 陈述了每种结论下的结果；其中 14.1 的结果是**以未合并状态撤回**。 | **开放——对合并构成闸门** |
| **OQ-17 范围** | **原为：**这次自举验证是按完整范围接受、按 M2+M4 的底线接受，还是作为独立特性接受？**现由用户于 2026-11-02 取消**（`decisions-oq17-n11.md`（用户的决策记录，保留在仓库之外；其 "Update 2026-11-02" 一节））：不做外部自举验证，也不规划任何外部工作。章程偏离依然成立（需求 15）。保留在此表中，是为了让早先的开放状态仍然可读。 | **已取消** |
| **OQ-15** | 记录问题的 issue。**已解决：** #1153，追踪器 #1154 的子 issue，同级 issue #1152。 | 已解决 |
| **CI 自举验证覆盖**（尚无 `OQ` 编号） | **`run.sh` 是否应扩展，使 CI 自举作业覆盖第三个包？** 目前它只覆盖到 `agent-plugin/museloop`（`P-67`），因此需求 8.12 把该声称限定为「由 `make check-agent-plugin` 在 CI 中把关」。扩展它属于新增范围，而 `record-dogfood-demo.mjs` 尚未阅读。仅作记录，不加入需求。 | **开放——需要用户决定** |
| **M1 / M2 / M4**（上游的，不是我们的） | #573 自身尚未决定、维护者待定的问题。需求 10.6 拒绝敲定 M1；需求 3.5 拒绝假定 M4；**OQ-12** 所选的名字处在 M2 也许仍会敲定的命名空间中，这一点被记录为已知风险而非已解决。 | 上游开放 |

需求 14 是**OQ-1b 仍能改变结果**的唯一之处：按 D4 已被推翻来推进，是决定去*提出*，而不是认定维护者已经同意。

`research.md:307-317` 提出八个开放问题。对应关系：其中 1 → **OQ-1a** 与 **OQ-1b**、**OQ-2**；2 → **OQ-6**、**OQ-7**；3 → **OQ-3**；4 → **OQ-4**；5 → **OQ-5**；6 → **OQ-8**（署名已解决为 `plauzy`，现随文章一起推迟）；7 → 需求 10.6 拒绝敲定 M1；8 → **OQ-10**，已推迟。

## 可追溯性矩阵

正确性属性定义在 [`design.md`](design.md) 中。

| 正确性属性 | 由什么验证 |
|---|---|
| P1 — 与 event-plugin 及迁移类 skill 的词汇不相交 | 需求 3 |
| P2 — 审计规则是 museloop 加载器检查的超集 | 需求 1、2 |
| P3 — `skills/` 与打包副本之间的镜像一致性 | 需求 7 |
| P4 — 包与全新构建逐字节相同 | 需求 8、9 |
| P5 — 闸门前置条件的可靠性，不存在悄悄空转的闸门 | 需求 1、4、8、11 |
| P6 — 声称诚实，没有超出其证据的断言 | 需求 2、3、5、10、11、12 |
| P7 — 净新增的安全性，不出现双目录安装 | 需求 6 |
| P8 — 在决策 D4 下的可逆性 | 需求 14 |

| 交付物 | 由哪些需求规定 |
|---|---|
| `Creator_Skill` | 需求 1、3、5、6、7 |
| `Audit_Skill` | 需求 2、3、4、5、6、7 |
| `Dogfood_Package` | 需求 8、9、10 |
| ~~`Blog_Post`~~ —— 已推迟 | 需求 12，保留为带理由的推迟 |
| 跨切面的闸门与边界 | 需求 11、13、14 |
| ~~在外部包上对 `Creator_Skill` 做自举验证~~ —— 已取消 | 需求 15 记录该决定 |
| 从 AG-UI 对账中承接的词汇 | 需求 16 |

| 开放问题 | 被哪些需求引用（而非被其解决） |
|---|---|
| OQ-1a（已决）、OQ-1b（开放）、OQ-2 —— 决策 D4 | 需求 1、2、14 |
| OQ-3 —— M4 重命名 | 需求 3 |
| OQ-4 —— 校验器选择 | 需求 4、11 |
| OQ-5 —— evals 形态与运行器修复 | 需求 5、13 |
| OQ-6 —— wheel 发布，**已决** | 需求 7 |
| OQ-7、OQ-12 —— 包的位置与名称，**两者均已决** | 需求 8、10 |
| OQ-8、OQ-9、OQ-10、OQ-11、OQ-14 —— 博客细节 | 需求 12 |
| OQ-13 —— `references/` 布局 | 需求 1、2、9 |
| OQ-16 —— 提交范围 | 需求 13 |
| OQ-17 —— 对 creator skill 做自举验证，**已取消（用户，2026-11-02）** | 需求 1、8、15；以及章程偏离一节 |
