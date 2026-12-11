# AGENTS.md

museloop 是一个新项目：本地优先的 Agent 调度层。盯看板捡任务 → 派给 Codex CLI 在隔离的
worktree 里执行 → 自己验证、自己提 PR、自己接反馈 → 接着干下一个。
功能清单以 `docs/功能选型.md` 为准，代码尚未开始写。

当前仓库里只有文档：

- `docs/research/` —— 调研与选型
- `docs/agents/` —— 工程技能的仓库级配置

需求和规格尚未定。定之前不动代码。

## 规格在哪

| 文件 | 内容 |
|---|---|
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

## Agent skills

### Issue tracker

问题与规格放在 GitHub Issues（`musey168/museloop`），用 `gh` CLI 操作。见 `docs/agents/issue-tracker.md`。

### Triage labels

默认五个 triage 标签：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。
见 `docs/agents/triage-labels.md`。

### Domain docs

单 context：根目录 `GLOSSARY.md` + `docs/adr/`。见 `docs/agents/domain.md`。
