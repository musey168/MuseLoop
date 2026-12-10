# LoopX 侧 P0 候选表

> ⚠️ **这是收敛底稿，不是现行规格。** 最终规格以 `docs/功能规格-P0.md` 为准。
> 本表里的记忆相关口径（走 hindsight 的回合召回、语义偏好、奖励记忆）**已作废**：记忆 5 条全砍，宿主 codex 自己管 hindsight。
> 详见 `docs/adr/0004-记忆走本机-hindsight.md` 的废止说明。

**来源**：`docs/功能清单-loopx.md`（476 条全量功能）→ 按用户拍板的砍法收敛为 P0 候选。
**上游**：GitHub `loopx-project/loopx`，commit `0168320`，浅克隆于 `/tmp/loopx-r1`。
**「借鉴来源」列**：格式 `LoopX <仓库相对路径>:<行号>`，路径相对 `/tmp/loopx-r1` 仓库根；行号取自原清单「关键源码位置」列，个别上游扩展名/路径按实际文件修正（如 `slot_accounting.py`、`event_ledger.py`、`request_amendment.py`）。
**规模档**：沿用原清单 S/M/L/XL。
**批次**：一批 = 能支撑「派工 → 起 agent → 回报告 → 汇总 → 人工放行 → 证据可追」主链路；二批 = 其余。
**默认**：全部 `留`；拿不准的标 `待定`（见文末说明）。

