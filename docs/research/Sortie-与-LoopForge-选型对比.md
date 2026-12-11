# Sortie 与 LoopForge 选型对比

调研日期：2026-12-11
范围：仅这两个项目。LoopX、Symphony、Paperclip、Gas City 已排除，不再展开。
所有结论来自仓库 README、docs、源码与 GitHub API 的只读核实，未安装运行。

---

## 一、先把黑话翻译成人话

下面这些词在两个项目的文档里到处出现，先统一说清楚，后面表格才好懂。

### 部署形态

| 说法 | 人话 | 典型代表 |
|---|---|---|
| 单二进制 | 一个可执行文件，下载下来放进 PATH 就能跑，不需要装数据库、不需要起容器 | 像 `ripgrep` 之于静态检查 |
| 镜像 | 一个打包好的文件系统快照，用 `docker run` 起一个隔离环境跑 | 像给程序套了个标准集装箱 |
| 原生 | 不套容器，直接在你这台机器上装依赖跑起来 | 需要本机已有 Node / Java / 数据库 |
| K8s 部署 | 跑在 Kubernetes 集群里，适合多机、多副本 | 需要你有集群 |

**为什么这决定体验**：单二进制 = 下载、跑、完了；镜像 = 你本机要常驻一个 Docker 守护进程，每个任务再起一个容器；原生 = 你本机要自己维护依赖版本。

### 任务源与筛选规则

- **任务源** = 「活从哪来」。可以是 GitHub 的 issue、Linear 的工单、平台自建的「需求板」、或者仓库里的本地文件。
- **筛选规则** = 「哪些活算我该接的」。通常是状态（待办 / 进行中 / 已关闭）、标签（`agent-ready`）、负责人、优先级、标题里的关键词。
- 两者的差别不是「能不能读 issue」，而是**谁来决定读哪条**：
  - Sortie 的规则写在 `WORKFLOW.md` 里，字段名固定（`active_states`、`terminal_states`、`query_filter`、`dispatch.rules`）。
  - LoopForge 的规则叫「触发配置」，绑在内建需求板的状态机上。

### 派工触发器

「什么时候去捡活」的五种方式：

| 方式 | 人话 |
|---|---|
| 轮询 | 每隔 N 秒问一次「有没有新活」，像闹钟 |
| cron | 按时间表，比如每天早上 9 点 |
| webhook | 外部事件推给你，有人开了 issue 就立刻通知 |
| 模板发布 | 你把一套流程存成模板，下次来活直接套用 |
| 对话直启 | 你在聊天框里说「干这个」 |

### 硬编码派工 vs 模型自觉

这是最容易踩坑的一个区别：

- **硬编码派工**：平台自己的调度器去扫队列、去认领、去派工。agent 不知道自己在队列里，人也不用写提示词。可预测、可测试。
- **模型自觉派发**：平台不主动扫，它只是给 agent 丢一句提示词：「活在那儿，你自己调 `issues_dispatch` 去领」。agent 得记得调、调对参数。**提示词没写好，就永远不派工。**

一句话：硬编码是「平台当调度员」，模型自觉是「指望 agent 自觉当调度员」。

### 并发控制

决定**同时开几个 agent 会话**。可以理解成同时开几个工位。

- Sortie：`agent.max_concurrent_agents`（默认 10）、`max_concurrent_agents_by_state`（按工单状态分桶）、`worker.max_concurrent_agents_per_host`（每台机器上限）。
- LoopForge：LOOP 配额与并发规则（**具体字段名和默认值没核实到**）。

### 成本上限

给 agent 烧的钱装个刹车。

- Sortie：每单美元上限 + 每天 / 每周 / 每月上限 + token 上限 + 警告百分比。**默认全是 0，等于不限**，只在启动时告警。
- LoopForge：更偏「账本」——人民币口径的 token 成本统计与报表（上报优先，未上报按公开价估算，1 USD = 7 CNY），能导出 HTML/SVG。

区别：Sortie 是刹车（超了停），LoopForge 是账本（统计清楚，超了怎么办要自己另外配）。

### 隔离方式

