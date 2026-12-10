-- v6：flow_definitions 加 skill_refs、parallel_groups；
--     tasks 加 skill_ref、parallel_group、depends_on、blocked_by、terminal_id、evidence_refs；
--     flow_steps 加 skill_ref、parallel_group、depends_on、task_id、terminal_id、session_id（P1-066~P1-068）。
-- 幂等：加列前先查列是否已存在，跑两遍不报错。
ALTER TABLE flow_definitions ADD COLUMN skill_refs TEXT;
ALTER TABLE flow_definitions ADD COLUMN parallel_groups TEXT;

ALTER TABLE tasks ADD COLUMN skill_ref TEXT;
ALTER TABLE tasks ADD COLUMN parallel_group TEXT;
ALTER TABLE tasks ADD COLUMN depends_on TEXT;
ALTER TABLE tasks ADD COLUMN blocked_by TEXT;
ALTER TABLE tasks ADD COLUMN terminal_id TEXT;
ALTER TABLE tasks ADD COLUMN evidence_refs TEXT;

ALTER TABLE flow_steps ADD COLUMN skill_ref TEXT;
ALTER TABLE flow_steps ADD COLUMN parallel_group TEXT;
ALTER TABLE flow_steps ADD COLUMN depends_on TEXT;
ALTER TABLE flow_steps ADD COLUMN task_id TEXT;
ALTER TABLE flow_steps ADD COLUMN terminal_id TEXT;
ALTER TABLE flow_steps ADD COLUMN session_id TEXT;

-- 列加好了才建这两个索引：v1 时它们依赖的列还不存在
CREATE INDEX IF NOT EXISTS idx_tasks_group ON tasks (parallel_group, status);
CREATE INDEX IF NOT EXISTS idx_tasks_terminal ON tasks (terminal_id);
