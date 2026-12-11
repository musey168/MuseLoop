-- 运行历史表 runs（#91）：一次 agent 回合一行，永久保留（docs/规格-数据表.md · runs）。
-- 运行历史不随工作区清理删除（#92 只清工作区目录），与 ADR 0016 的旧说法冲突时以数据表与本票为准。
-- 列定义见 docs/规格-数据表.md。
CREATE TABLE IF NOT EXISTS runs (
    id          TEXT PRIMARY KEY,
    issue_id    TEXT NOT NULL,
    project_id  TEXT NOT NULL DEFAULT '',
    attempt     INTEGER NOT NULL DEFAULT 1,
    role        TEXT NOT NULL DEFAULT '',
    thread_id   TEXT NOT NULL DEFAULT '',
    status      TEXT NOT NULL,
    started_at  TEXT NOT NULL,
    finished_at TEXT NOT NULL DEFAULT '',
    model       TEXT NOT NULL DEFAULT '',
    workspace   TEXT NOT NULL DEFAULT '',
    exit_reason TEXT NOT NULL DEFAULT '',
    cost_usd    REAL NOT NULL DEFAULT 0,
    cost_cny    REAL NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_runs_issue ON runs (issue_id, started_at);
CREATE INDEX IF NOT EXISTS idx_runs_status ON runs (status);

-- 事件按运行归集：#91 给 run_events 补 run_id（只增不改）。老数据 run_id 为空，仍按 issue_id 可查。
ALTER TABLE run_events ADD COLUMN run_id TEXT NOT NULL DEFAULT '';
CREATE INDEX IF NOT EXISTS idx_run_events_run ON run_events (run_id, id);