| 候选ID | 域 | 白话说明 | 借鉴来源(上游文件:行) | 规模档 | 验收方式 | 批次 | 默认 |
|---|---|---|---|---|---|---|---|
| L-01 | CLI-任务 | 列出可做任务，读取已提交操作回执 | LoopX loopx/cli_commands/todo_argument_validation.py:165 | M | `todo list` 返回未完成项；`todo receipt` 能按操作号读回原回执 | 一批 | 留 |
| L-02 | CLI-任务 | 新建任务、认领任务并更新进度 | LoopX loopx/cli_commands/todo_argument_validation.py:165 | M | `todo add` 后列表可见；`todo claim` 返回认领号；`todo update` 改值可读 | 一批 | 留 |
| L-03 | CLI-任务 | 提交任务成果并结算，自动派后继任务 | LoopX loopx/cli_commands/todo_argument_validation.py:165 | L | `todo complete` 需认领号，重复提交不重复结算，后继任务自动出现 | 一批 | 留 |
| L-04 | CLI-任务 | 先出任务计划预览，批准后才落库 | LoopX loopx/cli_commands/todo_argument_validation.py:165 | M | `todo plan` 不写状态，批准后库中才出现该任务 | 二批 | 留 |
| L-05 | CLI-目标 | 启停目标，设定并校验验收标准 | LoopX loopx/cli_commands/goal_lifecycle.py:21、loopx/cli_commands/goal_acceptance.py:25 | L | 停止目标后状态为暂停且历史仍在；`goal-acceptance` 校验通过 | 一批 | 留 |
| L-06 | CLI-目标 | 改目标方向、提修订提案、查共享目标冲突 | LoopX loopx/cli_commands/goal_direction.py:12、loopx/cli_commands/goal_amendment_proposal.py:234、loopx/cli_commands/shared_goal_alignment.py:205 | L | 不加执行参数不写状态；提案可接受或驳回；对齐能列出冲突项 | 二批 | 留 |
| L-07 | CLI-协作 | 把任务打包交给另一个智能体并接管 | LoopX loopx/cli_commands/todo_continuation.py:97、loopx/cli_commands/handoff_mode.py:70 | L | 交接后接手方能读到任务片段；交接模式改变后完成策略随之变化 | 一批 | 留 |
| L-08 | CLI-协作 | 给任务加执行所有权租约，防止重复施工 | LoopX loopx/cli_commands/task_lease.py:111 | L | 并发获取同一租约只有一个成功，旧持有者写入被拒 | 一批 | 留 |
| L-09 | CLI-配额 | 看各智能体算力配额，判断该不该跑 | LoopX loopx/cli_commands/quota_registration.py:38 | XL | `quota status` 返回各组配额；`quota should-run` 返回该跑/该通知/空闲并附证据 | 一批 | 留 |
| L-10 | CLI-配额 | 记配额扣费与冲正，保证账本收支平衡 | LoopX loopx/cli_commands/quota_registration.py:38、loopx/control_plane/quota/slot_accounting.py:1 | XL | 扣费后余额减少，冲正后余额回补且留痕 | 二批 | 留 |
| L-11 | CLI-配额 | 按上限取回上下文，过期条目自动裁剪 | LoopX loopx/cli_commands/quota_registration.py:38、loopx/control_plane/quota/context_delivery.ts:1 | M | 超上限的上下文被截断并记录；裁剪后体积下降 | 二批 | 留 |
| L-12 | CLI-回合 | 规划并执行一轮受控的宿主执行 | LoopX loopx/cli_commands/turn_registration.py:108 | XL | `turn plan` 不写状态；`turn run-once` 返回结构化结果且不重复结算 | 一批 | 留 |
| L-13 | CLI-回合 | 查回合事务日志，向控制器提交输入 | LoopX loopx/cli_commands/turn_registration.py:55 | M | 事务日志能读出中断点；提交输入后控制器继续推进 | 二批 | 留 |
| L-14 | CLI-回合 | 回合信封限定上下文与预算，阻塞时安全回退 | LoopX loopx/control_plane/quota/turn_envelope.ts:1、loopx/control_plane/quota/blocked_wait.ts:1 | XL | 信封含预算与引用可审计；高优先级阻塞时仍选安全回退 | 二批 | 留 |
| L-15 | CLI-回合 | 中断后识别并恢复未结算的回合 | LoopX loopx/control_plane/quota/unsettled_host_turn.py:1 | L | 中断后能列出未结算回合，恢复后只结算一次 | 二批 | 待定 |
| L-16 | CLI-委派 | 跨智能体派工，重复派发用同一单号 | LoopX loopx/cli_commands/delegation.py:17 | XL | 委派后可按原单号读回；超时重试不产生第二个任务 | 一批 | 留 |
| L-17 | CLI-委派 | 读管理者上下文并记录接手方决策 | LoopX loopx/cli_commands/manager_inbox.py:215 | L | 决策写入后能在收件箱历史查到 | 二批 | 留 |
| L-18 | CLI-委派 | 列出同伴智能体，校正它们的实测能力 | LoopX loopx/cli_commands/agent_directory.py:18、loopx/cli_commands/agent_capabilities.py:7 | M | 目录条目含能力与观测；校正后配额判定采用新能力 | 一批 | 留 |
| L-19 | CLI-委派 | 注册智能体，把宿主会话绑到智能体上 | LoopX loopx/cli_commands/registry_admin.py:456、loopx/cli_commands/registry_admin_thread_resolution.py:48 | M | 注册后目录可见；绑定后按会话号能解析到同一目标 | 一批 | 留 |
| L-20 | CLI-委派 | 协调状态由写入权威重放得出只读投影 | LoopX loopx/control_plane/coordination/local_authority_provider.ts:1、loopx/control_plane/coordination/coordination_projection.ts:1 | XL | 投影可由权威重放得到；推广需评审证据；租约移交后旧持有者写入被拒 | 一批 | 留 |
| L-21 | CLI-委派 | 三种权威存储后端跑同一套契约 | LoopX loopx/control_plane/coordination/sqlite_authority_store.ts:1、loopx/control_plane/coordination/file_authority_store.ts:1、loopx/control_plane/coordination/nokv_authority_store.ts:1 | XL | 三后端跑同一契约测试结果一致 | 二批 | 留 |
| L-22 | CLI-能力 | 查能力包目录，把能力绑到任务上调用 | LoopX loopx/cli_commands/capability.py:107 | L | 目录列出全部内置能力；绑定后任务带能力引用 | 一批 | 留 |
| L-23 | CLI-接入 | 初始化项目状态，注册项目与目标 | LoopX loopx/cli_commands/bootstrap_connect.py:21、loopx/cli_commands/project.py:24 | L | 初始化后生成项目注册表；`project resolve` 返回唯一解析结果 | 一批 | 留 |
| L-24 | CLI-接入 | 判定注册表里哪些内容允许公开推送 | LoopX loopx/cli_runtime.py:408 | M | 对只含本地的注册表返回禁止推送标记 | 一批 | 留 |
| L-25 | CLI-状态 | 汇总当前目标与下一步，导出单个目标证据包 | LoopX loopx/cli_commands/status_registration.py:31、loopx/cli_commands/status_registration.py:94 | L | 状态输出含目标、门禁、下一步；证据包命令不写状态 | 一批 | 留 |
| L-26 | CLI-状态 | 跨项目汇总目标、门禁、待办与风险 | LoopX loopx/cli_commands/summary_all_registration.py:56 | M | 全局汇总四类结果均可解析 | 二批 | 留 |
| L-27 | CLI-状态 | 体检安装与契约，给出就绪度评分 | LoopX loopx/cli_commands/doctor.py:20、loopx/cli_commands/ready_score.py:27、loopx/contract.py:1639 | XL | 体检各段齐全；脏仓库或泄漏样本下契约检查返回非零并列出风险 | 一批 | 留 |
| L-28 | CLI-状态 | 查运行历史与轨迹密度，找归因缺口 | LoopX loopx/cli_commands/history.py:33、loopx/history.py:360 | L | 按目标能读出运行列表与密度指标 | 一批 | 留 |
| L-29 | CLI-诊断 | 被动观测可靠性，本地性能诊断不上传 | LoopX loopx/cli_commands/reliability_diagnostics.py:55、loopx/capabilities/performance_diagnosis/cli.py:24 | L | 采完事件后状态里出现投影且不给运行权限；性能计划不执行采集 | 二批 | 留 |
| L-30 | CLI-研究 | 深度研究与探索图谱，结论可追到出处 | LoopX loopx/cli_commands/deepresearch.py:85、loopx/cli_commands/explore.py:50 | XL | 每条研究结论能追到来源；探索拓扑可导出 | 二批 | 待定 |
| L-31 | CLI-研究 | 冒烟档案与合并前门禁，失败就拦合并 | LoopX loopx/cli_commands/canary.py:417 | XL | 冒烟档案可列出并执行；合并前检查失败时给出拦截理由 | 一批 | 留 |
| L-32 | CLI-研究 | 基准实验四臂对比，并发与容量闸门 | LoopX loopx/cli_commands/benchmark_boundary.py:246、loopx/cli_commands/benchmark_concurrency.py:80、loopx/cli_commands/benchmark_token_capacity.py:59 | XL | 成本能归因到实验臂与源版本；超容量被拒并留回执 | 二批 | 留 |
| L-33 | CLI-研究 | 内容生产走来源到发布闸门，素材可回溯 | LoopX loopx/capabilities/content_ops/cli.py:138、loopx/capabilities/material_lifecycle/cli.py:152 | XL | 版式检查能报违规；素材重排后原始来源仍保留 | 二批 | 待定 |
| L-34 | MCP | MCP 工具读待处理请求与未消费结果 | LoopX loopx/collaboration_mcp.py:196 | XL | 客户端能列出全部工具；传入游标能翻页 | 一批 | 留 |
| L-35 | MCP | 同伴请求-评估-回复闭环，结果可幂等消费 | LoopX loopx/collaboration_mcp.py:255 | L | 请求可被同伴读到并回复；重复消费同一结果只生效一次 | 二批 | 留 |
| L-36 | MCP | 列出并启动委派，重复派发不重复执行 | LoopX loopx/collaboration_mcp.py:1676 | XL | 列表可翻页；同一操作号重试不产生第二次派发 | 一批 | 留 |
| L-37 | MCP | 读等委派结果，中断可恢复、可重校、可停 | LoopX loopx/collaboration_mcp.py:1712 | L | 等待超时返回进行中而非报错；恢复后仍是同一操作号 | 一批 | 留 |
| L-38 | MCP | 发现并请求外部原始会话里的协作 | LoopX loopx/collaboration_mcp.py:358 | M | 发现动作不创建任何权限 | 二批 | 留 |
| L-39 | MCP | MCP 里判断该不该执行、列出可做任务 | LoopX loopx/goal_mode_mcp.py:354、loopx/goal_mode_mcp.py:386 | XL | 三种服务名各自解析身份；判断结果与命令行一致 | 一批 | 留 |
| L-40 | MCP | MCP 里认领任务、补决策并结算完成 | LoopX loopx/goal_mode_mcp.py:397 | L | 认领返回操作号；缺决策时完成被拒；重复提交幂等 | 一批 | 留 |
| L-41 | MCP | MCP 读授权/权威/用量，拿租约并结算终态 | LoopX loopx/control_plane/oar/control_plane_mcp.ts:295 | M | 授权与权威摘要可读；并发拿租约只有一个成功 | 二批 | 留 |
| L-42 | MCP | 修订或取消已发出的协作请求 | LoopX loopx/collaboration_mcp.py:340、loopx/control_plane/collaboration/request_amendment.py:1 | L | 修订带版本栅栏；未加执行参数只返回预览 | 二批 | 留 |
| L-43 | MCP | Claude Code 的 MCP 接入入口 | LoopX loopx/claude_goal_mode/mcp/loopx_mcp.py:1 | S | 启动后能列出工具清单 | 二批 | 留 |
| L-44 | 能力包 | 公开问题到修复、验证、评审的全链闭环 | LoopX loopx/capabilities/issue_fix/catalog_entry.py:1 | XL | 该能力包全部冒烟用例通过 | 一批 | 留 |
| L-45 | 能力包 | 对最终改动做有界评审，授权一次安全修复 | LoopX loopx/capabilities/change_quality/cli.py:40 | L | 准备、修复、校验三段回执齐全 | 一批 | 留 |
| L-46 | 能力包 | 自治 PR 评审队列，按精确提交取证 | LoopX loopx/capabilities/pr_review_queue/catalog_entry.py:1 | XL | 队列条目能追到精确提交指纹 | 一批 | 留 |
| L-47 | 能力包 | 检出评审过的分支漂移并安全重建 | LoopX loopx/capabilities/integration_branch/cli.py:37 | M | 漂移检测可复现，重建后分支与账本一致 | 一批 | 留 |
| L-48 | 能力包 | 哨兵盯进度偏离，只记录不回写 | LoopX loopx/capabilities/progress_review/catalog_entry.py:1 | M | 影子模式下只产出漂移回执，不改状态 | 一批 | 留 |
| L-49 | 能力包 | 规划前提示还缺哪些能力 | LoopX loopx/capabilities/goal_capability_organization/catalog_entry.py:1 | S | 输出只是建议，不写权威状态 | 一批 | 留 |
| L-50 | 能力包 | 对外提交前扫掉私有上下文 | LoopX loopx/capabilities/public_safe_outbound/catalog_entry.py:1 | M | 含私有上下文的差异被判泄漏 | 一批 | 留 |
| L-51 | 能力包 | 按排期门控本地改动，非窗口期拦住 | LoopX loopx/capabilities/repository_change_window/cli.py:56 | L | 非允许窗口的提交被拦 | 二批 | 留 |
| L-52 | 能力包 | 把当前证据、建议、已验证结果分开存 | LoopX loopx/capabilities/decision_context/cli.py:79 | XL | 建议与结果分离可校验，评审可结算 | 一批 | 留 |
| L-53 | 能力包 | 校验声称已删除的遗留代码真删了 | LoopX loopx/capabilities/anti_entropy/catalog_entry.py:1 | L | 含遗留符号的差异被判失败 | 二批 | 留 |
| L-54 | 能力包 | 回合记忆指引（记忆统一走后端，只留接口） | LoopX loopx/capabilities/agent_turn_recall/catalog_entry.py:1 | M | 加执行参数才写；不自带记忆库 | 二批 | 留 |
| L-55 | 能力包 | 显式偏好与可选召回（记忆统一走后端，只留接口） | LoopX loopx/capabilities/semantic_preference/catalog_entry.py:1 | M | 后端缺失时降级为不召回 | 二批 | 留 |
| L-56 | 能力包 | 奖励候选须评审才生效（记忆统一走后端，只留接口） | LoopX loopx/capabilities/reward_memory/catalog_entry.py:1 | XL | 候选未经评审不可应用 | 二批 | 留 |
| L-57 | 宿主 | Codex 宿主激活：命令行、应用、IDE 插件 | LoopX loopx/host_loop_activation.py:144 | M | 生成激活包且命令行保持可见不切后台 | 一批 | 留 |
| L-58 | 宿主 | Claude Code 宿主激活：原生循环受门控 | LoopX loopx/host_loop_activation.py:184、loopx/claude_goal_mode/mcp/loopx_mcp.py:1 | XL | 每次心跳都过执行判定；钩子失败时按拒绝执行处理 | 一批 | 留 |
| L-59 | 宿主 | Pi 宿主激活：安装 goal 扩展 | LoopX loopx/host_loop_activation.py:236、loopx/hosts/pi/pi-goal-loop-runtime.mjs:1 | M | 扩展装好后可激活并回收结果 | 一批 | 待定 |
| L-60 | 宿主 | 通用 worker 桥接与宿主类型解析 | LoopX loopx/host_loop_activation.py:320、loopx/host_loop_activation.py:342 | L | 能列出全部宿主类型；歧义输入被拒 | 一批 | 留 |
| L-61 | 宿主 | 探测宿主能力，用执行器跑并读会话游标 | LoopX loopx/hosts/capabilities.py:1、loopx/hosts/oar_client.py:1、loopx/hosts/codex_rollout_cursor.py:1 | XL | 能力缺失时判定降级；游标能续读会话 | 二批 | 留 |
| L-62 | 宿主 | 装 skill 门面与斜杠命令到宿主目录 | LoopX loopx/hosts/skill_facade.py:1、loopx/hosts/slash_command_surfaces.py:23 | XL | 安装与退役幂等，退役不误删用户文件 | 二批 | 留 |
| L-63 | 扩展 | 扩展清单与版本协商 | LoopX loopx/extensions/manifest.py:13 | L | 越界版本请求被拒 | 二批 | 留 |
| L-64 | 扩展 | 扩展能力准入与就绪检查 | LoopX loopx/extensions/readiness.py:1、loopx/extensions/capability_admission.py:1 | L | 未就绪的提供方不可调用 | 二批 | 留 |
| L-65 | 扩展 | 扩展生命周期、脚手架与执行封装 | LoopX loopx/cli_commands/extension.py:94、loopx/extensions/runtime_lifecycle.py:85、loopx/extensions/process_runtime.py:1、loopx/extensions/scaffold.py:1 | XL | 生命周期状态可枚举；终止时整组进程退出 | 二批 | 留 |
| L-66 | 常驻服务 | 只读状态服务：健康检查与只读投影 | LoopX loopx/cli_commands/support_control.py:127、loopx/status_server.py:1105 | XL | 健康检查返回 200，根路径返回只读投影 | 一批 | 留 |
| L-67 | 常驻服务 | 状态服务写入路由：奖励与目标配置 | LoopX loopx/status_server.py:49 | M | 写入需带准确的计划版本号，版本不符则拒绝 | 一批 | 留 |
| L-68 | 状态数据 | 项目本地状态目录与项目注册表 | LoopX loopx/paths.py:19、loopx/registry.py:1 | XL | 初始化后生成项目注册表且被忽略规则覆盖 | 一批 | 留 |
| L-69 | 状态数据 | 目标权威状态文件 | LoopX loopx/paths.py:87 | L | 建任务后状态文件含可解析元数据行 | 一批 | 留 |
| L-70 | 状态数据 | 全局注册表与跨项目目标路由 | LoopX loopx/paths.py:23、loopx/global_registry.py:83 | XL | 合并后全局表可读；并发写有串行化 | 一批 | 留 |
| L-71 | 状态数据 | 机器配置文件与跨进程文件锁 | LoopX loopx/paths.py:1、loopx/file_lock.py:1 | M | 能读到机器策略文件；并发写只有一个成功 | 一批 | 留 |
| L-72 | 状态数据 | 运行历史索引与产物压缩 | LoopX loopx/history.py:360、loopx/control_plane/runtime/run_artifacts.py:1、loopx/control_plane/runtime/run_index_duplicates.py:1 | L | 并发追加不产生重复索引行；压缩后仍能回放摘要 | 一批 | 留 |
| L-73 | 状态数据 | 配额账本与结算记录 | LoopX loopx/control_plane/quota/slot_accounting.py:1 | XL | 账本收支平衡且可回读 | 一批 | 留 |
| L-74 | 状态数据 | 监控轮询账本与心跳回执 | LoopX loopx/control_plane/quota/monitor_poll_commit.ts:1 | XL | 轮询回执可回读且不重复 | 二批 | 留 |
| L-75 | 状态数据 | 事件账本与受控改动运行时 | LoopX loopx/control_plane/runtime/event_ledger.py:1、loopx/control_plane/effect_runtime.py:1 | XL | 事件可重放且幂等 | 一批 | 留 |
| L-76 | 状态数据 | 状态备份与本地迁移 | LoopX loopx/state_backup.py:1、loopx/control_plane/runtime/local_state_migration.py:1 | XL | 迁移可回滚并有回执 | 二批 | 留 |
| L-77 | 状态数据 | 语义词表与可插拔领域包 | LoopX loopx/semantics/vocabulary_v0.json:1、loopx/semantics/inventory.py:1、loopx/domain_packs/issue_fix.py:1、loopx/workflow_skills/__init__.py:1 | L | 新增词不注册则全树检查失败；领域包可校验 | 二批 | 留 |
| L-78 | 配置 | 全局命令行选项（注册表/运行时根/输出格式） | LoopX loopx/cli_runtime.py:190 | M | JSON 输出为严格 UTF-8；分发形态下隐藏的命令给出安装提示 | 一批 | 留 |
| L-79 | 配置 | 注册表解析与回退 | LoopX loopx/cli_runtime.py:221 | L | 注册表不存在时回退到全局表；不可读时退出码非零 | 一批 | 留 |
| L-80 | 配置 | 类型化配置目录 | LoopX loopx/configuration_catalog.py:48 | XL | 配置目录能列出全部条目并说明可用性 | 一批 | 留 |
| L-81 | 配置 | 关键功能开关（同伴协调/进度评审/多子智能体） | LoopX loopx/configuration_catalog.py:281 | S | 每个开关标注默认可用性与开启后效果 | 一批 | 留 |
| L-82 | 配置 | 环境变量：运行时根与投递账本目录 | LoopX loopx/paths.py:26 | M | 非法投递目录被拒 | 一批 | 留 |
| L-83 | 配置 | 上下文投递上限与零出网开关 | LoopX loopx/control_plane/quota/context_delivery.ts:1、loopx/entrypoint.py:107 | M | 超上限被截断并记录；零出网时不派发外部调度 | 二批 | 留 |
| L-84 | 工程化 | Python 测试主工作流 | LoopX .github/workflows/python-tests.yml:1 | XL | 分片与失败上下文产物齐全 | 一批 | 留 |
| L-85 | 工程化 | 控制平面 TS 测试与类型检查 | LoopX package.json:18 | XL | TS 测试全绿且类型检查通过 | 二批 | 留 |
| L-86 | 工程化 | 契约回归套件与验证树 | LoopX regression/run-regressions.py:1、loopx/control_plane/verify_tree/pack_loopx.ts:1 | XL | 回归脚本全绿；漂移守卫能检出孤儿套件 | 一批 | 留 |
| L-87 | 工程化 | Lean 4 形式化模型回归 | LoopX regression/TurnSettlementEvidence.lean:1、tests/models/turn_recovery/TurnRecovery.cfg:1 | XL | 形式化模型检查通过，反例配置能复现 | 一批 | 留 |
| L-88 | 工程化 | 契约检查与公私边界扫描 | LoopX loopx/contract.py:1639、docs/public-private-boundary.md:1 | XL | 泄漏样本必被检出；私有路径能被识别 | 一批 | 留 |
| L-89 | 工程化 | 外部出口 lint：禁止未声明的外发 | LoopX scripts/ci/lint-external-transports.mjs:1 | L | 违规外发使 lint 失败 | 一批 | 留 |
| L-90 | 工程化 | CI 影响选择与分片 | LoopX scripts/ci/impact_plan.py:1 | XL | 只改测试文件时只跑相关分片 | 二批 | 留 |
| L-91 | 工程化 | 可维护性棘轮与冒烟资质档案 | LoopX loopx/canary/maintainability_ratchet.py:690、loopx/canary/qualification_profiles.py:284 | L | 超预算模块被拦下；每个档案有命令与理由 | 二批 | 留 |

