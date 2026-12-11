-- 初始迁移：引擎级键值表。workspace.root、install.id、pricing.version 等都存这里。
-- 领域表（projects/issues/runs …）由各自的实现票以新的迁移追加，不在本票范围。
CREATE TABLE IF NOT EXISTS settings (
    key        TEXT PRIMARY KEY,
    value      TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