| 方式 | 人话 | 代价 |
|---|---|---|
| worktree | 同一个仓库开多个独立工作副本，各改各的，不打架 | 每个副本一份磁盘，但共享 git 对象，便宜 |
| 容器 | 每个任务跑在一个隔离的小系统里 | 每任务一个容器，重 |
| 目录 | 只是换个文件夹干活 | 同一仓库并行任务会互相污染 |

- Sortie：默认是**目录**隔离（`workspace.root/<工单号>`），仓库准备交给四个钩子（hook）自己做，想用 worktree 自己写一条 `git worktree add` 就行。
- LoopForge：明确**不是 worktree**。用 Docker / Linux bwrap / macOS seatbelt / 远端执行机，文档原话是「工作区默认新开时是空目录，平台不预先检出任何仓库、不建分支」。

### 验证由谁判

「这活到底做完没、能不能合」的判定者。

- Sortie：`self_review` —— 编排器（平台）自己跑 `verification_commands`，把 diff 交给 agent 做结构化裁决（继续修 / 收工），默认最多迭代 3 轮。
- LoopForge：平台侧 Script 节点跑 build / test / lint，另外有独立的评审、测试角色，加上验收脚本。

两个都**不**等于「GitHub CI 判官」——CI 到底绿不绿要看 GitHub checks，那是反馈回灌那一环的事。

---

## 二、完整功能对照表

### 2.1 装起来要费多少事

| 维度 | Sortie | LoopForge | 功能描述 | 使用场景 | 两者区别 | 通俗举例 | 优缺点 |
|---|---|---|---|---|---|---|---|
| 部署形态 | 单二进制为主，另有 Docker 镜像、K8s 部署文档、官方 GitHub Action | Docker Compose 为主（`./start.sh` 拉镜像 + MySQL），也支持原生安装 | 程序以什么形式跑起来 | 决定了你要装多少东西 | 一个下载即用，一个要常驻 Docker + 数据库 | Sortie 像下载一个 App；LoopForge 像部署一套带数据库的网站 | Sortie 轻；LoopForge 环境齐全但重 |
| 外部依赖 | 无数据库、无任务队列；需要 git、宿主 CLI（Codex 等）、可选 `ssh`/`gh` | MySQL 硬依赖 + Docker 沙箱 + Node 22 + Python 3 | 跑起来必须有的东西 | 本机 8GB Mac 的关键约束 | Sortie 零外部服务；LoopForge 要 Docker Desktop 常驻 + MySQL 常驻 | Sortie 只要一个文件；LoopForge 要同时开着 Docker 和数据库 | Sortie 省内存省心；LoopForge 功能多但吃资源 |
| 状态存储 | SQLite 单文件（默认 `.sortie.db`；改路径要重启且不迁移旧库） | MySQL（`AGENTFLOW_MYSQL_DSN`，有 migrations 与种子数据） | 状态存在哪 | 重启后能否接着跑、能不能多机共享 | 单文件 vs 数据库服务 | Sortie 像一个账本文件；LoopForge 像一个财务系统 | Sortie 零运维；LoopForge 撑得住团队与多机 |
| 文档与本地化 | `docs/` 28 节，`workflow-reference.md` 6618 行全字段表 + `openapi.json`，README 中英双版 | `docs/` 20 余篇，README 中英双份；**对话工作台目前只有中文界面** | 你能不能查清楚怎么配 | 上手速度 | Sortie 字段文档极细；LoopForge 中文界面友好 | 想查「这个字段什么含义」翻 Sortie；想看界面 LoopForge 更舒服 | 两者互补 |
| 许可证 | Apache-2.0 | MIT（open-core：生产数据与部署密钥不公开） | 能不能改、商用 | 你要自研或改造时 | 都可商用改造 | 两家都放你随便改 | — |
| 社区规模 | 245★ / 32 fork / **84 open issues** / v1.32.0（2026-11-10）/ 最后提交 2026-12-11 / Go | 6,660★ / 939 fork / **682 open issues** / v0.4.5（2026-12-06）/ 最后提交 2026-12-11 / Go+TS | 有多少人用、多久更新 | 出问题能不能找到人 | LoopForge 名气大得多，但待办也压得多 | Sortie 是小而密的新项目；LoopForge 是大而杂的新项目 | Sortie 迭代密度高；LoopForge 体量大 |