## 规模统计

- 总计 **91 行**；一批 **55 行**，二批 **36 行**。
- 分域行数：CLI 命令域 33、MCP 10、能力包 13、宿主 6、扩展 3、常驻服务 2、状态数据 10、配置 6、工程化 8。
- 能力包（F 模块）保留对核心链路有用的 8 条一批（L-44、L-45、L-46、L-47、L-48、L-49、L-50、L-52），其余 5 条二批。

## 已砍条目（不入候选表）

| 砍法 | 涉及上游条目 |
|---|---|
| 飞书/Lark 扩展全砍 | H14（loopx-lark 捆绑扩展）、C02–C13（goal-channel）、C15–C27（lark-inbox / lark-kanban / lark-bridge）、C44–C55（lark 扩展运行时）、D76（explore 飞书投影）、J08、J13、K16、K17、F13（periodic-report 投递端）、A52 之外的 lark 相关项 |
| Workbench / Tauri 桌面 / 旧 Dashboard 全砍 | I01–I11、I12–I23、I24 之外的 UI 项、I27–I30、A53、I28 |
| 宿主适配只留 4 类 | G01–G06、G08–G11、G13–G20、G24–G29（G07 Claude、G05/G02/G04 Codex 系列、G12 Pi、G21/G22 通用 worker 保留）、E34、E36、I30 |
| 上游发布链路全砍 | L21–L26（release artifacts / split candidate / runtime snapshots / desktop artifacts / package smoke / update notes）、L29（打包分发）、A31–A35（update / upgrade / promotion） |
| 集群与远程执行全砍 | C31、C32（远端权威探针与网关）、C42（冷源导入） |
| 记忆系统统一走后端 | F10、F11、F12（D37、D46、D47 语义偏好、奖励记忆、回合召回）→ 只保留最小接口（L-54、L-55、L-56） |

