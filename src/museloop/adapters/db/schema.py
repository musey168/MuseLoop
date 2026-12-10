"""单一状态库的表结构。

建表语句逐字照 ``docs/规格-数据表.md`` 建：46 张表、81 个索引。
不建外键约束（引用完整性由仓储层保证），不建记忆表（记忆全砍，见 ADR-0004）。

结构与规格的一致性由 ``tests/integration/test_schema_conformance.py`` 守住：
那份测试直接解析规格文档逐列比对，改这张表就得同步改规格。

v2~v6 的增量升级脚本在 ``migrations/``，本文件是当前结构的完整快照。
"""

from __future__ import annotations

import sqlite3

# 当前结构（v6）的完整建表语句
SCHEMA_SQL = """\
CREATE TABLE IF NOT EXISTS sessions (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 会话名，唯一，CLI 里的句柄
    status TEXT NOT NULL DEFAULT '运行中',  -- `运行中` / `暂停` / `已结束` / `异常`
    goal_id TEXT,  -- 关联目标 goals.id
    backend TEXT NOT NULL DEFAULT 'herdr-core',  -- 终端后端，唯一合法值（P0-015）
    herdr_session TEXT,  -- herdr-core 侧的会话名
    workspace_path TEXT NOT NULL,  -- 工作目录
    description TEXT,  -- 备注（P0-054 改备注）
    acceptance_criteria TEXT,  -- JSON：验收条款数组
    target_status TEXT NOT NULL DEFAULT '未启动',  -- 目标启停状态 `未启动` / `运行中` / `已暂停`（P0-011）
    current_state TEXT,  -- JSON：投影状态，由事件重放
    is_archived INTEGER NOT NULL DEFAULT 0,  -- 0/1
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    closed_at INTEGER,  -- 结束时间
    last_seen_at INTEGER  -- 最近一次心跳
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_sessions_name ON sessions (name);  -- 按名字查会话

CREATE INDEX IF NOT EXISTS idx_sessions_status ON sessions (status);  -- 列表过滤

CREATE INDEX IF NOT EXISTS idx_sessions_goal ON sessions (goal_id);  -- 按目标归集

CREATE INDEX IF NOT EXISTS idx_sessions_updated ON sessions (updated_at);  -- 最近活跃排序

CREATE TABLE IF NOT EXISTS terminals (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    session_id TEXT NOT NULL,  -- 归属会话 sessions.id
    name TEXT NOT NULL,  -- 终端名
    provider TEXT NOT NULL DEFAULT 'codex',  -- 编程助手类型（P0-022）
    status TEXT NOT NULL DEFAULT '启动中',  -- `启动中` / `运行中` / `已退出` / `已丢失`
    herdr_terminal TEXT,  -- herdr-core 侧句柄
    cwd TEXT NOT NULL,  -- 工作目录
    is_dedicated INTEGER NOT NULL DEFAULT 0,  -- 是否专用终端（P0-012）
    description TEXT,  -- 备注（P0-054）
    exit_code INTEGER,  -- 退出码
    buffer_from_seq INTEGER NOT NULL DEFAULT 0,  -- 输出缓冲起始序号，滚动窗口用（P0-019）
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    last_output_at INTEGER,  -- 最近输出时间
    exited_at INTEGER  -- 退出时间
);

CREATE INDEX IF NOT EXISTS idx_terminals_session ON terminals (session_id);  -- 列会话内终端

CREATE INDEX IF NOT EXISTS idx_terminals_status ON terminals (status);  -- 找活着的终端

CREATE INDEX IF NOT EXISTS idx_terminals_name ON terminals (name);  -- 按名找

CREATE TABLE IF NOT EXISTS terminal_output_chunks (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    terminal_id TEXT NOT NULL,  -- 归属终端
    seq INTEGER NOT NULL,  -- 终端内单调递增序号
    direction TEXT NOT NULL DEFAULT '输出',  -- `输出` / `输入`
    payload TEXT NOT NULL,  -- 文本内容
    byte_size INTEGER NOT NULL,  -- 字节数，用于窗口回收
    created_at INTEGER NOT NULL  -- 写入时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_chunks_terminal_seq ON terminal_output_chunks (terminal_id, seq);  -- 按序读终端输出

CREATE TABLE IF NOT EXISTS terminal_questions (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    terminal_id TEXT NOT NULL,  -- 提问的终端
    question TEXT NOT NULL,  -- 问题正文
    options TEXT,  -- JSON：候选答案数组
    answer TEXT,  -- 选中的答案
    status TEXT NOT NULL DEFAULT '待回答',  -- `待回答` / `已回答` / `已过期`
    context_ref TEXT,  -- 关联的证据 id
    created_at INTEGER NOT NULL,  -- 提问时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    answered_at INTEGER  -- 回答时间
);

CREATE INDEX IF NOT EXISTS idx_questions_terminal ON terminal_questions (terminal_id, status);  -- 查待回答提问

CREATE TABLE IF NOT EXISTS agents (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    terminal_id TEXT NOT NULL,  -- 所在终端
    session_id TEXT NOT NULL,  -- 冗余会话 id，列表免联表
    name TEXT NOT NULL,  -- 智能体名，唯一
    host_type TEXT NOT NULL DEFAULT 'codex',  -- 宿主类型，唯一合法值 codex（P0-027）
    status TEXT NOT NULL DEFAULT '待命',  -- `待命` / `工作中` / `等待回答` / `已结束` / `异常`
    model TEXT,  -- 编程助手自己报告的模型名，只做展示，museloop 不参与选型
    quota_group TEXT,  -- 所属配额组（P0-008）
    space_label TEXT,  -- herdr 空间标签，派出的 agent 自动归位到指定空间（P0-018）
    capability TEXT,  -- JSON：实测能力快照
    last_heartbeat_at INTEGER,  -- 心跳时间
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    ended_at INTEGER  -- 结束时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_agents_name ON agents (name);  -- 按名找智能体

CREATE INDEX IF NOT EXISTS idx_agents_session ON agents (session_id);  -- 按会话列同伴

CREATE INDEX IF NOT EXISTS idx_agents_status ON agents (status);  -- 状态过滤

CREATE TABLE IF NOT EXISTS agent_capabilities (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    agent_id TEXT NOT NULL,  -- 归属智能体
    capability TEXT NOT NULL,  -- 能力名
    value TEXT,  -- 能力值
    source TEXT NOT NULL DEFAULT '实测',  -- `实测` / `校正`
    observed_at INTEGER,  -- 观测时间
    created_at INTEGER NOT NULL,  -- 写入时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_capabilities_agent ON agent_capabilities (agent_id, capability);  -- 一智能体一能力一行

CREATE TABLE IF NOT EXISTS goals (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    project_id TEXT,  -- 归属项目
    name TEXT NOT NULL,  -- 目标名
    status TEXT NOT NULL DEFAULT '进行中',  -- `进行中` / `已达成` / `已搁置` / `已归档`
    direction TEXT,  -- 当前方向描述
    acceptance_criteria TEXT,  -- JSON：验收条款数组
    progress REAL NOT NULL DEFAULT 0,  -- 进度 0~1
    revision INTEGER NOT NULL DEFAULT 1,  -- 方向版本号
    risk_note TEXT,  -- 风险（P1-020 汇总）
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    achieved_at INTEGER,  -- 达成时间
    archived_at INTEGER  -- 归档时间
);

CREATE INDEX IF NOT EXISTS idx_goals_project ON goals (project_id);  -- 按项目列目标

CREATE INDEX IF NOT EXISTS idx_goals_status ON goals (status);  -- 状态过滤

CREATE TABLE IF NOT EXISTS goal_revisions (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    goal_id TEXT NOT NULL,  -- 归属目标
    revision INTEGER NOT NULL,  -- 提案对应版本
    proposed_direction TEXT NOT NULL,  -- 拟改方向
    rationale TEXT,  -- 理由
    conflict_with TEXT,  -- JSON：与其它目标的冲突点
    status TEXT NOT NULL DEFAULT '待决',  -- `待决` / `已接受` / `已拒绝`
    decided_by TEXT,  -- 决策者
    created_at INTEGER NOT NULL,  -- 提案时间
    decided_at INTEGER  -- 决策时间
);

CREATE INDEX IF NOT EXISTS idx_revisions_goal ON goal_revisions (goal_id);  -- 按目标列提案

CREATE TABLE IF NOT EXISTS tasks (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    goal_id TEXT,  -- 归属目标
    session_id TEXT,  -- 归属会话
    parent_task_id TEXT,  -- 后继任务的来源任务
    title TEXT NOT NULL,  -- 任务标题
    detail TEXT,  -- 任务说明
    skill_ref TEXT,  -- 本步要用的技能文件路径（不在本库存技能正文，P1-066）
    parallel_group TEXT,  -- 所属并行分组名，同组可同时跑（P1-067）
    depends_on TEXT,  -- JSON：前驱票 id 数组，全结算完这张票才就绪（P1-067）
    blocked_by TEXT,  -- JSON：当前实际挡住本票的票 id 数组（P1-067）
    terminal_id TEXT,  -- 跑这张票的终端（派工后回填）
    evidence_refs TEXT,  -- JSON：本票产出的证据 id 数组（P1-068）
    status TEXT NOT NULL DEFAULT '待认领',  -- 见上枚举
    priority INTEGER NOT NULL DEFAULT 50,  -- 数值越小越优先
    assignee_agent_id TEXT,  -- 认领者
    lease_id TEXT,  -- 当前持有租约
    idempotency_key TEXT,  -- 幂等键，重复派发不重复建
    progress TEXT,  -- JSON：进度记录数组（P0-004）
    result TEXT,  -- JSON：结算产出（P0-005）
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    claimed_at INTEGER,  -- 认领时间
    submitted_at INTEGER,  -- 提交时间
    settled_at INTEGER,  -- 结算时间
    cancelled_at INTEGER  -- 取消时间
);

CREATE INDEX IF NOT EXISTS idx_tasks_status ON tasks (status);  -- 看板按状态过滤

CREATE INDEX IF NOT EXISTS idx_tasks_goal ON tasks (goal_id);  -- 按目标归集

CREATE INDEX IF NOT EXISTS idx_tasks_assignee ON tasks (assignee_agent_id);  -- 查某智能体的活

CREATE UNIQUE INDEX IF NOT EXISTS idx_tasks_idem ON tasks (idempotency_key);  -- 重复派发去重

CREATE INDEX IF NOT EXISTS idx_tasks_group ON tasks (parallel_group, status);  -- 查某并行组里哪些票还在跑（P1-067）

CREATE INDEX IF NOT EXISTS idx_tasks_terminal ON tasks (terminal_id);  -- 按终端反查它跑的是哪张票

CREATE TABLE IF NOT EXISTS receipts (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    operation_id TEXT NOT NULL,  -- 操作号，唯一
    task_id TEXT,  -- 关联任务
    kind TEXT NOT NULL,  -- `派工` / `认领` / `结算` / `交接`
    payload TEXT,  -- JSON：回执内容
    created_at INTEGER NOT NULL  -- 产生时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_receipts_operation ON receipts (operation_id);  -- 按操作号取回

CREATE TABLE IF NOT EXISTS leases (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    task_id TEXT NOT NULL,  -- 关联任务
    agent_id TEXT NOT NULL,  -- 持有智能体
    token TEXT NOT NULL,  -- 租约令牌，写操作时校验
    status TEXT NOT NULL DEFAULT '持有中',  -- `持有中` / `已释放` / `已过期`
    created_at INTEGER NOT NULL,  -- 获取时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    expires_at INTEGER,  -- 过期时间
    released_at INTEGER  -- 释放时间
);

CREATE INDEX IF NOT EXISTS idx_leases_task ON leases (task_id);  -- 查任务当前租约

CREATE INDEX IF NOT EXISTS idx_leases_agent ON leases (agent_id);  -- 查智能体持有

CREATE TABLE IF NOT EXISTS handoffs (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    task_id TEXT NOT NULL,  -- 关联任务
    from_agent_id TEXT,  -- 交出方
    to_agent_id TEXT,  -- 接手方
    mode TEXT NOT NULL DEFAULT '接管',  -- `接管` / `协作`
    payload TEXT NOT NULL,  -- JSON：交接片段
    result TEXT,  -- JSON：接手方产出
    status TEXT NOT NULL DEFAULT '待接手',  -- `待接手` / `已接手` / `已完成` / `已取消`
    idempotency_key TEXT,  -- 幂等键
    created_at INTEGER NOT NULL,  -- 交接时间
    accepted_at INTEGER,  -- 接手时间
    completed_at INTEGER  -- 完成时间
);

CREATE INDEX IF NOT EXISTS idx_handoffs_task ON handoffs (task_id);  -- 按任务查交接

CREATE INDEX IF NOT EXISTS idx_handoffs_status ON handoffs (status);  -- 待接手清单

CREATE TABLE IF NOT EXISTS delegation_requests (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    kind TEXT NOT NULL,  -- `派工` / `协作` / `上报` / `交接`
    requester_agent_id TEXT,  -- 发起方
    target_agent_id TEXT,  -- 目标方
    task_id TEXT,  -- 关联任务
    payload TEXT NOT NULL,  -- JSON：请求内容
    response TEXT,  -- JSON：回应
    status TEXT NOT NULL DEFAULT '待处理',  -- `待处理` / `已评估` / `已回复` / `已消费` / `已取消`
    idempotency_key TEXT,  -- 结果幂等消费
    created_at INTEGER NOT NULL,  -- 发起时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    responded_at INTEGER,  -- 回应时间
    consumed_at INTEGER  -- 消费时间
);

CREATE INDEX IF NOT EXISTS idx_delegation_target ON delegation_requests (target_agent_id, status);  -- 待处理清单

CREATE UNIQUE INDEX IF NOT EXISTS idx_delegation_idem ON delegation_requests (idempotency_key);  -- 结果消费去重

CREATE TABLE IF NOT EXISTS quota_ledger (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    quota_group TEXT NOT NULL,  -- 配额组
    agent_id TEXT,  -- 关联智能体
    task_id TEXT,  -- 关联任务
    entry_type TEXT NOT NULL,  -- `扣费` / `冲正` / `充值`
    amount INTEGER NOT NULL,  -- 数值，扣费为正、冲正为负
    balance_after INTEGER NOT NULL,  -- 记账后余额
    reason TEXT,  -- 原因
    idempotency_key TEXT,  -- 幂等键，防重复扣费
    created_at INTEGER NOT NULL  -- 记账时间
);

CREATE INDEX IF NOT EXISTS idx_quota_group ON quota_ledger (quota_group, created_at);  -- 算组余额

CREATE UNIQUE INDEX IF NOT EXISTS idx_quota_idem ON quota_ledger (idempotency_key);  -- 防重复记账

CREATE TABLE IF NOT EXISTS messages (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    terminal_id TEXT NOT NULL,  -- 目标终端
    direction TEXT NOT NULL DEFAULT '入',  -- `入`（投给终端）/ `出`（终端回的）
    channel TEXT NOT NULL DEFAULT '收件箱',  -- `收件箱` / `直接写流` / `回执` / `事件`
    body TEXT NOT NULL,  -- 正文
    status TEXT NOT NULL DEFAULT '待投',  -- `待投` / `已投` / `已确认` / `失败`
    attempts INTEGER NOT NULL DEFAULT 0,  -- 已尝试次数
    last_error TEXT,  -- 最近失败原因
    task_id TEXT,  -- 关联任务（派工结果同投一条）
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    delivered_at INTEGER,  -- 投递时间
    confirmed_at INTEGER  -- 确认时间
);

CREATE INDEX IF NOT EXISTS idx_messages_terminal ON messages (terminal_id, created_at);  -- 终端消息流

CREATE INDEX IF NOT EXISTS idx_messages_status ON messages (status);  -- 待重投扫描

CREATE TABLE IF NOT EXISTS inbox_registrations (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    terminal_id TEXT NOT NULL,  -- 终端
    agent_id TEXT,  -- 占用收件箱的智能体
    inbox_path TEXT,  -- herdr-core 收件箱路径
    status TEXT NOT NULL DEFAULT '已登记',  -- `已登记` / `已注销`
    created_at INTEGER NOT NULL,  -- 登记时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    released_at INTEGER  -- 注销时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_inbox_terminal ON inbox_registrations (terminal_id);  -- 一个终端一条有效登记

CREATE TABLE IF NOT EXISTS flow_definitions (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 流程名，唯一
    version INTEGER NOT NULL DEFAULT 1,  -- 定义版本
    format TEXT NOT NULL DEFAULT 'yaml',  -- 定义格式
    body TEXT NOT NULL,  -- YAML 原文
    steps TEXT NOT NULL,  -- JSON：解析后的步骤数组
    skill_refs TEXT,  -- JSON：步骤引用的技能路径与文件名，形如 `[{"步骤键":"出规格","技能路径":"/abs/path/SKILL.md"}]`（P1-066）
    parallel_groups TEXT,  -- JSON：并行分组声明，形如 `[{"组名":"并行实现","步骤键":["票1","票2"]}]`（P1-067）
    checksum TEXT NOT NULL,  -- 内容校验和，改定义时比对
    status TEXT NOT NULL DEFAULT '有效',  -- `草稿` / `有效` / `停用`
    path TEXT,  -- 落盘路径（P0-115 存放目录）
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_flowdefs_name ON flow_definitions (name);  -- 按名查流程

CREATE INDEX IF NOT EXISTS idx_flowdefs_status ON flow_definitions (status);  -- 列可用流程

CREATE TABLE IF NOT EXISTS flow_step_index (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    flow_definition_id TEXT NOT NULL,  -- 归属流程
    step_key TEXT NOT NULL,  -- 步骤键，流程内唯一
    step_index INTEGER NOT NULL,  -- 步骤序号
    step_type TEXT NOT NULL,  -- `命令` / `派工` / `审批` / `条件` / `脚本`
    name TEXT  -- 步骤显示名
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_stepindex_def ON flow_step_index (flow_definition_id, step_key);  -- 定义内步骤唯一

CREATE TABLE IF NOT EXISTS flow_runs (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    flow_definition_id TEXT NOT NULL,  -- 走的哪个定义
    session_id TEXT,  -- 归属会话
    goal_id TEXT,  -- 归属目标
    status TEXT NOT NULL DEFAULT '排队',  -- `排队` / `运行中` / `暂停` / `已完成` / `已失败` / `已取消`
    current_step_key TEXT,  -- 当前步骤键
    input TEXT,  -- JSON：运行入参
    error TEXT,  -- 失败原因
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    started_at INTEGER,  -- 开始时间
    ended_at INTEGER  -- 结束时间
);

CREATE INDEX IF NOT EXISTS idx_flowruns_def ON flow_runs (flow_definition_id);  -- 按定义查运行

CREATE INDEX IF NOT EXISTS idx_flowruns_status ON flow_runs (status);  -- 在跑与待跑

CREATE INDEX IF NOT EXISTS idx_flowruns_session ON flow_runs (session_id);  -- 按会话查

CREATE TABLE IF NOT EXISTS flow_steps (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    flow_run_id TEXT NOT NULL,  -- 归属运行
    step_key TEXT NOT NULL,  -- 步骤键
    step_index INTEGER NOT NULL,  -- 步骤序号
    step_type TEXT NOT NULL,  -- 同 flow_step_index.step_type
    skill_ref TEXT,  -- 本步引用的技能文件绝对路径，agent 自己读（P1-066）
    parallel_group TEXT,  -- 所属并行分组（P1-067）
    depends_on TEXT,  -- JSON：前驱步骤键数组（P1-067）
    task_id TEXT,  -- 派工步骤关联的任务票（P1-067）
    terminal_id TEXT,  -- 派工步骤开的终端（P1-067）
    session_id TEXT,  -- 派工步骤起的 codex 会话号，用于续跑与回查
    status TEXT NOT NULL DEFAULT '待执行',  -- `待执行` / `执行中` / `已完成` / `已跳过` / `已失败`
    attempt INTEGER NOT NULL DEFAULT 0,  -- 第几次尝试
    input TEXT,  -- JSON：入参
    output TEXT,  -- JSON：产出
    error TEXT,  -- 失败原因
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    started_at INTEGER,  -- 开始时间
    ended_at INTEGER  -- 结束时间
);

CREATE INDEX IF NOT EXISTS idx_flowsteps_run ON flow_steps (flow_run_id, step_key, attempt);  -- 查步骤历史

CREATE TABLE IF NOT EXISTS approvals (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    flow_run_id TEXT NOT NULL,  -- 归属运行
    flow_step_id TEXT,  -- 归属步骤
    gate_name TEXT NOT NULL,  -- 闸名
    risk TEXT,  -- 风险说明
    plan TEXT NOT NULL,  -- JSON：待批内容
    status TEXT NOT NULL DEFAULT '待批',  -- `待批` / `已放行` / `已拒绝`
    decided_by TEXT,  -- 决策者
    reason TEXT,  -- 决策理由
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    decided_at INTEGER  -- 决策时间
);

CREATE INDEX IF NOT EXISTS idx_approvals_status ON approvals (status);  -- 待批清单

CREATE INDEX IF NOT EXISTS idx_approvals_run ON approvals (flow_run_id);  -- 按运行查审批

CREATE TABLE IF NOT EXISTS turn_envelopes (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    session_id TEXT NOT NULL,  -- 归属会话
    agent_id TEXT,  -- 归属智能体
    task_id TEXT,  -- 关联任务
    context_scope TEXT NOT NULL,  -- JSON：允许进上下文的内容范围
    budget_limit INTEGER NOT NULL DEFAULT 0,  -- 预算上限（token 或轮次）
    budget_used INTEGER NOT NULL DEFAULT 0,  -- 已用预算
    status TEXT NOT NULL DEFAULT '进行中',  -- `进行中` / `已封口` / `已回退`
    fallback_note TEXT,  -- 阻塞时回退的原因
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    closed_at INTEGER  -- 封口时间
);

CREATE INDEX IF NOT EXISTS idx_envelopes_session ON turn_envelopes (session_id, created_at);  -- 会话内查回合

CREATE TABLE IF NOT EXISTS schedules (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 定时任务名，唯一
    flow_definition_id TEXT NOT NULL,  -- 到点触发哪条流程
    cron TEXT NOT NULL,  -- 触发表达式
    timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',  -- 时区
    is_enabled INTEGER NOT NULL DEFAULT 1,  -- 0/1
    next_run_at INTEGER,  -- 下次触发时间
    last_run_at INTEGER,  -- 上次触发时间
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_schedules_name ON schedules (name);  -- 按名查

CREATE INDEX IF NOT EXISTS idx_schedules_next ON schedules (is_enabled, next_run_at);  -- 调度器扫描

CREATE TABLE IF NOT EXISTS schedule_runs (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    schedule_id TEXT NOT NULL,  -- 归属定时任务
    flow_run_id TEXT,  -- 触发生成的运行
    trigger_type TEXT NOT NULL DEFAULT '定时',  -- `定时` / `手动`
    status TEXT NOT NULL DEFAULT '已触发',  -- `已触发` / `已失败`
    error TEXT,  -- 失败原因
    created_at INTEGER NOT NULL  -- 触发时间
);

CREATE INDEX IF NOT EXISTS idx_schedruns_schedule ON schedule_runs (schedule_id, created_at);  -- 按任务查触发历史

CREATE TABLE IF NOT EXISTS events (
    seq INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,  -- 主键，自增序号，全局有序
    id TEXT NOT NULL UNIQUE,  -- 事件唯一 id
    event_type TEXT NOT NULL,  -- 事件类型，如 `会话.创建` / `任务.结算`
    aggregate_type TEXT NOT NULL,  -- 聚合根类型 `会话` / `任务` / `流程运行` …
    aggregate_id TEXT NOT NULL,  -- 聚合根 id
    session_id TEXT,  -- 冗余会话 id，列表免联表
    project_id TEXT,  -- 冗余项目 id
    actor TEXT NOT NULL DEFAULT '系统',  -- 触发者
    payload TEXT NOT NULL,  -- JSON：事件载荷
    ts INTEGER NOT NULL  -- 事件时间
);

CREATE INDEX IF NOT EXISTS idx_events_agg ON events (aggregate_type, aggregate_id, seq);  -- 按对象回放

CREATE INDEX IF NOT EXISTS idx_events_type ON events (event_type, ts);  -- 按类型检索

CREATE INDEX IF NOT EXISTS idx_events_session ON events (session_id, seq);  -- 会话内顺序读（P0-032）

CREATE INDEX IF NOT EXISTS idx_events_project ON events (project_id, seq);  -- 迁移新增

CREATE TRIGGER IF NOT EXISTS "events_只追加_不许更新" BEFORE UPDATE ON events
BEGIN
    SELECT RAISE(ABORT, '事件表只追加，不允许更新');
END;

CREATE TRIGGER IF NOT EXISTS "events_只追加_不许删除" BEFORE DELETE ON events
BEGIN
    SELECT RAISE(ABORT, '事件表只追加，不允许删除');
END;

CREATE TABLE IF NOT EXISTS evidence (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    kind TEXT NOT NULL DEFAULT '结论',  -- `结论` / `建议` / `已验证`
    statement TEXT NOT NULL,  -- 证据陈述
    goal_id TEXT,  -- 归属目标
    task_id TEXT,  -- 归属任务
    flow_run_id TEXT,  -- 归属流程运行
    source_refs TEXT,  -- JSON：来源数组，含文件路径与行号
    verification_command TEXT,  -- 验收命令
    verification_status TEXT NOT NULL DEFAULT '未验证',  -- `未验证` / `通过` / `失败`
    created_at INTEGER NOT NULL,  -- 产生时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE INDEX IF NOT EXISTS idx_evidence_goal ON evidence (goal_id);  -- 目标证据包

CREATE INDEX IF NOT EXISTS idx_evidence_kind ON evidence (kind);  -- 按类筛选

CREATE TABLE IF NOT EXISTS diff_summaries (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 汇总组名称
    task_ids TEXT,  -- JSON：参与的 agent 任务号数组
    branch TEXT,  -- 产出所在分支
    base_ref TEXT,  -- 合并基准
    status TEXT NOT NULL DEFAULT '待看',  -- `待看` / `有冲突` / `已留言` / `已合并` / `已放弃`
    merged_at INTEGER,  -- 合并时间
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE INDEX IF NOT EXISTS idx_diff_summaries_status ON diff_summaries (status);  -- 列待处理汇总组

CREATE TABLE IF NOT EXISTS diff_comments (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    diff_id TEXT NOT NULL,  -- 所属汇总组
    block_key TEXT NOT NULL,  -- 块标识（文件路径 + 块序号）
    file_path TEXT,  -- 文件路径
    author TEXT NOT NULL,  -- 留言人（智能体名或人工）
    body TEXT NOT NULL,  -- 留言正文
    resolved INTEGER NOT NULL DEFAULT 0,  -- 是否已解决
    created_at INTEGER NOT NULL  -- 留言时间
);

CREATE INDEX IF NOT EXISTS idx_diff_comments_diff ON diff_comments (diff_id);  -- 按汇总组取留言

CREATE INDEX IF NOT EXISTS idx_diff_comments_block ON diff_comments (diff_id, block_key);  -- 按块取留言

CREATE TABLE IF NOT EXISTS run_history (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    session_id TEXT NOT NULL,  -- 归属会话
    task_id TEXT,  -- 归属任务
    agent_id TEXT,  -- 执行者
    summary TEXT,  -- 摘要
    artifact_path TEXT,  -- 产物路径
    artifact_size INTEGER NOT NULL DEFAULT 0,  -- 产物字节数
    trace_density REAL NOT NULL DEFAULT 0,  -- 轨迹密度，归因缺口用
    started_at INTEGER NOT NULL,  -- 开始时间
    ended_at INTEGER,  -- 结束时间
    duration_ms INTEGER NOT NULL DEFAULT 0  -- 耗时
);

CREATE INDEX IF NOT EXISTS idx_runhistory_session ON run_history (session_id, started_at);  -- 会话内查历史

CREATE INDEX IF NOT EXISTS idx_runhistory_task ON run_history (task_id);  -- 任务查历史

CREATE TABLE IF NOT EXISTS audit_logs (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    actor TEXT NOT NULL,  -- 操作者：令牌名、智能体名或 `本地`
    action TEXT NOT NULL,  -- 动作，如 `任务.删除`
    resource_type TEXT NOT NULL,  -- 资源类型
    resource_id TEXT,  -- 资源 id
    detail TEXT,  -- JSON：脱敏后的细节
    created_at INTEGER NOT NULL  -- 发生时间
);

CREATE INDEX IF NOT EXISTS idx_audit_actor ON audit_logs (actor, created_at);  -- 查某人的操作

CREATE INDEX IF NOT EXISTS idx_audit_resource ON audit_logs (resource_type, resource_id);  -- 查某对象的操作

CREATE TABLE IF NOT EXISTS alerts (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    kind TEXT NOT NULL,  -- `进度偏离` / `缺能力` / `其它`
    severity TEXT NOT NULL DEFAULT '提示',  -- `提示` / `警告`
    scope_type TEXT NOT NULL,  -- `任务` / `会话` / `智能体` / `流程运行`
    scope_id TEXT,  -- 作用域 id
    message TEXT NOT NULL,  -- 告警正文
    detail TEXT,  -- JSON：证据细节
    is_acknowledged INTEGER NOT NULL DEFAULT 0,  -- 0/1，是否已确认
    created_at INTEGER NOT NULL  -- 产生时间
);

CREATE INDEX IF NOT EXISTS idx_alerts_scope ON alerts (scope_type, scope_id, created_at);  -- 按对象查告警

CREATE TABLE IF NOT EXISTS monitor_polls (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    agent_id TEXT,  -- 被观测智能体
    terminal_id TEXT,  -- 被观测终端
    poll_kind TEXT NOT NULL,  -- `心跳` / `配额` / `可靠性`
    status TEXT NOT NULL DEFAULT '正常',  -- `正常` / `异常` / `超时`
    latency_ms INTEGER NOT NULL DEFAULT 0,  -- 延迟
    detail TEXT,  -- JSON：观测细节
    polled_at INTEGER NOT NULL  -- 观测时间
);

CREATE INDEX IF NOT EXISTS idx_polls_agent ON monitor_polls (agent_id, polled_at);  -- 按智能体查

CREATE TABLE IF NOT EXISTS projects (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 项目名，唯一
    root_path TEXT NOT NULL,  -- 项目根目录，唯一
    status TEXT NOT NULL DEFAULT '已注册',  -- `已注册` / `已归档`
    default_goal_id TEXT,  -- 默认目标
    created_at INTEGER NOT NULL,  -- 注册时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    last_opened_at INTEGER  -- 最近打开时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_projects_name ON projects (name);  -- 按名查项目

CREATE UNIQUE INDEX IF NOT EXISTS idx_projects_root ON projects (root_path);  -- 按路径查项目

CREATE TABLE IF NOT EXISTS registry_entries (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    kind TEXT NOT NULL,  -- `项目` / `目标` / `智能体` / `终端`
    key TEXT NOT NULL,  -- 查找键，唯一
    ref_id TEXT NOT NULL,  -- 指向的实体 id
    scope TEXT NOT NULL DEFAULT '全局',  -- `全局` / `项目`
    project_id TEXT,  -- 项目范围时的项目 id
    version INTEGER NOT NULL DEFAULT 1,  -- 条目版本
    payload TEXT,  -- JSON：附加信息
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_registry_key ON registry_entries (kind, key, scope, project_id);  -- 解析与回退

CREATE TABLE IF NOT EXISTS profiles (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 配置档名，唯一
    category TEXT,  -- 分类
    version TEXT NOT NULL,  -- 版本号
    source TEXT NOT NULL DEFAULT '内置',  -- `内置` / `名称` / `路径`
    path TEXT,  -- 落盘位置
    manifest TEXT,  -- JSON：清单
    checksum TEXT,  -- 内容校验和
    created_at INTEGER NOT NULL  -- 安装时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_name ON profiles (name);  -- 列表按名查

CREATE TABLE IF NOT EXISTS settings (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    scope TEXT NOT NULL DEFAULT '全局',  -- `全局` / `项目` / `会话`
    scope_id TEXT,  -- 项目或会话 id
    key TEXT NOT NULL,  -- 设置项名
    value TEXT,  -- 值，JSON 或文本
    value_type TEXT NOT NULL DEFAULT '文本',  -- `文本` / `数值` / `布尔` / `JSON` / `路径`
    is_secret INTEGER NOT NULL DEFAULT 0,  -- 0/1，敏感值写散列不写明文
    source TEXT NOT NULL DEFAULT '默认',  -- `默认` / `文件` / `环境变量` / `界面`
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_settings_key ON settings (scope, scope_id, key);  -- 一作用域一设置项

CREATE TABLE IF NOT EXISTS processes (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 进程名，唯一（`调度器` / `事件泵`）
    pid INTEGER,  -- 操作系统进程号
    role TEXT NOT NULL,  -- `调度器` / `事件泵` / `其它`
    status TEXT NOT NULL DEFAULT '运行中',  -- `运行中` / `已退出` / `异常` / `已清理`
    heartbeat_at INTEGER,  -- 心跳时间
    started_at INTEGER NOT NULL,  -- 启动时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    ended_at INTEGER  -- 退出时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_processes_name ON processes (name);  -- 按名找进程

CREATE INDEX IF NOT EXISTS idx_processes_status ON processes (status);  -- 孤儿清理扫描

CREATE TABLE IF NOT EXISTS tokens (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 令牌名，唯一
    token_hash TEXT NOT NULL,  -- 令牌散列，原文不落库
    scopes TEXT NOT NULL,  -- JSON：可碰的能力清单
    status TEXT NOT NULL DEFAULT '启用',  -- `启用` / `禁用`
    expires_at INTEGER,  -- 过期时间
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    last_used_at INTEGER  -- 最近使用时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_tokens_name ON tokens (name);  -- 按名找令牌

CREATE UNIQUE INDEX IF NOT EXISTS idx_tokens_hash ON tokens (token_hash);  -- 鉴权查令牌

CREATE TABLE IF NOT EXISTS skills (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 技能名，唯一
    version TEXT NOT NULL,  -- 版本
    source TEXT NOT NULL DEFAULT '本地',  -- `本地` / `目录` / `仓库`
    path TEXT NOT NULL,  -- 说明文件位置
    manifest TEXT,  -- JSON：技能清单
    host_surface TEXT,  -- 装到宿主的门面与斜杠命令（P1-046）
    status TEXT NOT NULL DEFAULT '已安装',  -- `已安装` / `已回收` / `校验失败`
    is_enabled INTEGER NOT NULL DEFAULT 1,  -- 0/1
    created_at INTEGER NOT NULL,  -- 安装时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_skills_name ON skills (name);  -- 按名查技能

CREATE TABLE IF NOT EXISTS capability_packages (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 包名，唯一
    kind TEXT NOT NULL DEFAULT '能力包',  -- `能力包` / `领域包`
    version TEXT NOT NULL,  -- 版本
    path TEXT NOT NULL,  -- 包位置
    manifest TEXT NOT NULL,  -- JSON：能力清单
    vocabulary TEXT,  -- JSON：语义词表
    api_version TEXT NOT NULL,  -- 接口版本
    status TEXT NOT NULL DEFAULT '可用',  -- `可用` / `不可用` / `校验失败`
    is_enabled INTEGER NOT NULL DEFAULT 1,  -- 0/1
    created_at INTEGER NOT NULL,  -- 注册时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_cappackages_name ON capability_packages (kind, name);  -- 按类按名查

CREATE TABLE IF NOT EXISTS plugins (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 插件名，唯一
    version TEXT NOT NULL,  -- 版本
    entry_point TEXT NOT NULL,  -- 入口
    hooks TEXT NOT NULL,  -- JSON：挂的事件钩子
    manifest TEXT,  -- JSON：插件清单
    api_version TEXT NOT NULL,  -- 与宿主协商的接口版本（P1-047）
    readiness TEXT NOT NULL DEFAULT '未检查',  -- `未检查` / `就绪` / `不就绪`（P1-048）
    status TEXT NOT NULL DEFAULT '已注册',  -- `已注册` / `校验失败` / `已卸载`
    is_enabled INTEGER NOT NULL DEFAULT 1,  -- 0/1
    created_at INTEGER NOT NULL,  -- 注册时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    uninstalled_at INTEGER  -- 卸载时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_plugins_name ON plugins (name);  -- 按名查插件

CREATE TABLE IF NOT EXISTS features (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    feature_code TEXT NOT NULL,  -- 功能编号，形如 `P0-001`，唯一
    title TEXT NOT NULL,  -- 功能名
    domain TEXT NOT NULL,  -- 所属域
    batch TEXT NOT NULL DEFAULT '第一批',  -- `第一批` / `第二批`
    requirement TEXT NOT NULL,  -- 需求描述
    acceptance_command TEXT NOT NULL,  -- 验收命令，退出码即结论（P0-096）
    status TEXT NOT NULL DEFAULT '未跑',  -- `未跑` / `通过` / `失败`
    last_run_id TEXT,  -- 最近一次验收运行
    last_exit_code INTEGER,  -- 最近退出码
    last_run_at INTEGER,  -- 最近运行时间
    created_at INTEGER NOT NULL,  -- 登记时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_features_code ON features (feature_code);  -- 按编号查

CREATE INDEX IF NOT EXISTS idx_features_status ON features (status);  -- 功能总览页过滤

CREATE TABLE IF NOT EXISTS verification_runs (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    feature_id TEXT NOT NULL,  -- 关联功能
    status TEXT NOT NULL,  -- `通过` / `失败`
    exit_code INTEGER NOT NULL,  -- 退出码
    stdout_digest TEXT,  -- 输出摘要
    stderr_digest TEXT,  -- 错误输出摘要
    duration_ms INTEGER NOT NULL DEFAULT 0,  -- 耗时
    gate_result TEXT,  -- `放行` / `拦住`（合并前门禁）
    commit_ref TEXT,  -- 对应的提交号
    started_at INTEGER NOT NULL,  -- 开始时间
    ended_at INTEGER  -- 结束时间
);

CREATE INDEX IF NOT EXISTS idx_verruns_feature ON verification_runs (feature_id, started_at);  -- 按功能查历史

CREATE TABLE IF NOT EXISTS smoke_profiles (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 档案名，唯一
    definition TEXT NOT NULL,  -- JSON：功能编号与命令数组
    is_required INTEGER NOT NULL DEFAULT 0,  -- 是否合并前必须
    created_at INTEGER NOT NULL,  -- 创建时间
    updated_at INTEGER NOT NULL  -- 最后变更时间
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_smoke_name ON smoke_profiles (name);  -- 按名查档案

CREATE TABLE IF NOT EXISTS metrics (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    name TEXT NOT NULL,  -- 指标名
    scope_type TEXT NOT NULL,  -- `会话` / `任务` / `智能体` / `终端` / `全局`
    scope_id TEXT,  -- 作用域 id
    value REAL NOT NULL,  -- 数值
    unit TEXT,  -- 单位
    window TEXT,  -- 聚合窗口
    recorded_at INTEGER NOT NULL  -- 记录时间
);

CREATE INDEX IF NOT EXISTS idx_metrics_name ON metrics (name, scope_type, scope_id, recorded_at);  -- 按指标查曲线

CREATE TABLE IF NOT EXISTS pull_request_reviews (
    id TEXT NOT NULL PRIMARY KEY,  -- 主键
    repo_path TEXT NOT NULL,  -- 仓库路径
    branch TEXT NOT NULL,  -- 分支名
    commit_ref TEXT NOT NULL,  -- 取证用的精确提交号
    base_commit TEXT,  -- 基线提交号
    status TEXT NOT NULL DEFAULT '排队',  -- `排队` / `评审中` / `已通过` / `已拒绝` / `已漂移`
    verdict TEXT,  -- 评审结论
    findings TEXT,  -- JSON：问题清单，含文件与行号
    fix_authorized INTEGER NOT NULL DEFAULT 0,  -- 0/1，是否授权一次安全修复
    rebuilt_from TEXT,  -- 漂移重建的来源提交
    created_at INTEGER NOT NULL,  -- 入队时间
    updated_at INTEGER NOT NULL,  -- 最后变更时间
    finished_at INTEGER  -- 完成时间
);

CREATE INDEX IF NOT EXISTS idx_prreviews_queue ON pull_request_reviews (repo_path, branch, status);  -- 评审队列

CREATE INDEX IF NOT EXISTS idx_prreviews_commit ON pull_request_reviews (commit_ref);  -- 按提交取证
"""

