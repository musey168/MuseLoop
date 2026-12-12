-- 产物快照索引 artifacts（#77）：门禁命令的 stdout / stderr / 退出码按 run_id + issue_id 落库，
-- 成功与失败都留痕（docs/规格-数据表.md · artifacts，保留期 90 天，清理归 #92/ADR 0016）。
-- 列取最小可用集：kind 区分来源（当前 gate），command 记录命令，stdout/stderr 分开存。
CREATE TABLE IF NOT EXISTS artifacts (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    run_id     TEXT NOT NULL DEFAULT '',
    issue_id   TEXT NOT NULL,
    kind       TEXT NOT NULL DEFAULT '',
    command    TEXT NOT NULL DEFAULT '',
    exit_code  INTEGER NOT NULL DEFAULT 0,
    stdout     TEXT NOT NULL DEFAULT '',
    stderr     TEXT NOT NULL DEFAULT '',
    created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_artifacts_run ON artifacts (run_id);
CREATE INDEX IF NOT EXISTS idx_artifacts_issue ON artifacts (issue_id, created_at);
