-- 运行事件：本票只落"租约回收"一种事件，供过期回收可回查（#69）。
-- #91（运行历史）会在此基础上补 run_id 关联、更细事件类型与保留期清理；本表列只增不改。
CREATE TABLE IF NOT EXISTS run_events (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    issue_id   TEXT NOT NULL,
    kind       TEXT NOT NULL,
    message    TEXT NOT NULL DEFAULT '',
    data       TEXT NOT NULL DEFAULT '{}',
    created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_run_events_issue ON run_events (issue_id, created_at);
