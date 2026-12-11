package store

import (
	"context"
	"database/sql"
	"errors"
)

// Workspace 是 workspaces 表的一行：每个工单的工作区登记。
// 字段含义见 docs/规格-数据表.md 的 workspaces 段。
type Workspace struct {
	IssueID    string
	Path       string
	RepoPath   string
	Branch     string
	State      string // active / terminal / orphaned
	CreatedAt  string // RFC3339
	LastUsedAt string // RFC3339
}

// SaveWorkspace 插入或更新一条工作区登记；created_at 保留首次值。
func (s *Store) SaveWorkspace(ctx context.Context, w Workspace) error {
	return s.Write(ctx, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(ctx,
			`INSERT INTO workspaces (issue_id, path, repo_path, branch, state, created_at, last_used_at)
			 VALUES (?, ?, ?, ?, ?, ?, ?)
			 ON CONFLICT(issue_id) DO UPDATE SET
			   path = excluded.path,
			   repo_path = excluded.repo_path,
			   branch = excluded.branch,
			   state = excluded.state,
			   last_used_at = excluded.last_used_at`,
			w.IssueID, w.Path, w.RepoPath, w.Branch, w.State, w.CreatedAt, w.LastUsedAt,
		)
		return err
	})
}

// GetWorkspace 按工单号读取一条工作区登记；不存在时 ok=false。
func (s *Store) GetWorkspace(ctx context.Context, issueID string) (Workspace, bool, error) {
	var w Workspace
	err := s.db.QueryRowContext(ctx,
		`SELECT issue_id, path, repo_path, branch, state, created_at, last_used_at
		 FROM workspaces WHERE issue_id = ?`, issueID,
	).Scan(&w.IssueID, &w.Path, &w.RepoPath, &w.Branch, &w.State, &w.CreatedAt, &w.LastUsedAt)
	if errors.Is(err, sql.ErrNoRows) {
		return Workspace{}, false, nil
	}
	if err != nil {
		return Workspace{}, false, err
	}
	return w, true, nil
}
