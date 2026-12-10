# 上游功能 ID → museloop 规格条目映射表

**上游**：`docs/功能清单-loopx.md`（GitHub `loopx-project/loopx`，commit `0168320`）全量 476 条。
**目标表**：`docs/功能规格-P0.md`（第一批 P0-001~P0-116、第二批 P1-001~P1-065、待拍板 D-01~D-08）。
**匹配依据**：优先按「借鉴自/借鉴来源」列的源码路径对齐；路径对不上的按功能语义（名称 + 域 + 规模档 + 验收方式）判定。
**处置含义**：`留` = 已被某条规格覆盖；`砍` = 落在已砍类别内；`待定` = 归入第 4 节 D-01~D-08；`未处置` = 以上都不是，需拍板。

## 1. 映射总表

| 上游ID | 上游功能名 | 上游路径:行号 | 处置 | 对应规格编号或砍类别 | 判定依据 |
|---|---|---|---|---|---|
| LX-A01 | loopx version | loopx/cli_commands/version.py:29 | 留 | P0-099 | 版本命令并入统一帮助与版本入口 |
| LX-A02 | loopx commands | loopx/help_surface.py:17 | 留 | P0-099 | 按组组织的命令参考同属帮助面 |
| LX-A03 | loopx doctor | loopx/cli_commands/doctor.py:20 | 留 | P0-083 | 路径命中 cli_commands/doctor.py |
| LX-A04 | loopx check | loopx/contract.py:1639、loopx/cli_commands/status_registration.py:11 | 留 | P0-094、P0-083 | 路径命中 contract.py，契约检查并入合同并体检收口 |
| LX-A05 | loopx status | loopx/cli_commands/status_registration.py:31 | 留 | P0-039 | 路径命中 status_registration.py:31 |
| LX-A06 | loopx diagnose | loopx/cli_commands/status_registration.py:94 | 留 | P0-039 | 同族状态命令，属单目标证据包 |
| LX-A07 | loopx review-packet | loopx/cli_commands/status_registration.py:125 | 留 | P0-039 | 状态命令族，评审包属证据导出 |
| LX-A08 | loopx global-summary | loopx/cli_commands/summary_all_registration.py:56 | 留 | P1-020 | 路径命中 summary_all_registration.py |
| LX-A09 | loopx global-gates | loopx/cli_commands/summary_all_registration.py:75 | 留 | P1-020 | 全局门禁属跨项目汇总 |
| LX-A10 | loopx global-todos | loopx/cli_commands/summary_all_registration.py:89 | 留 | P1-020 | 全局待办属跨项目汇总 |
| LX-A11 | loopx global-risks | loopx/cli_commands/summary_all_registration.py:103 | 留 | P1-020 | 全局风险属跨项目汇总 |
| LX-A12 | loopx global-lifecycle | loopx/cli_commands/summary_all_registration.py:125 | 留 | P1-020 | 全局生命周期属跨项目汇总 |
| LX-A13 | loopx goal-portfolio | loopx/cli_commands/summary_all_registration.py:30 | 留 | P1-020 | 路径同族，跨目标证据汇总 |
| LX-A14 | loopx bootstrap | loopx/cli_commands/bootstrap_connect.py:21 | 留 | P0-106 | 路径命中 bootstrap_connect.py |
| LX-A15 | loopx connect | loopx/cli_commands/bootstrap_connect.py:21 | 留 | P0-106 | 与 bootstrap 同注册表 |
| LX-A16 | loopx agent-onboard | loopx/cli_commands/starter_bootstrap_registration.py:16 | 留 | P0-021、P0-027 | 宿主激活包，覆盖 Codex 激活与通用 worker 解析 |
| LX-A17 | loopx bootstrap-command-pack | loopx/cli_commands/starter_bootstrap_registration.py:54 | 留 | P0-027 | 手工宿主交接包属通用 worker 桥接 |
| LX-A18 | loopx start-goal | loopx/cli_commands/start_goal.py:194 | 留 | P0-011、P0-028 | 启动续接目标与一轮受控执行 |
| LX-A19 | loopx new-project-prompt | loopx/cli_commands/starter_bootstrap_registration.py:116 | 未处置 | — | 生成可复制提示词，规格表无对应条目 |
| LX-A20 | loopx codex-cli-bootstrap-message | loopx/cli_commands/starter_bootstrap_registration.py:132 | 留 | P0-021 | Codex CLI 安装引导文案属 Codex 宿主接入 |
| LX-A21 | loopx demo | loopx/cli_commands/starter.py:38 | 未处置 | — | 演示数据填充，规格表无对应条目 |
| LX-A22 | loopx first-run-report | loopx/cli_commands/first_run_report.py:58 | 未处置 | — | 首次运行回执与反馈链接，规格表无对应条目 |
| LX-A23 | loopx usage-ping | loopx/cli_commands/usage_ping.py:40 | 未处置 | — | 用量遥测开关，规格表无对应条目 |
| LX-A24 | loopx ready-score | loopx/cli_commands/ready_score.py:27 | 留 | P0-083 | 就绪度评分被体检条覆盖 |
| LX-A25 | loopx host-mode-plan | loopx/cli_commands/host_mode_plan.py:25 | 未处置 | — | 宿主模式选择层，规格表无对应条目 |
| LX-A26 | loopx preset list | loopx/cli_commands/preset.py:49、loopx/presets.py:202 | 未处置 | — | 循环启动包预设清单，规格表无对应条目 |
| LX-A27 | loopx preset show | loopx/cli_commands/preset.py:49 | 未处置 | — | 预设明细展开，规格表无对应条目 |
| LX-A28 | loopx project-skill（status/install/uninstall/sync） | loopx/capabilities/project_skill_delivery/cli.py:68 | 留 | P1-046 | 项目技能交付属技能门面安装 |
| LX-A29 | loopx workflow-skills | loopx/cli_commands/workflow_skills.py:20 | 留 | P1-065 | 工作流 Skill 属领域包与词表范畴 |
| LX-A30 | loopx slash-commands | loopx/cli_commands/slash_commands.py:21、loopx/hosts/slash_command_surfaces.py:23 | 留 | P1-046 | 路径命中 hosts/slash_command_surfaces.py:23 |
| LX-A31 | loopx update（check/plan/apply） | loopx/cli_commands/support_control_update.py:66 | 砍 | 上游发布链路 | 显式应用归档更新属上游发布链路 |
| LX-A32 | loopx upgrade | loopx/cli_commands/support_control_update.py:66 | 砍 | 上游发布链路 | 同上，CLI 与桌面一起升级 |
| LX-A33 | loopx upgrade-plan | loopx/cli_commands/support_control_promotion.py:74 | 砍 | 上游发布链路 | 升级传播计划属发布链路 |
| LX-A34 | loopx promotion-gate | loopx/cli_commands/support_control_promotion.py:43 | 砍 | 上游发布链路 | 晋级门禁属发布链路 |
| LX-A35 | loopx promotion-readiness record | loopx/cli_commands/support_control_promotion.py:57 | 砍 | 上游发布链路 | 晋级就绪证据记录属发布链路 |
| LX-A36 | loopx configuration-backup（export/compare/verify/restore） | loopx/cli_commands/configuration_backup.py:13 | 留 | P1-022 | 配置快照导出比对恢复属备份迁移族 |
| LX-A37 | loopx backup-state | loopx/cli_commands/support_control_backup.py:28 | 留 | P1-022 | 运行时状态备份属备份迁移族 |
| LX-A38 | loopx migrate-local-state | loopx/cli_commands/registry_admin_lifecycle.py:56 | 留 | P1-022 | 路径同族，本地状态路径迁移 |
| LX-A39 | loopx migrate-state | loopx/cli_commands/registry_admin_lifecycle.py:144 | 留 | P1-022 | 旧版状态迁移入口，同族 |
| LX-A40 | loopx archive-runtime | loopx/cli_commands/registry_admin_lifecycle.py:67 | 留 | P1-022 | 运行时根归档属备份迁移族 |
| LX-A41 | loopx uninstall-project | loopx/cli_commands/registry_admin_lifecycle.py:106 | 未处置 | — | 卸载项目本地状态，规格表无对应条目 |
| LX-A42 | loopx sync-global | loopx/cli_commands/registry_admin_lifecycle.py:132 | 留 | P0-043 | 路径命中 registry_admin_lifecycle.py，全局注册表合并 |
| LX-A43 | loopx retire-global-goal | loopx/cli_commands/registry_admin_lifecycle.py:87 | 留 | P0-043 | 全局 Goal 路由退役属全局注册表范畴 |
| LX-A44 | loopx registry | loopx/cli_runtime.py:401 | 留 | P0-043 | 注册表查询属全局注册表范畴 |
| LX-A45 | loopx registry-boundary | loopx/cli_runtime.py:408 | 留 | P0-076 | 路径命中 cli_runtime.py:408 |
| LX-A46 | loopx register-agent | loopx/cli_commands/registry_admin.py:456 | 留 | P0-026 | 路径命中 registry_admin.py:456 |
| LX-A47 | loopx bind-agent-thread | loopx/cli_commands/registry_admin.py:484 | 留 | P0-026 | 路径同族，thread 绑定 |
| LX-A48 | loopx unbind-agent-thread | loopx/cli_commands/registry_admin.py:540 | 留 | P0-026 | 路径同族，thread 解绑 |
| LX-A49 | loopx resolve-agent-thread | loopx/cli_commands/registry_admin_thread_resolution.py:48 | 留 | P0-026 | 路径命中 registry_admin_thread_resolution.py:48 |
| LX-A50 | loopx resolve-peer-route | loopx/cli_commands/registry_admin_thread_resolution.py:70 | 留 | P0-026 | 路径同族，peer 路由解析 |
| LX-A51 | loopx configure-goal | loopx/cli_commands/registry_admin_configure.py:22 | 留 | P0-011、P0-064 | 目标验收基础与模式配置，属目标管理与配置写入路由 |
| LX-A52 | loopx dsh-launch | loopx/cli_commands/dsh_launch.py:17 | 砍 | 非 codex 的 provider | DeepSeek Harness 启动属非 codex 宿主 |
| LX-A53 | loopx presentation（package/rollback/verify-readback） | loopx/cli_commands/presentation.py:55 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 展示产物打包回滚属展示面 |
| LX-A54 | loopx research-checkpoint | loopx/cli_commands/research_checkpoint.py:12 | 待定 | D-07 | 研究 checkpoint 属研究与探索范畴 |
| LX-B01 | loopx todo list | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-003 | 路径命中 todo_argument_validation.py |
| LX-B02 | loopx todo receipt / result-read | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-003 | 操作回执同属 todo 读取面 |
| LX-B03 | loopx todo plan | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-030 | 计划预览批准后落库属审批门 |
| LX-B04 | loopx todo plan-batch | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-030 | 批量计划同属审批门 |
| LX-B05 | loopx todo project-markdown | loopx/cli_commands/todo_argument_validation.py:165 | 未处置 | — | 回写项目 Markdown 视图，规格表无对应条目 |
| LX-B06 | loopx todo claim | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-004 | 路径命中 todo_argument_validation.py |
| LX-B07 | loopx todo add | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-004 | 同族，新建任务 |
| LX-B08 | loopx todo complete | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-005 | 同族，提交成果并结算 |
| LX-B09 | loopx todo supersede | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-005 | 任务取代属 Todo 终态与后继派生 |
| LX-B10 | loopx todo archive-completed | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-005 | 归档已完成 Todo 属任务生命周期收尾 |
| LX-B11 | loopx todo update | loopx/cli_commands/todo_argument_validation.py:165 | 留 | P0-004 | 同族，更新进度 |
| LX-B12 | loopx quota status | loopx/cli_commands/quota_registration.py:38 | 留 | P0-008 | 路径命中 quota_registration.py |
| LX-B13 | loopx quota plan | loopx/cli_commands/quota_registration.py:38 | 留 | P0-008 | 同族，配额计划 |
| LX-B14 | loopx quota should-run | loopx/cli_commands/quota_registration.py:38 | 留 | P0-008 | 同族，是否该跑的判定 |
| LX-B15 | loopx quota receipt | loopx/cli_commands/quota_registration.py:38 | 留 | P0-008 | 同族，配额回执 |
| LX-B16 | loopx quota context-read | loopx/cli_commands/quota_registration.py:38 | 留 | P1-018 | 上下文读取属配额上下文裁剪 |
| LX-B17 | loopx quota context-project | loopx/cli_commands/quota_registration.py:38 | 留 | P1-018 | 上下文投影同属配额上下文面 |
| LX-B18 | loopx quota context-hook / context-config | loopx/cli_commands/quota_registration.py:38 | 留 | P1-018、P1-040 | 上下文钩子与配置属投递上限与零出网 |
| LX-B19 | loopx quota context-prune | loopx/cli_commands/quota_registration.py:38 | 留 | P1-018 | 上下文裁剪属上限取回 |
| LX-B20 | loopx quota replan-view | loopx/cli_commands/quota_registration.py:38 | 留 | P0-041 | 读取决策上下文用于打开 replan 写入格式 |
| LX-B21 | loopx quota monitor-poll | loopx/cli_commands/quota_registration.py:38 | 留 | P1-021 | 路径同族，监控轮询 |
| LX-B22 | loopx quota scheduler-ack / scheduler-ack-current / scheduler-fail-current | loopx/cli_commands/quota_registration.py:38 | 留 | P1-021 | 调度确认与失败回执属心跳回执面 |
| LX-B23 | loopx quota spend-slot / void-slot | loopx/cli_commands/quota_registration.py:38 | 留 | P1-017 | 槽位扣费与作废属配额记账冲正 |
| LX-B24 | loopx turn plan | loopx/cli_commands/turn_registration.py:108 | 留 | P0-028 | 路径命中 turn_registration.py:108 |
| LX-B25 | loopx turn managed-step | loopx/cli_commands/turn_registration.py:127 | 留 | P0-028 | 同族，受控单步执行 |
| LX-B26 | loopx turn run-once | loopx/cli_commands/turn_registration.py:176 | 留 | P0-028 | 同族，跑一轮 |
| LX-B27 | loopx turn inspect-journal | loopx/cli_commands/turn_registration.py:55 | 留 | P0-029 | 路径命中 turn_registration.py:55 |
| LX-B28 | loopx turn submit-controller-input | loopx/cli_commands/turn_registration.py:96 | 留 | P0-029 | 同族，向控制器提交输入 |
| LX-B29 | loopx task-lease | loopx/cli_commands/task_lease.py:111 | 留 | P0-007 | 路径命中 task_lease.py |
| LX-B30 | loopx handoff | loopx/cli_commands/todo_continuation.py:97 | 留 | P0-006 | 路径命中 todo_continuation.py |
| LX-B31 | loopx handoff-mode | loopx/cli_commands/handoff_mode.py:70 | 留 | P0-006 | 路径同族，交接模式 |
| LX-B32 | loopx goal-lifecycle | loopx/cli_commands/goal_lifecycle.py:21 | 留 | P0-011 | 路径命中 goal_lifecycle.py |
| LX-B33 | loopx goal-actions | loopx/cli_commands/goal_actions.py:20 | 留 | P0-011 | 路径同族，目标动作 |
| LX-B34 | loopx goal-acceptance | loopx/cli_commands/goal_acceptance.py:25 | 留 | P0-011 | 路径命中 goal_acceptance.py |
| LX-B35 | loopx goal-direction | loopx/cli_commands/goal_direction.py:12 | 留 | P1-014 | 路径命中 goal_direction.py |
| LX-B36 | loopx goal-amendment-proposal / amendment-proposal | loopx/cli_commands/goal_amendment_proposal.py:234 | 留 | P1-014 | 路径命中 goal_amendment_proposal.py |
| LX-B37 | loopx shared-goal-alignment / goal-alignment | loopx/cli_commands/shared_goal_alignment.py:205 | 留 | P1-014 | 路径命中 shared_goal_alignment.py |
| LX-B38 | loopx authority-shadow | loopx/cli_commands/authority_shadow.py:96 | 留 | P0-038 | 权威影子即由权威重放得出的只读投影 |
| LX-B39 | loopx authority-archive（inspect/upgrade/restore-receipt/plan-migration/migrate/export/verify/restore/audit） | loopx/cli_commands/authority_archive.py:19 | 留 | P1-022 | 权威归档迁移导出恢复属备份迁移族 |
| LX-B40 | loopx coordination-shadow（inspect/inspect-source/qualify/read-candidate/promote/bootstrap/rollback/recover-promotion/prepare-import/apply-import/recover-import） | loopx/cli_commands/coordination_shadow.py:26 | 留 | P0-038 | 协调影子即只读投影与推广回执 |
| LX-B41 | loopx automation-cadence | loopx/cli_commands/automation_cadence.py:37 | 留 | P1-021 | 心跳轮询间隔属监控轮询与心跳回执 |
| LX-B42 | loopx project register | loopx/cli_commands/project.py:24 | 留 | P0-106 | 路径命中 project.py:24 |
| LX-B43 | loopx project bind-session / unbind-session | loopx/cli_commands/project.py:24 | 留 | P0-026 | 会话绑定解绑属注册与绑定面 |
| LX-B44 | loopx project recreate-goal | loopx/cli_commands/project.py:24 | 留 | P0-106 | 重建项目前台 Goal 属项目状态初始化 |
| LX-B45 | loopx project resolve | loopx/cli_commands/project.py:24 | 留 | P0-106 | 路径同族，项目解析 |
| LX-B46 | loopx checkpoint-context | loopx/cli_commands/project_lifecycle.py:22 | 留 | P1-014 | Goal 上下文 checkpoint 供重规划读取 |
| LX-B47 | loopx refresh-state | loopx/cli_commands/project_lifecycle_refresh_state.py:76 | 留 | P0-038 | 刷新投影不重写权威，属只读投影 |
| LX-B48 | loopx read-only-map | loopx/cli_commands/project_lifecycle.py:36 | 留 | P0-038 | 只读结构图属投影面 |
| LX-B49 | loopx reward | loopx/cli_commands/project_lifecycle.py:79 | 留 | P1-024 | 奖励记录属奖励候选评审族 |
| LX-B50 | loopx operator-gate | loopx/cli_commands/project_lifecycle.py:146 | 留 | P0-030 | 人工确认点属审批门 |
| LX-B51 | loopx history | loopx/cli_commands/history.py:33 | 留 | P0-040 | 路径命中 history.py:33 |
| LX-B52 | loopx history trajectory-hygiene | loopx/cli_commands/history.py:33 | 留 | P0-040 | 轨迹卫生属运行历史密度面 |
| LX-B53 | loopx native-child | loopx/capabilities/multi_subagent/cli.py:17 | 留 | P0-001 | 多子智能体即派工到别的智能体 |
| LX-B54 | loopx turn 的 turn-envelope 契约 | loopx/control_plane/quota/turn_envelope.ts | 留 | P1-015 | 路径命中 control_plane/quota/turn_envelope.ts |
| LX-B55 | task-lease 生命周期（acquire/proof/state） | loopx/control_plane/coordination/task_lease_acquire.ts | 留 | P0-007 | 路径命中 task_lease_acquire.ts |
| LX-B56 | Todo 终态生命周期与后继派生 | loopx/control_plane/coordination/todo_terminal_lifecycle.ts、todo_successor_derivation.ts | 留 | P0-005 | 路径命中 todo_terminal_lifecycle.ts |
| LX-B57 | 语义 replan 守卫合并 | loopx/control_plane/quota/semantic_replan_guard.ts | 留 | P1-014 | replan 前守卫合并属目标方向修订 |
| LX-B58 | 阶段-换页（stage-then-swap）上下文切换 | loopx/control_plane/quota/stage_then_swap.ts | 留 | P1-018 | 上下文分段切换属上下文裁剪与上限 |
| LX-B59 | 阻塞等待与重试策略 | loopx/control_plane/quota/blocked_wait.ts、blocked_retry.ts | 留 | P1-015 | 路径命中 blocked_wait.ts，阻塞时安全回退 |
| LX-B60 | 槽位记账与结算 | loopx/control_plane/quota/slot_accounting.ts、spend_commit.ts、settlement.py | 留 | P0-046、P1-017 | 路径命中 slot_accounting.ts |
| LX-B61 | 自适应子 Agent 容量 | loopx/control_plane/quota/adaptive_children.ts | 留 | P0-008 | 按宿主能力定子 Agent 上限，属配额判定 |
| LX-B62 | 未结算宿主 Turn 恢复 | loopx/control_plane/quota/unsettled_host_turn.ts | 待定 | D-06 | 路径命中 unsettled_host_turn.ts |
| LX-B63 | 执行准备与损失收口 | loopx/control_plane/quota/execution_preparation.ts | 未处置 | — | 执行准备与损失收口，规格表无对应条目 |
| LX-C01 | loopx delegation | loopx/cli_commands/delegation.py:17 | 留 | P0-001 | 路径命中 delegation.py |
| LX-C02 | loopx goal-channel setup | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | goal-channel 属飞书通道 |
| LX-C03 | loopx goal-channel attach | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C04 | loopx goal-channel target add / target list | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C05 | loopx goal-channel configure | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C06 | loopx goal-channel doctor | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C07 | loopx goal-channel sync | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C08 | loopx goal-channel notify-gate | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C09 | loopx goal-channel prepare-operation | loopx/cli_commands/goal_channel_operation.py:106 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C10 | loopx goal-channel deliver-operation | loopx/cli_commands/goal_channel_operation.py:106 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C11 | loopx goal-channel inspect-operation / consume-operation / report-operation | loopx/cli_commands/goal_channel_operation.py:106 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C12 | loopx goal-channel runtime setup/doctor/trigger/status/disable | loopx/cli_commands/goal_channel_runtime.py:21 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C13 | loopx goal-channel upgrade | loopx/cli_commands/goal_channel.py:61 | 砍 | LoopX 飞书/Lark 接入 | 同上 |
| LX-C14 | loopx manager-inbox | loopx/cli_commands/manager_inbox.py:215 | 留 | P1-001 | 路径命中 manager_inbox.py |
| LX-C15 | loopx lark-inbox drain | loopx/cli_commands/lark_inbox.py:123 | 砍 | LoopX 飞书/Lark 接入 | lark 收件箱 |
| LX-C16 | loopx lark-inbox ingest / history-catch-up | loopx/cli_commands/lark_inbox.py:123 | 砍 | LoopX 飞书/Lark 接入 | lark 收件箱 |
| LX-C17 | loopx lark-inbox collector-plan/install/route-reconcile/status/run | loopx/cli_commands/lark_inbox.py:123 | 砍 | LoopX 飞书/Lark 接入 | lark 收件箱 |
| LX-C18 | loopx lark-inbox material-read / material-verify | loopx/cli_commands/lark_inbox.py:123 | 砍 | LoopX 飞书/Lark 接入 | lark 收件箱 |
| LX-C19 | loopx lark-inbox ack / reply / send | loopx/cli_commands/lark_inbox.py:123 | 砍 | LoopX 飞书/Lark 接入 | lark 收件箱 |
| LX-C20 | loopx lark-inbox material-review / processing / reaction-complete | loopx/cli_commands/lark_inbox.py:123 | 砍 | LoopX 飞书/Lark 接入 | lark 收件箱 |
| LX-C21 | loopx lark-kanban schema / config / use | loopx/cli_commands/lark_kanban.py:60 | 砍 | LoopX 飞书/Lark 接入 | lark 看板 |
| LX-C22 | loopx lark-kanban setup / doctor | loopx/cli_commands/lark_kanban.py:60 | 砍 | LoopX 飞书/Lark 接入 | lark 看板 |
| LX-C23 | loopx lark-kanban plan-create / create-board | loopx/cli_commands/lark_kanban.py:60 | 砍 | LoopX 飞书/Lark 接入 | lark 看板 |
| LX-C24 | loopx lark-kanban seed-task / seed-cases | loopx/cli_commands/lark_kanban.py:60 | 砍 | LoopX 飞书/Lark 接入 | lark 看板 |
| LX-C25 | loopx lark-kanban sync-loopx-todos / sync-projection | loopx/cli_commands/lark_kanban.py:60 | 砍 | LoopX 飞书/Lark 接入 | lark 看板 |
| LX-C26 | loopx lark-kanban heartbeat | loopx/cli_commands/lark_kanban.py:60 | 砍 | LoopX 飞书/Lark 接入 | lark 看板 |
| LX-C27 | loopx lark-bridge | loopx/cli_commands/lark_bridge.py:11 | 砍 | LoopX 飞书/Lark 接入 | lark 桥接 |
| LX-C28 | loopx agent-directory | loopx/cli_commands/agent_directory.py:18 | 留 | P0-009 | 路径命中 agent_directory.py |
| LX-C29 | loopx agent-context | loopx/cli_commands/agent_context.py:16 | 留 | P0-009 | 读取 Agent 运行上下文属同伴目录面 |
| LX-C30 | loopx agent-capabilities | loopx/cli_commands/agent_capabilities.py:7 | 留 | P0-009 | 路径命中 agent_capabilities.py |
| LX-C31 | loopx remote-authority inspect | loopx/cli_commands/remote_authority.py:10 | 砍 | 集群与远程 | 远端权威探针属远程执行 |
| LX-C32 | 远端权威网关与 HTTP 契约 | loopx/control_plane/coordination/remote_authority_gateway.ts | 砍 | 集群与远程 | 远端权威网关与 HTTP 契约属远程执行 |
| LX-C33 | 协调投影与文件权威账本 | loopx/control_plane/coordination/coordination_projection.ts | 留 | P0-038、P1-019 | 路径命中 coordination_projection.ts |
| LX-C34 | 权威存储（文件 + SQLite + NOKV） | loopx/control_plane/coordination/sqlite_authority_store.ts | 留 | P1-019、P0-033 | 路径命中 sqlite_authority_store.ts |
| LX-C35 | 协作请求与回复（mailbox） | loopx/control_plane/collaboration/ | 留 | P1-026、P0-059 | 协作请求与回复属同伴协作闭环 |
| LX-C36 | 协作请求修订与控制 | loopx/control_plane/collaboration/request_amendment.ts | 留 | P1-029 | 路径命中 request_amendment.ts |
| LX-C37 | 原始会话内协作 | loopx/control_plane/collaboration/peers.ts | 留 | P1-027 | 原始会话内协作属外部会话发现 |
| LX-C38 | 代理编排（peer_orchestration） | loopx/control_plane/quota/peer_orchestration.ts | 留 | P0-001 | 编排 peer 执行顺序与并发属派工编排 |
| LX-C39 | 共享 Goal 权威提供方与影子 | loopx/control_plane/coordination/local_authority_provider.ts | 留 | P0-038 | 路径命中 local_authority_provider.ts |
| LX-C40 | 评审推广计划与回执 | loopx/control_plane/coordination/promotion_review.ts | 留 | P0-038 | 评审推广计划与回执属只读投影与推广 |
| LX-C41 | 任务租约所有权转移 | loopx/control_plane/coordination/lease_claim_transfer.ts | 留 | P0-007 | 任务租约所有权转移属执行所有权租约 |
| LX-C42 | 冷源备份与导入 | loopx/control_plane/coordination/cold_source_backup.ts | 砍 | 集群与远程 | 冷源备份与导入属远程导入 |
| LX-C43 | 管理上下文（Manager Context） | loopx/capabilities/manager_context/roundtrip.py | 留 | P1-001 | 路径命中 capabilities/manager_context/roundtrip.py |
| LX-C44 | 私有会话与私聊投影 | loopx/extensions/lark/private_conversations.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展私有会话投影 |
| LX-C45 | 团队计划与确认 | loopx/extensions/lark/team_plan_confirmation.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展团队计划与确认 |
| LX-C46 | 路由收件箱与管理者路由 | loopx/extensions/lark/manager_routing.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展管理者路由 |
| LX-C47 | Goal 话题（群组话题）运行时 | loopx/extensions/lark/goal_topic_runtime.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展话题运行时 |
| LX-C48 | 事件收集器运行时 | loopx/extensions/lark/event_collector_runtime.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展事件收集器 |
| LX-C49 | 群历史与游标 | loopx/extensions/lark/group_history.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展群历史与游标 |
| LX-C50 | 卡片回调与出站 | loopx/extensions/lark/card_callback.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展卡片回调 |
| LX-C51 | 消息投递合同与门禁契约 | loopx/extensions/lark/goal_channel_delivery_contract.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展投递合同 |
| LX-C52 | 身份形态与会话身份 | loopx/extensions/lark/conversation_identity.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展会话身份 |
| LX-C53 | 收件箱回复与反应 | loopx/extensions/lark/inbox_reply.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展收件箱回复 |
| LX-C54 | 文档评论提供方 | loopx/extensions/lark/document_comment_provider.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展文档评论 |
| LX-C55 | 评审通知发送器 | loopx/extensions/lark/reviewer_notification.py | 砍 | LoopX 飞书/Lark 接入 | lark 扩展评审通知 |
| LX-C56 | 治理化能力执行 | loopx/extensions/governed_capability_execution.py | 留 | P1-048 | 路径命中 governed_capability_execution.py，受治理执行属准入与就绪 |
| LX-C57 | 外部连接器（provider/运行时/权限） | loopx/extensions/external_connector_runtime.py | 未处置 | — | 外部连接器 provider 与运行时，规格表无对应条目 |
| LX-C58 | 能力准入（admission） | loopx/extensions/capability_admission.py | 留 | P1-048 | 路径命中 capability_admission.py |
| LX-D01 | loopx capability list | loopx/cli_commands/capability.py:107、loopx/capabilities/catalog.py:57 | 留 | P0-081 | 路径命中 cli_commands/capability.py:107 |
| LX-D02 | loopx capability show | loopx/cli_commands/capability.py:107 | 留 | P0-081 | 同族，能力详情 |
| LX-D03 | loopx capability inspect | loopx/cli_commands/capability.py:107 | 留 | P0-081 | 同族，能力检查 |
| LX-D04 | loopx capability bind / invoke | loopx/cli_commands/capability.py:107 | 留 | P0-081 | 同族，能力绑定与调用 |
| LX-D05 | loopx anti-entropy verify / inspect | loopx/cli_commands/anti_entropy.py:23 | 留 | P1-054 | 路径命中 cli_commands/anti_entropy.py |
| LX-D06 | loopx reliability-diagnostics ingest / receipt / status | loopx/cli_commands/reliability_diagnostics.py:55 | 留 | P1-052 | 路径命中 reliability_diagnostics.py |
| LX-D07 | loopx change-quality prepare / record / verify | loopx/capabilities/change_quality/cli.py:40 | 留 | P0-086 | 路径命中 capabilities/change_quality/cli.py |
| LX-D08 | loopx integration-branch configure / status / sync | loopx/capabilities/integration_branch/cli.py:37 | 留 | P0-088 | 路径命中 capabilities/integration_branch/cli.py |
| LX-D09 | loopx change-window install / status / verify / uninstall | loopx/capabilities/repository_change_window/cli.py:56 | 留 | P1-039 | 路径命中 capabilities/repository_change_window/cli.py |
| LX-D10 | loopx change-window record / reconcile / list / resolve | loopx/capabilities/repository_change_window/cli.py:56 | 留 | P1-039 | 同族，变更窗口记录与核对 |
| LX-D11 | loopx change-window hook / hook-runtime | loopx/capabilities/repository_change_window/cli.py:56 | 留 | P1-039 | 同族，变更窗口钩子 |
| LX-D12 | loopx content-ops media / image / generation / reference / preview | loopx/capabilities/content_ops/cli.py:138 | 待定 | D-08 | 路径命中 capabilities/content_ops/cli.py |
| LX-D13 | loopx content-ops exploration-plan / issue-fix-intake / issue-fix-metadata-preview | loopx/capabilities/content_ops/cli.py:138 | 待定 | D-08 | 同族，内容生产子命令 |
| LX-D14 | loopx content-ops observe-public-handle / project-private-connector-gate | loopx/capabilities/content_ops/cli.py:138 | 待定 | D-08 | 同族，内容生产子命令 |
| LX-D15 | loopx content-ops aggregate-packets / project-chatview-report | loopx/capabilities/content_ops/cli.py:138 | 待定 | D-08 | 同族，内容生产子命令 |
| LX-D16 | loopx content-ops walkthrough-artifact / item-create / item-transition / queue-status | loopx/capabilities/content_ops/cli.py:138 | 待定 | D-08 | 同族，内容生产子命令 |
| LX-D17 | loopx content-ops template-list / template-show / layout-plan / layout-check | loopx/capabilities/content_ops/cli.py:138 | 待定 | D-08 | 同族，版式与模板检查 |
| LX-D18 | loopx decision-context capture / capture-diagnose / capture-recovery / capture-status | loopx/capabilities/decision_context/cli.py:79 | 留 | P0-041 | 路径命中 capabilities/decision_context/cli.py |
| LX-D19 | loopx decision-context prepare-captured / prepare-evidence / prepare-review | loopx/capabilities/decision_context/cli.py:79 | 留 | P0-041 | 同族，准备证据与评审 |
| LX-D20 | loopx decision-context settle-review | loopx/capabilities/decision_context/cli.py:79 | 留 | P0-041 | 同族，结算评审 |
| LX-D21 | loopx decision-context hook / architecture / inspect-profile / source-manifest | loopx/capabilities/decision_context/cli.py:79 | 留 | P0-041 | 同族，钩子与画像 |
| LX-D22 | loopx decision-context recall-context | loopx/capabilities/decision_context/cli.py:79 | 留 | P0-041 | 同族，召回上下文 |
| LX-D23 | loopx material-lifecycle architecture / plan-wave-rerank | loopx/capabilities/material_lifecycle/cli.py:152 | 待定 | D-08 | 路径命中 capabilities/material_lifecycle/cli.py |
| LX-D24 | loopx material-lifecycle skill-status / install-skill / uninstall-skill | loopx/capabilities/material_lifecycle/cli.py:152 | 待定 | D-08 | 同族，素材技能安装 |
| LX-D25 | loopx issue-fix workflow-plan / feasibility | loopx/capabilities/issue_fix/cli.py:314 | 留 | P0-085 | 路径命中 capabilities/issue_fix/cli.py |
| LX-D26 | loopx issue-fix pr-lifecycle / pr-gate-reconcile | loopx/capabilities/issue_fix/cli.py:314 | 留 | P0-085 | 同族，PR 生命周期 |
| LX-D27 | loopx issue-fix pr-review-reconcile / pr-review-reconcile-acked / pr-review-ack | loopx/capabilities/issue_fix/cli.py:314 | 留 | P0-085 | 同族，PR 评审核对 |
| LX-D28 | loopx issue-fix reviewer-plan / reviewer-request / reviewer-notification-drain / reviewer-feedback-inbox | loopx/capabilities/issue_fix/cli.py:314 | 留 | P0-085 | 同族，评审者计划与反馈 |
| LX-D29 | loopx issue-fix repository-memory-sync / repository-snapshot / caller-repo-branch | loopx/capabilities/issue_fix/cli.py:314 | 留 | P0-085 | 同族，仓库快照与分支 |
| LX-D30 | loopx issue-fix outcome / metrics / metrics-supplement | loopx/capabilities/issue_fix/cli.py:314 | 留 | P0-085 | 同族，结果与度量 |
| LX-D31 | loopx issue-fix acceptance-fixture / repo-branch-fixture / promote-discovered-issue | loopx/capabilities/issue_fix/cli.py:314 | 留 | P0-085 | 同族，验收 fixture |
| LX-D32 | loopx reward-memory architecture / corpus-registry / health-check | loopx/capabilities/reward_memory/cli.py:89 | 留 | P1-024 | 路径命中 capabilities/reward_memory/cli.py |
| LX-D33 | loopx reward-memory candidate-review / ingest-event | loopx/capabilities/reward_memory/cli.py:89 | 留 | P1-024 | 同族，候选评审与事件摄取 |
| LX-D34 | loopx reward-memory evaluate / experiment-status / dogfood-evaluate | loopx/capabilities/reward_memory/cli.py:89 | 留 | P1-024 | 同族，评估与实验状态 |
| LX-D35 | loopx reward-memory utility-project / utility-reduce | loopx/capabilities/reward_memory/cli.py:89 | 留 | P1-024 | 同族，效用投影 |
| LX-D36 | loopx reward-memory operator-control / route-check | loopx/capabilities/reward_memory/cli.py:89 | 留 | P1-024 | 同族，操作者控制 |
| LX-D37 | loopx agent-turn-recall | loopx/capabilities/agent_turn_recall/cli.py:74 | 砍 | LoopX 记忆实现 | 路径命中 agent_turn_recall/cli.py，砍台账已列 D37 |
| LX-D38 | loopx review-batch compose / bind-decisions | loopx/cli_commands/review_batch.py:34 | 留 | P0-086 | 有界评审包与精确决策绑定属有界评审 |
| LX-D39 | loopx periodic-report compose-run / evaluate-trigger / evaluate-runtime-trigger | loopx/capabilities/periodic_report/cli.py:122 | 待定 | D-08 | 周期报告生成属内容生产 |
| LX-D40 | loopx periodic-report request / request-review / consume-pending | loopx/capabilities/periodic_report/cli.py:122 | 待定 | D-08 | 同族，报告请求与评审 |
| LX-D41 | loopx periodic-report configure-machine-defaults / inspect-machine-defaults / rollback-machine-defaults | loopx/capabilities/periodic_report/cli.py:122 | 待定 | D-08 | 同族，机器默认配置 |
| LX-D42 | loopx periodic-report plan-goal-delivery / deliver-goal-channel / publish-miaoda / archive-openviking | loopx/capabilities/periodic_report/cli.py:122 | 砍 | LoopX 飞书/Lark 接入 | 报告投递 goal-channel 依赖飞书通道 |
| LX-D43 | loopx periodic-report inspect-profile | loopx/capabilities/periodic_report/cli.py:122 | 待定 | D-08 | 同族，报告画像 |
| LX-D44 | loopx machine-config describe / preview / apply / inspect / remove / rollback | loopx/capabilities/machine_configuration/cli.py:95 | 留 | P0-044 | 机器配置读写属机器配置文件与锁 |
| LX-D45 | loopx machine-config credential status/set/clear | loopx/capabilities/machine_configuration/cli.py:95 | 未处置 | — | 机器级凭据槽位管理，规格表无对应条目 |
| LX-D46 | loopx semantic-preference agent / recall / doctor | loopx/capabilities/semantic_preference/cli.py:61 | 砍 | LoopX 记忆实现 | 路径命中 semantic_preference/cli.py，砍台账已列 D46 |
| LX-D47 | loopx semantic-preference openviking-provider / receipt / maintenance-receipt | loopx/capabilities/semantic_preference/cli.py:61 | 砍 | LoopX 记忆实现 | 同上，砍台账已列 D47 |
| LX-D48 | loopx value-connectors source-map / plan / install-check | loopx/capabilities/value_connectors/cli.py:58 | 未处置 | — | 价值连接器兼容层，规格表无对应条目 |
| LX-D49 | loopx value-connectors github-public-probe / github-reply-monitor | loopx/capabilities/value_connectors/cli.py:58 | 未处置 | — | GitHub 公开探测与回复监控，规格表无对应条目 |
| LX-D50 | loopx connector list / rank / register / use | loopx/capabilities/connector_registry/cli.py:56 | 未处置 | — | 公开连接器注册表，规格表无对应条目 |
| LX-D51 | loopx external-evidence discover / plan / execute | loopx/capabilities/external_research/cli.py:133 | 未处置 | — | 外部证据发现与执行，规格表无对应条目 |
| LX-D52 | loopx external-evidence readback / receipt / admit / retire | loopx/capabilities/external_research/cli.py:133 | 未处置 | — | 外部证据回读与准入，规格表无对应条目 |
| LX-D53 | loopx performance-diagnosis plan / inspect | loopx/capabilities/performance_diagnosis/cli.py:24 | 留 | P1-052 | 路径命中 capabilities/performance_diagnosis/cli.py |
| LX-D54 | loopx ml-experiment preview / volc-task-packet / volc-result-ledger | loopx/cli_commands/ml_experiment.py:29 | 未处置 | — | ML 实验与火山任务包，规格表无对应条目 |
| LX-D55 | loopx benchmark four-arm-contract / classify-artifacts / candidate-source-boundary | loopx/cli_commands/benchmark_boundary.py:246 | 留 | P1-053 | 路径命中 benchmark_boundary.py |
| LX-D56 | loopx benchmark source-revision-fence / cost-attribution | loopx/cli_commands/benchmark_boundary.py:246 | 留 | P1-053 | 同族，源版本栅栏与成本归因 |
| LX-D57 | loopx benchmark runtime-observation / runtime-continuity | loopx/cli_commands/benchmark_boundary.py:246 | 留 | P1-053 | 同族，运行时观测 |
| LX-D58 | loopx benchmark integrity-qualification / treatment-continuation-receipt / traex-evidence / verify-verifier-reward / continuation-decision | loopx/cli_commands/benchmark_continuation.py:65 | 留 | P1-053 | 路径命中 benchmark_continuation.py |
| LX-D59 | loopx benchmark concurrency-status/configure/admit/release/terminal-reconcile/tune | loopx/cli_commands/benchmark_concurrency.py:80 | 留 | P1-053 | 路径命中 benchmark_concurrency.py |
| LX-D60 | loopx benchmark resource-headroom-probe | loopx/cli_commands/benchmark_concurrency.py:80 | 留 | P1-053 | 同族，资源余量探测 |
| LX-D61 | loopx benchmark token-capacity-status/configure/observe/reject/admit/release | loopx/cli_commands/benchmark_token_capacity.py:59 | 留 | P1-053 | 路径命中 benchmark_token_capacity.py |
| LX-D62 | loopx benchmark rebalance-plan | loopx/cli_commands/benchmark_rebalance.py:20 | 留 | P1-053 | 路径命中 benchmark_rebalance.py |
| LX-D63 | loopx benchmark experiment-board-show/upsert/reconcile | loopx/cli_commands/benchmark_experiment_board.py:68 | 留 | P1-053 | 路径命中 benchmark_experiment_board.py |
| LX-D64 | loopx benchmark study-validate / study-dashboard / behavior-report | loopx/cli_commands/benchmark_study.py:69 | 留 | P1-053 | 路径命中 benchmark_study.py |
| LX-D65 | loopx benchmark upload-envelope / upload-local / upload-readback | loopx/cli_commands/benchmark_study.py:69 | 留 | P1-053 | 同族，上传与回读 |
| LX-D66 | loopx benchmark golden-cases-validate/curate/select | loopx/cli_commands/benchmark_golden_cases.py:131 | 留 | P1-053 | 路径命中 benchmark_golden_cases.py |
| LX-D67 | loopx benchmark trajectory-assess / trajectory-pack-register / trajectory-packs / trajectory-assessment-status / trajectory-assessment-cancel | loopx/cli_commands/benchmark_trajectory.py:14 | 留 | P1-053 | 路径命中 benchmark_trajectory.py |
| LX-D68 | loopx canary profiles / smoke-profiles / smoke-health / release-qualification | loopx/cli_commands/canary.py:417 | 留 | P0-084、P1-057 | 路径命中 canary.py:417 与 qualification_profiles.py |
| LX-D69 | loopx canary plan / run / smoke-suite | loopx/cli_commands/canary.py:417 | 留 | P0-084 | 同族，冒烟套件执行 |
| LX-D70 | loopx canary coverage-audit / quality-audit / premerge | loopx/cli_commands/canary.py:417 | 留 | P0-084 | 同族，合并前门禁与覆盖审计 |
| LX-D71 | loopx pr-review | loopx/cli_commands/pr_review.py:126 | 留 | P0-087 | 路径命中 cli_commands/pr_review.py |
| LX-D72 | loopx deepresearch（start/status/add-source/add-subquestion/resolve-question/resolve-contradiction/close/report） | loopx/cli_commands/deepresearch.py:85 | 待定 | D-07 | 路径命中 cli_commands/deepresearch.py |
| LX-D73 | loopx dreaming dry-run / decide | loopx/cli_commands/dreaming.py:24 | 未处置 | — | 后台自我反思预演与裁决，规格表无对应条目 |
| LX-D74 | loopx explore（turn-context/schema/node/edge/finding/summary/observe/observe-external） | loopx/cli_commands/explore.py:50 | 待定 | D-07 | 路径命中 cli_commands/explore.py |
| LX-D75 | loopx explore import-citations / source-history-reconcile / graph | loopx/cli_commands/explore.py:50 | 待定 | D-07 | 同族，引用导入与图谱 |
| LX-D76 | loopx explore presentation / feishu-setup / feishu-visual-configure / feishu-sync / feishu-card | loopx/cli_commands/explore_feishu_commands.py:28 | 砍 | LoopX 飞书/Lark 接入 | 路径命中 explore_feishu_commands.py |
| LX-D77 | loopx explore todo-branch-plan / worker-branch-plan / yardstick-fidelity | loopx/cli_commands/explore_planning_commands.py:50 | 待定 | D-07 | 路径命中 explore_planning_commands.py |
| LX-D78 | loopx explore evolutionary-plan / plateau-gate / budgeted-plan / counterfactual-eval | loopx/cli_commands/explore_planning_commands.py:50 | 待定 | D-07 | 同族，进化规划 |
| LX-D79 | loopx explore methodology-operators / checkpoint-ratchet | loopx/cli_commands/explore_planning_commands.py:50 | 待定 | D-07 | 同族，方法学算子 |
| LX-E01 | MCP 服务器 loopx-collaboration | loopx/collaboration_mcp.py:196 | 留 | P0-059 | 路径命中 collaboration_mcp.py:196 |
| LX-E02 | 工具 read_context | loopx/collaboration_mcp.py:224 | 留 | P0-059 | 同族，读上下文 |
| LX-E03 | 工具 read_peer_returns | loopx/collaboration_mcp.py:244 | 留 | P0-059 | 同族，读同伴回执 |
| LX-E04 | 工具 assess_request | loopx/collaboration_mcp.py:255 | 留 | P1-026 | 路径命中 collaboration_mcp.py:255 |
| LX-E05 | 工具 link_work | loopx/collaboration_mcp.py:271 | 留 | P1-026 | 同族，关联工作 |
| LX-E06 | 工具 request_peer | loopx/collaboration_mcp.py:295 | 留 | P1-026 | 同族，请求同伴 |
| LX-E07 | 工具 return_result | loopx/collaboration_mcp.py:317 | 留 | P1-026 | 同族，返回结果 |
| LX-E08 | 工具 control_peer_request | loopx/collaboration_mcp.py:340 | 留 | P1-029 | 路径命中 collaboration_mcp.py:340 |
| LX-E09 | 工具 original_conversation_collaboration | loopx/collaboration_mcp.py:358 | 留 | P1-027 | 路径命中 collaboration_mcp.py:358 |
| LX-E10 | 工具 consume_peer_result | loopx/collaboration_mcp.py:378 | 留 | P1-026 | 同族，幂等消费结果 |
| LX-E11 | 工具 list_execution_bindings | loopx/collaboration_mcp.py:1662 | 留 | P0-060 | 路径命中 collaboration_mcp.py:1662 |
| LX-E12 | 工具 inspect_execution_binding | loopx/collaboration_mcp.py:1667 | 留 | P0-060 | 同族，查看执行绑定 |
| LX-E13 | 工具 list_delegations | loopx/collaboration_mcp.py:1676 | 留 | P0-060 | 路径命中 collaboration_mcp.py:1676 |
| LX-E14 | 工具 start_delegation | loopx/collaboration_mcp.py:1697 | 留 | P0-060 | 同族，启动委派 |
| LX-E15 | 工具 adopt_delegation_result | loopx/collaboration_mcp.py:1702 | 留 | P0-061 | 同族，采纳委派结果 |
| LX-E16 | 工具 read_delegation / wait_delegation | loopx/collaboration_mcp.py:1712 | 留 | P0-061 | 路径命中 collaboration_mcp.py:1712 |
| LX-E17 | 工具 resume_delegation | loopx/collaboration_mcp.py:1722 | 留 | P0-061 | 同族，恢复委派 |
| LX-E18 | 工具 revalidate_delegation | loopx/collaboration_mcp.py:1727 | 留 | P0-061、P1-028 | 同族，重新校验委派 |
| LX-E19 | 工具 stop_delegation | loopx/collaboration_mcp.py:1732 | 留 | P0-061 | 同族，停止委派 |
| LX-E20 | MCP 共享 goal-mode 控制平面 | loopx/goal_mode_mcp.py:354 | 留 | P0-062 | 路径命中 goal_mode_mcp.py:354 |
| LX-E21 | 工具 should_run | loopx/goal_mode_mcp.py:386 | 留 | P0-062 | 同族，是否该执行 |
| LX-E22 | 工具 list_todos | loopx/goal_mode_mcp.py:397 | 留 | P0-062 | 同族，列出待办 |
| LX-E23 | 工具 claim_task | loopx/goal_mode_mcp.py:402 | 留 | P0-063 | 同族，认领任务 |
| LX-E24 | 工具 review_task_vision | loopx/goal_mode_mcp.py:407 | 留 | P0-063 | 同族，补决策 |
| LX-E25 | 工具 complete_task | loopx/goal_mode_mcp.py:426 | 留 | P0-063 | 同族，结算完成 |
| LX-E26 | 工具 host_prompt（Claude 专属） | loopx/goal_mode_mcp.py:382 | 砍 | 非 codex 的 provider | Claude 专属工具 |
| LX-E27 | OAR 控制平面 MCP 工具 loopx_turn_grant_status | loopx/control_plane/oar/control_plane_mcp.ts:295 | 留 | P1-028 | 路径命中 oar/control_plane_mcp.ts:295 |
| LX-E28 | OAR MCP loopx_authority_status | loopx/control_plane/oar/control_plane_mcp.ts:326 | 留 | P1-028 | 同族，读权威状态 |
| LX-E29 | OAR MCP loopx_session_usage | loopx/control_plane/oar/control_plane_mcp.ts:390 | 留 | P1-028 | 同族，读用量 |
| LX-E30 | OAR MCP loopx_authority_claim_todo | loopx/control_plane/oar/control_plane_mcp.ts:413 | 留 | P1-028 | 同族，认领待办 |
| LX-E31 | OAR MCP loopx_authority_acquire_task_lease | loopx/control_plane/oar/control_plane_mcp.ts:480 | 留 | P1-028 | 同族，拿任务租约 |
| LX-E32 | OAR MCP loopx_authority_settle_todo_terminal | loopx/control_plane/oar/control_plane_mcp.ts:550 | 留 | P1-028 | 同族，结算终态 |
| LX-E33 | Ark Turn MCP 客户端 | packages/loopx-ark-turn/src/loopx_ark_turn/mcp_tools.py:52 | 砍 | 非 codex 的 provider | Ark Turn 宿主专属客户端 |
| LX-E34 | KunlunCode MCP 入口 | loopx/kunluncode_goal_mode/cli.py:620 | 砍 | 非 codex 的 provider | KunlunCode 宿主入口 |
| LX-E35 | Claude Code MCP 入口 | loopx/claude_goal_mode/mcp/loopx_mcp.py:1 | 砍 | 非 codex 的 provider | Claude Code 宿主入口 |
| LX-E36 | Kiro CLI MCP 入口 | loopx/hosts/kiro_cli/mcp_server.py:1 | 砍 | 非 codex 的 provider | Kiro CLI 宿主入口 |
| LX-F01 | benchmark-toolkit（38 协议 / 1 smoke，20,561 行） | loopx/capabilities/benchmark_toolkit/catalog_entry.py | 留 | P1-053 | 路径命中 benchmark_toolkit |
| LX-F02 | integration-branch-reconcile（3 协议 / 1 smoke，1,479 行） | loopx/capabilities/integration_branch/catalog_entry.py | 留 | P0-088 | 路径命中 capabilities/integration_branch |
| LX-F03 | repository-change-window（7 协议 / 1 smoke，3,373 行） | loopx/capabilities/repository_change_window/catalog_entry.py | 留 | P1-039 | 路径命中 capabilities/repository_change_window |
| LX-F04 | change-quality-qualification（5 协议 / 1 smoke，3,017 行） | loopx/capabilities/change_quality/catalog_entry.py | 留 | P0-086 | 路径命中 capabilities/change_quality |
| LX-F05 | pull-request-review（13 协议 / 2 smoke，9,215 行） | loopx/capabilities/pr_review_queue/catalog_entry.py | 留 | P0-087 | 路径命中 capabilities/pr_review_queue |
| LX-F06 | issue-fix（24 协议 / 18 smoke，28,180 行） | loopx/capabilities/issue_fix/catalog_entry.py | 留 | P0-085 | 路径命中 capabilities/issue_fix |
| LX-F07 | decision-context（15 协议 / 1 smoke，8,319 行） | loopx/capabilities/decision_context/catalog_entry.py | 留 | P0-041 | 路径命中 capabilities/decision_context |
| LX-F08 | project-skill-delivery（2 协议 / 1 smoke，1,329 行） | loopx/capabilities/project_skill_delivery/catalog_entry.py | 留 | P1-046 | 项目技能交付属技能门面安装 |
| LX-F09 | material-lifecycle（11 协议 / 1 smoke，6,776 行） | loopx/capabilities/material_lifecycle/catalog_entry.py | 待定 | D-08 | 路径命中 capabilities/material_lifecycle |
| LX-F10 | agent-turn-recall（3 协议 / 1 smoke，1,358 行） | loopx/capabilities/agent_turn_recall/catalog_entry.py | 留 | P0-047 | 路径命中 capabilities/agent_turn_recall，只留接口与回执层 |
| LX-F11 | semantic-preference（6 协议 / 2 smoke，1,153 行） | loopx/capabilities/semantic_preference/catalog_entry.py | 留 | P1-023 | 路径命中 capabilities/semantic_preference，只留接口层 |
| LX-F12 | reward-memory（22 协议 / 7 smoke，12,861 行） | loopx/capabilities/reward_memory/catalog_entry.py | 留 | P1-024 | 路径命中 capabilities/reward_memory，只留接口层 |
| LX-F13 | periodic-report（23 协议 / 6 smoke，12,909 行） | loopx/capabilities/periodic_report/catalog_entry.py | 待定 | D-08 | 周期报告的内容生产部分归 D-08，投递端随飞书砍掉 |
| LX-F14 | content-ops（15 协议 / 7 smoke，6,037 行） | loopx/capabilities/content_ops/catalog_entry.py | 待定 | D-08 | 路径命中 capabilities/content_ops |
| LX-F15 | value-connectors（5 协议 / 1 smoke，1,961 行） | loopx/capabilities/value_connectors/catalog_entry.py | 未处置 | — | 价值连接器兼容门面，规格表无对应条目 |
| LX-F16 | explore（2 协议 / 2 smoke，15,126 行） | loopx/capabilities/explore/catalog_entry.py | 待定 | D-07 | 路径命中 capabilities/explore |
| LX-F17 | deep-research（2 协议 / 1 smoke，1,106 行） | loopx/capabilities/deep_research/catalog_entry.py | 待定 | D-07 | 路径命中 capabilities/deep_research |
| LX-F18 | public-safe-outbound（0 协议 / 1 smoke，1,473 行） | loopx/capabilities/public_safe_outbound/catalog_entry.py | 留 | P0-077 | 路径命中 capabilities/public_safe_outbound |
| LX-F19 | connector-registry（0 协议 / 1 smoke，754 行） | loopx/capabilities/connector_registry/catalog_entry.py | 未处置 | — | 公开连接器注册表能力包，规格表无对应条目 |
| LX-F20 | external-evidence-research（1 协议 / 2 smoke，815 行） | loopx/capabilities/external_research/catalog_entry.py | 未处置 | — | 外部证据研究能力包，规格表无对应条目 |
| LX-F21 | performance-diagnosis（2 协议 / 2 smoke，95 行 + TS 实现） | loopx/capabilities/performance_diagnosis/catalog_entry.py | 留 | P1-052 | 路径命中 capabilities/performance_diagnosis |
| LX-F22 | reliability-diagnostics（4 协议 / 2 smoke，2,084 行） | loopx/capabilities/reliability_diagnostics/catalog_entry.py | 留 | P1-052 | 路径命中 capabilities/reliability_diagnostics |
| LX-F23 | progress-review-sentinel（3 协议 / 1 smoke，874 行） | loopx/capabilities/progress_review/catalog_entry.py | 留 | P0-089 | 路径命中 capabilities/progress_review |
| LX-F24 | goal-capability-organization（1 协议 / 1 smoke，59 行 + TS 实现） | loopx/capabilities/goal_capability_organization/catalog_entry.py | 留 | P0-090 | 路径命中 capabilities/goal_capability_organization |
| LX-F25 | anti-entropy-governance（2 协议 / 2 smoke，3,728 行） | loopx/capabilities/anti_entropy/catalog_entry.py | 留 | P1-054 | 路径命中 capabilities/anti_entropy |
| LX-G01 | ark-managed-agent | loopx/host_loop_activation.py:111 | 砍 | 非 codex 的 provider | ark 托管代理 |
| LX-G02 | codex-app | loopx/host_loop_activation.py:124 | 留 | P0-021 | codex-app 属 Codex 宿主激活 |
| LX-G03 | codex-app-ssh | loopx/host_loop_activation.py:130 | 留 | P0-021 | codex-app-ssh 属 Codex 宿主激活 |
| LX-G04 | codex-ide-plugin | loopx/host_loop_activation.py:165 | 留 | P0-021 | codex-ide-plugin 属 Codex 宿主激活 |
| LX-G05 | codex-cli | loopx/host_loop_activation.py:144 | 留 | P0-021 | 路径命中 host_loop_activation.py:144 |
| LX-G06 | trae_app | loopx/host_loop_activation.py:157 | 砍 | 非 codex 的 provider | Trae 应用宿主 |
| LX-G07 | claude-code | loopx/host_loop_activation.py:184 | 砍 | 非 codex 的 provider | Claude Code 宿主 |
| LX-G08 | kunluncode | loopx/host_loop_activation.py:190 | 砍 | 非 codex 的 provider | KunlunCode 宿主 |
| LX-G09 | opencode | loopx/host_loop_activation.py:202 | 砍 | 非 codex 的 provider | OpenCode 宿主 |
| LX-G10 | opencode2 | loopx/host_loop_activation.py:208 | 砍 | 非 codex 的 provider | OpenCode 2 宿主 |
| LX-G11 | traex-cli | loopx/host_loop_activation.py:220 | 砍 | 非 codex 的 provider | Traex CLI 宿主 |
| LX-G12 | pi | loopx/host_loop_activation.py:236 | 砍 | 非 codex 的 provider | Pi 宿主，规格表 D-09 已定砍掉 |
| LX-G13 | gemini-cli | loopx/host_loop_activation.py:249 | 砍 | 非 codex 的 provider | Gemini CLI 宿主 |
| LX-G14 | cursor-agent | loopx/host_loop_activation.py:264 | 砍 | 非 codex 的 provider | Cursor Agent 宿主 |
| LX-G15 | zcode | loopx/host_loop_activation.py:277 | 砍 | 非 codex 的 provider | ZCode 宿主 |
| LX-G16 | agy | loopx/host_loop_activation.py:288 | 砍 | 非 codex 的 provider | agy 宿主 |
| LX-G17 | antigravity-app | loopx/host_loop_activation.py:294 | 砍 | 非 codex 的 provider | Antigravity 应用宿主 |
| LX-G18 | kiro-cli | loopx/host_loop_activation.py:295 | 砍 | 非 codex 的 provider | Kiro CLI 宿主 |
| LX-G19 | deepseek-harness | loopx/host_loop_activation.py:296 | 砍 | 非 codex 的 provider | DeepSeek Harness 宿主 |
| LX-G20 | deepseek-harness-native | loopx/host_loop_activation.py:307 | 砍 | 非 codex 的 provider | DeepSeek Harness 原生宿主 |
| LX-G21 | manual | loopx/host_loop_activation.py:320 | 留 | P0-027 | 路径命中 host_loop_activation.py:320 |
| LX-G22 | other-agent | loopx/host_loop_activation.py:326 | 留 | P0-027 | 路径命中 host_loop_activation.py:326 |
| LX-G23 | agent_type 目录与别名解析 | loopx/host_loop_activation.py:342、loopx/host_loop_activation.py:486 | 留 | P0-027 | 路径命中 host_loop_activation.py:342 |
| LX-G24 | Goal Mode：Claude Code（1,565 行） | loopx/claude_goal_mode/ | 砍 | 非 codex 的 provider | Claude Code Goal Mode |
| LX-G25 | Goal Mode：KunlunCode（2,433 行） | loopx/kunluncode_goal_mode/cli.py:615 | 砍 | 非 codex 的 provider | KunlunCode Goal Mode |
| LX-G26 | Goal Mode：ZCode（1,897 行） | loopx/zcode_goal_mode/ | 砍 | 非 codex 的 provider | ZCode Goal Mode |
| LX-G27 | Goal Mode：DSH（70 行 + loopx/hosts/dsh 1,966 行） | loopx/dsh_goal_mode/turn_host_adapter.py | 砍 | 非 codex 的 provider | DSH Goal Mode |
| LX-G28 | Goal Mode：Antigravity（loopx/agy_goal_mode 61 行 + loopx/hosts/agy 4,142 行） | loopx/hosts/agy/thread_activity.py | 砍 | 非 codex 的 provider | Antigravity Goal Mode |
| LX-G29 | 宿主适配：OpenCode / OpenCode 2 / Pi | loopx/hosts/opencode2/opencode2-goal-worker.mjs、loopx/hosts/pi/pi-goal-loop-runtime.mjs | 砍 | 非 codex 的 provider | OpenCode 与 Pi 宿主适配 |
| LX-G30 | 宿主能力探测（capabilities） | loopx/hosts/capabilities.py、loopx/hosts/codex_capabilities.py | 留 | P1-004 | 路径命中 hosts/capabilities.py |
| LX-G31 | 宿主执行器与 OAR 客户端 | loopx/hosts/oar_client.py、loopx/hosts/codex_rollout_cursor.py | 留 | P1-004 | 路径命中 hosts/oar_client.py 与 codex_rollout_cursor.py |
| LX-G32 | Skill 门面与 slash command 表面安装 | loopx/hosts/skill_facade.py、loopx/hosts/slash_command_surfaces.py:23 | 留 | P1-046 | 路径命中 hosts/skill_facade.py |
| LX-H01 | loopx extension init | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 路径命中 cli_commands/extension.py:94 |
| LX-H02 | loopx extension list | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展列表 |
| LX-H03 | loopx extension install | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展安装 |
| LX-H04 | loopx extension upgrade | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展升级 |
| LX-H05 | loopx extension enable / disable | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展启停 |
| LX-H06 | loopx extension rollback | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展回滚 |
| LX-H07 | loopx extension doctor | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展体检 |
| LX-H08 | loopx extension run | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展运行 |
| LX-H09 | loopx extension publish-projection | loopx/cli_commands/extension.py:94 | 留 | P1-049 | 同族，扩展投影 |
| LX-H10 | 扩展清单（manifest）与版本协商 | loopx/extensions/manifest.py:13、loopx/extensions/manifest.py:683 | 留 | P1-047 | 路径命中 extensions/manifest.py:13 |
| LX-H11 | 扩展运行时与生命周期 | loopx/extensions/runtime_lifecycle.py:85、loopx/extensions/runtime.py | 留 | P1-049 | 路径命中 extensions/runtime_lifecycle.py |
| LX-H12 | 扩展绑定与状态存储 | loopx/extensions/runtime_state.py | 留 | P1-049 | 路径命中 extensions/runtime_state.py |
| LX-H13 | 扩展准入与 readiness | loopx/extensions/readiness.py、loopx/extensions/capability_admission.py | 留 | P1-048 | 路径命中 extensions/readiness.py |
| LX-H14 | 捆绑扩展 loopx-lark（v1.7.0，105 个 Python 文件） | loopx/extensions/lark/extension.toml:1 | 砍 | LoopX 飞书/Lark 接入 | lark 捆绑扩展 |
| LX-H15 | 捆绑扩展 openviking-periodic-report（v1.0.0） | loopx/extensions/openviking_periodic_report/extension.toml:1 | 砍 | LoopX 飞书/Lark 接入 | 周期报告投递捆绑扩展 |
| LX-H16 | 捆绑扩展 openviking-semantic-preference（v1.0.0） | loopx/extensions/openviking_semantic_preference/extension.toml:1 | 砍 | LoopX 记忆实现 | 语义偏好捆绑扩展 |
| LX-H17 | 公开来源读取器 | loopx/extensions/public_source_reader.py:1 | 未处置 | — | 公开来源读取器，规格表无对应条目 |
| LX-H18 | Ego 来源读取器 / X 检索 | loopx/extensions/ego_source_reader.py:1、loopx/extensions/ego_x_search.py:1 | 未处置 | — | Ego 来源读取器与 X 检索，规格表无对应条目 |
| LX-H19 | 公开 GitHub 研究方法 | loopx/extensions/public_github_research.py:1 | 未处置 | — | 公开 GitHub 研究方法，规格表无对应条目 |
| LX-H20 | Hook 适配器机制 | loopx/extensions/hook_adapters.py | 留 | P0-080 | 扩展钩子机制与插件钩子同域 |
| LX-H21 | 扩展执行封装与进程运行时 | loopx/extensions/process_runtime.py:1 | 留 | P1-049 | 路径命中 extensions/process_runtime.py |
| LX-H22 | 后台服务与 Chat 守卫 | loopx/extensions/background_services.py | 留 | P1-049 | 后台服务与 Chat 守卫属扩展运行时生命周期 |
| LX-H23 | 扩展脚手架与入口表面 | loopx/extensions/scaffold.py、loopx/extensions/entrypoint_surface.py | 留 | P1-049 | 路径命中 extensions/scaffold.py |
| LX-I01 | @loopx/workbench-daemon | apps/workbench/packages/daemon/src/daemon-main.ts | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench daemon |
| LX-I02 | @loopx/workbench-web | apps/workbench/packages/web/src/App.tsx | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench web |
| LX-I03 | @calli/extension-api | apps/workbench/packages/extension-api/ | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 扩展 API |
| LX-I04 | @calli/ext-loopx | apps/workbench/packages/ext-loopx/index.mjs | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 扩展 |
| LX-I05 | @calli/ext-board | apps/workbench/packages/ext-board/BoardView.tsx | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 扩展 |
| LX-I06 | @calli/ext-memory | apps/workbench/packages/ext-memory/MemoryView.tsx | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 扩展 |
| LX-I07 | @calli/ext-voice | apps/workbench/packages/ext-voice/index.ts | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 扩展 |
| LX-I08 | @calli/ext-autotitle | apps/workbench/packages/ext-autotitle/AutoTitleView.tsx | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 扩展 |
| LX-I09 | @calli/e2e | apps/workbench/packages/e2e/test/mcp.spec.mjs | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 端到端测试 |
| LX-I10 | loopx workbench start/status/stop | loopx/cli_commands/workbench.py:21 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 路径命中 cli_commands/workbench.py |
| LX-I11 | Workbench 与 LoopX Core 的桥接 | loopx/control_plane/runtime/workbench_service.ts | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | workbench 与核心桥接 |
| LX-I12 | Dashboard 应用（apps/presentation/dashboard，379 文件 / 73,619 行） | apps/presentation/dashboard/src/views/dashboard-page.tsx | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Dashboard 应用 |
| LX-I13 | Dashboard 数据层（38 个 src/data/* 模块） | apps/presentation/dashboard/src/data/status-merge.ts | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Dashboard 数据层 |
| LX-I14 | Dashboard 聊天入口（src/chat/） | apps/presentation/dashboard/src/chat/main.tsx | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Dashboard 聊天入口 |
| LX-I15 | Dashboard 个人工作区（src/features/personal-workspace） | apps/presentation/dashboard/src/features/personal-workspace/ | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Dashboard 个人工作区 |
| LX-I16 | Dashboard 专项页 | apps/presentation/dashboard/src/views/benchmark-study-page.tsx | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Dashboard 专项页 |
| LX-I17 | 静态站点（apps/presentation/site） | apps/presentation/site/src/ | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 静态站点 |
| LX-I18 | Desktop 桌面壳（Tauri 2，Rust） | apps/desktop/loopx-control-plane/src-tauri/tauri.conf.json:1 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 路径命中 tauri.conf.json |
| LX-I19 | Desktop 服务生命周期与更新 | apps/desktop/loopx-control-plane/src-tauri/src/service_lifecycle.rs | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 桌面壳服务生命周期 |
| LX-I20 | Desktop 工作区交接与运行时选择 | apps/desktop/loopx-control-plane/src-tauri/src/workspace_handoff.rs | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 桌面工作区交接 |
| LX-I21 | Chat 服务（loopx chat / chat-endpoint） | loopx/cli_commands/support_control_chat.py:81 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Chat 服务属旧展示面 |
| LX-I22 | Chat HTTP API（约 40+ 路由） | loopx/chat_server.py:147 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Chat HTTP API 属旧展示面 |
| LX-I23 | Chat 的原生对话能力包（loopx/capabilities/native_chat，66 文件 / 33,816 行） | loopx/capabilities/native_chat/conversation_bindings.py | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 原生对话能力包属旧展示面 |
| LX-I24 | Status 服务（loopx serve-status） | loopx/cli_commands/support_control.py:127、loopx/status_server.py:1105 | 留 | P0-064 | 路径命中 cli_commands/support_control.py:127 |
| LX-I25 | Status 服务：奖励与配置写入路由 | loopx/status_server.py:49 | 留 | P0-064 | 路径命中 status_server.py:49 |
| LX-I26 | Status 服务：评审材料与扩展投影 | loopx/status_server.py:53 | 留 | P0-064 | 同族，评审材料与扩展投影 |
| LX-I27 | Dash 单页面板（loopx dash） | loopx/dash_server.py:1 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | Dash 单页面板 |
| LX-I28 | loopx dashboard | loopx/cli_commands/support_control_chat.py:178 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 旧 dashboard 命令 |
| LX-I29 | 展示产物打包与回滚 | loopx/extensions/presentation.py:1 | 砍 | LoopX Workbench/Tauri 桌面/旧 Dashboard | 展示产物打包与回滚 |
| LX-I30 | 预设与 slash-command 表面 | loopx/presets.py:26、loopx/hosts/slash_command_surfaces.py:23 | 留 | P1-046 | 路径命中 slash_command_surfaces.py:23 |
| LX-J01 | 项目本地 .loopx/ 目录 | loopx/paths.py:19 | 留 | P0-042 | 路径命中 paths.py:19 |
| LX-J02 | 项目注册表 .loopx/registry.json | loopx/paths.py:18、loopx/registry.py | 留 | P0-042 | 路径命中 paths.py:18 与 registry.py |
| LX-J03 | 项目 Goal 状态 .loopx/goals/<id>/ACTIVE_GOAL_STATE.md | loopx/paths.py:20、loopx/paths.py:87 | 留 | P0-033、P0-042 | 路径命中 paths.py:20 与 paths.py:87 |
| LX-J04 | 全局注册表 ~/.loopx/registry.global.json | loopx/paths.py:23、loopx/global_registry.py:83 | 留 | P0-043 | 路径命中 paths.py:23 |
| LX-J05 | 全局运行时根 ~/.loopx/ | loopx/paths.py:17 | 留 | P0-043 | 路径命中 paths.py:17 |
| LX-J06 | 遗留运行时根 ~/.codex/loopx/ | loopx/paths.py:18 | 留 | P1-022 | 旧版运行时位置是状态迁移来源 |
| LX-J07 | 机器配置 .loopx/machine/configuration.json | loopx/paths.py（.loopx/machine/configuration.json） | 留 | P0-044 | 机器配置文件属机器配置与文件锁 |
| LX-J08 | Goal 通道配置 .loopx/goal-channel.json | loopx/paths.py | 砍 | LoopX 飞书/Lark 接入 | Goal 通道配置 |
| LX-J09 | 集成分支账本 .loopx/integration-branch.json | loopx/paths.py | 留 | P0-088 | 集成分支账本属集成分支重建 |
| LX-J10 | PR 评审档案 .loopx/pr-review-profile.json | loopx/paths.py | 留 | P0-087 | PR 评审档案属 PR 评审队列 |
| LX-J11 | 语义偏好配置 .loopx/config/semantic-preference.json | loopx/paths.py | 留 | P1-023 | 语义偏好配置属语义偏好接口层 |
| LX-J12 | 深度研究账本 .loopx/deepresearch/ | loopx/paths.py | 待定 | D-07 | 深度研究账本属研究范畴 |
| LX-J13 | Lark 配置与收件箱 .loopx/config/lark/、.loopx/inbox/ | loopx/paths.py | 砍 | LoopX 飞书/Lark 接入 | Lark 配置与收件箱 |
| LX-J14 | 锁目录 .loopx/locks/ | loopx/file_lock.py | 留 | P0-044 | 路径命中 file_lock.py |
| LX-J15 | SQLite 权威存储 | loopx/control_plane/coordination/sqlite_authority_store.ts | 留 | P0-033、P1-019 | 路径命中 sqlite_authority_store.ts |
| LX-J16 | 文件权威存储与 NOKV 账本 | loopx/control_plane/coordination/file_authority_store.ts | 留 | P1-019 | 路径命中 file_authority_store.ts |
| LX-J17 | 运行历史 goals/<id>/runs/index.jsonl | loopx/history.py:360、loopx/control_plane/runtime/run_index_duplicates.ts | 留 | P0-045 | 路径命中 history.py:360 |
| LX-J18 | 运行产物与压缩 | loopx/control_plane/runtime/run_artifacts.ts | 留 | P0-045 | 路径命中 run_artifacts.ts |
| LX-J19 | 配额账本与结算记录 | loopx/control_plane/quota/slot_accounting.ts | 留 | P0-046 | 路径命中 slot_accounting.ts |
| LX-J20 | 监控轮询账本与心跳回执 | loopx/control_plane/quota/monitor_poll_commit.ts | 留 | P1-021 | 路径命中 monitor_poll_commit.ts |
| LX-J21 | 事件账本（effect runtime） | loopx/control_plane/effect_runtime.py、loopx/control_plane/event_ledger.py | 留 | P0-034 | 路径命中 effect_runtime.py 与 event_ledger.py |
| LX-J22 | 状态备份与迁移 | loopx/state_backup.py、loopx/control_plane/runtime/local_state_migration.ts | 留 | P1-022 | 路径命中 state_backup.py |
| LX-J23 | 语义词表注册表 | loopx/semantics/ | 留 | P1-065 | 路径命中 semantics/ |
| LX-J24 | Domain Pack 与工作流 Skill | loopx/domain_packs/ | 留 | P1-065 | 路径命中 domain_packs/ |
| LX-K01 | 全局 CLI 选项 | loopx/cli_runtime.py:190 | 留 | P0-065 | 路径命中 cli_runtime.py:190 |
| LX-K02 | 注册表解析与回退 | loopx/cli_runtime.py:221 | 留 | P0-107 | 路径命中 cli_runtime.py:221 |
| LX-K03 | 分发形态（standalone core vs 全量安装） | loopx/cli_runtime.py:1302、loopx/cli_runtime.py:909 | 留 | P0-065 | 路径命中 cli_runtime.py:1302 |
| LX-K04 | 配置目录 loopx/capabilities/configuration_catalog.py | loopx/configuration_catalog.py:48 | 留 | P0-108 | 路径命中 configuration_catalog.py:48 |
| LX-K05 | 开关 goal_capability_organization | loopx/configuration_catalog.py:146 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K06 | 开关 todo_replan_cadence | loopx/configuration_catalog.py:165 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K07 | 开关 local_authority_shadow（已退役） | loopx/configuration_catalog.py:206 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K08 | 开关 coordination_runtime_shadow | loopx/configuration_catalog.py:232 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K09 | 开关 multi_subagent | loopx/configuration_catalog.py:281 | 留 | P0-109 | 路径命中 configuration_catalog.py:281，多子智能体开关 |
| LX-K10 | 开关 peer_task_coordination | loopx/configuration_catalog.py:345 | 留 | P0-109 | 同伴协调开关被 P0-109 明确点名 |
| LX-K11 | 开关 progress_review | loopx/configuration_catalog.py:406 | 留 | P0-109 | 进度评审开关被 P0-109 明确点名 |
| LX-K12 | 开关 explore_harness | loopx/configuration_catalog.py:481 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K13 | 开关 pull_request_review | loopx/configuration_catalog.py:537 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K14 | 开关 change_quality_qualification | loopx/configuration_catalog.py:546 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K15 | 开关 reward_memory | loopx/configuration_catalog.py:629 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K16 | 开关 lark_event_inbox | loopx/configuration_catalog.py:735 | 砍 | LoopX 飞书/Lark 接入 | lark 事件收件箱开关 |
| LX-K17 | 开关 lark_kanban_heartbeat_sync | loopx/configuration_catalog.py:806 | 砍 | LoopX 飞书/Lark 接入 | lark 看板心跳同步开关 |
| LX-K18 | 开关 periodic_report | loopx/configuration_catalog.py:867 | 留 | P0-108 | 开关条目属类型化配置目录 |
| LX-K19 | 默认关闭项 content_ops / decision_context | loopx/configuration_catalog.py:868 | 留 | P0-108 | 默认关闭项属类型化配置目录 |
| LX-K20 | 环境变量 LOOPX_REGISTRY / LOOPX_RUNTIME_ROOT / LOOPX_OPERATION_DELIVERY_JOURNAL_DIR | loopx/paths.py:26 | 留 | P0-110 | 路径命中 paths.py:26 |
| LX-K21 | 环境变量 LOOPX_USAGE_PING / LOOPX_BYOC_ZERO_EGRESS | loopx/cli_commands/usage_ping.py:40、loopx/entrypoint.py:107 | 留 | P1-040 | 零出网开关属上下文投递与零出网 |
| LX-K22 | 环境变量 LOOPX_CONTEXT_DELIVERY* / LOOPX_CAPABILITY_SKILL_SIGNATURES / LOOPX_AUTO_CAPABILITY_PROBE | loopx/control_plane/quota/context_delivery.ts | 留 | P1-040 | 上下文投递环境变量属同一开关面 |
| LX-L01 | CI 工作流总览（19 个） | .github/workflows/ | 留 | P0-091 | 路径命中 .github/workflows/ |
| LX-L02 | Python 测试主工作流 | .github/workflows/python-tests.yml:1 | 留 | P0-091 | 路径命中 python-tests.yml |
| LX-L03 | 控制平面 TS 测试 | package.json:18、package.json:23 | 留 | P1-055 | 路径命中 package.json:18 |
| LX-L04 | 测试布局 | tests/ | 留 | P0-082 | 路径命中 tests/ |
| LX-L05 | 低频回归套件 regression/ | regression/run-regressions.py、regression/README.md:1 | 留 | P0-092 | 路径命中 regression/run-regressions.py |
| LX-L06 | Lean 4 形式化模型（33 个 .lean） | regression/TurnSettlementEvidence.lean:1、tests/models/host_lease/README.md:3 | 留 | P0-093 | 路径命中 TurnSettlementEvidence.lean |
| LX-L07 | TLA+ 模型 | tests/models/turn_recovery/TurnRecovery.cfg | 留 | P0-093 | 路径命中 TurnRecovery.cfg，同属形式化模型回归 |
| LX-L08 | Verify Tree 体系（TypeScript） | loopx/control_plane/verify_tree/pack_loopx.ts | 留 | P0-092 | 路径命中 verify_tree/pack_loopx.ts |
| LX-L09 | 契约检查 loopx check | loopx/contract.py:1639 | 留 | P0-094 | 路径命中 contract.py:1639 |
| LX-L10 | 外部请求/传输 lint | scripts/ci/lint-external-transports.mjs:1 | 留 | P0-078 | 路径命中 lint-external-transports.mjs |
| LX-L11 | 公私边界文档与扫描器 | docs/public-private-boundary.md:1 | 留 | P0-094、P0-077 | 路径命中 docs/public-private-boundary.md |
| LX-L12 | CI 影响选择与分片 | scripts/ci/impact_plan.py:1 | 留 | P1-056 | 路径命中 scripts/ci/impact_plan.py |
| LX-L13 | 两层 CI（本地优先 + 异步远端） | AGENTS.md:17、docs/development/ci-impact-selection.md | 留 | P1-056 | 路径命中 docs/development/ci-impact-selection.md |
| LX-L14 | 可维护性棘轮 | loopx/canary/maintainability_ratchet.py:690 | 留 | P1-057 | 路径命中 canary/maintainability_ratchet.py |
| LX-L15 | 冒烟画像与资质档案 | loopx/canary/qualification_profiles.py:284 | 留 | P1-057 | 路径命中 canary/qualification_profiles.py |
| LX-L16 | Benchmark 目录（12 个子目录） | benchmark/README.md:1 | 留 | P1-053 | 路径命中 benchmark/README.md |
| LX-L17 | Benchmark 工具包能力 | loopx/capabilities/benchmark_toolkit/catalog_entry.py | 留 | P1-053 | 路径命中 benchmark_toolkit |
| LX-L18 | 文档体系 | mkdocs.yaml:1、docs/README.md | 留 | P1-064 | 文档体系属功能地图与文档维护 |
| LX-L19 | 能力文档生成器 | docs/gen_capability_pages.py:1 | 留 | P1-064 | 能力文档生成器属文档维护 |
| LX-L20 | 双语与 RFC 状态检查 | scripts/check_rfc_bilingual.py:1 | 未处置 | — | RFC 双语与状态检查，规格表无对应条目 |
| LX-L21 | 发布流程：release artifacts | .github/workflows/release-artifacts.yml:1 | 砍 | 上游发布链路 | 发布产物工作流 |
| LX-L22 | 发布流程：split release candidate | .github/workflows/split-release-candidate.yml:1 | 砍 | 上游发布链路 | 拆分发布候选 |
| LX-L23 | 发布流程：runtime snapshots | .github/workflows/runtime-snapshots.yml:1 | 砍 | 上游发布链路 | 运行时快照 |
| LX-L24 | 发布流程：desktop artifacts / updater | .github/workflows/desktop-release-artifacts.yml:1、apps/desktop/loopx-control-plane/src-tauri/tauri.conf.json:23 | 砍 | 上游发布链路 | 桌面产物与更新器 |
| LX-L25 | 发布流程：package smoke / full public smokes | .github/workflows/package-smoke.yml:1 | 砍 | 上游发布链路 | 打包冒烟与公开冒烟 |
| LX-L26 | 发布流程：update notes | .github/workflows/update-notes.yml:1 | 砍 | 上游发布链路 | 更新说明 |
| LX-L27 | DCO 与 CODEOWNERS | .github/workflows/dco.yml:1、.github/CODEOWNERS | 未处置 | — | DCO 与 CODEOWNERS 仓库治理，规格表无对应条目 |
| LX-L28 | 依赖审查与 SonarCloud | .github/workflows/dependency-review.yml:1、.github/workflows/sonarcloud.yml:1 | 留 | P1-051 | 依赖审查与质量门禁属自动扫描 |
| LX-L29 | 打包分发（23 个 packages/） | packages/ | 砍 | 上游发布链路 | 打包分发矩阵 |
| LX-L30 | 内置 skills（10 个） | skills/、pyproject.toml（data-files 分发） | 留 | P1-044 | 内置 skills 属自带操作说明包 |

## 2. 统计

### 2.1 按处置分组

| 处置 | 条数 |
|---|---|
| 留 | 304 |
| 砍 | 119 |
| 待定 | 26 |
| 未处置 | 27 |
| **合计** | **476** |

### 2.2 砍掉的类别分布

| 砍掉的类别 | 条数 |
|---|---|
| LoopX 飞书/Lark 接入 | 45 |
| 非 codex 的 provider | 28 |
| LoopX Workbench/Tauri 桌面/旧 Dashboard | 27 |
| 上游发布链路 | 12 |
| LoopX 记忆实现 | 4 |
| 集群与远程 | 3 |
| **合计** | **119** |

> 说明：「LoopX 记忆实现」台账记 3 条（D37、D46、D47），本表另把 H16 捆绑的语义偏好扩展算进来，共 4 条。
> 「非 codex 的 provider」台账只点名 Claude Code provider 与 Pi 宿主激活；本表按 museloop 只接 codex 一类宿主的口径，把全部非 codex 宿主（G01~G29、E26、E33~E36、G24~G29）一并归入该类，故条数多于台账。

### 2.3 待拍板条目分布

| 待定编号 | 条数 |
|---|---|
| D-06 | 1 |
| D-07 | 10 |
| D-08 | 15 |

### 2.4 未处置清单（需用户拍板）

共 27 条。这些上游功能既没有被规格表任何一条覆盖，也不落在已砍类别里。

| 上游ID | 上游功能名 | 上游路径:行号 | 说明 |
|---|---|---|---|
| LX-A19 | loopx new-project-prompt | loopx/cli_commands/starter_bootstrap_registration.py:116 | 生成可复制提示词 |
| LX-A21 | loopx demo | loopx/cli_commands/starter.py:38 | 演示数据填充 |
| LX-A22 | loopx first-run-report | loopx/cli_commands/first_run_report.py:58 | 首次运行回执与反馈链接 |
| LX-A23 | loopx usage-ping | loopx/cli_commands/usage_ping.py:40 | 用量遥测开关 |
| LX-A25 | loopx host-mode-plan | loopx/cli_commands/host_mode_plan.py:25 | 宿主模式选择层 |
| LX-A26 | loopx preset list | loopx/cli_commands/preset.py:49、loopx/presets.py:202 | 循环启动包预设清单 |
| LX-A27 | loopx preset show | loopx/cli_commands/preset.py:49 | 预设明细展开 |
| LX-A41 | loopx uninstall-project | loopx/cli_commands/registry_admin_lifecycle.py:106 | 卸载项目本地状态 |
| LX-B05 | loopx todo project-markdown | loopx/cli_commands/todo_argument_validation.py:165 | 回写项目 Markdown 视图 |
| LX-B63 | 执行准备与损失收口 | loopx/control_plane/quota/execution_preparation.ts | 执行准备与损失收口 |
| LX-C57 | 外部连接器（provider/运行时/权限） | loopx/extensions/external_connector_runtime.py | 外部连接器 provider 与运行时 |
| LX-D45 | loopx machine-config credential status/set/clear | loopx/capabilities/machine_configuration/cli.py:95 | 机器级凭据槽位管理 |
| LX-D48 | loopx value-connectors source-map / plan / install-check | loopx/capabilities/value_connectors/cli.py:58 | 价值连接器兼容层 |
| LX-D49 | loopx value-connectors github-public-probe / github-reply-monitor | loopx/capabilities/value_connectors/cli.py:58 | GitHub 公开探测与回复监控 |
| LX-D50 | loopx connector list / rank / register / use | loopx/capabilities/connector_registry/cli.py:56 | 公开连接器注册表 |
| LX-D51 | loopx external-evidence discover / plan / execute | loopx/capabilities/external_research/cli.py:133 | 外部证据发现与执行 |
| LX-D52 | loopx external-evidence readback / receipt / admit / retire | loopx/capabilities/external_research/cli.py:133 | 外部证据回读与准入 |
| LX-D54 | loopx ml-experiment preview / volc-task-packet / volc-result-ledger | loopx/cli_commands/ml_experiment.py:29 | ML 实验与火山任务包 |
| LX-D73 | loopx dreaming dry-run / decide | loopx/cli_commands/dreaming.py:24 | 后台自我反思预演与裁决 |
| LX-F15 | value-connectors（5 协议 / 1 smoke，1,961 行） | loopx/capabilities/value_connectors/catalog_entry.py | 价值连接器兼容门面 |
| LX-F19 | connector-registry（0 协议 / 1 smoke，754 行） | loopx/capabilities/connector_registry/catalog_entry.py | 公开连接器注册表能力包 |
| LX-F20 | external-evidence-research（1 协议 / 2 smoke，815 行） | loopx/capabilities/external_research/catalog_entry.py | 外部证据研究能力包 |
| LX-H17 | 公开来源读取器 | loopx/extensions/public_source_reader.py:1 | 公开来源读取器 |
| LX-H18 | Ego 来源读取器 / X 检索 | loopx/extensions/ego_source_reader.py:1、loopx/extensions/ego_x_search.py:1 | Ego 来源读取器与 X 检索 |
| LX-H19 | 公开 GitHub 研究方法 | loopx/extensions/public_github_research.py:1 | 公开 GitHub 研究方法 |
| LX-L20 | 双语与 RFC 状态检查 | scripts/check_rfc_bilingual.py:1 | RFC 双语与状态检查 |
| LX-L27 | DCO 与 CODEOWNERS | .github/workflows/dco.yml:1、.github/CODEOWNERS | DCO 与 CODEOWNERS 仓库治理 |

### 2.5 规格条目反向覆盖数

| 规格编号 | 覆盖上游条目数 | 上游条目 |
|---|---|---|
| P1-053 | 16 | LX-D55、LX-D56、LX-D57、LX-D58、LX-D59、LX-D60、LX-D61、LX-D62、LX-D63、LX-D64、LX-D65、LX-D66、LX-D67、LX-F01、LX-L16、LX-L17 |
| P1-049 | 14 | LX-H01、LX-H02、LX-H03、LX-H04、LX-H05、LX-H06、LX-H07、LX-H08、LX-H09、LX-H11、LX-H12、LX-H21、LX-H22、LX-H23 |
| P0-108 | 11 | LX-K04、LX-K05、LX-K06、LX-K07、LX-K08、LX-K12、LX-K13、LX-K14、LX-K15、LX-K18、LX-K19 |
| P0-085 | 8 | LX-D25、LX-D26、LX-D27、LX-D28、LX-D29、LX-D30、LX-D31、LX-F06 |
| P1-022 | 8 | LX-A36、LX-A37、LX-A38、LX-A39、LX-A40、LX-B39、LX-J06、LX-J22 |
| P0-038 | 7 | LX-B38、LX-B40、LX-B47、LX-B48、LX-C33、LX-C39、LX-C40 |
| P0-041 | 7 | LX-B20、LX-D18、LX-D19、LX-D20、LX-D21、LX-D22、LX-F07 |
| P1-024 | 7 | LX-B49、LX-D32、LX-D33、LX-D34、LX-D35、LX-D36、LX-F12 |
| P1-028 | 7 | LX-E18、LX-E27、LX-E28、LX-E29、LX-E30、LX-E31、LX-E32 |
| P0-021 | 6 | LX-A16、LX-A20、LX-G02、LX-G03、LX-G04、LX-G05 |
| P0-026 | 6 | LX-A46、LX-A47、LX-A48、LX-A49、LX-A50、LX-B43 |
| P1-020 | 6 | LX-A08、LX-A09、LX-A10、LX-A11、LX-A12、LX-A13 |
| P1-026 | 6 | LX-C35、LX-E04、LX-E05、LX-E06、LX-E07、LX-E10 |
| P0-008 | 5 | LX-B12、LX-B13、LX-B14、LX-B15、LX-B61 |
| P0-011 | 5 | LX-A18、LX-A51、LX-B32、LX-B33、LX-B34 |
| P0-027 | 5 | LX-A16、LX-A17、LX-G21、LX-G22、LX-G23 |
| P0-043 | 5 | LX-A42、LX-A43、LX-A44、LX-J04、LX-J05 |
| P0-061 | 5 | LX-E15、LX-E16、LX-E17、LX-E18、LX-E19 |
| P0-106 | 5 | LX-A14、LX-A15、LX-B42、LX-B44、LX-B45 |
| P1-014 | 5 | LX-B35、LX-B36、LX-B37、LX-B46、LX-B57 |
| P1-018 | 5 | LX-B16、LX-B17、LX-B18、LX-B19、LX-B58 |
| P1-046 | 5 | LX-A28、LX-A30、LX-F08、LX-G32、LX-I30 |
| P0-005 | 4 | LX-B08、LX-B09、LX-B10、LX-B56 |
| P0-028 | 4 | LX-A18、LX-B24、LX-B25、LX-B26 |
| P0-059 | 4 | LX-C35、LX-E01、LX-E02、LX-E03 |
| P0-060 | 4 | LX-E11、LX-E12、LX-E13、LX-E14 |
| P0-064 | 4 | LX-A51、LX-I24、LX-I25、LX-I26 |
| P0-081 | 4 | LX-D01、LX-D02、LX-D03、LX-D04 |
| P1-019 | 4 | LX-C33、LX-C34、LX-J15、LX-J16 |
| P1-021 | 4 | LX-B21、LX-B22、LX-B41、LX-J20 |
| P1-039 | 4 | LX-D09、LX-D10、LX-D11、LX-F03 |
| P1-052 | 4 | LX-D06、LX-D53、LX-F21、LX-F22 |
| P0-001 | 3 | LX-B53、LX-C01、LX-C38 |
| P0-004 | 3 | LX-B06、LX-B07、LX-B11 |
| P0-007 | 3 | LX-B29、LX-B55、LX-C41 |
| P0-009 | 3 | LX-C28、LX-C29、LX-C30 |
| P0-030 | 3 | LX-B03、LX-B04、LX-B50 |
| P0-033 | 3 | LX-C34、LX-J03、LX-J15 |
| P0-039 | 3 | LX-A05、LX-A06、LX-A07 |
| P0-042 | 3 | LX-J01、LX-J02、LX-J03 |
| P0-044 | 3 | LX-D44、LX-J07、LX-J14 |
| P0-062 | 3 | LX-E20、LX-E21、LX-E22 |
| P0-063 | 3 | LX-E23、LX-E24、LX-E25 |
| P0-083 | 3 | LX-A03、LX-A04、LX-A24 |
| P0-084 | 3 | LX-D68、LX-D69、LX-D70 |
| P0-086 | 3 | LX-D07、LX-D38、LX-F04 |
| P0-087 | 3 | LX-D71、LX-F05、LX-J10 |
| P0-088 | 3 | LX-D08、LX-F02、LX-J09 |
| P0-094 | 3 | LX-A04、LX-L09、LX-L11 |
| P0-109 | 3 | LX-K09、LX-K10、LX-K11 |
| P1-040 | 3 | LX-B18、LX-K21、LX-K22 |
| P1-048 | 3 | LX-C56、LX-C58、LX-H13 |
| P1-057 | 3 | LX-D68、LX-L14、LX-L15 |
| P1-065 | 3 | LX-A29、LX-J23、LX-J24 |
| P0-003 | 2 | LX-B01、LX-B02 |
| P0-006 | 2 | LX-B30、LX-B31 |
| P0-029 | 2 | LX-B27、LX-B28 |
| P0-040 | 2 | LX-B51、LX-B52 |
| P0-045 | 2 | LX-J17、LX-J18 |
| P0-046 | 2 | LX-B60、LX-J19 |
| P0-065 | 2 | LX-K01、LX-K03 |
| P0-077 | 2 | LX-F18、LX-L11 |
| P0-091 | 2 | LX-L01、LX-L02 |
| P0-092 | 2 | LX-L05、LX-L08 |
| P0-093 | 2 | LX-L06、LX-L07 |
| P0-099 | 2 | LX-A01、LX-A02 |
| P1-001 | 2 | LX-C14、LX-C43 |
| P1-004 | 2 | LX-G30、LX-G31 |
| P1-015 | 2 | LX-B54、LX-B59 |
| P1-017 | 2 | LX-B23、LX-B60 |
| P1-023 | 2 | LX-F11、LX-J11 |
| P1-027 | 2 | LX-C37、LX-E09 |
| P1-029 | 2 | LX-C36、LX-E08 |
| P1-054 | 2 | LX-D05、LX-F25 |
| P1-056 | 2 | LX-L12、LX-L13 |
| P1-064 | 2 | LX-L18、LX-L19 |
| P0-034 | 1 | LX-J21 |
| P0-047 | 1 | LX-F10 |
| P0-076 | 1 | LX-A45 |
| P0-078 | 1 | LX-L10 |
| P0-080 | 1 | LX-H20 |
| P0-082 | 1 | LX-L04 |
| P0-089 | 1 | LX-F23 |
| P0-090 | 1 | LX-F24 |
| P0-107 | 1 | LX-K02 |
| P0-110 | 1 | LX-K20 |
| P1-044 | 1 | LX-L30 |
| P1-047 | 1 | LX-H10 |
| P1-051 | 1 | LX-L28 |
| P1-055 | 1 | LX-L03 |
