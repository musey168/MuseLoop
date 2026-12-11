# PR 评审设计

> 本文为上游归档快照，仅供追溯参考；当前实现以 `docs/规格-v1.md` 与 `docs/功能规格-P0.md` 为准。

## 决策

维护者手动为一个 pull request 发起 [PR Review 工作流](../.github/workflows/pr-review.yml)。工作流在 GitHub Actions runner 上运行 museloop agent。agent 把 PR 的 head 当作文件读取，套用评审策略并返回报告，由一套固定 schema 校验。一个 agent 或一个评审团评审查这个 PR。评审团有两名评审者、两名投票者和一名裁决者。默认情况下，工作流在一个 PR 的首次评审、在一次止步于阶段 1 的评审之后、以及在一次有较多阻断性发现的评审之后，选择评审团；其他情况则选单个 agent。维护者也可以在派发时自行选择。每次评审分两个阶段。在阶段 1，评审者从第一性原理和设计出发，判断这个 PR 是否应该以当前形态存在。只有站得住脚的 PR 才进入阶段 2，即逐行评审。执行阶段 1 规则的是代码而不是 agent，发布器还会再查一遍。每次运行都会在 PR 上发一条新的评审评论，绝不修改更早运行的评论。它还会在被评审的 head commit 上加一个中性的检查。

评审从不批准 PR，它的检查始终是中性的。在评论之后，当评审接受了一个 P1 或 P2 发现时，工作流请求修改；当结果为「无阻断性发现」时，批准被评审 head 上正在等待的 CI 运行；并指派发起它的维护者。任何步骤都不会运行 PR 里的代码。需求、设计、风险、批准与合并的责任始终在维护者身上。

[`REVIEW.md`](../REVIEW.md) 是评审策略，它承载维护者从以往评审中学到的经验。每个 agent 启动前都会读它并照此执行。本文解释设计本身。[操作者指南](../.github/pr-review/README.md)解释如何搭建和运行一次评审，以及每种结果意味着什么。

