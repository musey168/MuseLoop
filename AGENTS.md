# AGENTS.md

museloop 是一个新项目：本地优先的 Agent 调度层。盯看板捡任务 → 派给 Codex CLI 在隔离的
worktree 里执行 → 自己验证、自己提 PR、自己接反馈 → 接着干下一个。
功能清单以 `docs/功能选型.md` 为准，代码尚未开始写。

当前仓库里只有文档：

- `docs/` —— 规格（定稿后照着写代码）
- `docs/research/` —— 调研与选型
- `docs/agents/` —— 工程技能的仓库级配置

规格已定，代码尚未开始。动代码前先读 `docs/规格-总览.md`。

## 规格在哪

| 文件 | 内容 |
|---|---|
| `docs/规格-总览.md` | 边界、组成、五段交付、硬约束、不做清单 |
| `docs/功能规格.md` | 逐条功能与验收标准 |
| `docs/规格-架构.md` | 组件、目录结构、关键时序、并发模型 |
| `docs/规格-数据表.md` | SQLite 表清单与索引 |
| `docs/规格-接口.md` | CLI 命令表、HTTP 接口表、Prometheus 指标、OpenAPI |
| `docs/规格-界面.md` | dashboard 页面清单 |
| `docs/功能选型.md` | 逐项功能选型，标注每条取自 Sortie 还是 LoopForge |
| `docs/research/选型答疑.md` | 待决项的证据与理由 |
| `docs/research/Sortie-与-LoopForge-选型对比.md` | 两个项目的完整功能对照 |
| `docs/adr/` | 架构决策记录 |
| `GLOSSARY.md` | 术语表 |

参考仓库在仓库外，只读，不要改：`~/Desktop/museloop-ref/{sortie,LoopForge,symphony}`。
抄用其规格或逻辑时按 Apache-2.0 §4（sortie、symphony）注明来源。

## 仓库约定

- 分支：`main` 是默认主分支，`dev` 是开发分支；日常工作在 `dev`
- 文档、注释、界面文案一律中文；代码标识符用英文
- 命令行命令名是 `musey`（产品名 museloop），默认端口 `7878`；命名规则见 ADR 0017
- 命名只能取 `museloop` 和 `musey`：不得用 `MUSE` / `muse` / `Muse` 命名任何东西

## Agent skills

### Issue tracker

问题与规格放在 GitHub Issues（`musey168/museloop`），用 `gh` CLI 操作。见 `docs/agents/issue-tracker.md`。

### Triage labels

默认五个 triage 标签：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。
见 `docs/agents/triage-labels.md`。

### Domain docs

单 context：根目录 `GLOSSARY.md` + `docs/adr/`。见 `docs/agents/domain.md`。
