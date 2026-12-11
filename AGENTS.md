# AGENTS.md

## museloop

本地优先的 Agent 控制面：把任务派给跑在独立终端里的编程助手，收回结果，
汇总成可验收的证据，人工放行后才算数。

代码基线来自上游 CLI Agent Orchestrator，已完成去品牌、中文化、命令改造与本机部署。
下面写的是**现在仓库里的事实**，不是计划；计划在 `docs/research/工作台形态调研.md`。

## 硬规则

- 界面、命令行、错误信息、文档一律中文；代码标识符英文
- 不做模型选型，模型由编程助手自己决定
- **不要 Rust TUI、不要桌面版，Web 界面是唯一界面**（`museloop tui` 已移除）
- 调研先行：先出文档，等 Musey 拍板再写代码
- 提「更快 / 更好 / 该重构」必须给基线数据和验证命令

## 与旧规则不同的地方

这几条曾经写在硬规则里，但和现在的代码对不上，按代码为准：

- **provider 有 13 个**，不是只有 Codex：`src/museloop/models/provider.py` 的 `ProviderType`
  （外加测试用的 `mock_cli`）。界面与文档按 13 个写。
- **记忆、集群、远程都在**：`museloop memory` / `museloop fleet` / `museloop worker` /
  `museloop remote` 是实际命令，Web 界面有「记忆」页。
- **终端后端默认还是 tmux**：`src/museloop/backends/factory.py` 的默认值是 `tmux`，
  `herdr-app` / `herdr` 是可选项。目标状态是只用 herdr-core 并删掉旧后端，
  这件事是 `docs/research/工作台形态调研.md` §8 第 3 条，尚未做。
- **状态大多靠读屏判断**：provider 层在解析 TUI 画面猜「在忙 / 空闲 / 完成」。
  目标是换成协议事件（Codex app-server、herdr-core 的 OSC 7501），见同文档 §7。

## 上游残留

本仓库源自上游，下列路径已裁剪或改造，改动时注意：

- `tui/`、`agent-plugin/`、`museloop_mcp_apps/`、`examples/` 已删除（不要 TUI 与桌面生态）
- `docs/upstream/` 是上游文档，中文化后归入此处
- `docs/` 顶层是 museloop 自己的中文规格书
- `features/` 是功能规格的机器可读清单，验收对照用
- `test/agent_plugins/fixtures/museloop_plugin_v2_5_4_tree.json` 里留着上游英文原文，
  是为了跟上游 tag 逐字节比对，不是漏网之鱼

## 开发

```bash
uv sync
uv run pytest -v
uv run museloop --help
```

本机起服务（不用 Docker）：`scripts/serve-local.sh`，默认 <http://127.0.0.1:8000>，
日志在 `~/.museloop/logs/serve.log`，进程号在 `~/.museloop/serve.pid`。

## 规格在哪

| 文件 | 内容 |
|---|---|
| `docs/功能规格-P0.md` | 功能定稿表（185 条，留 171 条、砍 14 条），唯一功能基准 |
| `docs/规格-v1.md` | 技术栈、目录结构、验收体系、分期路线 |
| `docs/规格-数据表.md` | SQLite 表清单（46 张业务表 + 1 张迁移器自有表） |
| `docs/规格-接口.md` | CLI 命令表、HTTP 接口表、MCP 工具表 |
| `docs/规格-界面.md` | Web 页面清单 |
| `docs/research/工作台形态调研.md` | 产品边界与后续缺口优先级，动手前先读 |
| `docs/upstream/` | 上游技术文档 |

## Agent skills

### Issue tracker

本仓库的问题与规格放在 GitHub Issues（`musey168/museloop`），用 `gh` CLI 操作。

### Triage labels

默认五标签：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。

### Domain docs

单 context：根目录 `GLOSSARY.md` + `docs/adr/`。
