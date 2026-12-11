# museloop

本地优先的 Agent 调度层：盯看板、捡任务，把活派给 Codex CLI 在隔离的 worktree 里执行，
自己验证、自己提 PR、自己接反馈，然后接着干下一个。

English version: [README.en.md](README.en.md)

## 现在什么状态

**规格已定稿，代码尚未开始。** 仓库里目前只有文档与目录骨架。

| 阶段 | 内容 |
|---|---|
| 规格 | 已完成，见 [docs/规格-总览.md](docs/规格-总览.md) |
| 一、闭环主干 | 待开工：存储、工单模型、GitHub/GitLab 适配器、认领租约、硬编码派工、worktree 隔离、app-server 驱动 |
| 二、验证与反馈 | 四层验证、7 类反应、人工门、待确认收件箱 |
| 三、界面与账本 | dashboard、JSON API、OpenAPI、Prometheus、成本账本 |
| 四、编排进阶 | 软派发、定时任务、角色、条件路由、对话直启、LOOP 模板 |
| 五、补齐与生产化 | 其余五种任务源、崩溃恢复、安装发布 |

## 它长什么样

```
   GitHub/GitLab/...  ──┐
   文件型 / 内建需求板 ──┤
                        ▼
              ┌─────────────────┐
              │  museloop 引擎  │  调度 · 隔离 · 验证 · 回灌
              └────┬───────┬────┘
                   │       │ HTTP
                   ▼       ▼
         codex app-server  127.0.0.1:7878
         （常驻，线程=会话） dashboard / API / /metrics
                   │
                   ▼
         ~/Desktop/mwt/<工单号>   ← git worktree
```

## 特点

- **本地优先，单二进制**：不用 Docker，不依赖常驻数据库服务，只用本机已有的 git、codex CLI、ssh/gh。
- **真隔离**：每张工单一个 `git worktree`；四个生命周期钩子可接外部动作。
- **反馈驱动**：CI 红了、评审没改完、合并冲突了，agent 自己回来修，不是等人催。
- **留痕**：SQLite（WAL）记全链路：谁领的、跑了什么、花了多少钱。
- **人机边界清楚**：agent 不阻塞等人，需要人时进「待确认收件箱」。

## 命令

命令名是 `musey`（产品名是 museloop，命令取短）。

| 命令 | 作用 |
|---|---|
| `musey init` | 生成两层配置骨架 |
| `musey serve` | 启动引擎 |
| `musey doctor` | 体检 |
| `musey status` | 引擎状态 |
| `musey issue list\|show\|add\|claim\|release\|dispatch` | 工单 |
| `musey run list\|show\|watch` | 运行 |
| `musey say "<一句话>"` | 对话直启 |
| `musey inbox list\|approve\|reject\|rerun` | 待确认收件箱 |
| `musey cost report` | 成本报表 |
| `musey upgrade` | 查新版 |

完整命令表见 [docs/规格-接口.md](docs/规格-接口.md)。

## 文档

| 文件 | 内容 |
|---|---|
| [docs/规格-总览.md](docs/规格-总览.md) | 边界、组成、五段交付、硬约束、不做清单 |
| [docs/功能规格.md](docs/功能规格.md) | 逐条功能与验收标准 |
| [docs/规格-架构.md](docs/规格-架构.md) | 组件、目录结构、关键时序、并发模型 |
| [docs/规格-数据表.md](docs/规格-数据表.md) | SQLite 表清单与索引 |
| [docs/规格-接口.md](docs/规格-接口.md) | CLI 命令表、HTTP 接口表、Prometheus 指标、OpenAPI |
| [docs/规格-界面.md](docs/规格-界面.md) | dashboard 页面清单 |
| [docs/功能选型.md](docs/功能选型.md) | 每条功能取自 Sortie 还是 LoopForge |
| [docs/adr/](docs/adr/) | 架构决策记录 |
| [GLOSSARY.md](GLOSSARY.md) | 术语表 |

## 借鉴来源

功能设计参考了三个开源项目，代码与规格按各自许可证处理：

- [Sortie](https://github.com/sortie-ai/sortie)（Apache-2.0）—— 反馈回灌、Codex 协议接入、成本刹车
- [LoopForge](https://github.com/Tencent/LoopForge)（MIT）—— 流程编排、角色、人工门、审批收件箱
- [OpenAI Symphony](https://github.com/openai/symphony)（Apache-2.0）—— 编排循环的规格、
  仓库内策略文件（它的 `WORKFLOW.md` ↔ 我们的仓库层 `museloop.yaml`）、可观测性要求；
  它是 Elixir 参考实现，功能层面我们没有直接采用，只作规格参照

参考仓库在本机 `~/Desktop/museloop-ref/`，只读。抄用其规格或逻辑时按许可证要求注明来源。

## 许可证

MIT，见 [LICENSE](LICENSE)。作者：musey。
