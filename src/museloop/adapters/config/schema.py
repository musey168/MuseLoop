"""状态库建表语句。

表结构逐条照 `docs/规格-数据表.md` 的 46 张表定义生成：字段名、类型、可空与默认值
都取自规格；索引同样照规格列出（80 条）。

迁移器（`adapters/db/`）负责后续版本升级，这里只负责「建出全部表」。
一致性由 `tests/integration/test_表结构一致.py` 守住：那份测试直接解析规格文档
逐列逐索引比对。
"""

from __future__ import annotations

建表语句 = """
CREATE TABLE IF NOT EXISTS "sessions" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '运行中',
    "goal_id" TEXT,
    "backend" TEXT NOT NULL DEFAULT 'herdr-core',
    "herdr_session" TEXT,
    "workspace_path" TEXT NOT NULL,
    "description" TEXT,
    "acceptance_criteria" TEXT,
    "target_status" TEXT NOT NULL DEFAULT '未启动',
    "current_state" TEXT,
    "is_archived" INTEGER NOT NULL DEFAULT 0,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "closed_at" INTEGER,
    "last_seen_at" INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_sessions_name" ON "sessions" ("name");

CREATE INDEX IF NOT EXISTS "idx_sessions_status" ON "sessions" ("status");

CREATE INDEX IF NOT EXISTS "idx_sessions_goal" ON "sessions" ("goal_id");

CREATE INDEX IF NOT EXISTS "idx_sessions_updated" ON "sessions" ("updated_at");

CREATE TABLE IF NOT EXISTS "terminals" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "session_id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "provider" TEXT NOT NULL DEFAULT 'codex',
    "status" TEXT NOT NULL DEFAULT '启动中',
    "herdr_terminal" TEXT,
    "cwd" TEXT NOT NULL,
    "is_dedicated" INTEGER NOT NULL DEFAULT 0,
    "description" TEXT,
    "exit_code" INTEGER,
    "buffer_from_seq" INTEGER NOT NULL DEFAULT 0,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "last_output_at" INTEGER,
    "exited_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_terminals_session" ON "terminals" ("session_id");

CREATE INDEX IF NOT EXISTS "idx_terminals_status" ON "terminals" ("status");

CREATE INDEX IF NOT EXISTS "idx_terminals_name" ON "terminals" ("name");

CREATE TABLE IF NOT EXISTS "terminal_output_chunks" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "terminal_id" TEXT NOT NULL,
    "seq" INTEGER NOT NULL,
    "direction" TEXT NOT NULL DEFAULT '输出',
    "payload" TEXT NOT NULL,
    "byte_size" INTEGER NOT NULL,
    "created_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_chunks_terminal_seq" ON "terminal_output_chunks" ("terminal_id", "seq");

CREATE TABLE IF NOT EXISTS "terminal_questions" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "terminal_id" TEXT NOT NULL,
    "question" TEXT NOT NULL,
    "options" TEXT,
    "answer" TEXT,
    "status" TEXT NOT NULL DEFAULT '待回答',
    "context_ref" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "answered_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_questions_terminal" ON "terminal_questions" ("terminal_id", "status");

CREATE TABLE IF NOT EXISTS "agents" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "terminal_id" TEXT NOT NULL,
    "session_id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "host_type" TEXT NOT NULL DEFAULT 'codex',
    "status" TEXT NOT NULL DEFAULT '待命',
    "model" TEXT,
    "quota_group" TEXT,
    "space_label" TEXT,
    "capability" TEXT,
    "last_heartbeat_at" INTEGER,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "ended_at" INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_agents_name" ON "agents" ("name");

CREATE INDEX IF NOT EXISTS "idx_agents_session" ON "agents" ("session_id");

CREATE INDEX IF NOT EXISTS "idx_agents_status" ON "agents" ("status");

CREATE TABLE IF NOT EXISTS "agent_capabilities" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "agent_id" TEXT NOT NULL,
    "capability" TEXT NOT NULL,
    "value" TEXT,
    "source" TEXT NOT NULL DEFAULT '实测',
    "observed_at" INTEGER,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_capabilities_agent" ON "agent_capabilities" ("agent_id", "capability");

CREATE TABLE IF NOT EXISTS "goals" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "project_id" TEXT,
    "name" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '进行中',
    "direction" TEXT,
    "acceptance_criteria" TEXT,
    "progress" REAL NOT NULL DEFAULT 0,
    "revision" INTEGER NOT NULL DEFAULT 1,
    "risk_note" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "achieved_at" INTEGER,
    "archived_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_goals_project" ON "goals" ("project_id");

CREATE INDEX IF NOT EXISTS "idx_goals_status" ON "goals" ("status");

CREATE TABLE IF NOT EXISTS "goal_revisions" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "goal_id" TEXT NOT NULL,
    "revision" INTEGER NOT NULL,
    "proposed_direction" TEXT NOT NULL,
    "rationale" TEXT,
    "conflict_with" TEXT,
    "status" TEXT NOT NULL DEFAULT '待决',
    "decided_by" TEXT,
    "created_at" INTEGER NOT NULL,
    "decided_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_revisions_goal" ON "goal_revisions" ("goal_id");

CREATE TABLE IF NOT EXISTS "tasks" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "goal_id" TEXT,
    "session_id" TEXT,
    "parent_task_id" TEXT,
    "title" TEXT NOT NULL,
    "detail" TEXT,
    "skill_ref" TEXT,
    "parallel_group" TEXT,
    "depends_on" TEXT,
    "blocked_by" TEXT,
    "terminal_id" TEXT,
    "evidence_refs" TEXT,
    "status" TEXT NOT NULL DEFAULT '待认领',
    "priority" INTEGER NOT NULL DEFAULT 50,
    "assignee_agent_id" TEXT,
    "lease_id" TEXT,
    "idempotency_key" TEXT,
    "progress" TEXT,
    "result" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "claimed_at" INTEGER,
    "submitted_at" INTEGER,
    "settled_at" INTEGER,
    "cancelled_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_tasks_status" ON "tasks" ("status");

CREATE INDEX IF NOT EXISTS "idx_tasks_goal" ON "tasks" ("goal_id");

CREATE INDEX IF NOT EXISTS "idx_tasks_assignee" ON "tasks" ("assignee_agent_id");

CREATE UNIQUE INDEX IF NOT EXISTS "idx_tasks_idem" ON "tasks" ("idempotency_key");

CREATE INDEX IF NOT EXISTS "idx_tasks_group" ON "tasks" ("parallel_group", "status");

CREATE INDEX IF NOT EXISTS "idx_tasks_terminal" ON "tasks" ("terminal_id");

CREATE TABLE IF NOT EXISTS "receipts" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "operation_id" TEXT NOT NULL,
    "task_id" TEXT,
    "kind" TEXT NOT NULL,
    "payload" TEXT,
    "created_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_receipts_operation" ON "receipts" ("operation_id");

CREATE TABLE IF NOT EXISTS "leases" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "task_id" TEXT NOT NULL,
    "agent_id" TEXT NOT NULL,
    "token" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '持有中',
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "expires_at" INTEGER,
    "released_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_leases_task" ON "leases" ("task_id");

CREATE INDEX IF NOT EXISTS "idx_leases_agent" ON "leases" ("agent_id");

CREATE TABLE IF NOT EXISTS "handoffs" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "task_id" TEXT NOT NULL,
    "from_agent_id" TEXT,
    "to_agent_id" TEXT,
    "mode" TEXT NOT NULL DEFAULT '接管',
    "payload" TEXT NOT NULL,
    "result" TEXT,
    "status" TEXT NOT NULL DEFAULT '待接手',
    "idempotency_key" TEXT,
    "created_at" INTEGER NOT NULL,
    "accepted_at" INTEGER,
    "completed_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_handoffs_task" ON "handoffs" ("task_id");

CREATE INDEX IF NOT EXISTS "idx_handoffs_status" ON "handoffs" ("status");

CREATE TABLE IF NOT EXISTS "delegation_requests" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "kind" TEXT NOT NULL,
    "requester_agent_id" TEXT,
    "target_agent_id" TEXT,
    "task_id" TEXT,
    "payload" TEXT NOT NULL,
    "response" TEXT,
    "status" TEXT NOT NULL DEFAULT '待处理',
    "idempotency_key" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "responded_at" INTEGER,
    "consumed_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_delegation_target" ON "delegation_requests" ("target_agent_id", "status");

CREATE UNIQUE INDEX IF NOT EXISTS "idx_delegation_idem" ON "delegation_requests" ("idempotency_key");

CREATE TABLE IF NOT EXISTS "quota_ledger" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "quota_group" TEXT NOT NULL,
    "agent_id" TEXT,
    "task_id" TEXT,
    "entry_type" TEXT NOT NULL,
    "amount" INTEGER NOT NULL,
    "balance_after" INTEGER NOT NULL,
    "reason" TEXT,
    "idempotency_key" TEXT,
    "created_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_quota_group" ON "quota_ledger" ("quota_group", "created_at");

CREATE UNIQUE INDEX IF NOT EXISTS "idx_quota_idem" ON "quota_ledger" ("idempotency_key");

CREATE TABLE IF NOT EXISTS "messages" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "terminal_id" TEXT NOT NULL,
    "direction" TEXT NOT NULL DEFAULT '入',
    "channel" TEXT NOT NULL DEFAULT '收件箱',
    "body" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '待投',
    "attempts" INTEGER NOT NULL DEFAULT 0,
    "last_error" TEXT,
    "task_id" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "delivered_at" INTEGER,
    "confirmed_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_messages_terminal" ON "messages" ("terminal_id", "created_at");

CREATE INDEX IF NOT EXISTS "idx_messages_status" ON "messages" ("status");

CREATE TABLE IF NOT EXISTS "inbox_registrations" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "terminal_id" TEXT NOT NULL,
    "agent_id" TEXT,
    "inbox_path" TEXT,
    "status" TEXT NOT NULL DEFAULT '已登记',
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "released_at" INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_inbox_terminal" ON "inbox_registrations" ("terminal_id");

CREATE TABLE IF NOT EXISTS "flow_definitions" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "version" INTEGER NOT NULL DEFAULT 1,
    "format" TEXT NOT NULL DEFAULT 'yaml',
    "body" TEXT NOT NULL,
    "steps" TEXT NOT NULL,
    "skill_refs" TEXT,
    "parallel_groups" TEXT,
    "checksum" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '有效',
    "path" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_flowdefs_name" ON "flow_definitions" ("name");

CREATE INDEX IF NOT EXISTS "idx_flowdefs_status" ON "flow_definitions" ("status");

CREATE TABLE IF NOT EXISTS "flow_step_index" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "flow_definition_id" TEXT NOT NULL,
    "step_key" TEXT NOT NULL,
    "step_index" INTEGER NOT NULL,
    "step_type" TEXT NOT NULL,
    "name" TEXT
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_stepindex_def" ON "flow_step_index" ("flow_definition_id", "step_key");

CREATE TABLE IF NOT EXISTS "flow_runs" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "flow_definition_id" TEXT NOT NULL,
    "session_id" TEXT,
    "goal_id" TEXT,
    "status" TEXT NOT NULL DEFAULT '排队',
    "current_step_key" TEXT,
    "input" TEXT,
    "error" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "started_at" INTEGER,
    "ended_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_flowruns_def" ON "flow_runs" ("flow_definition_id");

CREATE INDEX IF NOT EXISTS "idx_flowruns_status" ON "flow_runs" ("status");

CREATE INDEX IF NOT EXISTS "idx_flowruns_session" ON "flow_runs" ("session_id");

CREATE TABLE IF NOT EXISTS "flow_steps" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "flow_run_id" TEXT NOT NULL,
    "step_key" TEXT NOT NULL,
    "step_index" INTEGER NOT NULL,
    "step_type" TEXT NOT NULL,
    "skill_ref" TEXT,
    "parallel_group" TEXT,
    "depends_on" TEXT,
    "task_id" TEXT,
    "terminal_id" TEXT,
    "session_id" TEXT,
    "status" TEXT NOT NULL DEFAULT '待执行',
    "attempt" INTEGER NOT NULL DEFAULT 0,
    "input" TEXT,
    "output" TEXT,
    "error" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "started_at" INTEGER,
    "ended_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_flowsteps_run" ON "flow_steps" ("flow_run_id", "step_key", "attempt");

CREATE TABLE IF NOT EXISTS "approvals" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "flow_run_id" TEXT NOT NULL,
    "flow_step_id" TEXT,
    "gate_name" TEXT NOT NULL,
    "risk" TEXT,
    "plan" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '待批',
    "decided_by" TEXT,
    "reason" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "decided_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_approvals_status" ON "approvals" ("status");

CREATE INDEX IF NOT EXISTS "idx_approvals_run" ON "approvals" ("flow_run_id");

CREATE TABLE IF NOT EXISTS "turn_envelopes" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "session_id" TEXT NOT NULL,
    "agent_id" TEXT,
    "task_id" TEXT,
    "context_scope" TEXT NOT NULL,
    "budget_limit" INTEGER NOT NULL DEFAULT 0,
    "budget_used" INTEGER NOT NULL DEFAULT 0,
    "status" TEXT NOT NULL DEFAULT '进行中',
    "fallback_note" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "closed_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_envelopes_session" ON "turn_envelopes" ("session_id", "created_at");

CREATE TABLE IF NOT EXISTS "schedules" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "flow_definition_id" TEXT NOT NULL,
    "cron" TEXT NOT NULL,
    "timezone" TEXT NOT NULL DEFAULT 'Asia/Shanghai',
    "is_enabled" INTEGER NOT NULL DEFAULT 1,
    "next_run_at" INTEGER,
    "last_run_at" INTEGER,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_schedules_name" ON "schedules" ("name");

CREATE INDEX IF NOT EXISTS "idx_schedules_next" ON "schedules" ("is_enabled", "next_run_at");

CREATE TABLE IF NOT EXISTS "schedule_runs" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "schedule_id" TEXT NOT NULL,
    "flow_run_id" TEXT,
    "trigger_type" TEXT NOT NULL DEFAULT '定时',
    "status" TEXT NOT NULL DEFAULT '已触发',
    "error" TEXT,
    "created_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_schedruns_schedule" ON "schedule_runs" ("schedule_id", "created_at");

CREATE TABLE IF NOT EXISTS "events" (
    "seq" INTEGER NOT NULL,
    "id" TEXT NOT NULL,
    "event_type" TEXT NOT NULL,
    "aggregate_type" TEXT NOT NULL,
    "aggregate_id" TEXT NOT NULL,
    "session_id" TEXT,
    "project_id" TEXT,
    "actor" TEXT NOT NULL DEFAULT '系统',
    "payload" TEXT NOT NULL,
    "ts" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_events_agg" ON "events" ("aggregate_type", "aggregate_id", "seq");

CREATE INDEX IF NOT EXISTS "idx_events_type" ON "events" ("event_type", "ts");

CREATE INDEX IF NOT EXISTS "idx_events_session" ON "events" ("session_id", "seq");

CREATE TABLE IF NOT EXISTS "evidence" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "kind" TEXT NOT NULL DEFAULT '结论',
    "statement" TEXT NOT NULL,
    "goal_id" TEXT,
    "task_id" TEXT,
    "flow_run_id" TEXT,
    "source_refs" TEXT,
    "verification_command" TEXT,
    "verification_status" TEXT NOT NULL DEFAULT '未验证',
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_evidence_goal" ON "evidence" ("goal_id");

CREATE INDEX IF NOT EXISTS "idx_evidence_kind" ON "evidence" ("kind");

CREATE TABLE IF NOT EXISTS "diff_summaries" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "task_ids" TEXT,
    "branch" TEXT,
    "base_ref" TEXT,
    "status" TEXT NOT NULL DEFAULT '待看',
    "merged_at" INTEGER,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_diff_summaries_status" ON "diff_summaries" ("status");

CREATE TABLE IF NOT EXISTS "diff_comments" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "diff_id" TEXT NOT NULL,
    "block_key" TEXT NOT NULL,
    "file_path" TEXT,
    "author" TEXT NOT NULL,
    "body" TEXT NOT NULL,
    "resolved" INTEGER NOT NULL DEFAULT 0,
    "created_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_diff_comments_diff" ON "diff_comments" ("diff_id");

CREATE INDEX IF NOT EXISTS "idx_diff_comments_block" ON "diff_comments" ("diff_id", "block_key");

CREATE TABLE IF NOT EXISTS "run_history" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "session_id" TEXT NOT NULL,
    "task_id" TEXT,
    "agent_id" TEXT,
    "summary" TEXT,
    "artifact_path" TEXT,
    "artifact_size" INTEGER NOT NULL DEFAULT 0,
    "trace_density" REAL NOT NULL DEFAULT 0,
    "started_at" INTEGER NOT NULL,
    "ended_at" INTEGER,
    "duration_ms" INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS "idx_runhistory_session" ON "run_history" ("session_id", "started_at");

CREATE INDEX IF NOT EXISTS "idx_runhistory_task" ON "run_history" ("task_id");

CREATE TABLE IF NOT EXISTS "audit_logs" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "actor" TEXT NOT NULL,
    "action" TEXT NOT NULL,
    "resource_type" TEXT NOT NULL,
    "resource_id" TEXT,
    "detail" TEXT,
    "created_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_audit_actor" ON "audit_logs" ("actor", "created_at");

CREATE INDEX IF NOT EXISTS "idx_audit_resource" ON "audit_logs" ("resource_type", "resource_id");

CREATE TABLE IF NOT EXISTS "alerts" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "kind" TEXT NOT NULL,
    "severity" TEXT NOT NULL DEFAULT '提示',
    "scope_type" TEXT NOT NULL,
    "scope_id" TEXT,
    "message" TEXT NOT NULL,
    "detail" TEXT,
    "is_acknowledged" INTEGER NOT NULL DEFAULT 0,
    "created_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_alerts_scope" ON "alerts" ("scope_type", "scope_id", "created_at");

CREATE TABLE IF NOT EXISTS "monitor_polls" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "agent_id" TEXT,
    "terminal_id" TEXT,
    "poll_kind" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '正常',
    "latency_ms" INTEGER NOT NULL DEFAULT 0,
    "detail" TEXT,
    "polled_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_polls_agent" ON "monitor_polls" ("agent_id", "polled_at");

CREATE TABLE IF NOT EXISTS "projects" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "root_path" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '已注册',
    "default_goal_id" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "last_opened_at" INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_projects_name" ON "projects" ("name");

CREATE UNIQUE INDEX IF NOT EXISTS "idx_projects_root" ON "projects" ("root_path");

CREATE TABLE IF NOT EXISTS "registry_entries" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "kind" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "ref_id" TEXT NOT NULL,
    "scope" TEXT NOT NULL DEFAULT '全局',
    "project_id" TEXT,
    "version" INTEGER NOT NULL DEFAULT 1,
    "payload" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_registry_key" ON "registry_entries" ("kind", "key", "scope", "project_id");

CREATE TABLE IF NOT EXISTS "profiles" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "category" TEXT,
    "version" TEXT NOT NULL,
    "source" TEXT NOT NULL DEFAULT '内置',
    "path" TEXT,
    "manifest" TEXT,
    "checksum" TEXT,
    "created_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_profiles_name" ON "profiles" ("name");

CREATE TABLE IF NOT EXISTS "settings" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "scope" TEXT NOT NULL DEFAULT '全局',
    "scope_id" TEXT,
    "key" TEXT NOT NULL,
    "value" TEXT,
    "value_type" TEXT NOT NULL DEFAULT '文本',
    "is_secret" INTEGER NOT NULL DEFAULT 0,
    "source" TEXT NOT NULL DEFAULT '默认',
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_settings_key" ON "settings" ("scope", "scope_id", "key");

CREATE TABLE IF NOT EXISTS "processes" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "pid" INTEGER,
    "role" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '运行中',
    "heartbeat_at" INTEGER,
    "started_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "ended_at" INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_processes_name" ON "processes" ("name");

CREATE INDEX IF NOT EXISTS "idx_processes_status" ON "processes" ("status");

CREATE TABLE IF NOT EXISTS "tokens" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "token_hash" TEXT NOT NULL,
    "scopes" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '启用',
    "expires_at" INTEGER,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "last_used_at" INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_tokens_name" ON "tokens" ("name");

CREATE UNIQUE INDEX IF NOT EXISTS "idx_tokens_hash" ON "tokens" ("token_hash");

CREATE TABLE IF NOT EXISTS "skills" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "version" TEXT NOT NULL,
    "source" TEXT NOT NULL DEFAULT '本地',
    "path" TEXT NOT NULL,
    "manifest" TEXT,
    "host_surface" TEXT,
    "status" TEXT NOT NULL DEFAULT '已安装',
    "is_enabled" INTEGER NOT NULL DEFAULT 1,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_skills_name" ON "skills" ("name");

CREATE TABLE IF NOT EXISTS "capability_packages" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "kind" TEXT NOT NULL DEFAULT '能力包',
    "version" TEXT NOT NULL,
    "path" TEXT NOT NULL,
    "manifest" TEXT NOT NULL,
    "vocabulary" TEXT,
    "api_version" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '可用',
    "is_enabled" INTEGER NOT NULL DEFAULT 1,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_cappackages_name" ON "capability_packages" ("kind", "name");

CREATE TABLE IF NOT EXISTS "plugins" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "version" TEXT NOT NULL,
    "entry_point" TEXT NOT NULL,
    "hooks" TEXT NOT NULL,
    "manifest" TEXT,
    "api_version" TEXT NOT NULL,
    "readiness" TEXT NOT NULL DEFAULT '未检查',
    "status" TEXT NOT NULL DEFAULT '已注册',
    "is_enabled" INTEGER NOT NULL DEFAULT 1,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "uninstalled_at" INTEGER
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_plugins_name" ON "plugins" ("name");

CREATE TABLE IF NOT EXISTS "features" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "feature_code" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "domain" TEXT NOT NULL,
    "batch" TEXT NOT NULL DEFAULT '第一批',
    "requirement" TEXT NOT NULL,
    "acceptance_command" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT '未跑',
    "last_run_id" TEXT,
    "last_exit_code" INTEGER,
    "last_run_at" INTEGER,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_features_code" ON "features" ("feature_code");

CREATE INDEX IF NOT EXISTS "idx_features_status" ON "features" ("status");

CREATE TABLE IF NOT EXISTS "verification_runs" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "feature_id" TEXT NOT NULL,
    "status" TEXT NOT NULL,
    "exit_code" INTEGER NOT NULL,
    "stdout_digest" TEXT,
    "stderr_digest" TEXT,
    "duration_ms" INTEGER NOT NULL DEFAULT 0,
    "gate_result" TEXT,
    "commit_ref" TEXT,
    "started_at" INTEGER NOT NULL,
    "ended_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_verruns_feature" ON "verification_runs" ("feature_id", "started_at");

CREATE TABLE IF NOT EXISTS "smoke_profiles" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "definition" TEXT NOT NULL,
    "is_required" INTEGER NOT NULL DEFAULT 0,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS "idx_smoke_name" ON "smoke_profiles" ("name");

CREATE TABLE IF NOT EXISTS "metrics" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "name" TEXT NOT NULL,
    "scope_type" TEXT NOT NULL,
    "scope_id" TEXT,
    "value" REAL NOT NULL,
    "unit" TEXT,
    "window" TEXT,
    "recorded_at" INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_metrics_name" ON "metrics" ("name", "scope_type", "scope_id", "recorded_at");

CREATE TABLE IF NOT EXISTS "pull_request_reviews" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "repo_path" TEXT NOT NULL,
    "branch" TEXT NOT NULL,
    "commit_ref" TEXT NOT NULL,
    "base_commit" TEXT,
    "status" TEXT NOT NULL DEFAULT '排队',
    "verdict" TEXT,
    "findings" TEXT,
    "fix_authorized" INTEGER NOT NULL DEFAULT 0,
    "rebuilt_from" TEXT,
    "created_at" INTEGER NOT NULL,
    "updated_at" INTEGER NOT NULL,
    "finished_at" INTEGER
);

CREATE INDEX IF NOT EXISTS "idx_prreviews_queue" ON "pull_request_reviews" ("repo_path", "branch", "status");

CREATE INDEX IF NOT EXISTS "idx_prreviews_commit" ON "pull_request_reviews" ("commit_ref");
"""
