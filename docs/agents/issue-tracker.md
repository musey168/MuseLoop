# Issue tracker: GitHub Issues

本仓库的票以 GitHub Issues 为准（`musey168/MuseLoop`）。`.scratch/` 下的 markdown 只是本地工作笔记，不作为依据。

## 约定

- 一票一个 issue，标题 `<NN>: <一句话>`，从 `01` 编号
- 规格仍然放 `.scratch/<feature-slug>/spec.md`（长文档不塞进 issue）
- triage 状态用标签（角色见 `triage-labels.md`）
- 依赖写在正文靠上的 `**Blocked by:** #N, #N` 行；列出的 issue 都关闭才算未阻塞
- 讨论和过程追加在 issue 评论里，结论写在正文 `## Comments` 下

## 当某个 skill 说「发布到 issue tracker」

`gh issue create --repo musey168/MuseLoop --title ... --body ...`，需要时加 `--label ready-for-agent`。

## 当某个 skill 说「取相关票」

`gh issue view <N> --repo musey168/MuseLoop`。

## Wayfinding 操作

供 `/wayfinder` 使用。

- **地图**：`.scratch/<effort>/map.md`（本地）
- **子票**：GitHub issue，正文写问题；类型写在正文靠上的 `**Type:**` 行（`map`/`research`/`prototype`/`grilling`/`task`）
- **阻塞**：正文靠上的 `**Blocked by:** #N, #N` 行；列出的 issue 都关闭才算未阻塞
- **前沿**：`gh issue list --repo musey168/MuseLoop --state open --label ready-for-agent`，编号小的优先
- **认领**：先在 issue 上留一条「认领」的评论再动手
- **解决**：在 `## Answer` 下追加答案，关闭 issue，再把一行摘要追加到 `map.md` 的 Decisions so far