### 2.2 活从哪来、怎么分

| 维度 | Sortie | LoopForge | 功能描述 | 使用场景 | 两者区别 | 通俗举例 | 优缺点 |
|---|---|---|---|---|---|---|---|
| 任务源 | GitHub / GitLab / Gitea / Linear / Jira + 文件型任务 | 内建「需求」板 + GitHub（内置 OAuth App，免 PAT）；GitLab/Gitea 只能 clone/push | 活从哪个系统接 | 你有 GitHub issue 就够 | Sortie 是通用 tracker 适配；LoopForge 是自建需求板为主、GitHub 为辅 | Sortie 接你现有的板；LoopForge 让你在它自己的板上开活 | Sortie 不迁移你的流程；LoopForge 要你把活搬进去 |
| 筛选规则 | `active_states` / `terminal_states` / `query_filter`（如 `label:agent-ready`）+ `dispatch.rules`（标签通配、issue 类型、优先级比较、标识符通配、负责人、标题整词匹配） | 需求状态 + 标签；「触发配置」按状态扫描需求，先过基线门禁再派发 | 决定哪些活归它接 | 无人值守时最关键的一步 | 两者规则强度差不多，字段名不同 | Sortie：「状态是 Todo 或 In Progress、带 agent-ready 标签、没人认领的，接」；LoopForge：「扫处于某状态的需求，过完门禁就派」 | Sortie 规则文档细；LoopForge 规则绑自建状态机 |
| 派工触发器 | **只有轮询**：`polling.interval_ms` 默认 30 秒；每类反馈反应还能自带轮询间隔 | AI 定时任务（cron/webhook）+ 触发配置 + LOOP 模板发布 + 对话直启 + 事件回环 | 什么时候去捡活 | 决定反应速度 | Sortie 靠固定节拍；LoopForge 事件驱动更全 | Sortie 像每 30 秒巡一圈；LoopForge 像有人按铃 | Sortie 简单可预测；LoopForge 触发面更广 |
| 派工是硬编码还是模型自觉 | **硬编码**：轮询器直接认领并派工 | **软派发**：定时任务把提示词丢给 agent，agent 自己调 `issues_dispatch` 去领 | 谁当调度员 | 无人值守能否真的跑起来 | 这是两者最本质的差别 | Sortie：平台自己派；LoopForge：指望 agent 记得去领 | Sortie 可靠；LoopForge 灵活但可能静默不派工 |
| 并发控制 | `max_concurrent_agents` 默认 10；按状态分桶；每台主机上限 | LOOP 配额与并发规则（**字段与默认值未核实**） | 同时开几个 agent | 你的 8GB Mac 最多 2～3 个 | Sortie 明确可配；LoopForge 有配额但细节不明 | Sortie：「最多同时 2 个会话」；LoopForge：「LOOP 有配额」 | Sortie 你能自己算清楚 |
| 成本上限 | 每单 `max_cost_usd` + 日 / 周 / 月上限 + `max_tokens` + 警告百分比（UTC 窗口结算） | 人民币口径成本统计与报表（可导出 HTML/SVG） | 钱和 token 的刹车 | 防止一个死循环烧掉你一个月额度 | Sortie 是硬上限；LoopForge 是统计口径 | Sortie：「这个 issue 超过 5 美元就停」；LoopForge：「这个月花了多少钱」 | Sortie 真能刹车；LoopForge 更适合看账 |

### 2.3 干活的过程

