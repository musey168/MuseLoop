# 变更碎片

每个 PR、每种类型加一个碎片：`changelog.d/<PR>.<type>.md`，`<PR>` 是 PR 号，`<type>` 只能是 `Added`、`Changed`、`Deprecated`、`Removed`、`Fixed` 或 `Security`。每个文件只写一行 Markdown 列表项，例如：

```text
changelog.d/1469.Changed.md
- 发布时汇总 PR 变更碎片。
```

发版时按类型顺序、再按 PR 号数值顺序合并碎片，同时并入 `CHANGELOG.md` 里手写的 `[Unreleased]` 条目；条目里没有引用 PR 号时会补上 `(#<PR>)`。版本号提升成功后，已收集的碎片会被删除。GitHub 自动生成的发布说明不受影响。

手动发版被 SIGKILL 中断时，先用 git 把半成品改动还原再重跑；普通错误会自动回滚。
