# AGENTS.md

## museloop

本地优先的 Agent 控制面：把任务派给跑在独立终端里的编程助手，收回结果，
汇总成可验收的证据，人工放行后才算数。

基于上游 CLI Agent Orchestrator（MUSELOOP，Apache-2.0）修改而来，见 `NOTICE`。

## 硬规则

- 界面、命令行、错误信息、文档一律中文；代码标识符英文
- 借鉴 LoopX 与 CLI Agent Orchestrator 的架构结构，代码自己维护，不复制上游源码
- 终端后端只用 herdr-core，不装 tmux，不自建 PTY
- 记忆全砍：宿主 codex 自己管 hindsight，museloop 只继承它的配置与 hook，不写入、不召回、不浏览
- 不做模型选型，模型由编程助手自己决定
- 只接 Codex 一个 provider
- 不做集群与远程、第三方插件市场、桌面端、飞书、外部身份系统
- **不要 Rust TUI、不要桌面版，Web 界面是唯一界面**
- 调研先行：先出文档，等 Musey 拍板再写代码
- 提「更快 / 更好 / 该重构」必须给基线数据和验证命令

## 上游残留

本仓库源自上游，下列路径已裁剪或改造，改动时注意：

- `tui/`、`agent-plugin/`、`museloop_mcp_apps/`、`examples/` 已删除（不要 TUI 与桌面生态）
- `docs/upstream/` 是上游英文文档，中文化后归入此处
- `docs/` 顶层是 museloop 自己的中文规格书
- `features/` 是 171 条功能规格的机器可读清单，验收对照用

## 开发

```bash
uv sync
uv run pytest -v
uv run museloop --help
```

## 规格在哪

| 文件 | 内容 |
|---|---|
| `docs/功能规格-P0.md` | 功能定稿表（185 条，留 171 条、砍 14 条），唯一功能基准 |
| `docs/规格-v1.md` | 技术栈、目录结构、验收体系、分期路线 |
| `docs/规格-数据表.md` | SQLite 表清单（46 张业务表 + 1 张迁移器自有表） |
| `docs/规格-接口.md` | CLI 命令表、HTTP 接口表、MCP 工具表 |
| `docs/规格-界面.md` | Web 页面清单 |
| `docs/upstream/` | 上游英文技术文档 |

## Agent skills

### Issue tracker

本仓库的问题与规格放在 GitHub Issues（`musey168/museloop`），用 `gh` CLI 操作。

### Triage labels

默认五标签：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。

### Domain docs

单 context：根目录 `GLOSSARY.md` + `docs/adr/`。
