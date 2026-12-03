# MuseLoop

个人工作台：把编程 Agent 的交付流程固化成可复用的 LOOP，人工关口把关，运行全程留痕。

## 导航

- 领域词汇：`GLOSSARY.md`
- 决策记录：`docs/adr/`
- 票：GitHub Issues（`musey168/MuseLoop`），以 issue 为准
- 规格：`.scratch/`（本地工作笔记，不作为依据）
- 流程配置：`docs/agents/`

## 命令

- 构建二进制：`bash scripts/build-binaries.sh`
- 原生启动：`bash scripts/dev.sh`（不需要 Docker）
- 后端测试：`go test ./...`
- 前端构建：`npm --prefix chatbot ci && npm --prefix chatbot run build`

## 约束

- 只做票里登记的改动，范围见 GitHub Issues；票外不改代码。
- 不引入任何外部品牌词、版权行、第三方署名文件。品牌扫描清单不入库。
- 沙箱只用 `local` 驱动：不隔离，直接在本机跑。
- 数据源只有 SQLite。
- 团队协作类功能先留着，等部署体验后再决定去留。

## Agent skills

### Issue tracker

票在 GitHub Issues（`musey168/MuseLoop`），规格在 `.scratch/<feature>/spec.md`。见 `docs/agents/issue-tracker.md`。

### Triage labels

五个标准角色，标签名与角色名一致。见 `docs/agents/triage-labels.md`。

### Domain docs

单上下文：`GLOSSARY.md` + `docs/adr/`。见 `docs/agents/domain.md`。
