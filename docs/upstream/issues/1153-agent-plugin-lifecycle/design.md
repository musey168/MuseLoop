# 设计文档：`museloop-agent-plugin-lifecycle`

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

> **Issue 归属：** [#1153](https://github.com/musey168/museloop/issues/1153) · **父跟踪项：** [#1154](https://github.com/musey168/museloop/issues/1154) · **同级：** [#1152](https://github.com/musey168/museloop/issues/1152)
> **需求：** [`requirements.md`](requirements.md) —— 以 `Requirement N.M` 形式引用，与 #573 测试套件使用的惯例一致。
> **事实权威：** `research.md`。来源行 `P-1`…`P-78` 位于 `requirements.md` 中。
> **已评审：** `review-1.md` —— 六条阻断性与十五条非阻断性发现均已采纳。后续轮次记录在 `review-2.md`、`review-6.md` 与工作状态文件中，均在 pull request 之外；第 6 轮那条阻断性发现 **R6-B-1** 也已采纳。
> **状态：** **OQ-1a**（推进）与 **OQ-16**（提交但不推送）**已由用户决定**。**OQ-1b** —— 维护者对 D4 的否决/收窄/维持 —— **仍未决，它门控的是合并而非工作本身**。需求 14 陈述了各种裁定下的结果；在「D4 维持」的情形下，该 pull request 将被撤回且不合并。

## 概述

两个新技能加一个交付它们的包。写一篇介绍如何构建它的文章**推迟到本 pull request 之外**（**OQ-8**–**OQ-10**、**OQ-14**）。

`museloop-agent-plugin-creator` 把一位贡献者从一个空目录带到 Agent Plugins 1.0.0 包，而 museloop 自己的校验器会判定它可加载。`museloop-agent-plugin-audit` 针对内嵌 schema **以及** museloop 所交付的一切都没有强制执行的三条 Agent Skills 限制，对既有包做机械检查。`Dogfood_Package` 交付这两个技能，由 museloop 的构建器构建，并且**由它自己携带的一个技能来审计**。

设计难点不在技能文本，而在四条各自会让某个显而易见的做法失效的约束：

1. **编写这一半是有争议的。** D4 否决了它（`P-1`）。审计这一半在 D4 的前提下依然成立，但只以收窄的形式成立（见下文）。
2. **museloop 交付的校验器做的事比看上去少。** `museloop plugin validate` 只检查技能的 `name`/`description` 非空以及目录名等于 `name`（`P-4`）。名称正则、1024 字符的 description 上限与 500 行的正文上限，在 museloop 随包交付的任何地方都没有被强制执行（`P-5`、`P-7`）。一个只是包一层 `museloop plugin validate` 的审计技能将毫无增量。
3. **有两道闸门除非专门处理否则是空的。** 当 `MUSELOOP_AGENT_PLUGINS_ENABLED` 未设置时，`museloop plugin validate` 以退出码 1 结束，输出拒绝文本而**没有 JSON**（`P-28`）—— 因此仅凭退出状态无法区分「变量缺失」与「真实发现项」，判别方式必须是「stdout 能否解析为 JSON」（需求 4.8）。而章程假定为一道闸门的 harness-oss 校验器，硬编码了自己的根目录并忽略 argv（`P-8`）。
4. **第一道闸门依赖于这个功能本来要填的那个洞。** 唯一检查那三条限制的脚本是 `validate_skills.py`，它位于一个来源不明的、非仓库跟踪的已安装技能里（`P-11`、`P-14`）。`review-1.md` 的 **F-3** 抓到了由此产生的矛盾：需求 6 称源技能「只是设计输入」，而阶梯却跑着它们的脚本。由 **OQ-4** 解决：这些限制改为**直接可测量**，闸门 1 则是 `Audit_Skill` 自带的校验器，于是「引导」这层说法被废止（需求 11.9）。

## 目标

- 用一个交付到本仓库中的产物，堵上那条收窄后的、有证据支撑的缺口。
- 让「自食其力」这一说法可以由一条命令证明，并观察其退出状态。
- 让两个新技能的**词汇**与事件插件技能、迁移技能互不相交。
- 把每一道闸门都标注为「已观察」或「未观察」，绝不另作声称。

## 非目标

- 修复 `run_trigger_evals.py` 在列表形态 eval 文件上的崩溃，或它那个未被使用的 `httpx` 依赖（`P-35`、`P-37`）。需求 13.1、13.2。
- 泛化 harness-oss 校验器（`P-8`）。需求 13.3。
- 落实 #573 的 **M4** 改名（`P-40`）。需求 13.4。
- 解决 #573 的 **M1** 分歧（`P-51`）。需求 13.5。
- 退役、改名或编辑已安装的 `museloop-skill-creator` / `museloop-skill-audit`（`P-11`）。需求 6.4。
- **在规格阶段的任何提交或推送，以及任何推送。** **OQ-16** 已决定：实现阶段提交、带签名、永不推送；推送与草稿 pull request 由主管在用户批准后进行。

## 术语

**绝不要写不带限定的「plugin」。** museloop 有两套互不相关的系统共用这个词（`research.md:22-42`），而 `review-1.md` 的 **N-11** 发现本文档有两处违反了自己的规则。这两处已在本修订中修好。

| 术语 | 含义 | museloop 代码 | 文档 |
|---|---|---|---|
| **Agent Plugin** | 一个符合 Agent Plugins 1.0.0 的可移植技能目录，可选地带 MCP server | `src/museloop/agent_plugins/`、`scripts/build_agent_plugin.py`、`agent-plugin/` | `docs/agent-plugins.md` |
| **event plugin** | 一个在 `museloop-server` 内运行的 Python 包，响应生命周期事件 | `src/museloop/plugins/` | `docs/plugins.md` |
| **Agent Skill** | 一个 `SKILL.md` 目录，两个新技能操作的基本单位 | `skills/`、`src/museloop/skills/` | `docs/skills.md` |

## 与 #573 的关系

| 决策 | 状态 | 影响 |
|---|---|---|
| **D4** —— museloop 的 agent 插件编写技能不在范围内（`P-1`） | **针对本功能记录了三次** | 门控的是**合并**，不是工作本身。**OQ-1b**；需求 14 |
| **M1** —— CLI 动词 | 仓库内部自相矛盾（`P-51`） | 本设计使用 `museloop plugin validate`，因为那才是今天真正在跑的东西（`P-29`），同时拒绝断言 M1 已敲定。需求 10.6 |
| **M2 / M4** —— 扩展命名空间与技能改名（`P-40`） | 未决 | 新技能目前命名为 `museloop-plugin`（**OQ-3**），包名可能会抢先占用该命名空间（**OQ-12**） |

**D4 在 `requirements.md` 中被正面处理**，且只基于两个理由（需求 14.5）。两者都在评审后做过修订：

- **理由 1** 现在是 `OBSERVED (direct)`：D4 点名的那个技能**没有从零起步的触发场景** —— 它的描述与正文在每一个从句里都预设了一个已存在的插件（`P-3`）。那条「未交付」的观察（`P-57`）被放在这个理由之下作为**背景**，而不是作为第三个理由，因为它复述的是 D4 的前提而非推翻它：`573/design.md:1172` 早已指向外部的 `agent-plugins-example` 包。
- **理由 2 比第一版声称的更窄。** `review-1.md` 的 **F-1** 指出，早期的措辞 —— 一个「没有既有技能填上」的审计缺口 —— 可以被本规格自己引用的那个 fixture 反驳：它的 `references/validation-checklist.md` 手工覆盖了命名，而它的描述声称有审计触发场景（`P-58`）。留存的理由是**机械强制**：30 个人工复选框不是一道被强制执行的检查，而且那份清单**既没提** 1024 字符上限，**也没提** 500 行上限。

## 架构

```mermaid
flowchart TB
    subgraph authoring["Authoring (contested by D4)"]
        direction TB
        CS["museloop-agent-plugin-creator"]
        CS -->|"writes"| PKG["Candidate Agent Plugin<br/>plugin.json + skills/ + optional mcp.json"]
    end

    subgraph auditing["Auditing (narrowed gap survives D4)"]
        direction TB
        AS["museloop-agent-plugin-audit"]
        PKG -->|"read by"| AS
        AS -->|"findings by severity"| REP["Audit report"]
    end

    MUSELOOPV["museloop plugin validate<br/>(gated: MUSELOOP_AGENT_PLUGINS_ENABLED)"]
    LIM["Three limits:<br/>name regex, desc 1024, body 500"]
    CHK["D4 skill's validation-checklist.md<br/>30 human checkboxes"]

    PKG -->|"manifest vs vendored schema;<br/>skill = non-blank name/desc + folder==name"| MUSELOOPV
    AS -->|"MECHANICALLY checks"| LIM
    MUSELOOPV -.->|"does NOT check"| LIM
    CHK -.->|"covers naming MANUALLY;<br/>silent on 1024 and 500"| LIM

    style LIM stroke-dasharray: 5 5
    style CHK stroke-dasharray: 3 3
```

两条虚线正是本设计存在的理由，而第二条是在评审后补上的：既有方案只手工覆盖了部分地面。

### 创建顺序

构建器会为它在规范来源找不到的技能抛出一个构建错误（`P-18`），而包中提交的是逐字节相同的副本（`P-16`）。依赖顺序是固定的。

```mermaid
flowchart LR
    A["skills/museloop-agent-plugin-creator/<br/>skills/museloop-agent-plugin-audit/<br/>(canonical source)"]
    B["SHIPPED_SKILLS<br/>scripts/sync_skills.py"]
    C["src/museloop/skills/<br/>(generated mirror, git-tracked)"]
    D["PackageConfig<br/>scripts/build_agent_plugin.py"]
    E["agent-plugin/&lt;pkg&gt;/skills/<br/>(committed byte copies)"]
    F["CODEBASE.md agent-plugin row"]
    G["test_packages.py<br/>real-pipeline install"]

    A -->|"required first (P-18)"| D
    A -->|"opt-in (OQ-6)"| B
    B -->|"sync_skills.py"| C
    D -->|"build_agent_plugin.py"| E
    D -->|"iff third package (P-22)"| F
    E -->|"must be added (P-63)"| G
```

最后那条边是按 `review-1.md` 的 **N-13** 补上的：真实流水线安装测试只对既有的两个包做参数化，并断言已安装集合恰好等于那两个（`P-63`），因此除非扩展那个测试，测试套件永远不会安装第三个包。

### 一个技能如何触达用户 —— 是分类法，不是清单

把这件事正确地枚举出来很重要，因为早先的一个修订是从*交付*界面推导它的搜索集合的，因此漏掉了一类。三类，按「用户会怎么得到这个技能」来划分：

| 类别 | 界面 | 示例 |
|---|---|---|
| **(a) 通过安装或升级 museloop 获得** | `SHIPPED_SKILLS`；被跟踪的 wheel 镜像；`init.py` 中的 `seed_default_skills` / `SKILL_RENAMES` | 14 个随包技能中的任意一个 |
| **(b) 通过安装别的东西获得** | 一份 `PackageConfig` 白名单及其已提交的包副本，经由 `museloop plugin add`；对一个 `skills/` 目录执行 `museloop skills add`；以受管符号链接的方式把插件投影进存储 | `revive-oss-pr` 的技能，被符号链接进存储（`P-54`） |
| **(c) 被演练但从未被获得** | 某个测试或 fixture 路径加载或交付了该技能，而没有任何用户得到它 | **#573 需求 23.5** 要求安装器把规范示例的技能交付给至少一个 provider（`P-60`） |

正是第 (c) 类让「museloop 不把它交付给任何人」这句话是错的：第 (c) 类让「museloop 能交付这个技能」为真，同时让「没有任何安装会获得它」也为真。把 (b) 与 (c) 混为一谈，就会让一个关于 museloop 交付了什么的主张被某个测试证伪。

**还有一条限定条件该放在这里而不是被埋掉：** `migrate-agent-plugin` 同时属于第 (b) 类和第 (c) 类，因为 museloop 的安装器会把它**投影**进存储与技能目录（`P-59`）。一位走 D4 文档路线的用户会经由 `museloop plugin add` 得到它。「没有激活之争」只在**默认**安装下才成立 —— 这恰恰是需求 3.8 的边界属于预防性而非多余的原因。

## 组件与接口

### 1. `Creator_Skill` —— `skills/museloop-agent-plugin-creator/`

```text
skills/museloop-agent-plugin-creator/
├── SKILL.md            # ≤1024-char description, ≤500-line body
└── evals/evals.json    # object shape; ≥5 should-trigger, ≥5 should-not-trigger
```

一个 `references/` 目录是 **OQ-13**；在这里是可选的，对审计技能则推荐有。`scripts/` 目录被刻意不定规：源技能里的 `scaffold_skill.py` 生成的是 *Agent Skill*，不是 Agent Plugin，而一个新的脚手架工具唯一的消费者就是它自己。

正文陈述内嵌 schema 中的 manifest 契约（`P-23`、`P-24`、`P-25`），并在告诉读者去校验的地方，写明闸门前置条件，包括该取值会被剥离并转为小写（`P-27`），以及未设置的闸门不输出 JSON（`P-28`）。

### 2. `Audit_Skill` —— `skills/museloop-agent-plugin-audit/`

审计的价值在于一种**机械的**超集关系。下表是技能正文以它开篇的那张表，现在它多出评审后加上的第三列：

| 检查项 | `museloop plugin validate` | D4 技能的清单 | `Audit_Skill` |
|---|---|---|---|
| Manifest 对照内嵌 schema | 是（`P-23`） | 手工（`P-58`） | 报告它 |
| 技能 `name`/`description` 非空 | 是（`P-4`） | 部分（`P-58`） | 是 |
| 目录名等于 frontmatter `name` | 是（`P-4`） | 手工，`:22`（`P-58`） | 是 |
| Agent Skills **名称正则** | **否**（`P-5`） | 手工，`:13`/`:22`（`P-58`） | **是，机械地** |
| Description ≤ **1024** 字符 | **否**（`P-5`） | **未提及**（`P-58`） | **是，机械地** |
| 正文 ≤ **500** 行 | **否**（`P-5`） | **未提及**（`P-58`） | **是，机械地** |
| 非法技能被跳过而非致命 | 是（`P-4`） | `:25` 提到独立性 | 报告这一区别 |

两条诚实性约束是结构性的。`museloop plugin validate` 是否**接纳**一个超限技能，在 T3 跑起来之前一直只是推断；**T3 对两个长度上限观察到了**（`P-6`），而名称正则与 64 字符界限仍是推断，因此需求 2.7 允许对前两项引用 T3，对其余要求写「推断」。而需求 2.11 禁止声称没有既有方案审计过 Agent Plugin —— 那份清单确实审计了，只是手工做的。

### 3. 自带的校验器 —— **已决定，OQ-4：方案 C**

| 方案 | 依赖 | 检查那三条限制？ | 成本 |
|---|---|---|---|
| **A.** 包一层 `museloop plugin validate --json` | 一次 museloop 安装**加上**一个真值性的 `MUSELOOP_AGENT_PLUGINS_ENABLED`（`P-27`、`P-28`） | **否**（`P-5`）—— 挫败了这个技能的目的 | 最低 |
| **B.** 打包一个固定到 `PIN.json` 哈希的脚本 | Python 加一个 PEP 723 依赖；不碰 museloop 界面、不走网络（`P-26`） | **是** | 需要与固定版本保持同步的第二个校验器 |
| **C.** 两者都做，分别报告 | 并集 | 是 | 最高 |

**已决定：C**（用户，2026-10-30）。单靠 A 无法满足需求 2.4。单靠 B 则丢掉了 museloop 自己的合规裁决。分开报告能保持两个非零退出码可区分，而需求 4.8 现在**机械地**要求这一点 —— 判别方式是 stdout 能否解析为 JSON，因为两种情况下退出码都是 1。

方案 B 还**取代了引导闸门**（需求 4.9、11.9）。这就是 `F-3` 矛盾的解决：一旦有一个仓库跟踪的脚本检查这些限制，阶梯就不再依赖一台机器上某个来源不明的脚本。

**打包的 schema 副本，点名出来以免被误认为漂移**（`P-74`）。校验器自带一份与内嵌 schema 逐字节相同的副本，放在 `skills/museloop-agent-plugin-audit/schemas/1.0.0/`，并在任何一份副本的哈希与其内嵌固定值不符、或它在自己之上发现的某份 museloop `PIN.json` 与之不一致时拒绝运行（退出码 2）。因此 `src/museloop/schemas/agent_plugins/1.0.0/` 里的字节现在有**更多副本**：`skills/` 下的、T4 的 wheel 镜像 `src/museloop/skills/museloop-agent-plugin-audit/schemas/` 下的、以及 T5 的包 `agent-plugin/museloop-agent-plugin-lifecycle/skills/museloop-agent-plugin-audit/schemas/` 下的。每一份都在运行时对照固定值检查，且没有一份是权威；内嵌副本与 `PIN.json` 仍然是权威（需求 9.8）。重新内嵌 schema 必须同时重新打包技能的那份副本，否则校验器拒绝运行 —— 这正是预期的失败方式。

**退出码与 museloop 的对比**（`P-76`）。校验器对任何发现项都退出 1，包括 museloop 评为 WARNING 的那些。因此在一个未知的顶层键上，它退出 1 而 `museloop plugin validate` 退出 0。这是退出码契约，而不是对该发现项有分歧。

源技能中被观察到的缺陷带来两条约束：PEP 723 块必须只声明脚本真正 import 的东西（`P-37`），且不得引用自己没有产出的产物（`P-56`）。

### 4. `Dogfood_Package` —— 位置 **OQ-7**，名称 **OQ-12**

| | **A. 第三个 `PackageConfig`**（推荐） | **B. 扩展 `museloop-contributor`** | **C. `harness-oss`**（否决） |
|---|---|---|---|
| 构建器改动 | 向 `PACKAGES` 追加一个新的 `PackageConfig`（`P-15`） | 一行白名单 | 无可用方案 |
| 与在途工作冲突 | 无 | ~~与开启中的 PR #1121 冲突~~ —— **已解决：#1121 已合并为 `00611d11`**（`P-21`） | 无 |
| `CODEBASE.md:53` | **必须**编辑（`P-22`） | 无义务 | 不适用 |
| `test_packages.py` | **必须**在每一个点名恰好两个包的位置扩展，而不只是安装测试（`P-63`、`P-69`；需求 8.11） | 已覆盖 | 不适用 |
| 落在这个功能的闸门之内 | 是 | 是 | **否** |
| 能在那里被校验 | 是 | 是 | **否**（`P-8`） |
| 远端姿态 | `origin` plauzy，`upstream` musey168 | 相同 | 只有 `origin`，**没有 `upstream`** |
| 在给 musey168 的 PR 里？ | 是 | 是 | **否** |
| 叙述 | **最强**：这个包就是交付物，并由它交付的技能来审计 | 较弱 | 不适用 |

**已决定：A，第三个名为 `museloop-agent-plugin-lifecycle` 的 `PackageConfig`**（**OQ-7**、**OQ-12**）。B 的在途冲突成本**已经消失** —— #1121 已合并为 `00611d11` —— 所以这个决定如今只站在叙述性的理由上：这个包就是交付物，而且它的名字与本规格的目录和 issue #1153 一致，于是包、规格与 issue 共用同一个字符串。被移除的成本是被记录而不是被抹掉，这样任何读到早期修订的人仍能读懂这个决定的推理。

**构建流程与 CI 声明，来自发布路径上的发现。** 在固定的版本上、进程内、只构建一次新包：`build_package(config, committed_package_version(), PACKAGES_DIR)`，然后 `make check-agent-plugin`。**绝不要用 `make agent-plugin`**，它会按 `pyproject.toml` 的版本重建所有包并移动固定值。陷阱在于 `committed_package_version()` 会读取 `PACKAGES` 中的每一项，所以一旦第三个配置被追加、而它的目录还不存在，它就返回 **`None`**，随后 `--check` 回退会把每个包都报告为 `CONTENT DIFFERS`（`P-68`）。要在追加之前取版本，或从既有的两个 manifest 中取，并断言它是 `2.5.3`（需求 8.13）。在 CI 中这个包**由 `make check-agent-plugin` 把关**，且**不做自食其力验证**：`agent-plugins-dogfood` 作业只通过 `run.sh` 抵达 `agent-plugin/museloop`（`P-67`；需求 8.12）。发布作业、`--require-bounded-client` 与 `--require-current-pin` 对第三个包无需改动（`P-70`）。

**评审后修正的一个声明。** 早先的一个修订说这个包是「由它所携带的技能产出的」。不是 —— 它由 `build_agent_plugin.py` 产出（需求 8.1）。`review-1.md` 的 **F-5** 抓到了这个过度声称。站得住的版本是**由**它所携带的技能**审计**，需求 8.10 现在把这规定为一个实际的任务步骤，而不是一句描述。

**以及那个后果，被记录而不是被留着隐含：** 只有审计这一半在本 pull request 自己的产物范围内做自食其力验证。`Audit_Skill` 在 T6 中针对该包运行；`Creator_Skill` **不**在外部包上做自食其力验证，**这是决定**：**OQ-17** 被放弃（用户，2026-11-02；需求 15），并且不计划任何外部工作。章程的第二个目标点名了两者，所以这个偏离是成立的 —— 在 `requirements.md` 的「Charter deviation: only the audit half is dogfooded (OQ-17 dropped)」一节中连同两条本可用但被否决的粉饰路径一并完整陈述。`review-2.md` 确认否决「由……引导」是对的，因为没有任何任务能让它为真；同样的理由也是为什么没有为凑出编写那一半而杜撰任务。

**C 被否决**，逐字带着与惯例调和的取舍：在阶梯的每一道闸门之外、没有 `upstream` 远端，而且给 musey168 的 pull request 根本不会包含自食其力的产物。再加上它的校验器**无法校验一个 museloop 包**（`P-8`）—— 即便从 museloop 工作树以 `agent-plugin/museloop` 为参数运行，它仍然报告 harness-oss 自己的包并退出 0。

### 5. `Blog_Post`

需求 12 只规定被机械强制的那些性质。**内容结构属于 `blog-outline.md`**，由另一个席位拥有（需求 12.10）。

`docusaurus.config.ts:64-66` 中的三处设置会抛错（`P-42`）：`onInlineAuthors`、`onInlineTags`、`onUntruncatedBlogPosts`。标记必须是 `{/* truncate */}`（`P-43`）—— 在 MDX 里 HTML 注释不是注释，会被渲染成可见文本。

**解决的一个矛盾。** `review-1.md` 的 **F-6** 发现需求 12.10 与 12.11 无法调和：12.10 把内容交给大纲，而大纲会发布 trailer 计数与闸门输出，正是 12.11 那个一刀切的计数禁令所禁止的 —— 而章程*又要求*那个作者身份声明引用重新计数后的 trailer。12.11 现在禁止把计数当作**投入或规模的度量**，但允许带日期与分母的 trailer 重新计数，以及某个闸门的原样输出。

## 正确性属性

### P1 —— 词汇不相交

两个新技能**靠词汇**就能与事件插件技能、迁移技能区分开，而这正是标准可以检查的东西。这个属性被刻意**不**写成激活属性：不存在 provider 层面的激活测试（`P-36`），所以在这里一个激活声明将无法被证伪。

评审后的两处细化。二元组「agent plugin」**不是**安全的区分词汇 —— `museloop-plugin` 的描述里通过「museloop」同时包含了这两个词（`P-39`），而启发式会做词干化。因此需求 3.2 点名了 `plugin.json`、`mcp.json` 与 `manifest`。而需求 3.10 记录了 `migrate-agent-plugin` 的边界**根本无法做闸门检查**，因为该启发式只把一个技能与被扫描目录中已有的技能作比较，而 `test/` 里的 fixture 永远不在 `skills/` 中。

**验证：需求 3.1、3.2、3.3、3.4、3.5、3.7、3.8、3.9、3.10**

### P2 —— 审计规则是超集

`Audit_Skill` 检查的每一条规则都**机械地**包含了 museloop 加载器遗漏的那三条限制。如果做不到，审计相对既有闸门就没有任何增量，这个功能的理由也就消失了。

**验证：需求 1.4、2.3、2.4、2.5、2.11**

### P3 —— 镜像一致性

对每一个 `SHIPPED_SKILLS` 条目，`skills/<name>/` 与 `src/museloop/skills/<name>/` 保持一致（`P-19`、`P-31`）。用文件系统命令检查，而不是 `git ls-files`，因为镜像在它的任务提交之前是未暂存的，而每一项检查都跑在那次提交之前（**OQ-16** 已决定；需求 7.8）。

**验证：需求 7.1、7.2、7.3、7.4、7.8**

### P4 —— 包字节一致

已提交的包字节与一次全新构建相同，包括每一份技能副本与 `references/` 子目录。`--check` 退出 0（`P-30a`）；陈旧的副本会报告内容不同，正如 #1121 的红灯阶段所记录的（`P-17`）。

**验证：需求 8.1、8.4、9.1、9.2、9.3、9.4、9.5**

### P5 —— 闸门前置条件的可靠性

任何闸门都不能因为与它声称要测量的东西无关的原因而通过或失败。三种隐患：未设置的闸门变量以退出码 1 结束，既没有合规结果也没有 JSON（`P-28`）；harness-oss 校验器会静默校验另一个包（`P-8`）；而一项 `git` 检查可能读到没有任何提交产出过的状态（`review-1.md` 的 **F-2**）。一道无法把这些与真实发现项区分开的闸门比没有闸门更糟，因为它的退出码看起来很权威。

**验证：需求 1.8、4.2、4.6、4.8、4.9、7.8、8.8、8.9、11.3、11.5、11.6、11.9**

### P6 —— 声明的诚实性

本功能产出的任何文档，都不得声称超过其证据所能支撑的内容。点名的情况：museloop 对超限**名称**的处理是推断的，而它对超长 description 或正文的接纳是观察到的（`P-6`、T3）；museloop 对未知 manifest 键的处理取决于它处在什么位置（`P-72`）；触发 eval 分数衡量的是某个指定目录里的一个关键词启发式（`P-36`）；Docusaurus 构建没有在本地跑过，只在 CI 里被强制执行（`P-47`、`P-62`）；兄弟构建器的那些 flag 是被阅读而非被运行（`P-30b`）；以及 front matter 在六篇中的五篇里是四个键，而不是六个（`P-46`）。

**验证：需求 2.7、3.6、5.5、5.7、5.8、10.8、11.1、11.7、11.8、12.2、12.8**

### P7 —— 净新增的安全性

这次改动新增两个技能目录、不重命名任何东西，因此 `seed_default_skills()` 不会让一个升级后的安装同时持有新旧两个文件夹，而 `SKILL_RENAMES` 保持原样（`P-20`）。

**验证：需求 6.1、6.2、6.3、6.4、6.5、6.7、6.8**

### P8 —— D4 下的可逆性

规格在 **OQ-1b** 的三种裁定下都能得出正确结果，包括该 pull request **被撤回且不合并**的那种。**早先的措辞是「未实现」，而 OQ-1a 让这一措辞无从抵达** —— 实现与带签名的提交如今先于任何维护者答复，因此唯一可抵达的不利结果是不合并。需求 14.2 现在点名了在收窄路径下会变化的每一项标准与每一处计数，而 `review-1.md` 的 **N-9** 认为早先写得不够。

**验证：需求 14.1、14.2、14.3、14.4、14.5、14.6**

## 左移闸门阶梯

**按 `review-1.md` 的 **F-4** 分成「已观察」与「未观察」**，该发现指出阶梯破坏了需求 11.1 —— 恰恰是这个功能要兜售的那条性质。

### 在 `556726a4` 上观察到 —— **未在 `00611d11` 或 `27311798` 上重新运行**

**这些退出状态是在更早的基线上测得的，并未在 `00611d11` 或当前基线 `27311798` 上重新核实。** #1121 移动了 `scripts/build_agent_plugin.py` 中的行号并改动了 `test/agent_plugins/test_packages.py`，而闸门 7 会统计它，所以尤其闸门 7 的「169 passed」是一个已经不存在的代码树上的数字。**如今一个准确的标注比一个反正还得重新核实才有用的数字更有价值** —— 重新运行它们是 `oss-dev` 在各个波次中的工作，而每道闸门的验收标准都要求在当时运行。

| # | 闸门 | 命令 | 观察结果 | 能抓住 |
|---|---|---|---|---|
| 2 | 镜像漂移 | `uv run python scripts/sync_skills.py --check` | **0** —— 「OK: 14 shipped skills are in sync.」（`P-31`） | `SHIPPED_SKILLS` 被编辑却没有重新生成镜像 |
| 3 | Schema 固定 | `uv run python scripts/vendor_agent_plugins_schemas.py --check` | **0** —— 「OK (local): 2 vendored Agent Plugins 1.0.0 schemas match PIN.json」（`research.md:188`） | 内嵌字节与 `PIN.json` 漂移 |
| 4 | 包漂移 + 合规性 | `uv run python scripts/build_agent_plugin.py --check` | **0**（`P-30a`） | 陈旧的已提交技能副本；白名单 ≠ 发现的技能；某个包不可加载 |
| 5 | 校验每个包 | `MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate ./agent-plugin/<pkg>` | **0**（`P-29`） | 已提交包中的 manifest 或技能缺陷 |
| 5b | **负控制** | `MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate ./test/agent_plugins/fixtures/corpus/manifest-missing-name` | **1** —— FATAL `manifest.invalid`（`P-29`） | 闸门 5 已经变得无法失败 |
| 5c | **闸门关闭演示** | `env -u MUSELOOP_AGENT_PLUGINS_ENABLED uv run museloop plugin validate ./agent-plugin/museloop` | **1** —— 拒绝输出，**无 JSON**（`P-28`） | **什么都不抓。** 见下方注记 |
| 6 | Markdown 链接 | `uv run python scripts/validate_markdown_links.py` | **0**（`P-33`） | 本目录中的断链或断片段 —— `docs/issues/` **不在**排除之列 |
| 7 | 定向测试 | `uv run pytest -q -p no:cacheprovider test/agent_plugins/test_packages.py test/agent_plugins/test_schema_pin.py test/agent_plugins/test_conformance_corpus.py test/test_museloop_contributing_skill_accuracy.py` | **0** —— 「169 passed in 147.36s」（`P-34`） | 包不变量、固定值、合规语料库、被引用技能存在的守卫 |

**可运行的形式都在这里，这一块是权威。** 上表只是摘要；下面这些命令才是你要复制的。按需求 10.9，可执行内容应当放在围栏代码块里，绝不放在表格单元中 —— 表格单元里的 `|` 必须转义成 `\|`，而本平台的 grep 会把它读成**字面竖线**，于是单元格的源文本并不是它的可运行文本；渲染器会把 `\|` 反转义，所以渲染出来的页面看着可运行，而读者打开源文件复制到的却不是 —— 因此测试标准是：按它在源文件里的样子、在读者会粘贴进去的 shell 下运行这条命令。当前没有任何单元里含竖线，所以今天没有被破坏；这个隐患是潜伏的，而这一块把它消除掉，而不是指望没人去加一个。

```bash
# 1  — skill limits (to execute; the bundled validator does not exist yet).
#      NOTE --skills-dir: skills/ is not a package root, it holds an inert
#      skills/plugin.json with no $schema, so a package-root call would reject it.
uv run --script skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py --skills-dir skills/

# 2  — mirror drift
uv run python scripts/sync_skills.py --check

# 3  — schema pin
uv run python scripts/vendor_agent_plugins_schemas.py --check

# 4  — package drift + conformance
uv run python scripts/build_agent_plugin.py --check

# 5  — validate each package (repeat per package directory)
MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate ./agent-plugin/museloop
MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate ./agent-plugin/museloop-contributor
MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate ./agent-plugin/museloop-agent-plugin-lifecycle

# 5b — negative control: a FATAL finding must exit non-zero
MUSELOOP_AGENT_PLUGINS_ENABLED=1 uv run museloop plugin validate \
  ./test/agent_plugins/fixtures/corpus/manifest-missing-name

# 5c — gate-off demonstration: exits 1 and emits NO JSON. Catches nothing; it
#      demonstrates the refusal. The discriminator is "stdout parses as JSON".
env -u MUSELOOP_AGENT_PLUGINS_ENABLED uv run museloop plugin validate ./agent-plugin/museloop

# 6  — markdown links (covers docs/issues/, which is not excluded)
uv run python scripts/validate_markdown_links.py

# 7  — targeted tests, exactly as observed, -p no:cacheprovider included
uv run pytest -q -p no:cacheprovider \
  test/agent_plugins/test_packages.py \
  test/agent_plugins/test_schema_pin.py \
  test/agent_plugins/test_conformance_corpus.py \
  test/test_museloop_contributing_skill_accuracy.py

# 8† — NOT a gate: a local measurement only. Its script lives solely in the
#      installed skills store, so listing it as a gate would break Requirement
#      11.9. No acceptance criterion depends on it.

# 9  — docs site build (not run locally; enforced by gh-pages.yml on pull_request)
cd docusaurus && npm ci && npm run typecheck && npm run build
```

闸门 7 现在带上了 `-p no:cacheprovider`，而第一版漏掉了它 —— 使得写下来的命令与实际观察到的那个不完全一致（`review-1.md` 的 **N-8**）。

### 不可在仓库复现，或未观察

| # | 闸门 | 命令 | 状态 | 在别处被强制执行吗？ |
|---|---|---|---|---|
| **1** | **技能限制** —— `Audit_Skill` 的**自带校验器**，固定到 `PIN.json` 哈希（**OQ-4**，已决定） | `uv run --script skills/museloop-agent-plugin-audit/scripts/validate_agent_plugin.py --skills-dir skills/` | **待执行** —— 它还不存在；需求 1.10、2.9、11.9 都建立在它之上。**`tasks.md` 的 T5「必须通过的命令」会运行它**，在 `--skills-dir` 模式与包模式下都跑，并要求退出 0；T2 规定了 `--skills-dir` 契约（评审 6，**R6-B-1**）。`27311798` 上 `skills/` 中的每个技能在直接测量时都通过那五条限制，所以这道闸门能过。**注意模式标志：** `skills/` *不是* 包根 —— 它持有 `skills/plugin.json`，一个没有 `$schema` 的惰性 proto-manifest —— 因此以包根方式调用会拒绝它（需求 4.3） | 否，但它不需要仓库之外的任何东西 |
| 8† | 逐技能的触发 eval —— **是一次本地测量，不是一道闸门** | `… run_trigger_evals.py -- --skill <name> <dir>` | **从未在这些技能上运行过。** 7/10 这个数字是*已安装的* `museloop-skill-creator` 在 `$S` 中测得的（`P-38`） | 否 |
| 9 | 文档站点构建 | `cd docusaurus && npm ci && npm run typecheck && npm run build` | **未运行**（`P-47`） | **是** —— `gh-pages.yml:30` 在 `pull_request` 上为 `docusaurus/**` 构建，构建步骤在 `:69`（`P-62`） |

### 表格承载不了的三条注记

**闸门 1 现在是一个仓库跟踪的校验器，这是解决矛盾，而不是记录矛盾。** 需求 6.2 称源技能「只是设计输入」，而早先的阶梯却跑着它们的 `validate_skills.py`，并且有两条验收标准依赖它 —— 于是那些标准无法从一次全新克隆中测试。**OQ-4 的决定彻底废止了那种说法：** `Audit_Skill` 交付自己的校验器，固定到同样的 `PIN.json` 哈希，它就是闸门 1。那一行独立的「仓库可复现的限制」并入了它。这些限制仍可用一行 `pyyaml` 直接测量，所以需求 1.10 与 2.9 在校验器存在**之前**就可测试，且从不依赖一个仓库里没有的脚本。需求 6.8 那一行依然成立：「只是设计输入」管的是新技能的**内容**，而不是一个人能否在本地跑一个脚本。

**闸门 5c 什么都不抓，而第一版的表格却声称相反。** 它无论有没有问题都退出 1，因此它*演示*了闸门关闭时的行为，却无法发现缺陷（`review-1.md` 的 **N-4**）。闸门 5 之所以安全，是因为它**内联地**设置那个变量，而不是因为阶梯能把两个退出码为 1 的情形区分开。机械的判别方式就是需求 4.8 的那个：在 `--json` 下，FATAL 发现项仍会输出可解析的 JSON 并带一个 `loadable` 键，而未设置的闸门输出拒绝文本且没有 JSON。

**闸门 8 不是闸门，并因此标了 †。** 它的脚本只存在于已安装的技能存储中，所以把它列为阶梯闸门会破坏**需求 11.9** 自己的规则 —— 阶梯不得点名一道其脚本不在仓库中的闸门。它被保留为实现者可以运行的**本地测量**，明确豁免于 11.9，并且**没有任何验收标准依赖它。** 话虽如此：它衡量的是一个关键词启发式，在某个指定目录里。它综合了词元重叠、Jaccard、正文重叠与二元组重叠，并且把超过阈值的技能称为触发 —— 该阈值是**相对于目录中其他技能**的（`P-36`）。它在评分前会剥掉「Not for …」从句，因此一个负向边界拿不到任何分数，尽管需求 3.1 要求有负向边界。所以需求 5.8 禁止设定一个数值通过阈值：7/10 这个基线是上下文，而不是一道杠，因为一个取决于目录里还有哪些其他技能的分数不可能成为标准。

### 被排除在阶梯之外

| 被排除项 | 原因 |
|---|---|
| `harness-oss/tools/validate-plugin.py` | **无法指向一个 museloop 包**（`P-8`）。需求 11.3 |
| `run_trigger_evals.py --all skills/` | 在 `agui-author` 的列表形态 eval 上**崩溃**，退出 1（`P-35`）。需求 11.4 |
| CI 的 `agent-plugins-dogfood` 作业 | 被查阅，未被运行。**它只抵达 `agent-plugin/museloop`**：`run.sh` 没有点名别的包（`P-67`）。所以它不是第三个包的闸门，而需求 8.12 禁止声称它是。扩展 `run.sh` 是一个待用户决定的开放问题 |
| 完整的 `pytest` 测试套件 | 研究阶段未运行；闸门 7 是那个定向子集 |
| 任何 `pyproject.toml` 检查 | **不是义务**（`P-49`）；加一条 `skills/**` 产物条目反而会让 CI 失败（`P-50`） |
| 任何**要求**某个文件已被暂存的检查 | 不使用。**OQ-16** 已决定（提交但不推送），但每一项检查都跑在它所属任务期间、在那次任务提交之前，因此一个「暂存计数」检查仍会读到零。需求 7.8 用的是文件系统命令。范围检查把已暂存路径列为**候选**，并要求一个都没有 |

## 结果与经验记录在哪里

第一版完全遗漏的、章程要求的内容（`review-1.md` 的 **F-5**：在三份文档中 grep `learning|fleet|smoke` 什么都没返回）。

**结果。** 这个 fleet 把它记录在 **`workflow_outcomes`** 表里，不是 `outcomes`。这项工作开始时该表**全表 0 行**，`memory.learning_enabled: true`，而现在对工作流 `agent-plugin-lifecycle-spec` 有四行：`9124f65c`、`821e3521`、`c79a4f5a`、`fa67120e`（`P-64`）。**那些行是主管的 `report_outcome` 调用，不是我的** —— 我重读了那张表以确认数量与工作流名，归属权仍归终端 `9feec10a`。

**经验。** `museloop-learning` 的契约是：一条经验以 `Applies when: <trigger>` 结尾，这正是它能被后续会话找到的原因，而且经验装的是结论而不是记录稿。`tasks.md` 的 **T6** 是那个同时为这个功能记录结果与经验的任务；在这个修订之前没有任何任务记录过，所以一项章程交付物没有归属人。

**安装冒烟测试。** `TestPackagesInstallThroughTheRealPipeline`，自 T5 起位于 `test/agent_plugins/test_packages.py:345`（在 `27311798` 上是 `:309`，`P-77`），通过真实流水线安装一个包并断言它被投影的技能名等于校验器给出的（`P-63`）。在 `27311798` 上它只对 `OPERATOR_DIR` 与 `CONTRIBUTOR_DIR` 做了参数化，位置在 `:312`，而 `test_both_packages_install_side_by_side` 在 `:336` 断言已安装集合等于 `{"museloop", "museloop-contributor"}` —— 所以第三个包需要扩展那个测试。它是该文件中十个点名恰好两个包的位置之一，这些位置在第三个包存在时仍能通过却并未覆盖它（`P-69`）；需求 8.11 把它们全部列出，因此这项义务是一份具体的编辑清单而不是一句含糊的话。

**fleet 故事**属于 `blog-outline.md`，此处只指向而不重复，按需求 12.10。

## 错误处理

| 情形 | 预期行为 | 证据 |
|---|---|---|
| 包内的非法技能 | **跳过并给出报告**，而非致命 | `P-4` |
| 未知的**顶层** manifest 键 | **WARNING** `manifest.unknown_field`，忽略该键，包仍可加载，退出 0。2026-11-01 修正；早先的修订说是 FATAL | `P-23`、`P-72` |
| manifest 对象内**嵌套**的未知键，例如 `author.twitter` | **FATAL** `manifest.invalid`，退出 1 —— 该子 schema 是封闭的 | `P-72` |
| manifest 中缺少 `name` | **FATAL**，退出 1 | `P-29` |
| 缺少 `skills/` 目录 | **不是**错误 | `P-23` |
| Agent Plugin 界面闸门未设置 | 退出 1，拒绝输出，**无 JSON**，无合规结果 | `P-28` |
| 某技能在白名单里但 `skills/` 中不存在 | 构建器抛出构建错误 | `P-18` |
| 已提交的包副本陈旧 | 漂移防护报告内容不同，非零退出 | `P-17` |
| 超限技能送到 `museloop plugin validate` | 对一个 2000 字符的 description 与一个 600 行的正文**观察到被接纳**（`"loadable": true`、`"findings": []`、退出 0）；名称限制仍是推断 | `P-6`（T3） |

「跳过而非致命」那一行引用的是 `P-4` 而不是 `P-23` —— 第一版为一个技能加载器的事实引用了 manifest 那一行（`review-1.md` 的 **N-8**）。

## 测试策略

三个闸门阶梯未覆盖的实验。`review-1.md` 的 **N-13** 发现它们没有一个映射到任务；**T3** 与 **T6** 现在承担前两个。

1. **超集关系（P2）—— `tasks.md` T3。** 一个 fixture 包，其中一个技能带 2000 字符的 description、另一个带 600 行的正文；`museloop plugin validate` 应当报告它们是干净的，而 `Audit_Skill` 应当标记它们。这把 `P-6` 从推断变成观察，是这里价值最高的单个实验。**已在第 1 波完成：** museloop 报告两个技能都干净，`"loadable": true`、`"findings": []`、退出 0（`t3-overlimit-experiment.md`），而自带校验器恰好会标记这类技能。它在一个临时目录里运行，不留下仓库产物，这同时也是它的局限：**本功能不新增任何持久测试**，而需求 8.11 对真实流水线安装测试的扩展是唯一的永久覆盖。这个缺口被明确接受，而不是被留着隐含。
2. **词汇不相交（P1）—— 部分可做闸门检查。** 逐技能的触发 eval，每个 eval 文件都带一条用事件插件措辞写的「不应触发」查询。`migrate-agent-plugin` 的边界**完全不能**做闸门检查（需求 3.10）。
3. **净新增的安全性（P7）—— 评审检查。** 断言 `SKILL_RENAMES` 未变，且没有任何存储同时持有新旧两个文件夹。

## 安全考量

- **校验时没有网络。** museloop 针对内嵌字节做校验，并被禁止在加载 Agent Plugin 时获取 schema（`P-26`）。自带校验器必须遵守这一点（需求 4.5）。
- **这道闸门是发布控制，不是安全边界。** `MUSELOOP_AGENT_PLUGINS_ENABLED` 把关的是一个尚未发布的界面（`P-27`）；两个新技能都不应指示读者永久设置它。
- **已安装的 Agent Plugin 以符号链接的方式把技能投影进存储**（`P-54`、`P-59`）。两个新技能都不应指示读者手工往那个存储里写东西。
- **包数据中没有凭据。** 本功能不引入任何 `env` 或 `headers` 块；`Dogfood_Package` 只交付技能，不需要 `mcp.json`。

## 依赖

| 依赖于 | 性质 | 风险 |
|---|---|---|
| `scripts/build_agent_plugin.py` | 向 `PACKAGES` 追加一个新的 `PackageConfig` | 低。#1121 对 `CONTRIBUTOR` 块的编辑已合并（`P-21`），所以那个曾经不利于方案 B 的冲突消失了。真正的隐患是构建步骤的 `None` 版本（`P-68`，需求 8.13） |
| `scripts/sync_skills.py` | 若在 wheel 中交付，则需一条 `SHIPPED_SKILLS` 条目 | 低；纯增量 |
| `test/agent_plugins/test_packages.py` | 必须在每一个两包位置扩展（`P-63`、`P-69`） | 方案 A 下由 T5 负责。每个位置不做这处编辑也能通过，因此只有需求 8.11 的清单能抓到遗漏 |
| 内嵌 schema + `PIN.json` | 只读权威 | 无；需求 9.8 禁止触碰它们 |
| `MUSELOOP_AGENT_PLUGINS_ENABLED` | 闸门 5、5b 的前置条件 | 空闸门隐患；由 5c 与需求 4.8 的 JSON 判别方式缓解 |
| `docusaurus/blog/authors.yml` | **与文章一起推迟。** 需要一条 `plauzy` 条目（`P-44`） | 没有它构建会抛错（`P-42`）；本 pull request 不触碰它 |
| `blog-outline.md` | 拥有文章的内容结构 | 另一个席位的文件；需求 13.7 |
| #573 的决策 D4 | **门控合并**（`P-1`） | **OQ-1b**，现在记在 issue #1153 上 |
| 提交与推送 | **已决定：**提交、带签名；永不推送（**OQ-16**） | 推送由主管在用户批准后进行 |

## 来自 AG-UI 调和的前瞻性词汇约束

**AG-UI 调和报告不包含任何 Agent Plugins 条目。** 它没有触及包形态、manifest、内嵌 schema、`PIN.json`、`museloop plugin validate`、功能闸门或技能打包，因此**本功能没有任何需求发生变化。** 它带来的是词汇。**这些约束在今天的这几份文档中总共只出现一次**，就是下面原样引用的 #436 标题，所以这一块的存在是为了阻止后来的编辑者引入更多，而不是为了纠正什么。需求 16 把它们作为标准承载。

| # | 约束 | 原因 |
|---|---|---|
| 1 | 对那六组件白名单要说**「受控的生成式 UI」**，绝不说裸的「生成式 UI」。**「A2UI」**与**「声明式」**只留给 A2UI 本身。 | 这份白名单是针对六个具名组件的一道闸门，不是一项通用能力 |
| 2 | 绝不声称白名单输出**「在任何兼容 AG-UI 的客户端中渲染」**，也不声称它在每一个基于第三方 UI 框架构建的客户端中都渲染 | 白名单是一道闸门，而 A2UI 只是一个候选目标。进一步声称 `GENERATIVE_UI` 不是 AG-UI 1.0 的事件类型属于**未经验证的建议**（`P-65`），此处不作为事实陈述（需求 16.2） |
| 3 | 避开第三方 UI 框架的产品语言：**「自我改进」**、**「AI 同事」**、**「一个检查点」**、**「受治理」** | **真正的风险。** 那个产品的自动学习「把每一个都提议为一个技能。每个技能都是一个 `SKILL.md`」与 `Creator_Skill` 所做的事、以及本功能的学习步骤相邻，因此借来的措辞会暗示一个本功能并不具备的共同设计 |
| 4 | 报告中的那句差异化表述没有可借鉴之处 | 它已经符合归属声明 |

**一处例外。** `research.md:241` 复现了 PR #436 的标题「feat(agui): AG-UI protocol adapter + generative UI (L1, default-off)」，其中裸的「generative UI」为约束 1 所禁止。早先的一个修订引用的是 `research.md:213`，那里并没有这样的声称。这个标题是**逐字的第三方产物**，按需求 12.14 保持不编辑 —— 为满足命名规则去编辑一段引用，会破坏它被引用的那份证据。

AG-UI 本身的修复**在本功能范围之外**，此处不作规定。

## 未经核实、带往下一轮而非就地解决的事项

| 条目 | 状态 | 为什么重要 |
|---|---|---|
| `museloop plugin validate` 是否**接纳**超限技能 | **对两个长度上限已观察**（T3、`P-6`）；对名称正则与 64 字符界限**是推断** | 理由 2 的前提。需求 2.7 允许 `Audit_Skill` 对长度限制引用 T3，对名称限制要求写「推断」 |
| 一个全新的 `MUSELOOP_HOME_DIR` 为什么会多出空的 `fifos/`、`logs/`、`logs/terminal/` | **效果已观察，原因推断**（启动时创建目录），未追踪（`P-73`） | 这里没有哪项检查断言 `MUSELOOP_HOME_DIR` 保持为空 |
| `museloop-skill-creator` / `museloop-skill-audit` 的来源出处 | **未知**（`P-11`、`P-14`） | 为什么两个新技能都是净新增、没有改名路径，以及为什么闸门 1 是自带校验器而不是它们的脚本 |
| Agent Plugins 规范的**正文** | 未读（`research.md:300`） | 没有任何需求引用规范中的某一节作为权威。限制见 **OQ-2** |
| Provider 层面的激活 | **不存在这样的测试**（`P-36`） | 为什么 P1 是一项词汇属性，而闸门 8 是一次排名测量 |
| Docusaurus 构建 | **未在本地运行**（`P-47`）；在 CI 中强制执行（`P-62`） | 需求 12.8 |
| 兄弟构建器的那些 flag | **被阅读，未被运行**（`P-30b`） | 有一行声称四个都跑过了，那是标错了 |
| **章程关于 harness-oss 校验器的前提本身就是错的** | **已更正** | 见下文 |
| ag-ui fork 的「领先 12 个提交」 | 是相对一个没有 fetch 的本地 ref 测得的 | 本设计不使用它 |
| #1121 证据中的收件箱时间戳 | 数据库时钟，时区未确认 | 本设计不使用它 |

### 记录在案的那条章程前提 —— 因为本功能的论点正是关于闸门的

章程把 `harness-oss/tools/validate-plugin.py` 描述为「针对同样那些 schema 字节的一个标准库校验器」。schema 字节确实是逐字节一致的（`P-10`）。但该脚本在 `:25` 处硬编码了 `ROOT = Path(__file__).resolve().parent.parent`，而且从不读 `sys.argv`，所以它**根本无法指向一个 museloop 包**（`P-8`）。因此它不是这道阶梯上的闸门（需求 11.3）。

它之所以属于记录而不是被悄悄更正，是因为本功能的论点是「左移闸门能抓住东西」，而可得的最诚实的演示就是：fleet 自己的治理文档规定了一道并不存在的闸门 —— 而且是在任何东西被构建之前就被抓住了。

**一处精确表述，因为这是支持论点与夸大论点之间的差别：没有任何闸门抓到了它。** 阶梯不可能抓到。一个静默校验自己那个包的校验器**会退出 0 并看起来像通过**，而一个空的通过仅凭退出状态与真实的通过无法区分。它是被一个运行该命令并阅读其输出的 agent 抓到的。正是这一类失败促成了控件 5c 与需求 4.8 的 JSON 判别方式的存在。

它与 `P-9` 配成**一**个点而不是两个：#1121 的审计简报报告了这个同一个校验器对 `agent-plugin/museloop` 与 `agent-plugin/museloop-contributor` 的通过，而鉴于 `:25`，那些运行校验的是 harness-oss 自己的包。museloop 的包由闸门 4 与 5 独立证明合规，所以 #1121 的结论成立，而那一处具体的证据并不支持它。两个相互独立的当事方 —— 一份治理章程与一份评审简报 —— 接受了同一个假阳性，这说明的是关于那个产物的事情，而不是关于任何一方的。

## 给用户的问题：已决定、已推迟与未决

完整表述与授权见 `requirements.md` 的「Decisions, and what remains open」。每一个**已决定**的行都是用户在 2026-10-30 决定的；**没有一个是维护者的答复**。

| 编号 | 问题 | 状态 |
|---|---|---|
| **OQ-1a** | 现在推进，还是等维护者？ | **已决定：推进。** |
| **OQ-1b** | 否决、收窄还是维持 **D4**？ | **未决** —— 维护者的决定，它门控合并。需求 14 让三种结果都成为正确结果 |
| **OQ-2** | 规范正文是否定义了从零起步的编写？ | 不是阻断项；理由 1 在这个技能自身的触发场景上成立 |
| **OQ-3** | 命名为 `museloop-plugin`，还是假定 **M4** 的改名？ | **已决定：** `museloop-plugin` |
| **OQ-4** | `Audit_Skill` 用哪个校验器？ | **已决定：方案 C**；自带校验器就是闸门 1 |
| **OQ-5** | eval 用对象还是列表形态；要不要修运行器？ | **已决定：** 对象；运行器不修 |
| **OQ-6** | 这两个技能是否在 wheel 中交付？ | **已决定：是** |
| **OQ-7** | `Dogfood_Package` 放哪里？ | **已决定：方案 A**，第三个 `PackageConfig` |
| **OQ-8**、**OQ-9**、**OQ-10**、**OQ-14** | 文章的各项细节 | **与文章一起推迟**，出在本 pull request 之外 |
| **OQ-11** | 截断标记的修正 | 仅供参考 |
| **OQ-12** | 这个包的**名称** | **已决定：** `museloop-agent-plugin-lifecycle`，带 M2/M4 的注意事项 |
| **OQ-13** | 要不要一个 `references/` 目录？ | **已决定：** `Audit_Skill` 要（`P-61`） |
| **OQ-15** | Issue 归属 | **已解决：** #1153 |
| **OQ-16** | 实现阶段可以提交吗？ | **已决定：**提交、带签名；永不推送 |
| **OQ-17** | 要不要在外部包上对 `Creator_Skill` 做自食其力验证？ | **已放弃（用户，2026-11-02）：**不做外部自食其力验证，也不计划任何外部工作（需求 15）。章程偏离成立 |
| CI 自食其力覆盖 | 要把 `run.sh` 扩展到第三个包吗？ | **未决**，是用户的决定（`P-67`，需求 8.12） |

## 需要维护者签字的决策

**D-b、D-c 与 D-d 由用户决定**（见上表以及 `requirements.md` 的决策一节）。维护者在评审时仍可能拒绝其中任何一个，而那个决定就是 D-a。

| 编号 | 决策 | 阻塞什么 |
|---|---|---|
| **D-a** | 鉴于 **D4**，这个功能**是否合并** | 合并本身。**OQ-1b** —— 工作本身在 **OQ-1a** 下推进 |
| **D-b** | `Dogfood_Package` 的位置与名称 | 需求 8、9、10.1。**OQ-7**、**OQ-12** |
| **D-c** | `Audit_Skill` 的校验器选择 | 需求 4、11.9。**OQ-4** |
| **D-d** | 是否在 wheel 中交付 | 需求 7。**OQ-6** |
| **D-e** | 新名称是否抢先占用了 **M2/M4** 的命名空间 | 需求 3.5。**OQ-3**、**OQ-12** |
| **D-f** | ~~实现阶段是否可以提交并推送~~ | **由用户决定（OQ-16）：**提交，永不推送。提交不需要维护者签字；由维护者决定合并（D-a） |

## 转达给 devops agent 的问题

记录在此是因为它们的答案会改变 `tasks.md` 的 T5，而不是本设计。全文见 `review-1.md`。

1. `gh-pages.yml` 的 `pull_request` 文档构建是不是 `musey168` `main` 上的必需状态检查？对于来自 fork 的 PR 它会运行吗？
2. `publish-to-pypi.yml` 的 `regenerate-agent-plugin` 在脚本遍历 `PACKAGES` 的前提下，会自动处理第三个包吗？`--require-bounded-client` 是否适用于一个没有 `mcp.json` 的包？**通过阅读回答，无需动作：会，而且这道闸门是全局的（`P-70`）。**
3. 第三个包会先在固定的版本上构建，且永远不会以那个版本发布。发布时的 `--require-current-pin` 能干净地重新固定它，还是需要一条发布顺序的注记？**通过阅读回答，无需动作：`version` 字段就是固定值，不是一个发布声明（`P-70`）。**
4. `agent-plugins-dogfood` 这个 CI 作业是否按名字列出包，因此第三个包需要改一次作业？**已回答：`run.sh` 只点名 `agent-plugin/museloop`（`P-67`）。是否编辑它是用户的决定，此处不加入。**
5. ~~在方案 B 下，与 #1121 采用什么合并顺序可以避免 `CONTRIBUTOR` 块上的冲突 hunk？~~ **已无实际意义：**#1121 已合并，而且方案 B 没有被采用。
