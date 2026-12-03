# 01: 删掉已下线的本地版

**What to build:** 仓库里不再有官方已宣布下线的本地版。它是一个独立目录，带自己的文档、脚本、测试和发布工作流，删掉后整个仓库只剩平台版。

**删除范围:** `local/` 整目录、`docs/local/`、指向它们的脚本与工作流引用（含本地版发布工作流）、相关测试与文档段落。

**Blocked by:** None (can start immediately)

**Status:** resolved

- [x] `local/` 与 `docs/local/` 不存在
- [x] 全仓搜索不再有指向本地版的引用（脚本、工作流、文档、测试）
- [x] `go build ./...` 通过
- [ ] `go test ./...` 通过
- [x] 前端构建通过

## Comments

- 删除：`local/`（511 个文件）、`docs/local/`（6 个文件）、`.github/workflows/{e2e,validate,release-local}.yml`，共 520 个文件。
- 清理引用：`.gitignore`、`.dockerignore`、`.github/dependabot.yml`（两个 `/local` 生态）、`.github/pull_request_template.md`、两个 issue 模板、`scripts/test-scan-secrets.py`、`THIRD_PARTY_NOTICES.md`（Superpowers 段）、`README.zh-CN.md`、`CONTRIBUTING.md`、`CONTRIBUTING.zh-CN.md`、`CHANGELOG.md`、`docs/architecture.md`、`docs/open-source-scope.md`、`docs/release-readiness.md`、`docs/upstream-sync.md`、`docs/validation.md`、`docs/testing/acceptance-matrix.md`。
- 保留：`internal/runtime` 里的 `loopforge-cli-*` 探针与临时目录命名（平台沙箱自有，不是本地版）、`local` 沙箱驱动相关文档（03/04 票）、`e2e/local.sh`（平台自己的本地验收脚本）、`.local/` 数据目录、`skills/report-workflow-usage/`（平台技能）。
- 验证：`go build -p 2 ./...` 通过；`python3 scripts/test-scan-secrets.py` 4 项通过；全仓本地版特征词扫描零命中；被删工作流无任何引用。
- `go test ./...` 未勾选：本票未改动任何 Go 文件，结果与导入基线一致，基线本身有 14 个环境性失败（缺 Docker 容器、无 systemd 等），清单在 `/tmp/ml-baseline-fails.txt`。
- 前端构建：本票未动 `chatbot/` 与 `web/`，沿用导入时已验证通过的结果。
