package store

import (
	"context"
	"database/sql"
	"errors"
	"time"
)

// 写回 outbox 的行状态（#81 P2）。pending 待重试、done 写回成功、dead 达上限停止。
const (
	WritebackPending = "pending"
	WritebackDone    = "done"
	WritebackDead    = "dead"
)

// WritebackOutbox 是 writeback_outbox 表的一行：一张票「待写回平台」的持久意图。
// 状态推进后先落这行再尝试写回；写回失败按退避重试，绝不影响本地工单状态。
type WritebackOutbox struct {
	ID              int64
	IssueID         string
	Source          string
	Repo            string
	IssueIdentifier string
	State           string
	Detail          string
	Attempts        int
	Status          string
	NextAttemptAt   time.Time
	CreatedAt       string
	UpdatedAt       string
}

// EnqueueWriteback 落一行（或更新）写回意图，供状态推进后立即入队（#81 P2）。
//
// 幂等：同一票已在 pending 且 state 未变时只刷新 detail，保留 attempts 与 next_attempt_at，
// 避免补偿扫描每跳把重试次数清零；state 变化或上一轮已 done/dead 时重置为全新 pending。
func (s *Store) EnqueueWriteback(ctx context.Context, e WritebackOutbox) error {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	return s.Write(ctx, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(ctx, `
			INSERT INTO writeback_outbox
				(issue_id, source, repo, issue_identifier, state, detail, attempts, status, next_attempt_at, created_at, updated_at)
			VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?)
			ON CONFLICT(issue_id) DO UPDATE SET
				source = excluded.source,
				repo = excluded.repo,
				issue_identifier = excluded.issue_identifier,
				state = excluded.state,
				detail = excluded.detail,
				status = 'pending',
				updated_at = excluded.updated_at,
				attempts = CASE
					WHEN writeback_outbox.status = 'pending' AND writeback_outbox.state = excluded.state
					THEN writeback_outbox.attempts ELSE 0 END,
				next_attempt_at = CASE
					WHEN writeback_outbox.status = 'pending' AND writeback_outbox.state = excluded.state
					THEN writeback_outbox.next_attempt_at ELSE excluded.next_attempt_at END`,
			e.IssueID, e.Source, e.Repo, e.IssueIdentifier, e.State, e.Detail,
			WritebackPending, e.NextAttemptAt.UnixNano(), now, now,
		)
		return err
	})
}

// EnsureWriteback 是补偿扫描用的入队：无行则插入；已有行且 state 相同则幂等跳过（不动 attempts/status）；
// 已有行但 state 不同（票又迁移到新状态）则重置为新的 pending。返回是否真的新增/重置了行。
func (s *Store) EnsureWriteback(ctx context.Context, e WritebackOutbox) (bool, error) {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	enqueued := false
	err := s.Write(ctx, func(tx *sql.Tx) error {
		res, err := tx.ExecContext(ctx, `
			INSERT INTO writeback_outbox
				(issue_id, source, repo, issue_identifier, state, detail, attempts, status, next_attempt_at, created_at, updated_at)
			VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?)
			ON CONFLICT(issue_id) DO UPDATE SET
				source = excluded.source,
				repo = excluded.repo,
				issue_identifier = excluded.issue_identifier,
				state = excluded.state,
				detail = excluded.detail,
				status = 'pending',
				attempts = 0,
				next_attempt_at = excluded.next_attempt_at,
				updated_at = excluded.updated_at
			WHERE writeback_outbox.state != excluded.state`,
			e.IssueID, e.Source, e.Repo, e.IssueIdentifier, e.State, e.Detail,
			WritebackPending, e.NextAttemptAt.UnixNano(), now, now,
		)
		if err != nil {
			return err
		}
		if n, _ := res.RowsAffected(); n > 0 {
			enqueued = true
		}
		return nil
	})
	return enqueued, err
}

// ListDueWritebacks 列出到期待重试的写回条目（status=pending 且 next_attempt_at<=now），
// 按到期时间与 id 稳定排序，最多 limit 条。
func (s *Store) ListDueWritebacks(ctx context.Context, now time.Time, limit int) ([]WritebackOutbox, error) {
	if limit <= 0 {
		limit = 100
	}
	rows, err := s.db.QueryContext(ctx, `
		SELECT id, issue_id, source, repo, issue_identifier, state, detail, attempts, status, next_attempt_at, created_at, updated_at
		FROM writeback_outbox
		WHERE status = ? AND next_attempt_at <= ?
		ORDER BY next_attempt_at, id
		LIMIT ?`, WritebackPending, now.UnixNano(), limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close() //nolint:errcheck // 只读查询

	var out []WritebackOutbox
	for rows.Next() {
		e, err := scanWriteback(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

// GetWriteback 按工单号读一条写回条目；不存在时 ok=false。
func (s *Store) GetWriteback(ctx context.Context, issueID string) (WritebackOutbox, bool, error) {
	row := s.db.QueryRowContext(ctx, `
		SELECT id, issue_id, source, repo, issue_identifier, state, detail, attempts, status, next_attempt_at, created_at, updated_at
		FROM writeback_outbox WHERE issue_id = ?`, issueID)
	e, err := scanWriteback(row)
	if errors.Is(err, sql.ErrNoRows) {
		return WritebackOutbox{}, false, nil
	}
	if err != nil {
		return WritebackOutbox{}, false, err
	}
	return e, true, nil
}

// MarkWritebackDone 把一条写回条目标记为 done（写回成功）。
func (s *Store) MarkWritebackDone(ctx context.Context, issueID string) error {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	return s.Write(ctx, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(ctx,
			`UPDATE writeback_outbox SET status = ?, updated_at = ? WHERE issue_id = ?`,
			WritebackDone, now, issueID)
		return err
	})
}

// UpdateWritebackRetry 记录一次失败重试：更新尝试次数、下次到期时间、状态与最新 detail/错误。
func (s *Store) UpdateWritebackRetry(ctx context.Context, issueID string, attempts int, nextAttemptAt time.Time, status, detail string) error {
	now := time.Now().UTC().Format(time.RFC3339Nano)
	return s.Write(ctx, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(ctx, `
			UPDATE writeback_outbox
			SET attempts = ?, next_attempt_at = ?, status = ?, detail = ?, updated_at = ?
			WHERE issue_id = ?`,
			attempts, nextAttemptAt.UnixNano(), status, detail, now, issueID)
		return err
	})
}

// scanWriteback 从一行（*sql.Row 或 *sql.Rows）扫描一条写回条目。
func scanWriteback(sc interface{ Scan(...any) error }) (WritebackOutbox, error) {
	var e WritebackOutbox
	var nextNanos int64
	if err := sc.Scan(&e.ID, &e.IssueID, &e.Source, &e.Repo, &e.IssueIdentifier, &e.State,
		&e.Detail, &e.Attempts, &e.Status, &nextNanos, &e.CreatedAt, &e.UpdatedAt); err != nil {
		return WritebackOutbox{}, err
	}
	e.NextAttemptAt = time.Unix(0, nextNanos).UTC()
	return e, nil
}
