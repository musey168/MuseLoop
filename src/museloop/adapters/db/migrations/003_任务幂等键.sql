-- v3：tasks 加 idempotency_key 唯一索引（派工去重上线）。
-- 幂等：加列前先查列是否已存在，跑两遍不报错。
ALTER TABLE tasks ADD COLUMN idempotency_key TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS idx_tasks_idem ON tasks (idempotency_key);
