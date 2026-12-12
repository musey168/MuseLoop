-- 项目实体（#175）：一个引擎管 N 个项目。项目只归档不删除，标识创建后不可改、不可复用。
-- 列定义见 docs/规格-数据表.md · projects / project_repos。
CREATE TABLE IF NOT EXISTS projects (
    id               TEXT PRIMARY KEY,
    name             TEXT NOT NULL DEFAULT '',
    description      TEXT NOT NULL DEFAULT '',
    default_repo_url TEXT NOT NULL DEFAULT '',
    workflow         TEXT NOT NULL DEFAULT '',
    budget           TEXT NOT NULL DEFAULT '{}',
    max_concurrent   INTEGER NOT NULL DEFAULT 0,
    workspace_root   TEXT NOT NULL DEFAULT '',
    state            TEXT NOT NULL DEFAULT 'active',
    archived_at      TEXT,
    created_at       TEXT NOT NULL,
    updated_at       TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_projects_state ON projects (state);
CREATE TABLE IF NOT EXISTS project_repos (
    project_id TEXT NOT NULL,
    repo_url   TEXT NOT NULL,
    path       TEXT NOT NULL,
    role       TEXT NOT NULL DEFAULT 'default',
    created_at TEXT NOT NULL,
    PRIMARY KEY (project_id, repo_url)
);
CREATE INDEX IF NOT EXISTS idx_project_repos_repo_url ON project_repos (repo_url);