# 规格里的 46 张表
TABLE_NAMES = (
    "sessions",
    "terminals",
    "terminal_output_chunks",
    "terminal_questions",
    "agents",
    "agent_capabilities",
    "goals",
    "goal_revisions",
    "tasks",
    "receipts",
    "leases",
    "handoffs",
    "delegation_requests",
    "quota_ledger",
    "messages",
    "inbox_registrations",
    "flow_definitions",
    "flow_step_index",
    "flow_runs",
    "flow_steps",
    "approvals",
    "turn_envelopes",
    "schedules",
    "schedule_runs",
    "events",
    "evidence",
    "diff_summaries",
    "diff_comments",
    "run_history",
    "audit_logs",
    "alerts",
    "monitor_polls",
    "projects",
    "registry_entries",
    "profiles",
    "settings",
    "processes",
    "tokens",
    "skills",
    "capability_packages",
    "plugins",
    "features",
    "verification_runs",
    "smoke_profiles",
    "metrics",
    "pull_request_reviews",
)

# 规格里的 81 个索引
INDEX_NAMES = (
    "idx_sessions_name",
    "idx_sessions_status",
    "idx_sessions_goal",
    "idx_sessions_updated",
    "idx_terminals_session",
    "idx_terminals_status",
    "idx_terminals_name",
    "idx_chunks_terminal_seq",
    "idx_questions_terminal",
    "idx_agents_name",
    "idx_agents_session",
    "idx_agents_status",
    "idx_capabilities_agent",
    "idx_goals_project",
    "idx_goals_status",
    "idx_revisions_goal",
    "idx_tasks_status",
    "idx_tasks_goal",
    "idx_tasks_assignee",
    "idx_tasks_idem",
    "idx_tasks_group",
    "idx_tasks_terminal",
    "idx_receipts_operation",
    "idx_leases_task",
    "idx_leases_agent",
    "idx_handoffs_task",
    "idx_handoffs_status",
    "idx_delegation_target",
    "idx_delegation_idem",
    "idx_quota_group",
    "idx_quota_idem",
    "idx_messages_terminal",
    "idx_messages_status",
    "idx_inbox_terminal",
    "idx_flowdefs_name",
    "idx_flowdefs_status",
    "idx_stepindex_def",
    "idx_flowruns_def",
    "idx_flowruns_status",
    "idx_flowruns_session",
    "idx_flowsteps_run",
    "idx_approvals_status",
    "idx_approvals_run",
    "idx_envelopes_session",
    "idx_schedules_name",
    "idx_schedules_next",
    "idx_schedruns_schedule",
    "idx_events_agg",
    "idx_events_type",
    "idx_events_session",
    "idx_events_project",
    "idx_evidence_goal",
    "idx_evidence_kind",
    "idx_diff_summaries_status",
    "idx_diff_comments_diff",
    "idx_diff_comments_block",
    "idx_runhistory_session",
    "idx_runhistory_task",
    "idx_audit_actor",
    "idx_audit_resource",
    "idx_alerts_scope",
    "idx_polls_agent",
    "idx_projects_name",
    "idx_projects_root",
    "idx_registry_key",
    "idx_profiles_name",
    "idx_settings_key",
    "idx_processes_name",
    "idx_processes_status",
    "idx_tokens_name",
    "idx_tokens_hash",
    "idx_skills_name",
    "idx_cappackages_name",
    "idx_plugins_name",
    "idx_features_code",
    "idx_features_status",
    "idx_verruns_feature",
    "idx_smoke_name",
    "idx_metrics_name",
    "idx_prreviews_queue",
    "idx_prreviews_commit",
)


def create_schema(conn: sqlite3.Connection) -> None:
    """按当前结构建表，已存在的表与索引原样跳过。"""
    conn.executescript(SCHEMA_SQL)
