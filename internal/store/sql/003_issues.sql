-- 统一工单表（所有任务源归一后同表存放，来源字段区分）+ 全文检索虚表。
-- 列定义见 docs/规格-数据表.md · 三、关键列 · issues。
-- FTS 同步在写入路径（issues.go UpsertIssue）里手动做，不用触发器：
-- 迁移按分号拆分语句，触发器体内的分号会被误拆（migrate.go execStatements 的已知限制）。
CREATE TABLE IF NOT EXISTS issues (
    id            TEXT PRIMARY KEY,
    source        TEXT NOT NULL,
    project_id    TEXT,
    work_type     TEXT NOT NULL DEFAULT 'code',
    repo_url      TEXT NOT NULL DEFAULT '',
    identifier    TEXT NOT NULL,
    title         TEXT NOT NULL DEFAULT '',
    body          TEXT NOT NULL DEFAULT '',
    status        TEXT NOT NULL DEFAULT 'todo',
    labels        TEXT NOT NULL DEFAULT '[]',
    priority      INTEGER,
    assignee      TEXT NOT NULL DEFAULT '',
    url           TEXT NOT NULL DEFAULT '',
    extra         TEXT NOT NULL DEFAULT '{}',
    created_at    TEXT NOT NULL DEFAULT '',
    updated_at    TEXT NOT NULL DEFAULT '',
    first_seen_at TEXT NOT NULL,
    last_seen_at  TEXT NOT NULL,
    UNIQUE (source, identifier)
);
CREATE INDEX IF NOT EXISTS idx_issues_source_status ON issues (source, status);
CREATE INDEX IF NOT EXISTS idx_issues_repo_url ON issues (repo_url);
CREATE INDEX IF NOT EXISTS idx_issues_updated_at ON issues (updated_at);

-- trigram 分词：默认 unicode61 不切 CJK，查中文命中为 0（已实测）。
CREATE VIRTUAL TABLE IF NOT EXISTS issues_fts USING fts5 (
    id UNINDEXED,
    title,
    body,
    tokenize = 'trigram'
);
