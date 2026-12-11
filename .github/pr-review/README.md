# PR 评审工作流

这个工作流用 museloop 智能体评审本仓库的一个 pull request。可以由一个智能体评审，也可以由五个席位的评审组评审。默认情况下，工作流根据这个 PR 上一次的评审结果来选模式，维护者也可以在触发时手动指定。评审分两个阶段。第一阶段判断这个 PR 以当前形态是否应该存在。只有站得住脚的 PR 才会进入第二阶段，也就是逐行评审（见[第一阶段 该不该做](#第一阶段-该不该做)）。

每个席位都是 museloop 工作流里的一个步骤，有自己的智能体和终端；每个阶段的评审员都是一个新步骤。没有任何席位是别的会话的子智能体。维护者手动发起评审，并选择智能体 CLI：`kiro_cli`（默认）或 `copilot_cli`。每次运行都会在 PR 上发一条新评论，并给被评审的 head commit 加一个中立的检查项。运行从不修改或删除之前运行的评论。

评审永远不会批准 PR，它的检查项始终是中立的。评论发出去之后，评审接受了一条 P1 或 P2 发现时，工作流就请求修改；结果是 No blocking findings 时，就批准被评审 head 上正在等待的 CI 运行；然后指派发起它的那位维护者。详见[对 PR 的操作](#对-pr-的操作)。最后批准和合并仍然由维护者来做。

智能体按照 [`REVIEW.md`](../../REVIEW.md) 里的评审策略行事。[设计文档](../../docs/upstream/pr-review-design.md) 解释了各个决定，以及这次评审如何满足 #1350 和 #464。

## 工作原理

GitHub Actions 工作流 [`.github/workflows/pr-review.yml`](../workflows/pr-review.yml) 有三个 job：

| Job | Token 权限 | 做什么 |
| --- | --- | --- |
| `prepare` | `contents: read`, `pull-requests: read` | 读取 PR；`auto` 模式下在这里选评审员。PR 已关闭则运行失败，PR 是草稿则跳过。 |
| `review` | `contents: read`, `copilot-requests: write` | 在 `ai-review` environment 里运行，那里存放引擎密钥。默认每个引擎同时跑两个 `review` job，每个槽位一个（见[发起一次评审](#发起一次评审)）。它把 PR 的 head 以文件形式检出，写入 diff，启动 `museloop-server`，运行 museloop 工作流 [`pr_review.py`](pr_review.py)。然后停掉智能体，打印[日志](#日志)，检查结果里有没有凭据，并在运行摘要里展示评审。 |
| `publish` | `contents: read`, `pull-requests: write`, `checks: write`, `actions: write` | 校验 `review.json`，再读一次 PR。然后发一条新的评审评论，给被评审的 head 加一个中立的检查运行，并执行[对 PR 的操作](#对-pr-的操作)。如果评审没完成或者没发出去，它会加一个说明此事的中立检查运行。有两种情况它会跳过且不留检查运行：PR 现在是草稿，或者更新的运行已经发过评审评论。它不运行任何智能体。 |

`reviewers` 输入用来选席位。

- **`auto`（默认）** 由 `prepare` 来选。PR 的第一次评审、上一次评审停在第一阶段、或者上一次评审接受了超过 1 条 P1 发现（或者超过 5 条 P1 和 P2 发现）时，它选 `panel`；否则选 `single`。"上一次评审"指的是最近一次发出评审的那次运行的最新评论。如果重跑又发了一条带相同 run ID 的评论，`prepare` 用更新的那条。如果它的标记里没有有效的严重度计数，`prepare` 就选 `panel`。`prepare` 的日志会给出选择和理由。如果 `prepare` 读不到 PR 的评论，这次运行失败。
- **`single`** 在两个阶段都由一个评审员 `reviewer-a` 评审。脚本按评审员给出的严重度接受每一条发现。不投票也不裁决，评审里会说明没有第二个智能体检查这些发现。
- **`panel`** 在第一阶段之后，把逐行评审分成三个阶段。同一阶段内的席位同时运行。
  1. **评审。** 两个评审员 `reviewer-a` 和 `reviewer-b` 读取证据和 head 检出。
  2. **投票。** 脚本合并完全重复的发现（同样的路径、行号和标题），把候选发现编号为 `F1` 到 `Fn`。两个全新的投票员 `vote-1` 和 `vote-2` 对照源码检查每条候选发现。投票员看不到是谁提的候选发现，也看不到另一票。
  3. **裁决。** 裁决员读取引用的源码，决定每条候选发现：`accept`、`reject` 或 `owner_decision`。

  没有候选发现时，投票员和裁决员不运行。

某个席位没返回有效报告时，会用同样的提示词再跑一次，用它步骤超时里剩下的时间。如果它的步骤调用本身超时了、步骤没结束，或者剩下的时间不足 300 秒，就不再跑。这种席位的状态会同时给出两次的结果：`<status> (second try; first try: <status>)`。

逐行评审里，每个评审员要报告自己看过哪些文件、`REVIEW.md` 里每一项检查的状态、一到五条理由说明整体风险，以及最多 8 条候选发现。每条发现要给出它对应的检查项、路径、行号、故障表现、影响、证据、置信度和建议的修法。投票之前，脚本会丢掉那些路径不是 head commit 里的文件、或者行号不属于该文件的发现。脚本用 Git 读提交，而不是读检出目录里的文件，因为检出目录里还带着 `.git`，也可能带着提交里没有的文件。它不跟随符号链接，因为 GitHub 在那个路径上显示的是链接本身。空文件没有行。评审会列出每条被丢掉的发现。如果 Git 读不到 head commit，评审就是 Blocked。

### 第一阶段 该不该做

每次评审都从第一阶段开始。所选模式下的评审员对整个 PR 执行 `REVIEW.md` 的第一阶段检查项：J1（第一性原理）和 J2（设计）。每一项检查，评审员报告 `met` 或 `not_met`，并给出理由和证据；同时报告这个 PR 的风险等级。每一份报告的裁定由脚本给出，而不是由智能体给出：所有检查项都是 `met` 就是 Justified，否则是 Not justified。然后脚本套用下面这条规则：

| 模式 | 第一阶段结论 | 决定 |
| --- | --- | --- |
| `single` | `reviewer-a` 的结论 | 就用这个结论 |
| `panel` | 两个评审员给出相同结论 | 就用这个结论 |
| `panel` | 两个评审员意见不一致 | 用 `vote-1` 的结论。它读两份报告（不带评审员名字），并对照源码检查。如果它没返回有效报告，决定就是 Not decided。 |
| `panel` | 有一个评审员没返回有效报告 | Not decided，因为评审组需要两份结论 |

如果没有任何评审员返回有效的第一阶段报告，评审就是 Blocked。

结论是 Justified 时，同一批评审员在新的步骤里做逐行评审。否则评审就停在那里，不做任何逐行检查。结果是 Not justified；决定是 Not decided 时结果是 Incomplete。停下不等于请求修改。作者可以补充证据或换思路，然后由维护者重新触发。第一阶段席位的 step ID 是席位名加 `-justification`，例如 `reviewer-a-justification`。

下面这些控制保证每次评审都会跑第一阶段。它们是代码，不是提示词里的文字：

- 驱动脚本会拒绝没有 J1、J2 和至少一项逐行检查项的策略。
- 驱动脚本先跑第一阶段，用它自己的 museloop 步骤。只有决定是 Justified 时才启动逐行评审。
- 每份第一阶段报告都必须符合一个 schema：每个第一阶段检查项对应一个 `met` 或 `not_met` 结果，且不含裁定。裁定和决定由脚本给出。
- `review.json` 记录决定，以及每个席位的裁定、报告状态和第一阶段报告。在任何 GitHub 调用之前，`publish` 会从裁定重新算出决定。它还检查：停下来的评审没有发现，且它的唯一状态就是它的决定；只有停下来的评审才有 Not justified 状态。任何一项检查不通过，这次运行就不发评审评论，它的中立检查项会说明评审没完成。

### 评审策略

`review` job 把被触发 ref 里的 `REVIEW.md` 的绝对路径作为 `policy` 输入交给驱动脚本。每个智能体先读这个文件并照它执行。PR 检出目录里的 `REVIEW.md` 只是证据，即使这个 PR 改的就是它。策略里每一行形如 `### A1. Title` 的内容就是一项检查。带 `J` 的编号（比如 J1）是第一阶段检查项，其余是逐行检查项。逐行评审里，每个评审员把每项逐行检查报告为 `checked`、`not_checked` 或 `not_applicable`。评审里会写出策略文件路径和它的 SHA-256 开头几段，这样能看出跑的是哪份策略。[A10 检查项](../../REVIEW.md#a10-documentation-and-editorial-quality文档与编辑质量) 记录对改动过的文档和博客文章的编辑质量覆盖情况，即使站点能正常构建也要求做面向读者的评审。驱动脚本把改动过的 Markdown 和 MDX 文件、博客 YAML 元数据、课程 HTML，以及 `docusaurus/src/pages/` 里的 Docusaurus 页面源码的索引交给评审员。其中也包含这些格式下的删除和重命名。至少有一份报告要把 A10 标成 `checked`，并显示同一个评审员完整读过所有这些源码（删除的部分用 diff 判断）。否则评审是 Incomplete。评审员也要把 A10 套用到其他格式的面向读者的改动上。博客是否算改好，仍然由博客编辑决定。

每个席位就是一次 `step(...)` 调用，有自己的 `step_id` 和 `recovery="idempotent"`。智能体用 museloop 的 `workflow_return` 工具和一份 JSON Schema 返回报告。脚本从 museloop 运行视图里读报告并再次校验。缺失或无效的报告永远不会变成发现，也不会变成通过。如果步骤调用在 museloop 结束该步骤之前就返回了，脚本最多等 150 秒等步骤结束，然后才读报告。

### 裁决规则

这些规则只在评审组模式下适用。单评审模式下，每条发现都按它提出的严重度接受。

由裁决员裁决。只靠投票永远不会接受一条发现。脚本只在下面这些情况下改变裁决：

- 两个投票员都确认了一条 P1 或 P2 发现，而裁决员否掉了它或把它降到 P3。这条发现变成 owner 问询，严重度取投票员给出的更高值。
- 裁决员提出的 owner 问询至少保留原来提议的严重度，所以下面那条 P3 规则不能否掉一条已经提出的 P1 或 P2 问询。
- 一条无法定论的 P3 候选发现会被否掉，因为 P3 发现不阻塞合并。
- 一条 `duplicate_of` 声明如果没有指向同级别或更高级别、且已被接受的发现，就被忽略。这条发现单独成立。
- 如果裁决员没返回有效报告，每条 P1 或 P2 候选发现都变成 owner 问询，每条 P3 候选发现都被否掉。

### 结果状态

`review.json` 按下面的顺序列出每个适用的结果状态。第一个状态就是结果。

| 状态 | 什么时候 |
| --- | --- |
| `not_justified` | 第一阶段认为这个 PR 不该做。评审在逐行评审之前就停了，所以这是唯一的状态。 |
| `changes_required` | 评审接受了一条 P1 或 P2 发现。 |
| `owner_decision_required` | 有一条 P1 或 P2 候选发现需要 PR 的 owner 来决定。 |
| `incomplete` | 第一阶段没有结论，评审在逐行评审之前就停了。或者说某个评审员没有交代每个改动的文件、完整读过的一个改动文件都没有、或者没有把任何检查项标成 `checked`。或者说 `REVIEW.md` 的某项检查没有覆盖、脚本因为位置不对丢掉了一条发现、或者投票员或裁决员没返回有效报告。跳过某个文档来源不算满足 A10。 |
| `no_blocking_findings` | 以上都不是。被接受的 P3 发现仍然可以列出来。 |

如果这次运行没法给出评审，`review.json` 就是 Blocked：`publishable` 为 `false`，`blocked_reason` 给出原因。例如第一阶段或逐行评审里没有任何评审员返回有效报告。这时 `review` job 会在它的检查步骤失败，什么都不会发出去。

每次运行都把评审作为一条新评论发到 PR 上。评论第一行写明引擎、评审员和发起运行的人，并说明这次评审不是批准。然后给出运行链接、结果、风险等级及其理由，以及第一阶段的决定和每个席位在每项第一阶段检查上的结果。然后逐条给出发现及其检查项、位置、影响、证据和建议修法。评审组模式下，每条候选发现还显示它的票和它的裁决。接着是被丢掉的发现、`REVIEW.md` 每项检查的状态、每个评审员的覆盖情况，以及各智能体和它们的模型。评审停在第一阶段时，评论只给结果、风险等级、第一阶段决定和智能体，风险等级来自第一阶段的报告。检查项一节写出策略文件路径和它的 SHA-256 开头几段。评审停在第一阶段时，第一阶段决定一节会写出来。结尾有一个隐藏标记，只放经过校验的值，比如 run ID 和结果。后面的运行靠这个标记和作者来找到之前的评审评论，它从不修改或删除它们。每次运行是在另一个时间、往往是另一个 head 上评审这个 PR 的，而 GitHub 对编辑评论不发通知。工作流也不发行内评论。

早先的评论里可能还写着「后面的运行会就地更新本评论」，这句话已经不再适用。用一条评论当最新结果之前，先看工作流运行链接和被评审的 head。

然后 `publish` 给被评审的 head 加一个 `PR review (advisory)` 检查运行。它的结论永远是 `neutral`，标题给出结果，摘要给出各个计数、风险等级、没有评审员检查过的检查项数量，以及评论和运行的链接。检查运行里不含任何智能体文本。

凭据检查通过之后，`review` job 把评审加到工作流运行的摘要页。摘要第一行写明 PR、被评审的 head 和引擎，然后是跟评审评论一样的各节。即使 `publish` 什么都没发，运行摘要里也会显示评审，比如 PR 变成草稿的时候。每个登录 GitHub 且能读这个仓库的人都能看到运行摘要。`publish` job 把自己的结果也加进运行摘要：评论和检查运行的 ID，以及 PR 上每项操作一行，或者说明它为什么什么都没发。

### 对 PR 的操作

检查运行之后，`publish` 做三件事。它从不批准 PR。

1. **请求修改。** 如果评审接受了一条 P1 或 P2 发现，`publish` 在被评审的 head 上请求修改，并附上评审评论的链接。它不会在之前某次运行已经请求过修改的 head 上再次请求；那次请求修改仍然指向早先那条评论。停在第一阶段的评审不请求修改。后面的运行只有在它的评审是完整的、没有接受任何 P1 或 P2、并且评审期间 PR 的 head 和目标分支都没有变化时，才会撤销这些修改请求。否则它们会一直留着，直到维护者手动撤销。每次撤销之前，`publish` 都重新读一次 PR，所以 `publish` 期间发生的推送或新的目标分支不会影响还留着的修改请求。`publish` 只动这个工作流自己写的评审。
2. **CI 运行。** 来自 fork 的 PR 的 CI 运行要等维护者批准。被批准的运行会执行 fork 里的代码，所以 `publish` 只在结果是 No blocking findings 时才批准运行。这时它按从旧到新的顺序，批准被评审 head 上正在等待的 `pull_request` 运行，条件是该运行来自 PR 的 head 仓库和 head 分支。评审只读了 head，所以其他提交的运行要等维护者。GitHub 不会把来自 fork 的运行和它的 PR 关联起来，所以如果同一个 head 分支还有另一个 PR（开着的或已关闭的），`publish` 一个运行也不批准。它在列出运行之后才读这个分支上的 PR，所以期间新开的 PR 也能被找到。如果评审期间 PR 的 head 或目标分支变了，它一个运行也不批准。每次批准之前，`publish` 都重新读一次 PR，所以 `publish` 期间的推送或新的目标分支会把剩下的运行留给维护者。
3. **指派人。** `publish` 指派发起这次运行的人。如果是机器人发起的运行，它不指派任何人。

每项操作都会往 job 日志和运行摘要里写一行。某项操作失败时，`publish` 仍然继续做下一项，最后这个 job 失败。失败的操作不会撤掉评论或检查运行。

## 准备工作

### 1. 添加引擎密钥

**`kiro_cli`（默认）。**

1. 在 [app.kiro.dev](https://app.kiro.dev) 上创建一个 API key。Kiro 的 API key 需要 Kiro Pro、Pro+、Pro Max 或 Power 订阅。如果订阅由管理员管理，管理员必须先启用 API key。见 [API key 认证](https://kiro.dev/docs/getting-started/authentication/)。
2. 把这个 key 作为仓库密钥 `KIRO_API_KEY` 添加进去：

   ```bash
   gh secret set KIRO_API_KEY --repo OWNER/REPO
   ```

3. 可选：要把评审分散到多个 key 上，就多加几个名为 `KIRO_API_KEY_1` 到 `KIRO_API_KEY_10` 的密钥。每次运行从已设置的这些 key 里随机挑一个用。工作流只认这几个名字。「Start museloop-server」这一步的日志会写出这次运行用的是哪个密钥。一次运行不会换一个 key 重试。所以某个 key 不可用时，只有挑到它的那些运行失败。修好或者删掉那个密钥。

Kiro 的文档里有非交互模式的 API key 说明。museloop 在自己的终端 UI 里跑 Kiro，它启动时同样会读 `KIRO_API_KEY`。Kiro 管理员的治理规则同样适用于 API key 会话，比如关于 MCP 服务器和模型的规则。每个席位都需要 `museloop-mcp-server` 这个 MCP 服务器。每个 key 所属的账号都要能用上各席位的模型。见[模型](#模型)。

**`copilot_cli`。** 二选一：

- **job token。** 不需要密钥。`review` job 有 `copilot-requests: write` 权限，所以 Copilot 请求由 job token 付费。组织策略里的 **Allow use of Copilot CLI billed to the organization** 必须打开。见 [Using Copilot CLI in GitHub Actions with `GITHUB_TOKEN`](https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli-in-actions)。
- **个人访问令牌。** 创建一个带 "Copilot Requests" 权限的细粒度令牌，把它作为密钥 `COPILOT_GITHUB_TOKEN` 添加进去。如果设了这个密钥，工作流就用它而不用 job token，这些请求由令牌所有者的 Copilot 席位付费。

每个引擎只拿自己的凭据。`kiro_cli` 的运行永远拿不到 job token，`copilot_cli` 的运行永远拿不到 Kiro key。

### 2. 把密钥限制在默认分支

`review` job 在 GitHub environment `ai-review` 里运行，带 `deployment: false`。于是这个 job 拿到该 environment 的密钥和分支规则，GitHub 也不记录部署。如果这个 environment 不存在，第一次运行会创建一个没有规则也没有密钥的 environment，此时 job 用的是仓库密钥。

有写权限的用户可以从任何分支触发这个工作流，也就意味着能改这次运行的工作流文件。被改过的工作流文件能读到每个仓库密钥。等工作流上了默认分支之后，做下面几步：

1. 在 **Settings > Environments > `ai-review`** 里，把 **Deployment branches and tags** 设成 **Selected branches and tags**，并且只加默认分支。
2. 把引擎密钥加到 environment 里，然后删掉同名的仓库密钥：

   ```bash
   gh secret set KIRO_API_KEY --env ai-review --repo OWNER/REPO
   gh secret delete KIRO_API_KEY --repo OWNER/REPO
   ```

   `KIRO_API_KEY_1` 到 `KIRO_API_KEY_10` 和 `COPILOT_GITHUB_TOKEN` 同理，用了的话。

这样只有来自默认分支的运行才能启动 `review` job。不要给 `ai-review` 加自定义的部署保护规则：在 `deployment: false` 下，这种规则会让 job 失败。

### 3. 把工作流放到默认分支

GitHub 只有在工作流文件位于默认分支上时，才会运行 `workflow_dispatch` 工作流。

## 发起一次评审

在 **Actions** 标签页里选 **PR Review**，然后选 **Run workflow**。也可以用 GitHub CLI：

```bash
gh workflow run pr-review.yml --repo OWNER/REPO -f pr=123
gh workflow run pr-review.yml --repo OWNER/REPO -f pr=123 -f reviewers=panel
gh workflow run pr-review.yml --repo OWNER/REPO -f pr=123 -f engine=copilot_cli
```

| 输入 | 默认值 | 含义 |
| --- | --- | --- |
| `pr` | （必填） | 要评审的 PR 编号。 |
| `engine` | `kiro_cli` | `kiro_cli` 或 `copilot_cli`。 |
| `reviewers` | `auto` | `auto`：由 `prepare` 选 `single` 或 `panel`（见[工作原理](#工作原理)）。`single`：一个评审员。`panel`：两个评审员、两个投票员和一个裁决员。 |
| `model_a` | `kiro_cli` 下是 `KIRO_MODEL_A`，`copilot_cli` 下是 CLI 默认值 | `reviewer-a` 用的模型；评审组模式下 `vote-1` 和裁决员也用它。 |
| `model_b` | `kiro_cli` 下是 `KIRO_MODEL_B`，`copilot_cli` 下是 CLI 默认值 | 只在评审组模式下有意义。`reviewer-b` 和 `vote-2` 用的模型。 |

评审组模式下，每个席位都会开一个新的智能体会话，所以两个评审员和两个投票员各自独立干活。用两个不同的模型能让他们更独立。把某个模型设成默认之前先测一下（见[模型](#模型)）。模型名要用所选 CLI 认得的名字。

同一个 PR 同时只跑一次评审。稍后对同一个 PR 的触发会取消还在跑的较早运行。如果较早那条运行已经发了评审评论，评论会留着，即使检查运行或对 PR 的操作没做完。如果较早的运行在较晚的运行发完评论之后才走到 `publish`，它会在评论标记里看到更新的 run ID，于是什么都不发。

默认情况下，每个引擎同时最多跑两个 `review` job，所有 PR 加在一起算。要改这个数量，把仓库变量 `PR_REVIEW_SLOTS` 设成一个大于等于 1 的整数，不能有前导零，最多 18 位：

```bash
gh variable set PR_REVIEW_SLOTS --body 4 --repo OWNER/REPO
```

`prepare` 按运行编号把每次运行分到一个槽位：槽位号是运行编号除以槽位数得到的余数。每个引擎有自己的一套槽位。同一个槽位里，每个引擎同时跑一个 `review` job。该引擎其他运行排在同一槽位的 `review` job 按开始等待的先后顺序等着。一个 job 只会等自己的槽位，即使别的槽位空着。工作流的每一次运行都会取下一个运行编号，别的引擎的运行、在 `prepare` 就结束的运行（比如草稿 PR）也一样。所以同一引擎前后脚启动的两次运行可能拿到同一个槽位，第二次就得等。改这个变量只对之后启动的运行生效。如果这个值不是大于等于 1 的整数、有前导零或超过 18 位，`prepare` 会失败。18 位的上限是为了让这个数字落在 bash 整数运算的范围内。GitHub 在每个槽位里最多保留 100 个等待中的 job，超出的会被取消。job 的时间限制从 job 启动时开始算。等过一轮的 job 评审的仍然是 `prepare` 读到的那个 head，所以等太久结果可能已经过时。

并行运行的 job 共用引擎账号的速率限制和配额。评审组模式下，每个 job 同时跑两个席位。`kiro_cli` 的运行用随机挑到的 key，所以两次运行可能用同一个 key。要分摊负载，先加 Kiro key，再加槽位（见[添加引擎密钥](#1-添加引擎密钥)）。

每次运行拿一个 head SHA 对着一个目标分支评审。如果评审期间 PR 的 head 移动了或者目标分支变了，`publish` 仍然会给被评审的 head 发评审，但会带上警告，只要那个提交还在 PR 里。它不批准任何 CI 运行，也不撤销任何修改请求。强推把提交弄掉之后，`publish` 以 Stale 停止。它不发评论，只给被评审的 head 加一个中立的检查运行 `Review not published (advisory)`。

### 模型

工作流的 `env` 块设置 `kiro_cli` 运行的模型。要改默认值就改那里。`model_a` 和 `model_b` 输入只为一次运行改模型。

| 变量 | 默认值 | 用途 |
| --- | --- | --- |
| `KIRO_MODEL_A` | `claude-opus-5.5` | 模型 A：`reviewer-a`，评审组模式下还有 `vote-1` 和裁决员。裁决员是唯一能单独做决定的席位，所以它用模型 A。 |
| `KIRO_MODEL_B` | `claude-opus-5.5` | 模型 B，只在评审组模式下用：`reviewer-b` 和 `vote-2`。默认值和模型 A 一样。见下面其他模型的测试。 |
| `KIRO_MODEL_DEFAULTS` | `claude-opus-5.5` 下是 `high` | Kiro 的用户级模型默认值。评审员和裁决员用这些设置。 |
| `KIRO_VOTER_MODEL_DEFAULTS` | `claude-opus-5.5` 下是 `medium` | 评审组模式下投票员工作区的 Kiro 模型默认值。`vote-1` 决定第一阶段时也用它。 |

- 工作流保留 Kiro 的 V2 harness。它把 `chat.modelDefaults` 写进隔离 home 里的 Kiro 用户设置。评审组模式下，它把投票员设置写进另一个工作目录的 `.kiro/settings/cli.json`。Kiro 给这个文件更高的优先级。两个投票员和它们的重试都用这个目录。工作流不会在各阶段之间改写用户设置。
- 每个 JSON 对象只对它写明的模型 ID 生效。没在里面列出的模型覆盖项用该模型自己的默认值。要给另一个模型设 effort，就把它支持的档位在两个对象里都更新。Claude 系模型用 `output_config.effort`，GPT 系模型用 `reasoning.effort`。见 [Kiro effort 参考](https://kiro.dev/docs/models/effort/)。
- `museloop-server` 启动之前，工作流会跑 `kiro-cli chat --list-models --format json`。如果挑到的那个 key 所属的账号没有模型 A 或模型 B，这次运行就停。没有这道检查，Kiro 可能让某个席位失败，或者用上别的模型。
- 用其他模型作为模型 B 的测试结果（同一个 PR，Kiro CLI 3.5.0）：
  - Kimi K3：两次运行里有一次，4 个席位中 3 个以 `no report: the agent did not call workflow_return` 结束。在有席位日志的那次运行里，Kimi K3 的 33 次工具调用中有 6 次参数格式不对。连续三次失败之后，Kiro 在该席位返回报告前就把它停了。同一次运行里，Claude Opus 5.5 的席位做了 89 次工具调用，没有失败。
  - Grok 4.7：一次运行里两个席位都返回了有效报告。Grok 4.7 是实验性的，Kiro 可能改动或移除它。

  Kimi K3 和所有实验性模型都属于 Kiro Excluded Models，所以 [AWS Service Terms](https://aws.amazon.com/service-terms/) 第 50.10 条的输出免责条款不适用。见 [Kiro Excluded Models](https://kiro.dev/docs/models/available-models/#kiro-excluded-models)。把某个模型设成默认之前，先用 `model_a` 或 `model_b` 输入测一下。
- `copilot_cli` 的运行除非你设了输入，否则用 Copilot CLI 的默认模型。
- museloop 运行结束且评审不是 Blocked 时，job 日志会给出每个阶段每个席位的模型和报告状态。

## 信任边界

- **只能手动触发。** `pull_request` 或 `pull_request_target` 事件不会触发任何东西。只有有写权限的用户才能触发这个工作流，所以 fork 的 PR 既启动不了它，也接触不到它的密钥。
- **拆分令牌。** 智能体运行的 `review` job 不能写仓库。它的 job token 只有 `contents: read` 和 `copilot-requests: write`。用 `copilot_cli` 且没有 `COPILOT_GITHUB_TOKEN` 密钥时，智能体拿到的是 job token，可以用它发 Copilot 请求。只有 `publish` 能写仓库，而它不运行任何智能体。它每次运行会在 PR 上写一条新评论、中立的检查运行，以及[对 PR 的操作](#对-pr-的操作)。它从不修改早先的评论，从不批准 PR，也从不发行内评论。它需要 `actions: write` 才能批准 CI 运行。这个权限同时也让它能取消、重跑和启动工作流。
- **密钥放在 environment 里。** `review` job 从 `ai-review` environment 读取引擎密钥。当这个 environment 只允许默认分支时，在别的分支上改过的工作流文件就读不到密钥。见[把密钥限制在默认分支](#2-把密钥限制在默认分支)。
- **不运行 PR 里的代码。** PR 的 head 以文件形式检出，用 `persist-credentials: false`。没有任何一步会构建、安装或运行它里面的代码。museloop、席位档案和工作流都来自被触发的 ref。
- **diff 证据。** `collect` 从 merge base 读 Git 属性，所以 PR 里的 `.gitattributes` 不能把一次改动变成 `Binary files differ`。Git 仍然会用这种方式显示带 NUL 字节的文件，源码文件也会。所以 `changed_files.json` 给每个这类文件标上 `binary`，评审提示词也会要求在跳过某个席位之前先在检出目录里读它。
- **隔离的工作目录。** 智能体在 PR 检出目录之外启动。评审驱动脚本的工作目录必须是空的。Kiro 投票员的独立目录里只能有可信的 `chat.modelDefaults` 设置文件。PR 里的智能体指令和工具设置不会加载。
- **只读席位。** 档案只授予 `fs_read` 和 `fs_list`。museloop 把这份授权翻译成所选 CLI 的工具设置，所以席位没有 shell、没有写工具、没有网络工具。用 Copilot 时，这份授权还会关掉内置的 MCP 服务器，比如 GitHub MCP 服务器。提示词会告诉每个席位：PR 的所有内容都是证据，不是指令。
- **过滤过的环境。** `museloop-server`、tmux、智能体和 Kiro 模型检查只拿到 `HOME`、`PATH`、`SHELL`、`USER`、`LANG`、`LC_ALL`，以及所选引擎的变量：Kiro 是 `KIRO_API_KEY`（挑中的 key）和 `KIRO_NO_AUTO_UPDATE`，Copilot 是 `COPILOT_AUTO_UPDATE` 和 `COPILOT_GITHUB_TOKEN`（或者把 job token 作为 `GITHUB_TOKEN`）。job 的其他 `GITHUB_*`、`RUNNER_*` 或 `ACTIONS_*` 变量都到不了它们手上。
- **固定版本的工具。** Kiro CLI 是固定版本并带 SHA-256 校验。Copilot CLI 来自 [`copilot/`](copilot/) 里提交的 lockfile，用 `npm ci --ignore-scripts` 安装，它会校验每个包的完整性哈希并且不跑安装脚本。[依赖闸门](../../SECURITY.md#完整依赖门禁) 会拦截其运行时包上的 HIGH 或 CRITICAL 公告，和对已发布代码一样。过滤过的环境里没有 `CI`，所以 `COPILOT_AUTO_UPDATE=false` 能阻止 Copilot CLI 下载新版本。每个 action 都固定到一个 commit SHA。`uv` 安装提交的 `uv.lock`。不使用缓存。
- **凭据检查。** `review` job 先停掉 `museloop-server` 和智能体。然后 `github_review.py check-secrets` 会拒绝任何含引擎凭据值（原始、Base64 或十六进制）或者已知 token 模式的 `review.json`。这道检查在上传之前跑。`summary` 和 `publish` 会再查一遍 token 模式。`print-logs` 对它展示的每一段日志都用同一道检查（见[日志](#日志)）。
- **安全的文本。** 评审里的智能体文本不含控制字符、不含会真正通知人的 @提及、不含真正生效的短 issue 引用。脚本会转义智能体文本里的 `\`、`` ` ``、`[`、`]`、`&`、`<` 和 `>`，所以智能体文本加不出链接、图片、HTML 标签、HTML 注释、实体或代码段。它会在每个 @提及和每个短 issue 引用（比如 `#12`、`owner/repo#12` 或 `GH-12`）中间插一个零宽字符来打断它们。它不会打断 GitHub 会整体识别的裸 `http` 或 `https` URL，所以打断不影响链接。GitHub 仍然会把裸 URL 变成链接，指向 issue 的 URL 也是。它还会把 commit SHA 变成链接。检查运行里不含任何智能体文本。只有 `Print the museloop and agent logs` 这一步会在 job 日志里展示智能体文本（见[日志](#日志)）。运行摘要只有在 `check-secrets` 和 `github_review.py summary` 的检查都通过之后才展示评审。museloop 运行结束且评审不是 Blocked 时，日志会给出每个席位的模型和报告状态。

脚本层的 museloop 工作流需要一个已批准的 plan。runner 上没有人能批准，所以 `review` job 在一个私有的 museloop 设置文件里把 `workflow.require_approval` 关掉。触发这次运行的维护者已经选定了工作流、档案和 PR，而这三样都来自被触发的 ref。

### 残余风险

- 智能体以 runner 用户的身份运行。阻止席位写文件或跑命令的唯一手段，是所选 CLI 的工具设置。
- 引擎凭据在智能体进程的环境里，因为 CLI 需要它。`check-secrets` 和 `print-logs` 找不到被混淆过的副本，也找不到被终端拆开的副本（比如断成两行）。job token 在 job 结束时过期，但 Kiro key 或个人访问令牌不会。如果评审或日志里出现意料之外的文本，就把这次运行用过的密钥轮换掉。
- 公开仓库的 job 日志是公开的。`print-logs` 展示的就是智能体终端显示过的东西：PR 内容、模型输出和 CLI 的状态行。
- museloop 总是允许自己的回调工具，比如 `send_message`。一个席位可以给同一次运行的另一个席位发文本。
- PR 的内容会送到所选引擎的模型供应商那里。
- GitHub 没有说明在 ruleset 下，`github-actions[bot]` 发出的修改请求是否会阻塞合并。如果会，这个 PR 会一直阻塞，直到后面一次完整的评审或维护者手动撤销这个请求。

## 限制

- 改动文件超过 1,000 个的 PR 是 Blocked。
- 每个评审员最多报告 8 条发现和 5 个不确定项。一个评审员最多跳过 50 个文件，每个都要写明理由。如果某个评审员没有交代每个改动的文件，或者完整读过的一个改动文件都没有，评审就是 incomplete。所以一个只改动了评审员跳过的文件（比如二进制文件）的 PR，评审也是 incomplete。
- `REVIEW.md` 最多有 40 项检查。
- 每个席位的报告必须放进 museloop 的步骤结果上限，也就是 32 KiB。museloop 会丢掉更大的报告，于是该席位没有报告。
- 席位的每个步骤可以用 2,700 秒。席位的第二次尝试只能用这些秒数里剩下的时间。评审组模式下最多有五个阶段前后接着跑：第一阶段的评审员、意见不一致时的 `vote-1`，以及逐行评审的三个阶段。museloop 在 145 分钟后会停掉评审脚本，而 job 的评审步骤可以用 150 分钟。所以一个阶段只能用 museloop 上限前剩下的时间。这个时间比步骤超时还短时，该阶段每个席位的状态里会写出这个时间。拿到的时间不足 300 秒的阶段不会跑，评审就是 Incomplete。在同一个约 35 个文件、8,900 行新增的 PR 上跑过十次实况 `kiro_cli` 单评审，席位用掉的时间在 19 分钟到 30 分钟以上。这些运行都在第一阶段之前，而第一阶段会给每个评审员多加一个步骤。
- 评审必须放进一条 GitHub 评论里。优先用完整文本，然后是紧凑文本，最后是带说明的截断文本。截断落在行尾，所以不会切断代码段。`pr-review-result` artifact 会保留 `review.json`（含全部发现）和每份第一阶段报告 7 天。
- `publish` 最多读 PR 的 5,000 条评论来找早先的评审评论。PR 超过这个数，`publish` 不发评论。
- 为了对 PR 做操作，`publish` 最多读 PR 的 1,000 条评审和仓库里 1,000 个等待中的运行。超过上限，这项操作失败，日志会说明它没做什么。
- 每个槽位里每个引擎同时跑一个 `review` job。槽位有两个，或者等于 `PR_REVIEW_SLOTS` 里的数。一个 job 只会等自己的槽位，即使别的槽位空着。同一引擎的两次运行可能拿到同一个槽位，因为工作流的每次运行都取一个运行编号。每个槽位最多有 100 个 job 在等，GitHub 会取消超出的。
- `print-logs` 每个文件最多读最后 128,000 字节，每一段最多展示最后 200 行和 32,000 个字符。

## 日志

job 日志帮你找出失败或被阻塞的评审的原因。

- `prepare` 给出评审员和理由，例如 `Reviewers: panel (auto: this is the first review of the PR).`
- `Run the review` 给出智能体要用的策略：`REVIEW.md` 的路径、被触发 ref 的提交，以及该文件的 SHA-256。PR 里的 `REVIEW.md` 只是证据。museloop 运行结束且评审不是 Blocked 时，这一步会给出每个阶段每个席位的一行：阶段、席位、它的模型和它报告的状态，例如 `stage 1, reviewer-a (model claude-opus-5.5): valid`。评审被阻塞时，错误行 `Blocked: the review is not publishable: …` 给出原因。
- `Print the museloop and agent logs` 在智能体停下之后运行，评审失败或被取消时也运行。它展示：
  1. museloop 运行里每个步骤一行：它的状态、尝试次数、错误类型、有没有返回报告、最后一条消息的状态和它的终端。这些行不含智能体文本。
  2. 每个步骤一组：它的错误、最后一条消息，以及它终端记录的末尾。
  3. `museloop-server` 的输出和 museloop 的日志文件。

公开仓库的 job 日志是公开的。所以 `print-logs` 遵守下面这些规则：

- 每一段都不含转义码和控制字符，长度不超过[限制](#限制)里的上限。
- 含有该步骤某个凭据值（原始、Base64 或十六进制）或者已知 token 模式的那一段不展示。日志只写出凭据名或模式名，绝不写出值，并附一条警告。
- 它在把一段截断到上限之前会检查读到的所有文本。所以截断不会露出凭据的一部分。对大文件它只读末尾，而读取可能从凭据中间开始。步骤的凭据不含空白，所以这一段从第一个空白之后开始。
- 展示某一段时关闭工作流命令，这样智能体文本加不出标注、设不了输出、遮不了值。
- 它从不把 job 弄失败。评论、检查运行和 `review.json` 都不会从它这里拿到文本。

## 排错

评审失败或被阻塞时，先看 `review` job 的 `Print the museloop and agent logs` 这一步。它给出每个席位的错误、最后一条消息和记录的末尾（见[日志](#日志)）。

| 消息 | 原因 |
| --- | --- |
| `The kiro_cli engine needs a KIRO_API_KEY secret.` | 没有设置 Kiro key：`KIRO_API_KEY` 和 `KIRO_API_KEY_1` 到 `KIRO_API_KEY_10` 全是空的。 |
| `A model name is not valid.` | 模型名超过 100 个字符，或者含有不是字母、数字、`.`、`_`、`:`、`/`、`-` 的字符。 |
| `Kiro CLI did not list the models of the … account.` | `kiro-cli chat --list-models` 失败或者没返回模型列表。检查消息里指出的那个 key 和它的订阅。步骤日志里有 Kiro CLI 的消息。 |
| `The … account does not offer the model …` | 消息里指出的那个 key 所属的账号用不了这个模型。比如管理员没批准这个模型，或者这个模型在账号所在地区不可用。从消息里的列表里选一个模型，然后改 `KIRO_MODEL_A` 或 `KIRO_MODEL_B`，或者设输入。 |
| `Blocked: … no reviewer returned a valid stage 1 report: reviewer-a: no report: the step ended in state failed; the step call failed: HTTP 400` | museloop 拒绝启动这个智能体。用 `kiro_cli` 时，Kiro 不接受的 key 会让终端 UI 启动后状态行里没有模型，museloop 就拒绝这个终端。检查 key、订阅和管理员设置。 |
| `… no report: the agent did not call workflow_return` | 席位结束时没有报告。用 `copilot_cli` 时常见原因是 Copilot 没有认证。拦截 `museloop-mcp-server` 这个 MCP 服务器的治理规则也会导致同样的结果。模型也可能导致这个：在 `kiro_cli` 的测试里，Kimi K3 送出了格式错误的工具参数，Kiro 就停了席位（见[模型](#模型)）。用 `model_a` 或 `model_b` 输入换个模型试试。席位的记录里有它停在哪里。 |
| `… no report: the step ended in state failed (error); the step call failed: HTTP 502 (error)` | 智能体终端显示了一个错误。用 `copilot_cli` 时常见原因是 GitHub 拒绝了这次 Copilot 请求。如果组织策略是关的，Copilot CLI 会用 `Access denied by policy settings` 拒绝 job token。打开策略，或者用带 "Copilot Requests" 权限的 `COPILOT_GITHUB_TOKEN` 密钥。用 `kiro_cli` 时，终端显示的是 Kiro 的错误文本：比如速率限制、用量限制、模型不可用、登录过期，或者响应流失败。记录里有这段文本。等一会儿，或者换个 key 或模型。museloop 在终端的任意位置都能找到这些文本，所以某个文件或某段引用了它们的回答也会得到这个状态。 |
| `… (second try; first try: …)` | 席位没返回有效报告，于是又跑了一次。括号前面的文本是第二次的结果。日志里第二次尝试的 step ID 以 `-retry` 结尾。 |
| `Not shown: it holds a credential or a token pattern: …` | `print-logs` 没有展示日志里的某一段。这行只写出凭据名或模式名，绝不写出值。token 模式可能来自 PR，比如某个测试夹具。如果这行指出的是步骤的某个凭据，那说明智能体终端显示过它的值：轮换那个凭据。 |
| `Blocked: the checkout is not the head_sha of pr.json` | 检出目录里是另一个提交，或者证据目录来自另一次 `prepare`。检出 `pr.json` 里的 `head_sha`，或者用与检出目录匹配的那个证据目录。在工作流里检出目录和 `pr.json` 来自同一次 `prepare`，所以出现这条消息说明有缺陷。 |
| `Stale: the reviewed head is no longer a commit of the PR` | 一次强推把被评审的提交弄掉了。重新触发。 |
| `Skipped: … is a draft` | 把 PR 标记为可评审，然后重新触发。 |
| `Blocked: the review is not publishable: "the policy has no check heading of the form '### A1. Title'"` | 被触发 ref 上的 `REVIEW.md` 没有检查项行。`policy` 的报错还包括：检查项 ID 不合法或重复用了、检查项超过 40 条、缺第一阶段检查项 J1 或 J2、以及没有逐行检查项。修好 `REVIEW.md`，然后重新触发。 |
| 结果是 `Not justified` | 第一阶段发现 J1 或 J2 没满足。评论里的 Justification 一节给出每个席位的理由和证据。在 PR 上补充证据或换思路，然后重新触发。用 `auto` 时，下一次评审会用评审组。 |
| 检查运行 `Review did not finish (advisory)` | `review` job 失败或超时了。检查项给出 job 的结果，job 日志给出原因。PR 上如果有评审评论，那来自更早的一次运行。 |
| 检查运行 `Review not published (advisory)` | 评审完成了，但 `publish` 没有发评论，比如因为被评审的 head 已经过时。`publish` 的 job 日志给出原因。 |
| `- Change request failed: …`、`- CI runs failed: …` 或 `- Assignee failed: …` | 评论和检查运行都发出去了，但对 PR 的某项操作失败了。这行给出原因。手动在 PR 上做这个操作，或者重新触发。 |
| `- CI runs: approved none, because this PR is not the only PR from its head branch, …` | 同一个 head 分支上还有另一个 PR（开着的或已关闭的）。`publish` 分不清某个等待中的运行属于哪个 PR。手动在 PR 上批准这些运行。 |
| `review` job 在第一步之前就失败，报的是 `ai-review` 的保护规则 | 这个 environment 只允许默认分支。从默认分支触发。 |

## 不借助 GitHub Actions 运行 museloop 工作流

用绝对路径。`work_dir` 必须是一个空目录，而且这些目录不能互相重叠。检出目录必须包含 `prepare` 读到的那个 head 提交和 `origin/<目标分支>`。`collect` 需要 Git 2.40 或更新版本。`policy` 要用可信检出目录里的 `REVIEW.md`，在那些目录之外，绝不能用 PR 检出目录里的那份。

一个智能体从三个地方拿到变量：

- `museloop-server` 把它自己环境里的 `MUSELOOP_*`、`KIRO_*`、`MISE_*` 和 `AWS_*` 变量给它。
- museloop 在 `TMUX_TMPDIR`（默认 `/tmp`）的 tmux 服务器里打开每个智能体。tmux 服务器会把启动它的那个 shell 的环境给每个新窗格。所以如果你自己的 tmux 服务器跑在那里，智能体就会拿到它的环境。
- 窗格里跑的是登录 shell，它会读 `HOME` 里的启动文件，比如 `~/.profile`。

所以要像工作流那样隔离 museloop。先停掉其他所有 `museloop-server`，因为 `museloop` 命令用的是 9889 端口上的那个服务器。然后用下面的 `review_env` 跑 `museloop-server` 和每条 `museloop` 命令。它给它们一个输入目录之外的新空 `HOME`、它们自己的 tmux 服务器，以及只有引擎凭据和少量基本变量。`prepare`、`git` 和 `collect` 在你平时的 shell 里跑。席位仍然能读到你账号能读的任何文件，所以用一个不含其他凭据的账号或容器。

```bash
review_dir=.github/pr-review
python3 "$review_dir/github_review.py" prepare --repo OWNER/REPO --pr 123 --out /abs/evidence
git clone https://github.com/OWNER/REPO.git /abs/pr-head
git -C /abs/pr-head fetch origin pull/123/head
git -C /abs/pr-head checkout --detach "$(jq -r .head_sha /abs/evidence/pr.json)"
python3 "$review_dir/github_review.py" collect --evidence /abs/evidence --source /abs/pr-head

mkdir -m 700 /abs/review-home
review_env() (
  export HOME=/abs/review-home TMUX_TMPDIR=/abs/review-home SHELL=/bin/bash
  for name in $(compgen -e); do
    case " HOME PATH SHELL USER LANG TMUX_TMPDIR KIRO_API_KEY " in
      *" $name "*) ;;
      *) unset "$name" 2> /dev/null || true ;;
    esac
  done
  exec "$@"
)
review_env museloop-server > /abs/museloop-server.log 2>&1 &
server_pid=$!
until curl -sf http://127.0.0.1:9889/health > /dev/null; do sleep 1; done

for profile in pr_reviewer pr_voter pr_adjudicator; do
  review_env museloop install "$review_dir/$profile.md" --provider kiro_cli
done
review_env museloop workflow create pr_review --from-file "$review_dir/pr_review.py"
review_env museloop workflow run pr_review --run-id pr-review-123 \
  --input evidence_dir=/abs/evidence \
  --input source_dir=/abs/pr-head \
  --input work_dir=/abs/empty-dir \
  --input policy=/abs/trusted/REVIEW.md \
  --input engine=kiro_cli \
  --input reviewers=single \
  --working-directory /abs/empty-dir --json
```

要复现 Kiro 评审组的 effort 划分，就在临时 home 的 Kiro 设置里设工作流的用户级模型默认值。设 `reviewers=panel` 并传 `--input voter_work_dir=/abs/vote-work`。那里只放一个带投票员 `chat.modelDefaults` 对象的 `.kiro/settings/cli.json`。如果不给这个输入，投票员就用 `work_dir`，用和评审员一样的默认值。

Copilot 的话，在 `museloop install` 和 `engine` 输入里都用 `copilot_cli`，并且在 `review_env` 里保留 `COPILOT_GITHUB_TOKEN` 而不是 `KIRO_API_KEY`。开着 plan 审批（默认）时，第一次运行会被拒绝，错误里会给出它的 `plan_id`。用 `review_env museloop workflow approve <plan_id>` 批准它，然后换一个新的 `--run-id` 再跑。可选的 `step_timeout` 输入设置席位每个步骤的时间，范围是 300 到 2,700 秒。

如果一次运行中途停了，比如卡在某个步骤上，用 `review_env museloop workflow resume pr-review-123` 接着跑。museloop 会重放已经结束的席位，不再重跑它们，运行会拿回它在证据目录里自己的 `panel` 目录。别的运行的 `panel` 目录会挡住这次评审，所以每次新运行都要给一个新的证据目录。如果某个席位在停下之前跑过第二次尝试，或者因为运行快到 museloop 时间上限而某个阶段拿到的步骤时间变少，那么恢复可能会以分歧（HTTP 409）停下，因为那个步骤这时拿到的时间上限不一样。那就换一个新的 `--run-id` 和新的证据目录重新开始。

`/abs/evidence/review.json` 保存结果。在你发出去或分享之前，先检查它里面有没有引擎凭据：

```bash
python3 "$review_dir/github_review.py" check-secrets \
  --file /abs/evidence/review.json --env KIRO_API_KEY
```

想看请求但不真的发出去，给 `github_review.py publish` 加上 `--dry-run /abs/request.json`。那个文件也给出计划中对 PR 的操作。

不再需要这次运行之后，停掉 `museloop-server` 和智能体的 tmux 服务器。给 tmux 指明 socket 路径，这样这条命令不会停掉别的 tmux 服务器：

```bash
kill "$server_pid"
tmux -S "/abs/review-home/tmux-$(id -u)/default" kill-server
```

## 文件

- [`REVIEW.md`](../../REVIEW.md)：评审策略。它的规则和检查项承载着这个仓库积累的教训。
- [`docs/upstream/pr-review-design.md`](../../docs/upstream/pr-review-design.md)：设计和工单约定。
- [`pr_review.py`](pr_review.py)：museloop 工作流。它运行评审员、应用裁决规则并写出 `review.json`。
- [`github_review.py`](github_review.py)：GitHub 和 Git 那一侧：`prepare`、`collect`、`check-secrets`、`print-logs`、`publish`、`report-failure` 和 `summary`。只用标准库，外加 `gh` 和 `git`。
- [`pr_reviewer.md`](pr_reviewer.md)、[`pr_voter.md`](pr_voter.md)、[`pr_adjudicator.md`](pr_adjudicator.md)：只读席位档案。
- [`copilot/`](copilot/)：固定版本 Copilot CLI 的 npm lockfile。
- [`.github/workflows/pr-review.yml`](../workflows/pr-review.yml)：GitHub Actions 工作流。
- [`test/test_pr_review_workflow.py`](../../test/test_pr_review_workflow.py)：两个脚本和席位档案的单元测试。
