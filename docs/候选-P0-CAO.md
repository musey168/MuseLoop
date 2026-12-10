# CAO 侧 P0 候选表

> ⚠️ **这是收敛底稿，不是现行规格。** 最终规格以 `docs/功能规格-P0.md` 为准。
> 本表里的记忆相关口径（对接 hindsight 的注入/召回）**已作废**：记忆 5 条全砍，宿主 codex 自己管 hindsight。
> 详见 `docs/adr/0004-记忆走本机-hindsight.md` 的废止说明。

> 上游来源：`/tmp/cao-check`（`awslabs/cli-agent-orchestrator`，commit `372500b`），盘点底稿 `docs/功能清单-cao.md`（708 条）。
> 本表只做收敛，不含实现代码。`借鉴来源` 列的路径相对上游仓库根，行号取该 commit 的行号。

## 0. 本次收敛规则

已按拍板砍掉的：集群与远程（K 全模块）、决策平台（J01–J18、J22–J25）、CAO 记忆系统（G01–G14、G18–G39）、tmux 后端（E04–E07）、herdr-app 后端（E11–E14）、Agent Plugin 市场（I09–I22）、CAO 全部界面（H01–H31）、除 Claude Code 与 Codex 外的 provider（D01、D04–D14、D17–D19）、上游专属发布运维（PyPI 发布、agent-plugin 锁步发布、Devcontainer、release workflow、版本 bump）。

保留并收敛：定时任务（J19–J21）、记忆后端只留自动注入/精选上下文/注入资格判定三条（改为对接 hindsight）、herdr 后端（E01–E03、E08–E10、E15）、事件插件机制（I01–I08）与技能机制（I23–I39）。

HTTP、CLI、数据、运维、安全、插件、流程、MCP 八个大模块按用途合并成组，组内列出被合并的子项。

## 1. 候选表

