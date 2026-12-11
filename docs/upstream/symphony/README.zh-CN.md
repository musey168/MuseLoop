# OpenAI Symphony 文档集（本地归档）

本目录是上游项目 [openai/symphony](https://github.com/openai/symphony) 的文档归档，供新项目参考与复用。

- 上游版本：`be10a1b79df723d6d7612b5651c8522704dafb2e`（2026-12-11 拉取）
- 许可证：Apache-2.0，原始 `LICENSE` 与 `NOTICE` 一并保留在本目录
- 拉取范围：全部文档、配置样例与 `.codex/skills` 工作流技能（22 个文件，264 KB）
- 未拉取：Elixir 源码、测试、CI 配置、静态资源（需要时再单独取）

## 一、先澄清：上游不止一份文档

之前口头说的「一份 SPEC」不准确。实际情况：

| 项目 | 数量 / 体量 |
|---|---|
| `SPEC.md` | 2312 行 / 12050 词 / 92 KB / 18 章 + 附录 A |
| 仓库文件总数 | 132 个 |
| 文档 + 技能（已拉取） | 22 个文件 |
| 其中可执行策略 | 8 个 `.codex/skills`（含 19.5 KB 的 `land_watch.py`） |

看到「只有 200 多字」大概率是打开了根目录 `README.md`（1777 字节），或者是搜到了别的同名项目。`SPEC.md` 是仓库里最长的文件，GitHub 页面首屏只显示开头一段，容易误判。

## 二、文档地图

### 必读（决定架构）

| 文件 | 体量 | 作用 |
|---|---|---|
| `SPEC.md` | 92 KB | 语言无关的服务规格，把「自治调度」写成了合同 |
| `README.md` | 1.8 KB | 五步工作方式概述 + 安装两种路径 |

### 策略与样例（照着抄就能跑）

| 文件 | 体量 | 作用 |
|---|---|---|
| `elixir/WORKFLOW.md` | 19 KB | 仓库内策略契约样例：YAML 头 + prompt 模板 + 钩子 + Codex 配置 |
| `elixir/README.md` | 19 KB | 参考实现的使用说明、tracker 适配器、工具注入、blocked 语义 |
| `elixir/AGENTS.md` | 3.1 KB | 给 AI 编码助手的上游工作约定 |
| `elixir/test/fixtures/startup_workflow.md` | 83 B | 最小启动样例 |

### 反馈回灌实现（本套材料里最值钱的部分）

| 文件 | 体量 | 作用 |
|---|---|---|
| `.codex/skills/land/SKILL.md` | 10 KB | 「落地」流程：定位 PR → 本地全绿 → 处理冲突 → acknowledge review 意见 → 盯 checks → 失败拉日志修 → 全绿后 squash 合并 |
| `.codex/skills/land/land_watch.py` | 19.6 KB | 上述流程的异步等待助手：checks 去重与汇总、阻断性 review 判定、Codex 评论过滤、限流处理、按线程追踪回复时间 |
| `.codex/skills/commit/SKILL.md` | 2.5 KB | 提交规范 |
| `.codex/skills/push/SKILL.md` | 4.4 KB | 推送规范 |
| `.codex/skills/pull/SKILL.md` | 4.7 KB | 拉取与冲突处理 |
| `.codex/skills/debug/SKILL.md` | 4.3 KB | 调试流程 |
| `.codex/skills/release/SKILL.md` | 1.2 KB | 发版流程 |
| `.codex/skills/linear/SKILL.md` | 6.8 KB | 直接调 Linear GraphQL 读写工单（不依赖 MCP 时用） |

### 辅助材料

| 文件 | 体量 | 作用 |
|---|---|---|
| `elixir/docs/token_accounting.md` | 9.2 KB | token 与成本计量口径 |
| `elixir/docs/logging.md` | 1.6 KB | 结构化日志字段约定 |
| `.codex/worktree_init.sh` | 345 B | 上游自己的工作区准备脚本（依赖 mise，仅作参考） |
| `.github/pull_request_template.md` | 537 B | PR 描述模板 |
| `docs/symphony-smoke-*.md` | 各 ~120 B | 冒烟测试标记文件 |

## 三、`SPEC.md` 章节地图

| 章 | 标题 | 解决什么 |
|---|---|---|
| §1 | Problem Statement | 问题定义与信任边界 |
| §2 | Goals / Non-Goals | 明确不做什么（不做富 Web UI、不做通用工作流引擎、不强制沙箱） |
| §3 | System Overview | 九个组件与分层 |
| §4 | Core Domain Model | 领域模型与状态字段 |
| §5 | Workflow Specification | **仓库内 `WORKFLOW.md` 契约**（本次最该抄的一章） |
| §6 | Configuration Specification | 配置项与默认值 |
| §7 | Orchestration State Machine | `Unclaimed / Claimed / Running / RetryQueued / Released` |
| §8 | Polling, Scheduling, Reconciliation | 轮询节拍与对账 |
| §9 | Workspace Management and Safety | 9.1 布局 / 9.2 创建复用 / 9.3 **仓库准备是实现自定** / 9.4 四个钩子 / 9.5 **安全不变式** |
| §10 | Agent Runner Protocol | 10.1 启动契约 / 10.2 会话启动 / 10.3 流式回合 / 10.4 上报事件 / 10.5 **审批与要人输入** / 10.6 超时与错误映射 / 10.7 Runner 合同 |
| §11 | Issue Tracker Integration Contract | tracker 适配器要提供什么 |
| §12 | Prompt Construction | prompt 模板变量与渲染 |
| §13 | Logging, Status, Observability | 日志字段、状态面、token 计量 |
| §14 | Failure Model and Recovery | 14.1 失败分类 / 14.2 恢复 / 14.3 重启后部分状态 / 14.4 需要人介入的点 |
| §15 | Security and Operational Safety | 15.1 信任边界 / 15.2 文件系统安全 / 15.3 **密钥处理** / 15.4 钩子脚本安全 / 15.5 加固建议 |
| §16 | Reference Algorithms | **语言无关伪代码**：启动、轮询派工、对账、派一个工单、worker 尝试、worker 退出与重试 |
| §17 | Test and Validation Matrix | 七类必测项 |
| §18 | Implementation Checklist | 18.1 一致性必做项 / 18.2 推荐扩展 / 18.3 上生产前的操作验证 |
| 附录 A | SSH Worker Extension | 把执行放到远端机的可选扩展 |

## 四、对我们的用法

**可以直接抄的（语言无关，Python 照写即可）**

1. §16 的六个参考算法：启动 → 轮询 → 对账 → 派单 → worker 尝试 → 退出与重试，这是整个调度器的骨架。
2. §5 的 `WORKFLOW.md` 契约：策略随代码走，YAML 头 + prompt 模板 + 生命周期钩子。
3. §9.5 的安全不变式与 §15.3 的密钥不下放子进程。
4. §10 的 Codex 协议接入：`initialize → initialized → thread/start → turn/start`，审批策略会话级固定、事件流驱动状态。

**需要按我们的前提改造的**

1. §9.3 明说「仓库准备是实现自定」——官方样例是 `git clone`，我们要换成 **herdr 开 worktree**（你已有，直接调用即可）。
2. §11 的 tracker 契约：我们的任务源以 GitHub Issues 为主，对应 `github` 适配器（含 `github_api` 工具的权限边界）。
3. §14 的失败分类要按本机现实重写：8GB Mac 上并发压到 2～3，失败多半是资源问题不是网络问题。

**最值得单独学的**

- `.codex/skills/land/`：把「PR 反馈 → 自动修 → 再推 → 合并」写成一个可执行流程，含 checks 去重、阻断性 review 判定、Codex 评论与人工评论分流。**这是整套材料里唯一把反馈回灌真正实现出来的东西**，而它不在 SPEC 里，在 skill 里。
- `elixir/docs/token_accounting.md`：成本口径，我们做预算刹车时可直接参考。

## 五、建议阅读顺序

1. `README.md`（5 分钟，先建立整体印象）
2. `SPEC.md` §1～§3、§5、§7（问题、组件、策略契约、状态机）
3. `SPEC.md` §9、§10、§15（隔离、安全、Codex 接入）
4. `SPEC.md` §14、§16（失败恢复 + 参考算法）
5. `.codex/skills/land/SKILL.md` + `land_watch.py`（反馈回灌的真实实现）
6. `elixir/WORKFLOW.md`（一份能抄的策略样例）

## 六、许可说明

上游为 Apache-2.0。本目录保留原始 `LICENSE` 与 `NOTICE`，内容未做修改或品牌改写。若后续把其中的规格、伪代码或 skill 逻辑用于本项目代码，需要在产出物里注明来源（Apache-2.0 §4 要求保留声明）。
