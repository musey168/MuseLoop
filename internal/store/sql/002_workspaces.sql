-- 工作区登记：每张票一个目录一个分支（issue #71）。
-- 目录本身由 git worktree 创建，本表只登记路径/源仓库/分支/状态，供查询与清理用。
CREATE TABLE IF NOT EXISTS workspaces (
    issue_id     TEXT PRIMARY KEY,
    path         TEXT NOT NULL,
    repo_path    TEXT NOT NULL,
    branch       TEXT NOT NULL,
    state        TEXT NOT NULL DEFAULT 'active',
    created_at   TEXT NOT NULL,
    last_used_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_workspaces_state ON workspaces (state);
