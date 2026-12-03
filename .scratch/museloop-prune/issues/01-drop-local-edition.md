# 01: 删掉已下线的本地版

**What to build:** 仓库里不再有官方已宣布下线的本地版。它是一个独立目录，带自己的文档、脚本、测试和发布工作流，删掉后整个仓库只剩平台版。

**删除范围:** `local/` 整目录、`docs/local/`、指向它们的脚本与工作流引用（含本地版发布工作流）、相关测试与文档段落。

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

- [ ] `local/` 与 `docs/local/` 不存在
- [ ] 全仓搜索不再有指向本地版的引用（脚本、工作流、文档、测试）
- [ ] `go build ./...` 通过
- [ ] `go test ./...` 通过
- [ ] 前端构建通过