| 候选ID | 域 | 白话说明 | 借鉴来源(上游文件:行) | 规模档 | 验收方式 | 批次 | 默认 |
|---|---|---|---|---|---|---|---|
| C-01 | CLI | 打印帮助和版本，并给 AI 代理一份上手说明 | CAO src/cli_agent_orchestrator/cli/main.py:24 | S | `cao --help` 秒出且列出全部命令，`cao --skill` 输出代理可用指南 | 一批 | 留 |
| C-02 | CLI | 把任务派给一个新终端，并等它做完返回结果 | CAO src/cli_agent_orchestrator/cli/commands/agent.py:139 | M | `cao agent assign` 后终端存在并带任务描述，`cao agent handoff` 能等到结果 | 一批 | 留 |
| C-03 | CLI | 查某个终端的状态、取它的回复、给它发消息、随时取消 | CAO src/cli_agent_orchestrator/cli/commands/agent.py:339 | S | `cao agent status/result/send-message/cancel` 四条命令都能落到该终端上 | 一批 | 留 |
| C-04 | CLI | 读写本地配置，改完重启仍然生效 | CAO src/cli_agent_orchestrator/cli/commands/config.py:31 | S | `cao config set terminal.backend herdr` 后重启服务端仍按此后端工作 | 一批 | 留 |
| C-05 | CLI | 集中管理交给编程助手的环境变量 | CAO src/cli_agent_orchestrator/cli/commands/env.py:14 | S | `cao env set` 写入的变量在被拉起的编程助手进程里能读到 | 二批 | 留 |
| C-06 | CLI | 一键初始化本地状态库和目录 | CAO src/cli_agent_orchestrator/cli/commands/init.py:213 | M | `cao init` 后数据库文件和各数据表都出现 | 一批 | 留 |
| C-07 | CLI | 从名称或路径装一个现成的配置档 | CAO src/cli_agent_orchestrator/cli/commands/install.py:63 | M | `cao install` 后该配置档出现在本地列表里并可校验通过 | 一批 | 留 |
| C-08 | CLI | 起一个会话，把编程助手跑在独立终端里 | CAO src/cli_agent_orchestrator/cli/commands/launch.py:156 | L | `cao launch` 返回会话名，主控终端与工作终端都建起来 | 一批 | 留 |
| C-09 | CLI | 在会话里开一个 MCP 服务，让编程助手能反向调用 | CAO src/cli_agent_orchestrator/cli/commands/mcp_server.py:8 | S | 编程助手的 MCP 配置里能看到该服务并能连通 | 一批 | 留 |
| C-10 | CLI | 看当前会话有哪些终端和工人，并关掉会话 | CAO src/cli_agent_orchestrator/cli/commands/session.py:75 | M | `cao info` 与 `cao session list` 输出一致，`cao shutdown` 后会话消失 | 一批 | 留 |
| C-11 | CLI | 装、删、列出可复用的技能说明包 | CAO src/cli_agent_orchestrator/cli/commands/skills.py:152 | S | `cao skills add` 后技能出现在本地技能目录，`cao skills list` 能列出 | 二批 | 留 |
| C-12 | CLI | 把误关掉的终端找回来接回会话 | CAO src/cli_agent_orchestrator/cli/commands/terminal.py:14 | S | `cao terminal restore` 后该终端重新出现在会话终端列表里 | 二批 | 留 |
| C-13 | CLI | 查配置档、改配置档、按模板生成新配置档 | CAO src/cli_agent_orchestrator/cli/commands/profile.py:98 | M | `cao profile validate` 能指出非法字段，`cao profile create` 生成文件落盘 | 二批 | 留 |
| C-14 | CLI | 登记定时任务、按开关启停、手动立刻跑一次 | CAO src/cli_agent_orchestrator/cli/commands/schedule.py:11 | M | `cao schedule add` 登记后可被 `cao schedule run` 触发，`enable/disable` 状态可见 | 二批 | 留 |
| C-15 | CLI | 用命令行写流程、跑流程、看进度、接着跑 | CAO src/cli_agent_orchestrator/cli/commands/workflow.py:373 | XL | `cao workflow validate` 通过，`cao workflow run` 产出结果，`cao workflow resume` 能从断点继续 | 二批 | 留 |
| C-16 | CLI | 给本地记忆做一次体检，找出脏数据 | CAO src/cli_agent_orchestrator/cli/commands/memory.py:200 | M | `cao memory doctor` 输出问题清单，默认只读不改 | 二批 | 待定 |
| C-17 | MCP | 把任务交出去并等结果回传 | CAO src/cli_agent_orchestrator/mcp_server/server.py:289 | L | 目标终端完成后调用方拿到最终结果 | 一批 | 留 |
| C-18 | MCP | 不等待地派出一个任务 | CAO src/cli_agent_orchestrator/mcp_server/server.py:614 | L | 调用后新终端被创建并带着任务描述 | 一批 | 留 |
| C-19 | MCP | 给别的终端发消息，以及上报“我做完了” | CAO src/cli_agent_orchestrator/mcp_server/server.py:915 | M | 消息进入对方收件箱，上报完成后该终端被释放 | 一批 | 留 |
| C-20 | MCP | 让编程助手按需读一份技能说明 | CAO src/cli_agent_orchestrator/mcp_server/server.py:1105 | S | 返回的技能正文与本地技能文件一致 | 一批 | 留 |
| C-21 | MCP | 取回交接结果、看同组终端、给终端改备注 | CAO src/cli_agent_orchestrator/mcp_server/server.py:1114 | M | 服务重启后仍能取到交接结果，备注变更对同组终端可见 | 一批 | 留 |
| C-22 | MCP | 搜索并安装现成配置档 | CAO src/cli_agent_orchestrator/ops_mcp_server/server.py:400 | M | 安装后配置档可被列出并读到详情 | 二批 | 留 |
| C-23 | MCP | 跑流程、审批计划、查进度与结果、读事件 | CAO src/cli_agent_orchestrator/mcp_server/server.py:2616 | M | 计划未批准时调用被明确拒绝，批准后流程能跑完并取到结果 | 二批 | 留 |
| C-24 | MCP | 新建、修改、查看、校验流程定义 | CAO src/cli_agent_orchestrator/mcp_server/server.py:3597 | M | 新建返回内容指纹，改冲突时被拒，校验能列出违规项 | 二批 | 留 |
| C-25 | MCP | 远程起会话、读终端输出、查终端状态、关会话 | CAO src/cli_agent_orchestrator/ops_mcp_server/server.py:513 | L | 起会话成功，能读到终端输出，关会话后会话消失 | 一批 | 留 |
| C-26 | HTTP | 服务健康检查与全局事件推送 | CAO src/cli_agent_orchestrator/api/main.py:2344 | S | `GET /health` 返回 200，`GET /events` 能持续推送事件 | 一批 | 留 |
| C-27 | HTTP | 建、列、查、删会话，给会话打标签 | CAO src/cli_agent_orchestrator/api/main.py:4883 | L | `POST /sessions` 返回会话名，`GET /sessions` 能列出，删除后查不到 | 一批 | 留 |
| C-28 | HTTP | 在会话里开终端、开关专用终端、列终端 | CAO src/cli_agent_orchestrator/api/main.py:5375 | L | 开出的终端出现在终端列表里 | 一批 | 留 |
| C-29 | HTTP | 给终端喂输入、按键、读输出、退出、改备注、删终端 | CAO src/cli_agent_orchestrator/api/main.py:5835 | M | 输入后终端输出能读到变化，删除后终端查不到 | 一批 | 留 |
| C-30 | HTTP | 终端实时通道，双向推送画面与按键 | CAO src/cli_agent_orchestrator/api/main.py:11179 | L | 连上后能实时收到终端输出并把按键送进去 | 二批 | 留 |
| C-31 | HTTP | 终端提问时给出可选答案，并取回该终端的记忆上下文 | CAO src/cli_agent_orchestrator/api/main.py:6010 | M | 提交答案后终端离开等待态，记忆上下文接口能返回内容 | 二批 | 留 |
| C-32 | HTTP | 给终端投递消息，以及取回派工结果 | CAO src/cli_agent_orchestrator/api/main.py:10655 | M | 消息进入收件箱，凭任务号能取回交接结果 | 一批 | 留 |
| C-33 | HTTP | 配置档的增删改查、校验、搜索、模板 | CAO src/cli_agent_orchestrator/api/main.py:3699 | M | 安装接口装完后 `GET /agents/profiles/{name}` 能读到 | 二批 | 待定 |
| C-34 | HTTP | 目录与偏好设置读写 | CAO src/cli_agent_orchestrator/api/main.py:4250 | M | 改完设置再读，值一致 | 二批 | 留 |
| C-35 | HTTP | 事件插件的注册、校验与卸载 | CAO src/cli_agent_orchestrator/api/main.py:4584 | S | 注册后插件能被列出，非法插件被校验接口拒绝 | 二批 | 留 |
| C-36 | HTTP | 流程定义与运行的全套接口 | CAO src/cli_agent_orchestrator/api/main.py:7188 | L | 提交运行返回运行号，未审批时被拒并给出计划号，查结果接口能取到最终结果 | 二批 | 留 |
| C-37 | HTTP | 定时任务的登记、修改、启停与触发 | CAO src/cli_agent_orchestrator/api/main.py:11601 | M | 登记后 `POST /flows/{name}/run` 能触发一次 | 二批 | 留 |
| C-38 | Provider | 接入 Claude Code 作为可编排的编程助手 | CAO src/cli_agent_orchestrator/providers/claude_code.py:533 | XL | 能识别对话输入框并稳定抽取其输出 | 一批 | 留 |
| C-39 | Provider | 接入 Codex CLI 作为可编排的编程助手 | CAO src/cli_agent_orchestrator/providers/codex.py:1670 | XL | 能正确识别 Codex 新版输入框并抽取输出 | 一批 | 留 |
| C-40 | Provider | 统一登记各家编程助手及其可用状态 | CAO src/cli_agent_orchestrator/providers/manager.py:35 | L | `GET /agents/providers` 返回名称、二进制与是否已安装 | 一批 | 留 |
| C-41 | Provider | 约定所有编程助手共同遵守的行为契约 | CAO src/cli_agent_orchestrator/providers/base.py:88 | L | 新增一个编程助手只实现契约里的挂载点即可通过契约测试 | 一批 | 留 |
| C-42 | Provider | 把「允许用哪些工具」翻译成各家助手的落地方式 | CAO src/cli_agent_orchestrator/utils/tool_mapping.py:1 | L | 每家助手的工具权限差异都能查到落地结果 | 一批 | 留 |
| C-43 | Provider | 把编排用的 MCP 配置投递进编程助手 | CAO src/cli_agent_orchestrator/utils/mcp_resolution.py:1 | L | 编程助手里能看到编排用的 MCP 服务并能连通 | 一批 | 留 |
| C-44 | 后端 | 约定终端后端必须提供哪些能力 | CAO src/cli_agent_orchestrator/backends/base.py:88 | L | 各后端都能通过同一组契约测试 | 一批 | 留 |
| C-45 | 后端 | 按配置挑选用哪个终端后端 | CAO src/cli_agent_orchestrator/backends/factory.py:23 | M | 配了非法后端名时报错并列出合法值 | 一批 | 留 |
| C-46 | 后端 | 登记可用后端并按需取用 | CAO src/cli_agent_orchestrator/backends/registry.py:14 | S | 只查不取用时不会真的创建后端对象 | 一批 | 留 |
| C-47 | 后端 | 用 herdr 承载终端，替代 tmux | CAO src/cli_agent_orchestrator/backends/herdr_backend.py:187 | XL | 日志里能看到 herdr 事件触发记录，终端可开可写 | 一批 | 留 |
| C-48 | 后端 | 把消息投递到 herdr 收件箱 | CAO src/cli_agent_orchestrator/services/herdr_inbox_service.py:1 | L | 四种触发方式都能在日志里观测到 | 一批 | 留 |
| C-49 | 后端 | 登记每个收件箱属于哪个会话 | CAO src/cli_agent_orchestrator/services/herdr_inbox_registry.py:1 | M | 登记与注销成对生效 | 一批 | 留 |
| C-50 | 后端 | 用配置键切换终端后端 | CAO src/cli_agent_orchestrator/backends/factory.py:47 | M | `cao config set` 改完后端立刻生效 | 一批 | 留 |
| C-51 | 后端 | 派工时给会话打上空间归属标签 | CAO src/cli_agent_orchestrator/backends/herdr_app_backend.py:133 | S | `hc ls` 能看到带 `herdr.space` 标签的会话 | 一批 | 留 |
| C-52 | 流程 | 按定义把流程一步步跑起来 | CAO src/cli_agent_orchestrator/services/workflow_service.py:1700 | XL | 端到端跑通一个流程定义并拿到结果 | 一批 | 留 |
| C-53 | 流程 | 持久化保存每次流程跑到哪一步 | CAO src/cli_agent_orchestrator/services/workflow_journal.py:1 | XL | 进程重启后仍能读回某次运行的进度 | 一批 | 留 |
| C-54 | 流程 | 流程跑危险步骤前必须先批准 | CAO src/cli_agent_orchestrator/services/approval_gate.py:1 | L | 未批准被拒、批准后放行 | 一批 | 留 |
| C-55 | 流程 | 中断后接着跑，或重放某一步 | CAO src/cli_agent_orchestrator/services/workflow_service.py:1 | XL | 续跑后从中断点继续，重放结果带可对比标记 | 一批 | 留 |
| C-56 | 流程 | 按顺序号读流程事件，并定期清理过期记录 | CAO src/cli_agent_orchestrator/services/workflow_journal.py:189 | M | 续读事件无重复无缺口，过期记录被清掉 | 一批 | 留 |
| C-57 | 流程 | 用 YAML 描述流程并做语法校验 | CAO src/cli_agent_orchestrator/models/workflow.py:336 | L | 非法定义报出稳定排序的错误集合 | 二批 | 留 |
| C-58 | 流程 | 步骤支持条件判断、跳转、失败重试与参数上限 | CAO src/cli_agent_orchestrator/models/workflow.py:259 | S | 条件为假时跳过该步，重试次数按配置生效 | 二批 | 留 |
| C-59 | 流程 | 流程定义的存储与索引 | CAO src/cli_agent_orchestrator/services/workflow_spec_service.py:177 | L | 越界路径被拒，索引可重建 | 二批 | 留 |
| C-60 | 流程 | 流程每一步的视图与本次执行清单 | CAO src/cli_agent_orchestrator/services/workflow_step_view.py:1 | M | 步骤视图字段稳定，执行清单可导出 | 二批 | 留 |
| C-61 | 流程 | 用脚本写流程的编程接口 | CAO src/cao_workflow/__init__.py:148 | M | 脚本调 `step` 少传参数会立刻报错 | 二批 | 留 |
| C-62 | 记忆 | 每轮对话开始前自动带上相关记忆 | CAO src/cli_agent_orchestrator/services/memory_service.py:5743 | M | 首条消息前出现记忆注入块 | 一批 | 留 |
| C-63 | 记忆 | 给模型看的是筛选过的高价值记忆 | CAO src/cli_agent_orchestrator/services/memory_service.py:6226 | M | 精选上下文与普通注入能区分开 | 一批 | 留 |
| C-64 | 记忆 | 判断哪些记忆值得注入 | CAO src/cli_agent_orchestrator/services/memory_eligibility.py:1 | M | 资格规则可单测，边界情况有明确结论 | 一批 | 留 |
| C-65 | 插件 | 提供插件钩子，让扩展在关键事件上插一脚 | CAO src/cli_agent_orchestrator/plugins/base.py:1 | M | 第三方插件能被加载，插件报错不影响主流程 | 一批 | 留 |
| C-66 | 插件 | 自带的记忆写入、事件记录、界面资源插件 | CAO src/cli_agent_orchestrator/plugins/builtin/claude_code_memory.py:1 | M | 记忆能被注入对应会话，事件缓冲里查得到记录 | 二批 | 留 |
| C-67 | 插件 | 扫描并加载本地技能说明包 | CAO src/cli_agent_orchestrator/utils/skills.py:85 | M | 加载结果与目录里的技能文件一一对应 | 二批 | 留 |
| C-68 | 插件 | 自带一整套操作说明（会话、派工、协议、记忆、流程、存活检查） | CAO src/cli_agent_orchestrator/skills/cao-session-management/SKILL.md:1 | S | 每篇说明与实际行为一致 | 二批 | 留 |
| C-69 | 插件 | 自学：用反馈自动改写工作习惯 | CAO src/cli_agent_orchestrator/skills/cao-learning/SKILL.md:1 | S | 说明与实际行为一致 | 二批 | 待定 |
| C-70 | 插件 | 自带 provider、事件插件、贡献指南三类说明 | CAO src/cli_agent_orchestrator/skills/cao-provider/SKILL.md:1 | S | 每篇说明与实际行为一致 | 二批 | 留 |
| C-71 | 插件 | 自带 MCP Apps、界面构建、AG-UI、插件创作与审计说明 | CAO src/cli_agent_orchestrator/skills/mcp-apps-builder/SKILL.md:1 | S | 每篇说明与实际行为一致 | 二批 | 待定 |
| C-72 | 定时任务 | 到点自动触发一条流程 | CAO src/cli_agent_orchestrator/services/flow_service.py:1 | L | 到点后对应流程被自动触发一次 | 二批 | 留 |
| C-73 | 安全 | 谁能调本机服务：身份校验与令牌 | CAO src/cli_agent_orchestrator/security/auth.py:85 | M | 无凭据的请求被拒，本机令牌能正常通过 | 一批 | 待定 |
| C-74 | 安全 | 限定每个令牌能碰哪些能力 | CAO src/cli_agent_orchestrator/security/auth.py:356 | M | 越权调用被拒，且返回明确的权限提示 | 一批 | 留 |
| C-75 | 安全 | 限定每个编程助手只能调哪些工具 | CAO src/cli_agent_orchestrator/security/mcp_tool_gate.py:59 | M | 白名单外的工具调用被拒，越权发起者被绑住 | 一批 | 留 |
| C-76 | 安全 | 记录谁做了什么，日志里敏感信息脱敏 | CAO src/cli_agent_orchestrator/services/audit_log.py:138 | M | 审计记录可查可清，日志里看不到明文密钥 | 二批 | 留 |
| C-77 | 安全 | 全链路追踪与指标统计 | CAO src/cli_agent_orchestrator/telemetry/otel.py:1 | M | 一次调用能在追踪系统里看到完整调用链 | 二批 | 留 |
| C-78 | 安全 | 挡住本地服务被非预期访问 | CAO src/cli_agent_orchestrator/api/main.py:2253 | S | 伪造来源的请求被拒 | 二批 | 留 |
| C-79 | 安全 | 统一事件总线、事件推送与事件日志 | CAO src/cli_agent_orchestrator/services/event_bus.py:41 | M | 各处产生的事件都能被订阅方收到并留档 | 二批 | 留 |
| C-80 | 安全 | 消息投递到终端的四条路径与重投保障 | CAO src/cli_agent_orchestrator/services/inbox_service.py:1 | M | 消息最终落到终端收件箱，未确认会重投 | 一批 | 留 |
| C-81 | 运维 | 一键自升级，并识别当前是哪种安装方式 | CAO src/cli_agent_orchestrator/cli/commands/update.py:368 | M | 执行后版本号变化，且能报出安装来源 | 二批 | 留 |
| C-82 | 运维 | 命令入口与服务启动参数的定义 | CAO pyproject.toml:132 | S | 安装后 `cao`/`cao-server` 等命令可用，`cao-server --help` 正常 | 一批 | 留 |
| C-83 | 运维 | CI 主干：单测、代码风格、变更范围门禁 | CAO .github/workflows/ci.yml:1 | XL | 提 PR 后单测与风格检查全绿 | 二批 | 留 |
| C-84 | 运维 | 依赖漏洞、密钥泄露、危险动作的自动扫描 | CAO .github/workflows/codeql.yml:1 | M | 扫描作业在 PR 上跑并给出结论 | 二批 | 留 |
| C-85 | 运维 | 日常维护脚本、一键命令与功能地图文档 | CAO Makefile:7 | L | `make help` 列出的目标都能执行，文档地图能索引到实现位置 | 二批 | 留 |
| C-86 | 运维 | 分层测试框架与各层测试目录 | CAO test/:1 | XL | `pytest` 能按目录分层跑通并产出覆盖率 | 一批 | 留 |
| C-87 | 数据 | 状态根目录、可用环境变量覆盖、托管变量文件 | CAO src/cli_agent_orchestrator/constants.py:143 | M | 改了环境变量后数据目录跟着换 | 一批 | 留 |
| C-88 | 数据 | 统一配置文件与旧格式迁移 | CAO src/cli_agent_orchestrator/services/settings_service.py:15 | M | 改完配置重启仍在，旧文件能被迁移读入 | 一批 | 留 |
| C-89 | 数据 | 数据库、日志、管道、锁与 agent 目录布局 | CAO src/cli_agent_orchestrator/constants.py:173 | M | 目录按约定出现，第二个服务进程被独占锁挡住 | 一批 | 留 |
| C-90 | 数据 | 流程定义与定时任务的存放目录 | CAO src/cli_agent_orchestrator/constants.py:1117 | M | 流程定义文件放在约定目录并能被读到 | 二批 | 留 |
| C-91 | 数据 | 会话、终端、收件箱、委派关系与启动记录的数据表 | CAO src/cli_agent_orchestrator/clients/database.py:109 | L | 这些表建好后写入的数据能查出来 | 一批 | 留 |
| C-92 | 数据 | 定时任务、交接结果、幂等键与流程运行的数据表 | CAO src/cli_agent_orchestrator/clients/database.py:1239 | M | 交接结果重启后仍能取到，重复提交被幂等键挡住 | 二批 | 留 |
| C-93 | 数据 | 数据库结构升级器 | CAO src/cli_agent_orchestrator/clients/database.py:1438 | L | 从旧版本数据目录启动能自动升到最新结构 | 一批 | 留 |
| C-94 | 数据 | 会话创建、列举与前缀删除保护 | CAO src/cli_agent_orchestrator/services/session_service.py:76 | M | 按前缀删会话时不会误删同名其他会话 | 一批 | 留 |
| C-95 | 数据 | 终端创建的幂等、原子删除与状态取值 | CAO src/cli_agent_orchestrator/services/terminal_service.py:2031 | L | 同一请求重复提交只建一个终端 | 一批 | 留 |
| C-96 | 数据 | 终端状态监控与滚动输出缓冲 | CAO src/cli_agent_orchestrator/services/status_monitor.py:46 | XL | 终端状态持续更新且输出缓冲按窗口滚动 | 一批 | 留 |
| C-97 | 数据 | 数据保留期与清理策略 | CAO src/cli_agent_orchestrator/services/cleanup_service.py:83 | M | 过期数据被清掉，仍在用的数据不被误删 | 二批 | 留 |