| 维度 | Sortie | LoopForge | 功能描述 | 使用场景 | 两者区别 | 通俗举例 | 优缺点 |
|---|---|---|---|---|---|---|---|
| 隔离方式 | 目录 `workspace.root/<工单号>` + 四个生命周期钩子（建目录前 / 运行前 / 运行后 / 删目录前）；**内置不做仓库准备** | Docker / bwrap / seatbelt / 远端执行机；**明确不是 worktree** | 多个任务并行时怎么不打架 | 同一仓库多任务并行 | Sortie 把隔离交给你钩子；LoopForge 给容器 | Sortie：「开目录前先跑一条命令」；LoopForge：「每个任务一个容器」 | **你有 herdr，Sortie 这条正好接上** |
| 驱动 Codex 的方式 | **常驻 `codex app-server`** 子进程，JSON-RPC：initialize → thread/start → turn/start，会话身份 = 线程 ID | **每个 run 起一个 `codex exec` 进程**（非常驻），靠 `exec resume` 拼回来；私有 CODEX_HOME 隔离宿主配置 | 怎么把 Codex 叫起来 | 长时间连续干活 | 常驻协议 vs 一次性进程 | Sortie：一直开着 Codex 服务，一件事一件事派；LoopForge：每件事开一次 Codex，关了再靠 resume 续 | Sortie 省进程、省 token 上下文；LoopForge 隔离更彻底 |
| Codex 沙箱 | 跟随 Codex 自身配置 | 在 Docker / bwrap / seatbelt 里**强制 `danger-full-access`**（注释：Codex 自带 sandbox 无法嵌套，bubblewrap 报 `sandbox_apply: Operation not permitted`） | Agent 能碰什么 | 安全边界 | Sortie 尊重 Codex 沙箱；LoopForge 在容器内放开 | — | Sortie 更保守；LoopForge 容器内等于全权 |
| 凭据处理 | 只以环境变量名传递，不落命令行；MCP 用 `-c mcp_servers.<name>=<内联表>` 注入 | 个人 Key 或「执行机器」的本地登录 | 密钥怎么给 agent | 安全 | 都做了隔离，Sortie 更明确 | — | — |
| 审批策略 | 线程级 approval policy **固定 never-ask**，配其它值在配置校验期直接拒绝（理由：无人值守没人能应答） | 平台注入 gate 审批 MCP 工具，审批是流程节点 | 要不要人点批准 | 无人值守 | 两者都取消运行时审批，Sortie 是会话级固定 | Sortie：「不问了」；LoopForge：「不问了，但流程里留了关口」 | 无人值守的前提 |
| 验证由谁判 | `self_review`：编排器跑验证命令 + 生成 diff + agent 结构化裁决，迭代上限默认 3 | Script 节点（build / test / lint）+ 独立角色（方案 / 实现 / 评审 / 测试）+ 验收脚本 | 谁说「这活干完了」 | 防止 agent 说完成就完成 | Sortie 是编排器驱动一轮循环；LoopForge 是流程里排好角色 | Sortie：「跑测试，把改动扔给 agent 判断要不要再来一轮」；LoopForge：「流程里排一个测试角色和一个评审角色」 | Sortie 轻；LoopForge 分工细但更重 |
| 谁开 PR | agent 自己开，并且必须写 `.sortie/scm.json`（PR 号、仓库、分支），编排器靠这个文件接管后续反馈 | agent 自己 push + `gh` 或调 API；另有直推共享分支模式 | 从代码到 PR | 你要的「自动提 PR」 | 都由 agent 动手，Sortie 多了个交接文件 | Sortie：「agent 开完 PR 得写张单子交接」 | 两者都能自动开 PR |

### 2.4 PR 之后：反馈回灌

这一段是「驾驶员」和「工具箱」的分水岭。

