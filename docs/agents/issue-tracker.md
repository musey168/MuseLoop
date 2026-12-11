# Issue tracker: GitHub

本仓库的问题与规格放在 GitHub Issues（`musey168/museloop`）。所有操作用 `gh` CLI。

## 约定

- **建 issue**：`gh issue create --title "..." --body "..."`；多行正文用 heredoc。
- **读 issue**：`gh issue view <number> --json number,title,body,labels,comments`。
- **列 issue**：`gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'`，配合 `--label`、`--state` 过滤。
- **把 issue 挂成父 issue 的子 issue**：`gh issue create --parent <父号> ...`，或事后 `gh issue edit <父号> --add-sub-issue <子号>`（需 gh 2.94+）。老版本 gh：`gh api --method POST repos/<owner>/<repo>/issues/<父号>/sub_issues -F sub_issue_id=<子号数据库id>`（数据库 id，见下文「阻塞」）。不支持子 issue 时，在子 issue 正文首行写 `Part of #<父号>`。
- **阻塞**：用 GitHub 原生 issue 依赖，这是唯一权威且 UI 可见的表达。加边：`gh issue create --blocked-by <n>,<n> ...` 或 `gh issue edit <子号> --add-blocked-by <阻塞号>`（需 gh 2.94+）。老版本 gh：`gh api --method POST repos/<owner>/<repo>/issues/<子号>/dependencies/blocked_by -F issue_id=<阻塞号数据库id>`，其中数据库 id 用 `gh api repos/<owner>/<repo>/issues/<n> --jq .id` 取，**不是** `#编号` 或 `node_id`。不支持依赖时，在子 issue 正文首行写 `Blocked by: #<n>, #<n>`。所有阻塞项关闭后该票才算可开工。
- **统计未关闭的阻塞项**：`gh api repos/<owner>/<repo>/issues/<n> --jq .issue_dependencies_summary.blocked_by`（只算未关闭的；0 表示可开工）。`gh issue view <n> --json blockedBy` 会把已关闭的也算上，要用 `--jq '[.blockedBy.nodes[] | select(.state == "OPEN")] | length'` 过滤。
- **评论**：`gh issue comment <number> --body "..."`。
- **加减标签**：`gh issue edit <number> --add-label "..."` / `--remove-label "..."`。
- **关闭**：先用 `gh issue comment <number> --body "..."` 说明原因，再 `gh issue close <number>`。对已关闭的 issue，`gh issue close --comment` 会丢弃评论但仍返回 0。

仓库从 `git remote -v` 推断，在 clone 内运行时 `gh` 会自动识别。

只往用户自己的仓库提 issue。除非用户自己拥有，否则**不要**往 `mattpocock/skills`（这些 skills 的来源仓库）提。fork 里 `gh` 可能默认指向 upstream，所以每个 session 第一次 `gh issue create` 之前，先用 `gh repo view --json nameWithOwner` 确认目标仓库不是上游。

## Pull requests as a triage surface

**PRs as a request surface: no.**（若本仓库把外部 PR 当成需求入口，改为 `yes`；`/triage` 会读这个开关。）

改成 `yes` 时，PR 走和 issue 一样的标签与状态流转，用对应的 `gh pr` 命令：

- **读 PR**：`gh pr view <number>`，然后 `gh pr view <number> --comments`（非 TTY 下 `--comments` 只打印评论，不打印正文），差异用 `gh pr diff <number>`。
- **列待 triage 的外部 PR**：`gh api --paginate 'repos/{owner}/{repo}/pulls?state=open' --jq '.[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR") | not) | {number, title, author: .user.login, author_association, labels: [.labels[].name]}'`。
- **评论 / 打标签 / 关闭**：`gh pr comment`、`gh pr edit --add-label`/`--remove-label`、`gh pr close`。

GitHub 的 issue 与 PR 共用一个编号空间，所以裸的 `#42` 可能是任意一种：用 `gh pr view 42` 解析，失败再回退 `gh issue view 42`。

## 技能说「publish to the issue tracker」时

建一个 GitHub issue。

## 技能说「fetch the relevant ticket」时

按上文「读 issue」读。

## Wayfinding 操作

供 `/wayfinder` 使用。**地图**是一个带子 issue 的 issue，**票**是它的子 issue。

- **地图**：一个带 `wayfinder:map` 标签的 issue，正文包含 Notes / Decisions-so-far / Fog。`gh issue create --label wayfinder:map`。
- **子票**：作为地图子 issue 的 issue（见「把 issue 挂成父 issue 的子 issue」）。不支持子 issue 时，在地图正文里维护任务列表，并在子票正文首行写 `Part of #<地图号>`。标签：`wayfinder:<类型>`（`research`/`prototype`/`grilling`/`task`）。认领后把票指派给主导开发者。
- **阻塞**：见「约定」中的「阻塞」。
- **前沿查询**：按地图顺序列出仍开放、无 assignee、无未关闭阻塞的子 issue，第一个即前沿。`gh api --paginate repos/<owner>/<repo>/issues/<地图号>/sub_issues --jq '.[] | select(.state == "open" and (.assignees | length) == 0 and .issue_dependencies_summary.blocked_by == 0) | "#\(.number) \(.title)"'`。不支持子 issue 时，从地图的任务列表里读，并跳过已有 assignee 或「Blocked by」里有未关闭 issue 的票。
- **认领**：`gh issue edit <n> --add-assignee @me`，这是该 session 的第一次写操作。
- **结论落地**：`gh issue comment <n> --body "<回答>"`，再 `gh issue close <n>`，然后往地图的 Decisions-so-far 里追加一条上下文指针（gist + 链接）。
