# museloop

本地优先的 Agent 控制面：把任务派给跑在独立终端里的 Codex CLI，收回结果，汇总成可验收的证据，人工放行后才算数。

## 硬规则

- 界面、命令行、错误信息、文档一律中文；代码标识符英文
- 借鉴 LoopX 与 CLI Agent Orchestrator 的**架构结构**，代码全部自己写，不复制上游源码
- 终端后端只用 herdr-core，不装 tmux，不自建 PTY
- 记忆全砍：宿主 codex 自己管 hindsight，museloop 只继承它的配置与 hook，不写入、不召回、不浏览
- 不做模型选型，模型由编程助手自己决定（magpie 是 codex CLI 那层的事，与本项目无关）
- 只接 Codex 一个 provider
- 不做集群与远程、第三方插件市场、桌面端、飞书、外部身份系统
- 调研先行：先出文档，等 Musey 拍板再写代码
- 提「更快 / 更好 / 该重构」必须给基线数据和验证命令

## 规格在哪

| 文件 | 内容 |
|---|---|
| `docs/功能规格-P0.md` | 功能定稿表（185 条，留 171 条、砍 14 条），唯一功能基准 |
| `docs/规格-v1.md` | 技术栈、目录结构、验收体系、分期路线 |
| `docs/规格-数据表.md` | SQLite 表清单（46 张业务表 + 1 张迁移器自有表） |
| `docs/规格-接口.md` | CLI 命令表、HTTP 接口表、MCP 工具表 |
| `docs/规格-界面.md` | Web 页面清单（13 个页面，含流程运行页） |
| `docs/功能清单-cao.md`、`docs/功能清单-loopx.md` | 上游全量功能清单（CAO 708 条、LoopX 476 条） |
| `docs/映射-上游ID-*.md` | 上游条目 → 规格条目追溯表 |

## 流程方法内化

本机那套「想法 → 规格 → 票 → 派工」工作法（技能文件）内化成 museloop 的功能：方法文件只读、只存绝对路径不存正文；museloop 管「谁来跑、跑到哪、证据在哪、要不要放行」。状态全落 SQLite。见 `docs/规格-v1.md` 第 5 节。

技能文件在本机装在两处，扫描时都要扫：`~/.codex/skills/` 与 `~/.codex/plugins/cache/mattpocock/mattpocock-skills/*/skills/{engineering,productivity}/`。那批「手动型」技能模型不会自动触发，派工时必须把技能文件路径明确写进任务描述。见 `docs/规格-v1.md` 第 5.7 节。

## Agent skills

### Issue tracker

本仓库的问题与规格放在 GitHub Issues（`musey168/museloop`），用 `gh` CLI 操作。见 `docs/agents/issue-tracker.md`。

### Triage labels

默认五标签：`needs-triage`、`needs-info`、`ready-for-agent`、`ready-for-human`、`wontfix`。见 `docs/agents/triage-labels.md`。

### Domain docs

单 context：根目录 `GLOSSARY.md` + `docs/adr/`。见 `docs/agents/domain.md`。
