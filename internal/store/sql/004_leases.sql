-- 认领租约：一张票同时只有一个租约（主键工单号）。列定义见 docs/规格-数据表.md · leases。
-- holder 为持有人在跑时非空；释放后置空串表示当前无人持有，但保留 attempt 作为第几次尝试的历史计数。
-- 过期扫描与续期归 #69：扫描过期回收时须跳过 holder='' 的已释放行。
CREATE TABLE IF NOT EXISTS leases (
    issue_id    TEXT PRIMARY KEY,
    holder      TEXT NOT NULL,
    attempt     INTEGER NOT NULL,
    acquired_at TEXT NOT NULL,
    expires_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_leases_expires_at ON leases (expires_at);