| 维度 | Sortie | LoopForge | 功能描述 | 使用场景 | 两者区别 | 通俗举例 | 优缺点 |
|---|---|---|---|---|---|---|---|
| review 评论回灌 | ✅ `review_comments` / `bot_review`（默认重试 2 次、升级标签 `needs-human`、最多 3 个续跑回合） | ❌ 未核实到自动回灌；流程内只能「打回上游节点」重做 | 评审意见自动改 | 你要的真闭环 | **Sortie 有，LoopForge 没有** | Sortie：「有人留了条评论，agent 自己去改，改完再推」 | Sortie 完胜 |
| CI 失败回灌 | ✅ `ci_failure`（带观察窗口，失败日志喂回 agent；也是唯一在配置热重载时生效的反应） | ⚠️ 有 PR 状态跟踪与合入检测，未见自动修 | CI 红了自动修 | 同上 | Sortie 明确有 | Sortie：「CI 红了，日志给 agent，它修完重推」 | Sortie 完胜 |
| 合并冲突 | ✅ `merge_conflicts` | ⚠️ 仅流程内重做 | 分支落后 | 日常 | — | — | — |
| label 命令派单 | ✅ `label_commands`（PR 上打标签就能再派单） | ❌ | 用标签遥控 | 临时插单 | Sortie 有 | 「给 PR 打个 `fix` 标签，它自己回来修」 | Sortie 顺手 |
| 自动合并 | ✅ `auto_merge`（有合并前置状态机 + token 权限预检）+ `merge_completion` | ❌（人工关口 Accept） | 绿了自动合 | 想彻底放手时 | **Sortie 有** | Sortie：「检查全绿就合」 | Sortie 完胜 |
| 人工门 | 升级标签 / 评论应答 + 通知后端（tracker 评论 / Slack / Telegram / Discord / webhook）+ `triage` 命令 | Human gate 节点（批准 / 补充上下文重跑 / 打回上游）+「待我确认」收件箱 | 什么时候拉人 | 阻塞时 | 两者都有，Sortie 偏消息，LoopForge 偏流程界面 | 「卡住了就通知我」 | 各有偏好 |

### 2.5 多 agent、治理、可观测

| 维度 | Sortie | LoopForge | 功能描述 | 使用场景 | 两者区别 | 通俗举例 | 优缺点 |
|---|---|---|---|---|---|---|---|
| 多 agent 模型 | 单编排器 + 按规则路由到不同 agent 类型 + 阶段链（默认最多连跳 10 步） | 角色（提示词 + 执行器 + 模型 + 规则 + Skills + MCP + 产物 + 门禁）跨流程与对话复用 + 条件路由扇出与汇合 | 多个 agent 怎么分工 | 多工种 | Sortie 是流水线阶段；LoopForge 是角色团队 | Sortie：「一步开发一步测试」；LoopForge：「开发角色、测试角色、评审角色」 | LoopForge 分工表达力强 |
| 任务认领与租约 | 派工身份 + `max_sessions` + 连续 3 次无产出就挂起打标签 | 定时任务执行期维护租约 | 防止两个会话抢同一活 | 并发 | Sortie 无租约模型，靠状态字段 | — | Sortie 简单 |
| 可观测性 | 内置 dashboard + JSON API + 变更流 + 健康探针 + Prometheus 指标 + 每模型计价 | 节点状态、工具轨迹、worker 日志、节点产物快照、工作区预览、待确认收件箱、成本与效能报表、OpenAPI | 你怎么知道它在干嘛 | **你说要「不用一直盯终端」，这块是关键** | Sortie 是运维视角；LoopForge 是流程视角 | Sortie：「看仪表盘」；LoopForge：「看流程跑到哪一步」 | 两边都够用 |
| 崩溃恢复 | 启动清理终态工单的工作区 + 失败退避重试（默认 5 分钟，provider 报重置最多等 7 天）+ 停滞判定 5 分钟 | 运行快照 + 沙箱快照，可从任意节点重跑，`runs_retry` 沿用原运行 ID | 挂了怎么办 | 长时间运行 | 都有 | 「重启后接着干」 | 两边都及格 |
| 遥测 | 无（唯一外呼是拉价格表） | 未核实到开关 | 有没有偷偷上报 | 隐私 | Sortie 明说没有 | — | Sortie 更省心 |

### 2.6 已知缺陷（都来自官方文档或源码）

