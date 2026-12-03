# Issue tracker: Local Markdown

本仓库的票和规格都是 markdown 文件，放在 `.scratch/` 下。

## 约定

- 一个功能一个目录：`.scratch/<feature-slug>/`
- 规格是 `.scratch/<feature-slug>/spec.md`
- 实现票一票一个文件：`.scratch/<feature-slug>/issues/<NN>-<slug>.md`，从 `01` 编号，绝不合成一个文件
- triage 状态写在文件靠上的 `Status:` 行（角色字符串见 `triage-labels.md`）
- 讨论和过程追加在文件末尾的 `## Comments` 标题下

## 当某个 skill 说「发布到 issue tracker」

在 `.scratch/<feature-slug>/` 下新建文件（目录不存在就建）。

## 当某个 skill 说「取相关票」

读被引用路径的文件。

## Wayfinding 操作

供 `/wayfinder` 使用。

- **地图**：`.scratch/<effort>/map.md`
- **子票**：`.scratch/<effort>/issues/NN-<slug>.md`，正文写问题；`Type:` 行记类型（`research`/`prototype`/`grilling`/`task`），`Status:` 行记 `claimed`/`resolved`
- **阻塞**：文件靠上的 `Blocked by: NN, NN` 行；列出的票都 `resolved` 才算未阻塞
- **前沿**：扫 `issues/` 目录里未解决、未阻塞、未认领的票，编号小的优先
- **认领**：先写 `Status: claimed` 再动手
- **解决**：在 `## Answer` 下追加答案，写 `Status: resolved`，再把一行摘要追加到 `map.md` 的 Decisions so far