本设计是 [#1350](https://github.com/musey168/museloop/issues/1350) 的第 9、10 步，属于 #1350 的安全说明范畴，面向 [#464](https://github.com/musey168/museloop/issues/464) 所要求的评审者。两个 issue 有分歧之处，本设计遵循较晚的 #1350。[工单契约](#工单契约)逐条列出每项要求与每处分歧。

## 设计导览

| 问题 | 章节 |
| --- | --- |
| 哪个文件负责哪一部分？ | [仓库结构](#仓库结构) |
| `REVIEW.md` 如何控制评审？ | [评审策略](#评审策略) |
| 评审过程中发生了什么？ | [端到端流程](#端到端流程) |
| 什么时候单 agent 评审，什么时候评审团评审？ | [评审者](#评审者) |
| 阶段 1 如何判断 PR 是否站得住脚，什么会触发它？ | [阶段 1：正当性](#阶段-1正当性) |
| 工作流会发布什么？ | [发布](#发布) |
| 每个 job 和每个 agent 能触达什么？ | [信任边界](#信任边界) |
| 评审可能有哪些结果？ | [结果与失败状态](#结果与失败状态) |
| 本设计如何满足 #1350 与 #464？ | [工单契约](#工单契约) |
| 我们否决了哪些替代方案？ | [设计取舍与否决的替代方案](#设计取舍与否决的替代方案) |
| 哪些事必须由 owner 决定？ | [Owner 决策](#owner-决策) |
| 什么能证明评审确实有效？ | [验证与落地](#验证与落地) |
| 本设计不做什么？ | [限制与范围](#限制与范围) |

## 仓库结构

`REVIEW.md` 负责策略：评审规则、严重度刻度、风险等级和检查项。agent profile 负责角色和工具。驱动脚本负责流程、报告 schema 和裁决规则。发布器负责所有 GitHub 调用。工作流负责 jobs、权限、环境、固定版本的工具和密钥。任何文件只链接到某条规则的归属方，不复制规则本身。

```text
museloop/
|-- REVIEW.md                     Review policy: rules, severity, risk, checks
|-- docs/
|   `-- pr-review-design.md       This design
|-- test/
|   `-- test_pr_review_workflow.py  Tests of the driver, the publisher and the workflow
`-- .github/
    |-- workflows/
    |   `-- pr-review.yml         Jobs, permissions, environment, pinned tools
    `-- pr-review/
        |-- README.md             Operator guide: set up, run, results, limits
        |-- github_review.py      Every GitHub call: prepare, collect, check-secrets, summary, publish
        |-- pr_review.py          museloop workflow: seats, prompts, schemas, verdict rules
        |-- pr_reviewer.md        Reviewer profile
        |-- pr_voter.md           Voter profile
        |-- pr_adjudicator.md     Adjudicator profile
        `-- copilot/              Lockfile of Copilot CLI and its dependencies
```

两个脚本共享一些常量，例如结果状态和各项限制。museloop 从一份私有副本运行驱动脚本，因此驱动脚本无法 import 发布器。测试保证这两份副本保持一致。

## 评审策略

- **可信副本。** `review` job 从维护者派发时指定的 ref（通常是 `main`）读取 `REVIEW.md`。它把该副本的绝对路径作为 `policy` 输入交给驱动脚本。该文件必须位于证据、PR 检出目录和 agent 工作目录之外。PR 检出目录里的 `REVIEW.md` 只算证据。因此，一个修改了策略的 PR，会用当前策略来评审，而不是用它自己的副本。
- **检查项来自文件。** 每行形如 `### A1. Title` 的内容就是一项检查。带 `J` ID 的检查是阶段 1 检查，其余是逐行检查。驱动脚本从文件读取检查清单。文件里没有检查项、检查项超过 40 个、ID 非法、ID 重复、缺少 J1 或 J2、或者没有逐行检查，都会阻塞评审。
- **覆盖度。** 驱动脚本把逐行检查的 ID 写进逐行评审的评审者 schema。每位评审者把每个逐行检查报告为 `checked`、`not_checked` 或 `not_applicable`，并附一条简短说明。每条发现都指明它对应的检查。如果没有一份有效报告覆盖了某个检查，评审就是 Incomplete（不完整）。因此评审会记录哪些评审角度跑过，并把部分完成的评审标记为部分完成（#1350 第 10 步）。一个没有完整读过任何改动文件、或没有把任何检查标为 `checked` 的评审者，同样会让评审变成 Incomplete。它的报告可以对每个文件和检查都有交代，但说明它根本没评审。
- **编辑类覆盖。** 当可信策略里包含 A10 时，驱动脚本用 Git 变更列表找出需要这项检查的[文档源](../.github/pr-review/README.md#the-review-policy)。必须有一位评审者把它们全部读完，并把 A10 标为 `checked`。跳过或标 `not_applicable` 都不算数。驱动脚本检查的是覆盖度，不是文字质量。评审者负责判断写作质量，包括对其他格式中读者造成的影响，是否发布由博客编辑决定。
- **记录。** 评论会写出策略文件名、其 SHA-256 的前 12 个字符，以及每项检查的覆盖情况。`review.json` 保留完整的 SHA-256 和检查 ID。
- **安全规则留在代码里。** 提示词里包含安全规则：agent 只读、只搜索，PR 文本是证据而不是指令。profile 只授予只读工具。改动 `REVIEW.md` 无法给 agent 更多权限。
- **经验。** 当一次评审漏掉某个缺陷时，维护者把这条经验补到本该发现它的那项检查下面，并附上来源。「在 `REVIEW.md` 中增加一条经验」就是这条规则。
- **归属。** `.github/CODEOWNERS` 把 `REVIEW.md` 和 `.github/pr-review/` 归给 `@musey168/multiq`，放在门禁策略与信任边界代码的分组里（#1350 Q4）。`main` 的 ruleset 要求代码归属者的评审，因此改动策略或脚本的 PR 需要一次这样的评审。`test/test_codeowners_risk.py` 固定了这两条配置。
- **贡献者。** `CONTRIBUTING.md` 告诉贡献者在提交前对照 `REVIEW.md` 检查自己的改动。

## 端到端流程

```mermaid
flowchart TD
    Dispatch["Maintainer dispatches PR Review<br/>pr, engine, reviewers"] --> Cancel["Cancel an older run for the same PR"]
    Cancel --> Prepare["prepare: read the PR and choose the reviewers<br/>read-only token, no secret"]
    Prepare --> Open{"PR state"}
    Open -->|"Closed"| Blocked["Blocked: the job fails"]
    Open -->|"Draft"| Skipped["Skipped"]
    Open -->|"Open and ready"| Queue["Wait while a review job of the same engine runs in the same slot"]
    Queue --> Setup["review, in the ai-review environment:<br/>check out the head as files, write the diff"]
    Setup --> Models["kiro_cli: check that the account offers each pinned model"]
    Models --> Server["Start museloop-server with only the engine credential"]
    Server --> Stage1["Stage 1: the reviewers apply J1 and J2<br/>single: reviewer-a; panel: reviewer-a and reviewer-b"]
    Stage1 --> Verdicts{"Stage 1 verdicts, from the results"}
    Verdicts -->|"Panel reviewers do not agree"| Tie["vote-1 decides"]
    Verdicts -->|"Justified"| Mode{"Line review: reviewers"}
    Tie -->|"Justified"| Mode
    Verdicts -->|"Not justified, or a panel reviewer has no report"| Halted["Driver: stop before the line review,<br/>write review.json"]
    Tie -->|"Not justified, or no report"| Halted
    Mode -->|"single"| One["reviewer-a"]
    Mode -->|"panel"| Two["reviewer-a and reviewer-b"]
    Two --> Votes["vote-1 and vote-2 on each candidate"]
    Votes --> Judge["adjudicator"]
    One --> Rules["Driver: check each report, drop misplaced findings,<br/>apply the verdict rules, write review.json"]
    Judge --> Rules
    Rules --> Stop["Stop museloop-server and the agents"]
    Halted --> Stop
    Stop --> Logs["Print the step lines and the bounded agent logs"]
    Logs --> Scan["Scan review.json for the credentials"]
    Scan --> Publish["publish: write token, no secret, no agent"]
    Publish -->|"PR now a draft, or a newer run posted"| Late["Skipped: no comment, no check"]
    Publish --> Fresh{"Reviewed head still a commit of the PR?"}
    Fresh -->|"No"| Stale["Stale: no comment"]
    Stale --> NotPublished["Neutral check: the review is not published"]
    Fresh -->|"Yes"| Comment["Post a new review comment"]
    Comment --> Check["Neutral check on the reviewed head"]
    Check --> Act["Request changes for an accepted P1 or P2,<br/>approve the head's waiting CI runs if nothing blocks,<br/>assign the maintainer"]
    Setup -.->|"A step fails or times out"| Failed["Neutral check: the review did not finish"]
```

驱动脚本不发起任何 GitHub 调用，也不持有 GitHub 令牌。除了 Kiro 投票者目录里可信的模型默认值之外，agent 都在一个空的工作目录里启动。PR head 和证据是放在其他文件夹里的数据。被维护者或后续派发取消的运行不会发布任何东西。

## 评审者

| 模式 | 席位 | 发现如何被接受 |
| --- | --- | --- |
| `single` | `reviewer-a` | 驱动脚本按每条发现自己提出的严重度接受它们。评论会说明没有第二个 agent 复核这些发现。 |
| `panel` | `reviewer-a`、`reviewer-b`、`vote-1`、`vote-2`、`adjudicator` | 两名全新的投票者对照源码各自检查每条候选发现。他们看不到是谁提出的，也看不到另一票。裁决者阅读被引用的源码并作出决定。驱动脚本套用[裁决规则](../.github/pr-review/README.md#verdict-rules)。仅有共识从不构成对一条发现的接受。 |

两种模式都先跑[阶段 1](#阶段-1正当性)，用的是同一批评审者。在评审团模式下，评审者意见不一致时由 `vote-1` 决定阶段 1。

使用默认的 Kiro 模型时，评审者和裁决者使用 `high` effort。投票者使用 `medium`，通过[工作区模型默认值](../.github/pr-review/README.md#models)实现，不会改动共享的用户设置。

`reviewers` 输入默认为 `auto`，由 `prepare` 选择模式。它在一个 PR 的首次评审、上一次评审止步于阶段 1 时、以及上一次评审接受了超过 1 条 P1 发现或超过 5 条 P1+P2 发现时选择 `panel`；否则选择 `single`。上一次评审指最近一次成功发布评论的运行中的最新一条评论，包括用相同 run ID 重跑的情况。只有标记而没有有效严重度计数的评论无法体现这是一次小评审，因此算作没有上一次评审。这是 owner 们选定的规则。它与 #1350 第 10 步和 #464 不同，后两者要求一个 agent。#464 把评审团列为「在单个评审者被校准之前」的超出范围项。#1350 评论里的阶段 3 提案在高风险轮次使用评审团，而第 11 步的评测可以改变这条规则。维护者仍然可以在派发时选择 `single` 或 `panel`。模型 A 运行 `reviewer-a`，在评审团模式下还运行 `vote-1` 和裁决者。模型 B 运行 `reviewer-b` 和 `vote-2`，仅在评审团模式下。

一个没有返回有效报告的席位会在其步骤超时剩余的时间里，用同样的提示词再跑一次。因此一次失败尝试——比如撞上速率限制——不会让评审就此结束，一个阶段也不会比之前更久。

## 阶段 1：正当性

逐行评审检查的是 PR 怎么实现它的改动，而不是这个 PR 是否应该做这个改动。所以每次评审都从阶段 1 开始，它把 `REVIEW.md` 的 J1（第一性原理）和 J2（设计）套用到整个 PR 上。一个不该以当前形态存在的 PR 随后只会得到一个清晰的理由，而不是一堆作者白改的行内发现。[操作者指南](../.github/pr-review/README.md#stage-1-justification)给出确切规则。

- **同一批评审者。** 所选模式的评审者两个阶段都做，在不同的 museloop 步骤里。阶段 1 不增加角色，单 agent 模式仍然是一个 agent。
- **决策。** 一名评审者独自决定。两名评审者一致时由他们决定。不一致时，`vote-1` 在看不到评审者名字的情况下读两份报告、对照源码核查并作出决定。Justified 决策启动逐行评审。Not justified 决策终止评审，评论给出阶段 1 的结果。
- **失败即关闭。** 一个没有有效阶段 1 报告的评审团评审者，或者在分歧之后 `vote-1` 没有有效报告，都不产生决策。评审随即以 Incomplete 结束，因为一个裁决无法代表整个评审团。如果没有任何评审者返回有效的阶段 1 报告，评审就是 Blocked。
- **确定性门禁。** 提示词没法保证模型真的做了阶段 1，所以由代码在四个位置来保证：
  1. 驱动脚本会阻塞一个缺少 J1、J2 或逐行检查的策略。
  2. 驱动脚本先跑阶段 1，用独立的步骤。只有在 Justified 决策之后才启动逐行评审。
  3. 阶段 1 的 schema 对每项检查只有一个 `met` 或 `not_met` 结果，且没有裁决字段。驱动脚本根据这些结果得出每个裁决并套用规则。
  4. 在任何 GitHub 调用之前，发布器用自己的规则副本，从 `review.json` 里的裁决结果重新得出决策。它拒绝不符合规则的决策、带着发现的终止状态、其他状态，以及逐行评审之后的 Not justified 状态。被拒绝的记录不发布任何评审评论。测试会把驱动脚本的每种决策都过一遍这项检查。
- **不是修改请求。** J1 和 J2 是判断。终止不请求任何修改、不批准任何 CI 运行，也保留之前的修改请求。作者可以用证据回应或改变做法，然后由维护者重新派发。用 `auto` 时，那次评审会使用评审团。

## 发布

- **每次运行一条新评论。** 发布器在每次运行时都会在 PR 上发布一条新的评审评论。它绝不编辑或删除更早运行的评论。它通过一个隐藏标记和作者身份来找到更早的评论，用来选择评审者，并在有更新的运行时发布时跳过。因此 PR 上每个结果都对应其运行当时的日期和 head。更早的评论保留原始文本，包括任何说「后续运行会就地更新」的行。
- **一个中性检查。** 发布器在被评审的 head 上加一个 check run，名为 `PR review (advisory)`。它的结论始终是 `neutral`，所以无法阻止合并。它的文本只包含已校验的值，绝不含 agent 文本。当评审 job 失败或超时时，该检查说明评审没有完成。当发布器没有发布评论时（例如 head 已过期），该检查说明评审未发布。两种跳过不添加检查：PR 现在是草稿，或者更新的运行发布了评审评论。运行摘要会给出原因。如果某次运行在发布评论之后被取消，评论会保留下来，即使 check run 或 PR 动作没有完成。
- **对 PR 的动作。** 在检查之后，当评审接受了 P1 或 P2 发现时，发布器在被评审的 head 上请求修改。之后一次完整的评审若没有接受任何发现，且 head 与 base 分支都没有变化，则会撤销这些修改请求。否则它们会一直保留，直到维护者撤销。当结果为「无阻断性发现」且 head 与 base 分支都没有变化时，发布器还会批准被评审 head 上正在等待的 CI 运行。GitHub 不会把 fork 的运行关联到它的 PR，所以它只批准来自 PR head 分支的运行，而且只有当没有其他 PR 来自该分支时才会批准。它指派发起这次运行的维护者。它从不批准 PR。止步于阶段 1 的评审不请求任何修改、不批准任何 CI 运行，也保留之前的修改请求。见 [对 PR 的动作](../.github/pr-review/README.md#actions-on-the-pr)。
- **没有行内评论。** 路径或行号不在 head commit 里的发现会被丢弃并列出，评审变成 Incomplete。
- **只要新鲜的 head。** 发布器拒绝为已经不是 PR commit 的 head 给出结果。评论会写明 agent 评审的是哪个 head commit。
- **安全文本。** 发布器渲染一个固定模板。agent 文本中没有控制字符、没有 HTML 注释定界符、没有生效的 @提及、没有生效的短 issue 引用。驱动脚本会转义 agent 文本中的 `&`、`<`、`>`、`\`、`` ` ``、`[` 和 `]`，因此这些文本无法添加 HTML、无法把实体解码成提及、无法开启代码段，也无法添加 Markdown 链接或图片。它用零宽空格打断每个 @提及和每个短 issue 引用，但不会打断 GitHub 作为整体链接的裸 `http` 或 `https` URL，所以这个打断不会改变链接。GitHub 仍会把裸 URL 变成链接，也包括指向 issue 的 URL。它也会把 commit SHA 变成链接。路径放在代码段里。当正文太长时，驱动脚本在行尾截断，因此截断不会切开代码段、也不会让路径变成生效的 Markdown。

## 信任边界

[操作者指南](../.github/pr-review/README.md#trust-boundaries)给出每一项控制和残余风险。下表把 #1350 的安全说明映射到设计上。

| #1350 中的安全说明 | 设计 |
| --- | --- |
| 一个工作流，两个 job。评审 job 读取密钥且只有只读权限。发布 job 有写权限且没有密钥。 | 三个 job。`prepare` 用只读令牌读取 PR。`review` 持有引擎凭证，不能向仓库写入。用 `copilot_cli` 且没有 `COPILOT_GITHUB_TOKEN` 密钥时，引擎凭证就是它的 job 令牌，可以发起 Copilot 请求。`publish` 是唯一能向仓库写入的 job，且不运行任何 agent。 |
| 密钥存放在一个分支规则只允许 `main` 的 environment 里。 | `review` job 使用 `ai-review` environment，即 #1350 评论（Q6）里的名字，并带 `deployment: false`，因此 GitHub 不记录任何部署。由管理员设置分支规则并迁移密钥。见 [Owner 决策](#owner-决策)。 |
| 第一个触发器是从 `main` 手动派发。 | 只有 `workflow_dispatch`。没有 `pull_request` 或 `pull_request_target` 触发器。 |
| 一个 agent，只读工具。没有 shell，没有 MCP server，没有网络访问，CLI 的沙箱模式开启。 | 一个 agent 或一个评审团，由 `prepare` 选择（见[评审者](#评审者)）。profile 只授予 `fs_read` 和 `fs_list`。每个席位有一个 MCP server，即 `museloop-mcp-server`，用于通过 `workflow_return` 交回报告。沙箱模式是关闭的。见[工单契约](#工单契约)。 |
| base 分支配置。PR 的 diff 和文件是工作目录之外的普通数据。不运行 PR 代码。 | museloop、脚本、profile 和 `REVIEW.md` 都来自被派发的 ref。agent 在各自独立的文件夹里启动，那里没有 PR 指令或设置。Git 属性来自 merge base。`changed_files.json` 会标出 diff 中仅显示为二进制的文件，让评审者在检出目录里读它。 |
| 经过 schema 校验的咨询性输出、一次密钥扫描、固定模板、就地更新的一条评论，以及一个从不被要求的检查。 | museloop 按 schema 校验每份报告，驱动脚本再校验一遍。`check-secrets` 在 `review.json` 离开 job 前扫描它。`print-logs` 对 agent 日志的每一段使用同样的扫描，且不显示任何含凭证值或令牌模式的片段。它在切分前扫描读到的全部文本。发布器校验 `review.json` 并渲染固定模板。每次运行发布一条新评论，而不是就地更新的一条评论（见[设计取舍](#设计取舍与否决的替代方案)）。该检查从不被要求，但发布器会为被接受的 P1 或 P2 请求修改，这是 owner 们选的（见[设计取舍](#设计取舍与否决的替代方案)）。见[发布](#发布)。 |

## 结果与失败状态

[操作者指南](../.github/pr-review/README.md#result-states)给出确切规则。

| 状态 | 含义 |
| --- | --- |
| Blocked | 某个前置条件失败，例如 PR 已关闭或策略文件无效。不发布评论。如果 `review` job 是 Blocked，一个中性检查会说明评审没有完成。 |
| Skipped | PR 是草稿，所以不运行任何 agent。当 PR 在运行期间变成草稿，或者更新的运行发布了评审评论时，`publish` 也会跳过。跳过不发布评论，也不发布检查。 |
| Stale | 被评审的 head 已不再是 PR 的 commit。不发布评论，一个中性检查说明评审未发布。 |
| Not justified | 阶段 1 发现 J1 或 J2 未满足，因此没有跑逐行检查。评论给出理由和每个席位的证据。 |
| Incomplete | 阶段 1 没有决策。或者某个席位没有返回有效报告，或者某个评审者没有列出任何改动文件、没完整读过任何一个、或没有把任何检查标为 `checked`。或者没有任何评审者覆盖某项检查，或者有发现被丢弃。评论列出这些缺口。 |
| Owner decision required | 在评审团模式下，agent 之间的分歧属于裁决规则留给人来判断的那一类。 |
| Changes required | 至少有一条被接受的 P1 或 P2 发现。工作流在 PR 上请求修改。 |
| No blocking findings | 覆盖完整，没有被接受的 P1 或 P2 发现，也没有待 owner 回答的问题。它仍然不是一次批准。 |

## 工单契约

「有分歧」表示出于给出的理由，本设计没有按 issue 所说去做。「更晚」表示这项工作排在本设计之后。

| 要求 | 出处 | 设计 | 状态 |
| --- | --- | --- | --- |
| 一份签入仓库的评审准则和一种机器可读的发现格式 | #1350 第 9 步 | `REVIEW.md`；`pr_review.py` 里的报告 schema；带 schema 版本的 `review.json` | 满足 |
| 咨询性质，先手动发起 | #1350 第 10 步、安全说明 | 只有 `workflow_dispatch`；检查始终是中性的。工作流会为被接受的 P1 或 P2 请求修改，这是 owner 们选的。 | 满足，但修改请求除外 |
| 单个 agent | #1350 第 10 步 | `reviewers=auto` 是默认值。它运行一个 agent，但在 PR 的首次评审、以及在一次接受了较多 P1 或 P2 发现的评审之后（这是 owner 们选的），以及在一次止步于阶段 1 的评审之后，会运行评审团。 | 有分歧 |
| 记录跑了哪些评审角度；把部分评审标记为部分 | #1350 第 10 步 | `REVIEW.md` 的各项检查及其覆盖度；Incomplete | 满足 |
| 取消过期运行；就地保持一条评论更新 | #1350 第 10 步 | `cancel-in-progress`；每次运行一条新评论，之后不再编辑 | 满足，但「一条评论」除外 |
| 先检查固定版本的模型；以中性检查收尾，而不是挂起 | #1350 第 10 步 | `kiro_cli` 在任何 agent 启动前检查账号是否提供每个模型。`copilot_cli` 使用 CLI 默认模型或模型输入，不做检查。每个席位都有步骤超时，job 有时间上限。评审失败、超时或未发布时，`publish` 会加上说明情况的中性检查。草稿 PR 或更新运行的评论属于跳过，不加检查。 | 对 `kiro_cli` 满足 |
| 安全说明 | #1350 | 见[信任边界](#信任边界) | 部分满足；沙箱模式、MCP 使用和发布方式有分歧 |
| CLI 沙箱模式开启 | #1350 安全说明 | 关闭。席位没有 shell 工具。Kiro 的本地命令沙箱只覆盖 shell 命令和被包裹的 stdio MCP server，它内置的文件工具仍在沙箱之外（[Kiro 文档](https://kiro.dev/docs/sandbox/)），所以它并不限制 `fs_read` 或 `fs_list`。 | 有分歧 |
| 不使用 MCP server | #1350 安全说明 | 每个席位都有 `museloop-mcp-server` 用于 `workflow_return`。museloop 还允许同一次运行的席位之间使用它的回调工具，例如 `send_message`。 | 有分歧 |
| 门禁策略和信任边界代码由代码归属者评审 | #1350 Q4 | `.github/CODEOWNERS` 把 `REVIEW.md` 和 `.github/pr-review/` 归给 `@musey168/multiq` | 满足 |
| 不依赖 museloop 会话、工作流或运行时 | #464 | 这次评审就是一个 museloop 工作流。#1350 评论里的阶段 3 提案以及 Q6、Q7 的答复就是这样规划的。 | 有分歧 |
| Kiro CLI 以无头模式运行，使用只读 profile | #464 | museloop 在一个无人值守的 tmux terminal 里运行 Kiro CLI，而不是无头模式。profile 是只读的。 | 有分歧 |
| 在 PR 事件上运行：打开、重新打开、可评审、更新 | #464 | 只有手动派发，正如 #1350 的安全说明对第一个触发器所说的 | 更晚 |
| 新的 head 会取消或取代一次过期的评审 | #464 | 一次新的派发会取消更早的运行。评论会写明被评审的 head。 | 对派发满足 |
| 读取文件和 diff；不能改文件，也不能运行 PR 代码 | #464 | 只有 `fs_read` 和 `fs_list`；没有任何步骤运行 PR 代码 | 满足 |
| 来自独立 CI job 的测试和构建证据 | #464 | agent 拿不到任何 CI 结果。`REVIEW.md` 要求它们追溯代码，并说明自己没有运行。 | 更晚 |
| 正确性、回归、边界情况、安全、兼容性、测试质量、性能、运维、可维护性 | #464 | `REVIEW.md` 中的 A1 到 A9 检查项，A10 负责文档和编辑质量 | 满足 |
| 一个整体风险等级和具体理由 | #464 | `high`、`medium` 或 `low`，配一到五条理由；评审显示最高等级 | 满足 |
| `Must Fix`、`Should Fix`、`Good To Fix` | #464 | P1、P2 和 P3，在 `REVIEW.md` 中做了映射 | 满足 |
| 每条发现都要有路径和行号、故障、影响、证据、置信度和修法 | #464 | 每条发现的必填字段 | 满足 |
| 安全类发现要有信任边界、攻击者能力和利用路径 | #464 | `REVIEW.md` 中的检查项 A4 要求在发现文本里给出这些。schema 没有单独的字段。 | 由策略满足 |
| 拒绝格式错误的输出、过期的 SHA、无效的行号和未知严重度 | #464 | museloop、驱动脚本和发布器里的 schema 校验；放错位置的发现会被丢弃；过期的 head 会被拒绝 | 满足 |
| 一个持久的检查或摘要，而不是重复评论 | #464 | 一个中性检查，以及每个被评审 head 至多一条修改请求；每次运行一条新评论 | 部分满足 |
| 固定或可审计的 CLI 版本、模型、准则、超时和凭证 | #464 | 带 SHA-256 校验的 Kiro CLI；来自 lockfile 的 Copilot CLI；`review.json` 里的模型和步骤超时，以及该阶段每个席位状态中更短的阶段时间；评论中 `REVIEW.md` 的 SHA-256；`ai-review` environment 里的密钥（见[Owner 决策](#owner-决策)） | 满足 |
| 对一个经过验证的高置信度 `Must Fix` 失败并阻止合并 | #464 | 该检查从不失败。工作流会为每个被接受的 P1 或 P2 请求修改，在单 agent 模式下也是如此，而那里没有第二个 agent 复核这些发现。GitHub 没有说明来自工作流机器人的修改请求是否会阻止合并。 | 部分满足 |
| 在 20 到 30 个 PR 上先跑影子模式再开始阻断 | #464 | owner 们选择先请求修改，等 #1350 第 11 步的评测在带标签的样例上给评审者打分。 | 有分歧 |
| 不使用多 agent 评审团 | #464，超出范围 | 默认的 `auto` 在 PR 的首次评审、以及在一次接受了较多 P1 或 P2 发现的评审之后（这是 owner 们选的），以及在一次止步于阶段 1 的评审之后，会运行评审团。 | 有分歧 |

## 设计取舍与否决的替代方案

| 取舍 | 理由 |
| --- | --- |
| 用 museloop 工作流，而不是独立 runner | #1350 规划的就是 museloop 工作流。museloop 为每个席位提供自己的 agent、输出 schema、步骤超时，以及驱动脚本可以读取的运行视图。 |
| 从被派发的 ref 取 `REVIEW.md`，并以绝对路径传入 | 一个正在被评审的 PR 不能削弱评审它的那份策略。出于这个原因，否决了读取 PR 检出目录里的副本。 |
| 检查 ID 来自 `REVIEW.md`，而不是代码里的清单 | 维护者加一项检查只需编辑一个文件，覆盖规则会跟着走。 |
| 提示词里不放策略正文 | 两份副本会漂移。提示词只保留安全规则，而策略改动不得削弱这些规则。 |
| PR 的首次评审以及一次有较多被接受 P1/P2 发现的评审之后用评审团；其余用单个 agent，但在一次止步于阶段 1 的评审之后除外 | owner 们选择了这条规则，而不是每次派发时再选一次。首次评审没有对该 PR 更早的检查，而较多的阻断性发现说明这是个高风险 PR，所以评审团会再复核每一条发现。后续轮次发现较少时用一个 agent，更省账号配额。第 11 步的评测可以改变这条规则。 |
| 在逐行评审之前加一个正当性阶段，用同一批评审者 | owner 们这样选的。逐行评审找的是行内缺陷，不是错误方向，所以阶段 1 先问这个 PR 是否该以当前形态存在。否决了单独设阶段 1 评审者，因为那会增加席位、消耗更多账号配额。否决了两个阶段共用一份报告，因为那样代码就无法保证 agent 先做了阶段 1。 |
| 由代码套用阶段 1 规则，发布器再查一遍 | owner 们要求一个确定性检查。提示词可以请求模型去做阶段 1，但没法保证。策略检查、步骤顺序、schema 和发布器检查共同让阶段 1 在每次评审中都真实发生并套用其规则。出于这个原因否决了仅靠提示词强制。 |
| 阶段 1 出现分歧时由 `vote-1` 决定 | owner 们选择一名投票者。它用多一个阶段解决分歧，然后两名评审者都继续进入逐行评审。 |
| 评审团评审者没有阶段 1 报告时，评审以 Incomplete 结束 | 评审团需要两份裁决。凭一份裁决就决定，会让阶段 1 变成一次没有说明的普通评审。维护者可以重新派发。 |
| 一次止步于阶段 1 的评审之后使用评审团 | 终止意味着没有逐行评审，所以它的计数说明不了 PR 的任何情况。于是下一次评审就是该 PR 的首次逐行评审，和首次评审一样。 |
| 没有有效报告的席位在剩余时间里再跑一次 | 一次失败尝试——比如撞上速率限制或漏掉 `workflow_return`——会让单 agent 评审变成 Blocked。第二次尝试用同样的提示词，只有步骤超时剩下的那点时间，所以一个阶段不会比之前更久。否决了更多次尝试或给一个新的完整超时，因为那会让阶段更长。 |
| 每种引擎同时运行固定数量的 `review` job，每个槽位一个，排成队列 | 一次只跑一个 job 让多 PR 评审变得很慢。同时运行会共享引擎账号的速率限制和配额，所以维护者在仓库变量 `PR_REVIEW_SLOTS` 里设置数量，默认是二。一个 GitHub 并发组一次只跑一个 job，所以每个槽位就是一个组。`prepare` 按运行编号挑槽位，因此连续运行编号会轮流使用各槽位。每次运行都会拿到一个运行编号，其他引擎的运行以及止步于 `prepare` 的运行也会占号，所以同一引擎的两次运行可能拿到同一个槽位，而另一个槽位还空着。否决了挑空闲槽位的做法，因为它必须读取正在运行的 job，而两次运行可能同时读到它们并挑中同一个槽位。运行编号不需要读取。`queue: max` 让其他 job 等待而不是被取消。否决了 `cancel-in-progress`，因为它会取消一次正在运行的评审。 |
| 在 job 日志里打印 agent 日志 | 一次 Blocked 的评审必须不用重跑就给出原因。公开仓库的 job 日志是公开的，所以该步骤只显示有界尾部且不含转义序列，不显示任何含凭证值或令牌模式的片段，并在显示 agent 文本时关掉工作流命令。 |
| 每次运行一条新 issue 评论，既不编辑也不写成 PR review | 每次运行是在另一个时间点评审 PR，head 也常常不同。编辑会把新结果留在早先评论的日期和位置上，读者可能就错过了。代码归属者维护者在 [#1607](https://github.com/musey168/museloop/pull/1607) 中选择了只追加的发布方式。该决策取代了 #1350 和 #464 里的「一条评论」规则。修改请求仍然是一条简短的 PR review，链接到那条评论，每个 head 至多一条。后续运行在同一 head 上保留的修改请求会链接到更早运行的评论。 |
| 不使用行内评论 | 行内评论会为每次运行的每条发现开一个话题。head commit 之外的发现会被丢弃并让评审变成 Incomplete，读者因此会看到缺口。 |
| 始终中性的检查 | 模型输出不确定，所以这个检查不是合并门禁。中性检查把结果显示在 head commit 上。 |
| 为被接受的 P1 或 P2 请求修改；从不批准 | owner 们这样选的。合并框会显示该发现，维护者可以撤销请求。批准权留在维护者手里。 |
| 直到一次 head 与 base 分支都未变化的完整评审出现，才撤销修改请求 | 不完整的评审，或者针对更早 head 或另一个 base 分支的评审，都没有为当前 PR 重新检查该发现。 |
| 当结果为「无阻断性发现」时批准被评审 head 上正在等待的 CI 运行，并指派维护者 | owner 们这样选的，这样在一次不阻断任何内容的评审之后，fork PR 上的 CI 运行也能通过。被批准的运行会执行 fork 的代码。因此，一个未解决的 P1 或 P2、一个待 owner 回答的问题或一次不完整的评审，都会把这些运行留给维护者；评审没读过的那些 commit 的运行也一样。GitHub 不会把 fork 的运行关联到它的 PR，所以同一分支同一 commit 的另一个 PR 的运行看起来也一样。发布器此时不批准任何运行。来自 fork 的运行拿到只读令牌且没有密钥。GitHub 无法指派工作流机器人。 |
| 取消同一个 PR 的更早运行 | #1350 第 10 步。最新的一次派发才是维护者想要的那次。 |
| 驱动脚本一直等到每个席位结束 | 步骤调用可能在 museloop 结束该步骤之前就返回。驱动脚本只在每个步骤结束后读取报告，或在固定等待之后读取。 |
| 用 lockfile 固定 Copilot CLI，以 `npm ci --ignore-scripts` 安装 | 它固定的是 CLI 的每一个依赖，而不只是 CLI 版本。过滤后的环境里没有 `CI`，所以 `COPILOT_AUTO_UPDATE=false` 能在运行时保持那个版本。 |
| 每次运行用一把 Kiro 密钥，从已设置的密钥里随机挑一把 | owner 们这样选的，为的是把评审分散到不止一把密钥上。一个步骤只能按名字取密钥，所以工作流命名 `KIRO_API_KEY` 和 `KIRO_API_KEY_1` 到 `KIRO_API_KEY_10`，并跳过空的那把。只有被挑中的那把密钥会到达 agent。 |

## Owner 决策

这些需要一位有管理员权限的维护者，本设计无法代为决定。

| 决策 | 在 owner 决定之前的风险 | 缓解措施 |
| --- | --- | --- |
| 给 `ai-review` environment 设置一条只允许 `main` 的部署分支规则。GitHub 会在第一次提到它的运行时创建这个 environment（此时没有规则）。等工作流进入 `main` 之后再设置规则，因为那时其他分支发起的运行就用不了这个 environment。不要添加自定义的部署保护规则：配合 `deployment: false`，它会让 job 失败。 | 任何分支上的工作流都能使用这个 environment。 | 只有有写权限的用户才能派发工作流。 |
| 把每个 Kiro 密钥 secret，以及你若使用的 `COPILOT_GITHUB_TOKEN`，移入这个 environment。然后删掉仓库 secret。 | 仓库里的任何工作流都能读仓库 secret。 | 没有其他工作流读取 Kiro 密钥 secret。 |
| 谁负责这把密钥及其预算（#1350 Q6）。评论里倾向于用 GitHub OIDC 走 Amazon Bedrock，把 Kiro 密钥作为兜底。 | 一把长期有效的密钥。`check-secrets` 找不出混淆过的副本。 | 如果某次评审出现意料之外的文本，就轮换密钥。 |
| 保留 `auto` 规则，还是在 #1350 第 11 步评测之后改变规则或默认值。 | 单个 agent 没有对自己的发现的第二次复核。评审团最多跑五个席位，消耗更多账号配额。 | 评论会说明没有第二个 agent 复核这些发现。 |

## 验证与落地

| 证据层 | 必须覆盖的范围 |
| --- | --- |
| 单元测试 | `test/test_pr_review_workflow.py`：策略文件、各 schema、两种模式下的阶段 1 及其分歧裁决与终止、单 agent 与评审团模式、`auto` 对评审者的选择、席位的第二次尝试、步骤调用之后才结束的步骤的等待、覆盖度、风险、被丢弃的发现、裁决规则、安全文本、席位 profile 的只读授予、每个提示词里的安全规则、发布器的检查（包括阶段 1 记录的检查）、每个会阻塞任一脚本的条件的拒绝用例、每次运行的新评论与 5,000 条评论上限、中性检查、修改请求及其撤销、CI 运行批准、被指派者、失败的动作、工作流权限与触发器、各引擎的槽位与队列、策略与席位行数、日志步骤以及 `print-logs` 的边界和扫描，以及共享常量。`test/test_codeowners_risk.py`：`REVIEW.md` 和 `.github/pr-review/` 的代码归属者。`test/providers/test_kiro_cli_unit.py`：Kiro 的错误文本。 |
| 静态检查 | CI 的 Code Quality job 对两个脚本跑 `black`、`isort` 和 `ruff` 死代码门禁。zizmor 工作流审计 `pr-review.yml`。Markdown 链接检查覆盖文档。没有 CI job 对这些文件跑 `mypy` 或 `actionlint`。 |
| 实际运行 | 对一个真实 PR 以 `reviewers=single` 派发。它发布一条新评论、给被评审的 head 加一个中性检查，并报告在 PR 上的每个动作。评论显示策略 SHA-256、阶段 1 决策和每项检查的覆盖度。job 日志在逐行评审之前为每个阶段 1 席位显示一行 `stage 1`。用默认 `auto` 派发会在 `prepare` 日志里给出所选模式及其理由。 |
| 校准 | #1350 第 11 步评测：12 到 30 个来自过往 PR 的带标签样例。它在同一批样例上给 `single` 和 `panel` 评分。它可以改变默认值和 `auto` 规则，并决定任何自动触发。 |

改动 profile、驱动脚本、发布器、模型或 CLI 版本之后要重新验证。这些是验收要求，不是「每一层都已通过」的声明。

## 限制与范围

- agent 不能运行代码。它们追溯代码，运行时行为的证据仍然是 CI。
- agent 以 runner 用户身份运行。阻止席位写文件或执行命令的唯一控制，是 CLI 的只读工具设置。席位可以读取 runner 用户能读取的任何文件。
- museloop 会丢弃超过 32 KiB 的报告，那样该席位就没有报告。评审随即是 Incomplete；如果没有任何评审者有报告，则是 Blocked。
- 每位评审者最多报告 8 条发现，最多列出 50 个跳过的文件。改动文件超过 1,000 个的 PR 是 Blocked。
- GitHub 仍会把 agent 文本中的裸 URL 变成链接。
- 席位的第二次尝试只得到其步骤超时剩下的时间。晚些时候失败的席位没有第二次机会。
- 阶段 1 增加一个阶段，评审团评审者意见不一致时增加两个。评审团评审最多顺序跑五个阶段，但 museloop 会在 145 分钟后停止评审脚本。所以每个阶段只得到那个上限之前的剩余时间。当剩余时间少于步骤超时时，该阶段每个席位的状态会给出这段时间。少于 300 秒的阶段不运行，此时评审是 Incomplete。在默认的 2,700 秒步骤超时下，如果每个更早的阶段都用满了时间，裁决者就不会运行。当评审团评审者在阶段 1 意见不一致时，投票者也不会运行。
- `vote-1` 在阶段 1 单独决定分歧，使用模型 A 和投票者 effort。它按席位顺序拿到两份报告，不带评审者的名字。
- 阶段 1 是一个判断。评论会显示每个 `not_met` 结果的证据，好让作者回应。
- 每种引擎的每个槽位同时只跑一个 `review` job。有两个槽位，或 `PR_REVIEW_SLOTS` 中的数量。一个 job 会等待自己的槽位，即使另一个槽位空着。同一引擎的两次运行可能拿到同一个槽位，因为工作流的每次运行都会拿到一个运行编号。每个槽位最多有 100 个 job 等待，超过上限 GitHub 会取消该 job。长时间等待可能让结果过期。
- `print-logs` 显示每一部分日志的最后 200 行和 32,000 个字符，而公开仓库的 job 日志是公开的。
- museloop 会在席位的 terminal 里任何位置找到 Kiro 错误文本。因此用 `kiro_cli` 时，一个引用了这些文本的文件或回答都会让该席位以失败告终。改动了这些文本的 PR 可能需要改用 `copilot_cli`。
- 超出范围：自动触发（对 fork PR 也一样）、阻断性检查、自动修复、把 CI 结果当作证据、Bedrock OIDC 和影子模式。