| 项目 | 缺陷 | 对你的影响 |
|---|---|---|
| Sortie | app-server 会把工作目录写进**用户级 Codex 配置**并标记为可信项目，删工作区也不清除；该配置层声明的 MCP **不受 sandbox 约束** | 长期跑要定期清理 Codex 配置；MCP 凭据用独立变量 |
| Sortie | `thread/resume` 失败会**静默开新线程**（看着像恢复了，其实上下文没了） | 要看 run history 才发现上下文断档 |
| Sortie | 改 `workspace.root` 重启会留孤儿目录 | 定期清目录 |
| Sortie | `max_sessions` / `max_tokens` / `max_cost_usd` 全设 0 = 无上限，只在启动时告警 | **必须手填上限** |
| Sortie | 除 `ci_failure` 外，反应配置在热重载时不生效 | 改配置要重启 |
| LoopForge | 派发是「模型自觉」 | 提示词写不好就静默不派工 |
| LoopForge | 不做 worktree 隔离 | 你已有 herdr，这条可以无视，但内置方案帮不上你 |
| LoopForge | 官方 `docs/validation.md`：付费 Codex / Claude 通道**只做了协议级测试，没有真跑过** | Codex 通道未经验证 |
| LoopForge | Local 版本已弃用、计划下线 | 只能用平台版（Docker + MySQL） |
| LoopForge | 新装默认监听 `0.0.0.0:8090`，且同事可自助注册 | 需要自己收紧 |
| LoopForge | Docker socket 权限等于宿主控制权（官方原文：「for trusted teams, not untrusted multi-tenant isolation」） | 只在自己机器上用 |

---

## 三、你现在的流程缺什么

你目前的形态（按你的描述整理）：**matt 全套 skills 驱动 Codex，herdr 开 worktree 并循环派工，你人盯着终端看结果。**

对照下来，你现在有的是「调度 + 隔离 + 人在场」，缺的是下面四块：

1. **独立验收**：现在你是唯一的验收人，靠盯终端判断 Codex 干得对不对。没有「跑测试 / 看 CI / 出证据」这一层。
2. **真闭环**：PR 评审意见、CI 红了，matt 只会在当前会话里改一次，不是「反馈 → 自动改 → 再推」的机制。
3. **预算刹车**：8GB Mac 加 token 成本，现在靠你自觉喊停。
4. **任务队列与留痕**：herdr 的派工循环在会话里，历史证据在终端滚动条里，事后查不回来。

**这四块正好是 Sortie 相对你现状补的部分**（`self_review` 独立验证、7 类 reaction 反馈回灌、成本与并发上限、SQLite 留痕与 dashboard）。部署形态、隔离方式、调度循环你已经有了，不需要再买一遍。

---

## 四、Symphony 是什么，Sortie 为什么借鉴它

### Symphony 是什么

OpenAI 在 2026-02 开源的项目（`openai/symphony`，28,382★，Apache-2.0），两部分：

1. **`SPEC.md`（2312 行，语言无关的服务规格）**：一份把「自治调度」写成合同的文档。
2. **Elixir 参考实现**：官方自己说是「prototype software… We recommend implementing your own hardened version based on SPEC.md」。

它解决的问题和你要的一模一样：把「人盯着一群 agent 干活」变成「常驻服务自己拉活」。README 五步：轮询 tracker → 每个 issue 建一个工作区 → 在工作区里起 Codex App Server → 下发 workflow prompt → 让 Codex 一直干到完。

它真正的贡献**不是代码，是那份规格**，规格里定死了几件事：

- 什么样的工单可以被派（dispatch eligibility：状态在 active_states、不在 terminal_states、标签匹配、adapter 说可派）
- 工作区生命周期：create → run → remove 四个钩子，以及路径必须落在根目录下的硬不变式
- 编排状态机：`Unclaimed / Claimed / Running / RetryQueued / Released`
- 与 Codex 的协议级接入（app-server JSON-RPC）、凭据不下放子进程、失败退避与「续跑重检」

### Sortie 为什么借鉴它

Sortie 的 README 自己写了：「Sortie's architecture is informed by OpenAI Symphony」，并列出四处偏离：

| 维度 | Symphony | Sortie |
|---|---|---|
| 语言 | Elixir | Go（部署简单） |
| 持久化 | 内存态为主 | SQLite（重启能续） |
| 扩展 | 写死 Linear + Codex | 可插拔 adapter，任意 tracker / agent |
| 完成信号 | 靠 agent 自己写回工单 | 编排器管理交接状态 |

也就是说：**Sortie 抄的是规格里的骨架，不是那份代码**。而且它补了 Symphony 缺的东西——持久化、adapter 抽象、反馈回灌、预算上限。社区里还有 Go 版的 Contrabass、TS 版的 anmho/symphony，**Python 版至今没有**。

### 我们自研的话，要不要借鉴

分两层回答：

