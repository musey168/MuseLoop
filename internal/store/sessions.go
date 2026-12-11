package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"time"
)

// ErrSessionNotFound 表示线程映射不存在。
var ErrSessionNotFound = errors.New("线程映射不存在")

// 线程会话状态（docs/规格-数据表.md · sessions.state）。
const (
	SessionLive   = "live"
	SessionLost   = "lost"
	SessionClosed = "closed"
)

// Session 是 sessions 表的一行：codex 线程与工单的映射，线程即会话身份。
type Session struct {
	ThreadID  string
	IssueID   string
	Attempt   int
	CodexHome string
	State     string
	CreatedAt string
}

// SaveSession 落库线程↔工单映射。重复写同一线程即更新（先 live，后可能转 lost/closed），
// 不报主键冲突，保证重启后按线程找回映射。
func (s *Store) SaveSession(ctx context.Context, sess Session) error {
	threadID := strings.TrimSpace(sess.ThreadID)
	issueID := strings.TrimSpace(sess.IssueID)
	if threadID == "" {
		return fmt.Errorf("线程 ID 不能为空")
	}
	if issueID == "" {
		return fmt.Errorf("工单 ID 不能为空")
	}
	state := strings.TrimSpace(sess.State)
	if state == "" {
		state = SessionLive
	}
	attempt := sess.Attempt
	if attempt <= 0 {
		attempt = 1
	}
	now := time.Now().UTC().Format(time.RFC3339Nano)
	return s.Write(ctx, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(ctx, `INSERT INTO sessions
			(thread_id, issue_id, attempt, codex_home, state, created_at)
			VALUES (?,?,?,?,?,?)
			ON CONFLICT(thread_id) DO UPDATE SET
				issue_id = excluded.issue_id,
				attempt = excluded.attempt,
				codex_home = excluded.codex_home,
				state = excluded.state`,
			threadID, issueID, attempt, sess.CodexHome, state, now,
		); err != nil {
			return fmt.Errorf("落库线程映射失败：%w", err)
		}
		return nil
	})
}

// GetSession 按线程 ID 查映射；不存在返回 ErrSessionNotFound。
func (s *Store) GetSession(ctx context.Context, threadID string) (Session, error) {
	var sess Session
	err := s.db.QueryRowContext(ctx, `SELECT thread_id, issue_id, attempt, codex_home, state, created_at
		FROM sessions WHERE thread_id = ?`, threadID).
		Scan(&sess.ThreadID, &sess.IssueID, &sess.Attempt, &sess.CodexHome, &sess.State, &sess.CreatedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return Session{}, ErrSessionNotFound
	}
	if err != nil {
		return Session{}, fmt.Errorf("查询线程映射失败：%w", err)
	}
	return sess, nil
}

// SetSessionState 改线程会话状态（如 resume 校验发现上下文丢失时置 lost）。
func (s *Store) SetSessionState(ctx context.Context, threadID, state string) error {
	return s.Write(ctx, func(tx *sql.Tx) error {
		res, err := tx.ExecContext(ctx, `UPDATE sessions SET state = ? WHERE thread_id = ?`, state, threadID)
		if err != nil {
			return fmt.Errorf("改线程状态失败：%w", err)
		}
		n, _ := res.RowsAffected()
		if n == 0 {
			return ErrSessionNotFound
		}
		return nil
	})
}

// RecordSession 满足 harness/codex 的 SessionStore 接缝（基本类型入参，避免 store 反向依赖 harness）。
func (s *Store) RecordSession(ctx context.Context, threadID, issueID string, attempt int, codexHome string) error {
	return s.SaveSession(ctx, Session{ThreadID: threadID, IssueID: issueID, Attempt: attempt, CodexHome: codexHome})
}

// MarkSessionLost 把线程标记为上下文已丢，满足 harness/codex 的 SessionStore 接缝。
func (s *Store) MarkSessionLost(ctx context.Context, threadID string) error {
	return s.SetSessionState(ctx, threadID, SessionLost)
}