## 2. 拿不准的条目

| 候选ID | 为什么拿不准 | 需要谁拍板 |
|---|---|---|
| C-16 | 上游的体检命令依赖记忆自检器（清单 G18、G19），而这两条已按规则砍掉；要保留得自己重写一份轻量体检。 | 用户确认是否还需要「记忆体检」这个能力 |
| C-33 | 配置档接口整块带 14 条路由（模板、预览、来源、校验），但最终只保留 Claude Code 与 Codex 两个配置档，很可能用不到模板与预览那一大套。 | 用户确认配置档要做到多细：只装现成的，还是也要模板与预览 |
| C-69 | 自学习技能包描述的是自动改写工作习惯的能力，而自学习模块（清单 J22–J25）已砍。 | 用户确认自学习是否砍到底 |
| C-71 | 这一组说明里，MCP Apps 与 AG-UI 面向的界面已全砍（清单 H 全模块），插件创作与审计面向的插件市场也已砍（清单 I09–I22）。 | 用户确认这批说明是删掉还是改写 |
| C-73 | 本机单用户场景下，接入身份提供方的鉴权（清单 L01）大概率用不上，只需本地令牌；上游把两种模式都实现了。 | 用户确认本机服务是否需要对外鉴权 |

## 3. 备注

- C-51 是替代被砍的 herdr-app 后端（清单 E11–E14）的新能力：派工时用 `hc run --bg --name <n> --label herdr.space=<id>` 给会话打空间归属。「借鉴来源」指向被它取代的模块，不是可直接照搬的实现。
- C-62–C-64 的记忆能力全部保留上游接口形状，但存储与检索后端改为对接 hindsight，不再用上游的本地记忆库。
- 表内「白话说明」一律中文表述；`workflow_journal.py`、`tool_mapping.py` 这类英文只出现在上游路径里，便于对照源码。
- 一批共 57 条，二批共 40 条，合计 97 条。