**一、自研「调度器」——不建议。** 调度器（扫任务、认领、建工作区、拉起 agent、重试）已经是 Sortie 这类产品的全部内容，你自研一遍不会比它好，而且它还在活跃更新。真要造，Sortie 的 Go 实现比 Symphony 的 Elixir 原型更值得读——后者已经三个月没提交，官方还劝你别直接用。

**二、自研「编排规则」——必须借鉴，而且优先借鉴 Sortie。** 具体这四样值得抄：

1. **反馈反应（reaction）机制**：把「什么事件触发 agent 回来干活」做成可配置的类别（CI 失败、评审评论、bot 评审、合并冲突、label 命令、自动合并、合并完成），每类带重试次数、升级条件、续跑回合上限。**这是整个生态里最稀缺的一块。**
2. **交接文件**（Sortie 的 `.sortie/scm.json`）：agent 干了活要把「PR 号 / 仓库 / 分支」写成结构化文件，编排器才知道接哪条反馈。人肉交接最容易在这里断。
3. **常驻 app-server + 线程即会话身份**：不要每轮 fork 一个 Codex 进程，否则上下文和 token 都浪费。
4. **凭据只走变量名**：不进命令行、不进配置明文。

**三、还有个更省事的做法**：直接用 Sortie，把它的 `after_create` / `before_remove` 钩子改成跑 `git worktree add` / `git worktree remove`（herdr 的 worktree 功能是 UI-only，引擎调不到，详见 ADR 0003）。这样「隔离」由 git 提供、「调度与反馈」由 Sortie 提供，两边都不重复造。

---

## 五、结论

**选 Sortie。** 理由按权重：

1. **你要的是「反馈驱动」的自动驾驶**，只有 Sortie 把「CI 红了 / 评审没改完 → agent 自动回来修 → 再推」做成了产品功能（7 类 reaction + 自动合并前置状态机）。LoopForge 的 GitHub 评审与 CI 回灌未核实到，流程内只能打回上游重做。
2. **你已有的部分不冲突**：herdr 继续管 worktree 和终端，matt 继续做 Codex 的技能包；Sortie 只补「任务队列 + 独立验证 + 反馈回灌 + 预算刹车 + 留痕」。
3. **Codex 接入层级差一档**：Sortie 常驻 `codex app-server`、线程即会话、失败重试不丢上下文；LoopForge 每 run 起一个 `codex exec`，容器内还被强制 `danger-full-access`。
4. **8GB Mac 的现实**：Sortie 单二进制 + SQLite；LoopForge 要 Docker Desktop + MySQL 常驻 + 每节点容器。
5. **LoopForge 强的那块**（可视化 LOOP 配方、角色团队、条件路由、人民币成本报表）只有在你要「多个角色的可视化团队」时才值钱；单人多项目场景用不上。

**落地步骤**：

1. `brew install --cask sortie-ai/tap/sortie`
2. 仓库放 `WORKFLOW.md`：`tracker.kind: github`、`query_filter: "label:agent-ready"`、`agent.max_concurrent_agents: 2`、`max_cost_usd` 与 `max_daily_cost_usd` 写死上限（**别留 0，0 等于不限**）
3. `after_create` 钩子改成跑 `git worktree add`，`before_remove` 改成跑 `git worktree remove`（herdr 只负责把 checkout 显示成 space）
4. `reactions` 先只开 `ci_failure` 和 `review_comments`（`max_continuation_turns` 默认 3），跑一周再加 `auto_merge`
5. 要求 agent 每次开完 PR 写 `.sortie/scm.json`，否则反馈接不上
6. 定期清 Codex 用户级配置里的可信项目残留（app-server 的已知副作用）

---

## 六、未核实项

- Sortie：无公开 benchmark；`label_commands` 与 `merge_completion` 两个反应只读了配置契约未读实现；dashboard 前端只有一个 `web/index.html`，未逐页核实
- LoopForge：LOOP 配额与并发默认值、任务级去重与抢占、遥测开关、GitHub 评审与 CI 失败自动回灌，均**未核实到**（是「没找到证据」，不是「确认没有」）；`loopforge-cli` 子命令清单未逐一核实
- 两个项目都没安装、没运行，全部结论来自只读核实