## 标 `待定` 的条目

| 候选ID | 白话说明 | 待定原因 |
|---|---|---|
| L-15 | 中断后识别并恢复未结算的回合 | 依赖宿主执行器的中断语义；museloop 的宿主是否暴露未结算状态待定，若不暴露则本条可删 |
| L-30 | 深度研究与探索图谱 | museloop 是否需要「研究结论可追来源」与「探索拓扑」两种产物未拍板；若不做研究型目标则整条可删 |
| L-33 | 内容生产走来源到发布闸门，素材可回溯 | museloop 定位是控制平面，不做内容生产；保留仅为复用「素材清单 + 来源权威」范式，可整条删 |
| L-59 | Pi 宿主激活 | Pi 已被拍板保留为宿主之一，但 museloop 首发是否真接 Pi 待定；可先只做通用 worker 桥接（L-60） |

## 记忆后端说明

L-54（回合召回）、L-55（语义偏好）、L-56（奖励记忆）三条只保留「接口 + 回执 + 准入校验」层，**不自建记忆库**；记忆的存取统一走 hindsight。验收口径按「provider 缺失时降级为不召回、不写本地记忆库」判定。

## 批次划分理由

1. 一批 55 行全部落在「派工 → 起 agent → 回报告 → 汇总 → 人工放行 → 证据可追」这条链路的节点上：派工（L-16、L-36、L-07）、起 agent（L-19、L-57～L-60）、回报告（L-28、L-37、L-72、L-73）、汇总（L-25、L-66、L-67、L-68～L-71）、人工放行（L-09、L-27、L-31、L-50、L-88）、证据可追（L-75、L-88、L-89）。
2. 二批 36 行是主链路的旁支或增强项：研究评测类（L-30～L-33）、跨后端对冲类（L-10、L-21、L-41）、扩展机制类（L-63～L-65）、运维工程化增强类（L-85、L-90、L-91），它们不影响链路闭合，先做会拖慢主链路。
3. 状态层与配置层几乎全进一批，因为「证据可追」的前提是状态持久化、写入权威、事件账本与配置目录先落地；J、K 两域合计 16 行中的一批占比最高。
4. 工程化域只把「测试 + 契约检查 + 公私边界 + 外部出口 lint + Lean 回归」放进一批——这五项是放行前的判定依据；CI 分片、TS 测试、棘轮属于效率优化，放二批。
5. MCP 面只保留三组核心：协作委派工具、目标模式控制面、权威结算工具；同行请求修订、原始会话发现、Claude 入口等归二批，避免 MCP 工具面膨胀导致宿主侧选择困难。
