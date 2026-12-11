-- 成本账本表 costs（#89）：一次计价一行，永久保留（docs/规格-数据表.md · costs）。
-- 用版本 010 而非 009：009 留给 #91 运行历史（runs），两票并行不撞迁移号。
-- 每条记录写明当时用的价格表版本 pricing_version，历史成本可复算（ADR 0015）。
-- project_id 落账时从工单继承并固化，之后不随工单改项目而变化（历史账不搬家）。
CREATE TABLE IF NOT EXISTS costs (
    id              TEXT PRIMARY KEY,
    run_id          TEXT NOT NULL DEFAULT '',
    issue_id        TEXT NOT NULL,
    project_id      TEXT NOT NULL DEFAULT '',
    model           TEXT NOT NULL,
    tokens_in       INTEGER NOT NULL DEFAULT 0,
    tokens_out      INTEGER NOT NULL DEFAULT 0,
    cost_usd        REAL NOT NULL DEFAULT 0,
    cost_cny        REAL NOT NULL DEFAULT 0,
    pricing_version TEXT NOT NULL,
    created_at      TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_costs_created_at ON costs (created_at);
CREATE INDEX IF NOT EXISTS idx_costs_issue ON costs (issue_id);
-- 项目级日/月成本按 UTC 窗口直接从账本聚合，靠这条索引（归属列要求 (project_id, created_at)）。
CREATE INDEX IF NOT EXISTS idx_costs_project_created ON costs (project_id, created_at);
