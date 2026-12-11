# 问题跟踪：GitHub

本仓库的问题与规格都以 GitHub issue 的形式存放。所有操作都用 `gh` CLI。

## 约定

- **建 issue**：`gh issue create --title "..." --body "..."`。多行正文用 heredoc。
- **读 issue**：`gh issue view <number> --json number,title,body,labels,comments`。
- **列 issue**：`gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'`，按需配 `--label` 和 `--state` 过滤。
- **把 issue 设为某父 issue 的子 issue**：`gh issue create --parent <parent> ...`，或事后用 `gh issue edit <parent> --add-sub-issue <child>`（`gh` 2.94+）。旧版 `gh`：`gh api --method POST repos/<owner>/<repo>/issues/<parent>/sub_issues -F sub_issue_id=<child-db-id>`（数据库 id，见下面的**阻塞关系**）。不支持子 issue 时，在子 issue 正文开头写 `Part of #<parent>`。
- **阻塞关系**：GitHub 原生的 **issue dependencies**，也是界面上可见的正规表示。加一条边用 `gh issue create --blocked-by <n>,<n> ...` 或 `gh issue edit <child> --add-blocked-by <blocker>`（`gh` 2.94+）。旧版 `gh`：`gh api --method POST repos/<owner>/<repo>/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`，其中 `<blocker-db-id>` 是阻塞项的数字**数据库 id**（`gh api repos/<owner>/<repo>/issues/<n> --jq .id`，_不是_ `#number` 或 `node_id`）。用不了依赖功能时，退回到在子 issue 正文开头写一行 `Blocked by: #<n>, #<n>`。所有阻塞项都关闭后，这张票就算解锁。
- **统计未关闭的阻塞项**：`gh api repos/<owner>/<repo>/issues/<n> --jq .issue_dependencies_summary.blocked_by`（只统计未关闭的阻塞项；为 0 表示可以开工）。`gh issue view <n> --json blockedBy` 会连已关闭的阻塞项一起列出来，所以要过滤：`--jq '[.blockedBy.nodes[] | select(.state == "OPEN")] | length'`。
- **给 issue 留言**：`gh issue comment <number> --body "..."`
- **加/去标签**：`gh issue edit <number> --add-label "..."` / `--remove-label "..."`
- **关闭**：先用 `gh issue comment <number> --body "..."` 说明原因，再 `gh issue close <number>`。对已关闭的 issue 执行 `gh issue close --comment`，评论会被丢掉，退出码仍是 0。

仓库从 `git remote -v` 推断；在 clone 目录里运行时 `gh` 会自动处理。

只往用户自己的仓库提 issue。除非用户自己拥有，否则永远不要提到 `mattpocock/skills`（这些技能来源的仓库）。在 fork 里 `gh` 可能默认指向上游父仓库，所以每个会话第一次 `gh issue create` 之前，先用 `gh repo view --json nameWithOwner` 确认目标；如果不是用户的仓库，向用户确认。

## 把 PR 当作分诊入口

**把 PR 当作需求入口：否。** _（如果本仓库把外部 PR 当作功能需求，就改成"是"；`/triage` 会读这个标记。）_

设为"是"时，PR 走和 issue 相同的标签与状态，命令换成对应的 `gh pr`：

- **读 PR**：`gh pr view <number>`，再 `gh pr view <number> --comments`（不在 TTY 里时，`--comments` 只打印评论，不打印正文），diff 用 `gh pr diff <number>`。
- **列出待分诊的外部 PR**：`gh api --paginate 'repos/{owner}/{repo}/pulls?state=open' --jq '.[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR") | not) | {number, title, author: .user.login, author_association, labels: [.labels[].name]}'`。
- **留言 / 打标签 / 关闭**：`gh pr comment`、`gh pr edit --add-label`/`--remove-label`、`gh pr close`。

GitHub 的 issue 和 PR 共用一个编号空间，所以光看 `#42` 分不清是哪个：用 `gh pr view 42` 确认，不行再退回 `gh issue view 42`。

## 技能说"发布到问题跟踪器"时

建一个 GitHub issue。

## 技能说"取相关票"时

按上面的**读 issue**来做。

## 探路操作

供 `/wayfinder` 使用。**地图**是单个 issue，**子票**是挂在它下面的票。

- **地图**：一个带 `wayfinder:map` 标签的 issue，装着 笔记 / 已定决策 / 盲区 三部分正文。用 `gh issue create --label wayfinder:map`。
- **子票**：作为 GitHub 子 issue 挂在地图下的 issue（见**把 issue 设为某父 issue 的子 issue**）。没启用子 issue时，在地图正文里加一个任务清单，把子票写进去，并在子票正文开头写 `Part of #<map>`。标签：`wayfinder:<type>`（`research`/`prototype`/`grilling`/`task`）。被认领之后，票分配给主导的开发者。
- **阻塞关系**：见约定里的**阻塞关系**。
- **前沿查询**：按地图顺序列出地图下未关闭、无 assignee、无未关闭阻塞项的子 issue，第一个归你。`gh api --paginate repos/{owner}/{repo}/issues/<map>/sub_issues --jq '.[] | select(.state == "open" and (.assignees | length) == 0 and .issue_dependencies_summary.blocked_by == 0) | "#\(.number) \(.title)"'`。没有子 issue 时，改从地图的任务清单里读子票，剔除有 assignee 或 `Blocked by` 行里有未关闭 issue 的那些。
- **认领**：`gh issue edit <n> --add-assignee @me`，这是会话里的第一次写操作。
- **了结**：`gh issue comment <n> --body "<answer>"`，再 `gh issue close <n>`，然后把上下文指针（gist + 链接）追加到地图的 已定决策 部分。
