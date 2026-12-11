-- codex 线程与工单的映射（#73）：会话身份 = 线程 ID。列定义见 docs/规格-数据表.md · sessions。
-- state='lost' 表示 resume 后校验发现 turns 为空、上下文已丢（ADR 0004）；永久保留。
CREATE TABLE IF NOT EXISTS sessions (
    thread_id  TEXT PRIMARY KEY,
    issue_id   TEXT NOT NULL,
    attempt    INTEGER NOT NULL DEFAULT 1,
    codex_home TEXT NOT NULL DEFAULT '',
    state      TEXT NOT NULL DEFAULT 'live',
    created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_sessions_issue ON sessions (issue_id);
