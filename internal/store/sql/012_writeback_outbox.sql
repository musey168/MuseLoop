-- 写回 outbox（#81 P2 崩溃补偿）：状态推进后先把「待写回平台」这条意图持久化，
-- 再由主循环按退避重试写回，成功后标记 done；进程在「改状态」与「写回」之间崩溃也不会丢。
--
-- next_attempt_at 用 Unix 纳秒（INTEGER）而非文本，避免 RFC3339 小数位不同导致
-- 字符串比较与时间先后不一致；created_at / updated_at 仍用 RFC3339 文本便于排查。
-- status：pending（待重试）/ done（写回成功）/ dead（达上限停止）。
CREATE TABLE IF NOT EXISTS writeback_outbox (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    issue_id         TEXT NOT NULL,
    source           TEXT NOT NULL,
    repo             TEXT NOT NULL DEFAULT '',
    issue_identifier TEXT NOT NULL,
    state            TEXT NOT NULL,
    detail           TEXT NOT NULL DEFAULT '',
    attempts         INTEGER NOT NULL DEFAULT 0,
    status           TEXT NOT NULL DEFAULT 'pending',
    next_attempt_at  INTEGER NOT NULL,
    created_at       TEXT NOT NULL,
    updated_at       TEXT NOT NULL,
    UNIQUE (issue_id)
);
CREATE INDEX IF NOT EXISTS idx_writeback_outbox_due ON writeback_outbox (status, next_attempt_at);
