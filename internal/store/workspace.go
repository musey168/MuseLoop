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

// ListWorkspaces 列出全部工作区登记，按 issue_id 稳定排序。
func (s *Store) ListWorkspaces(ctx context.Context) ([]Workspace, error) {
	rows, err := s.db.QueryContext(ctx,
		`SELECT issue_id, path, repo_path, branch, state, created_at, last_used_at
		 FROM workspaces ORDER BY issue_id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var out []Workspace
	for rows.Next() {
		var w Workspace
		if err := rows.Scan(&w.IssueID, &w.Path, &w.RepoPath, &w.Branch, &w.State, &w.CreatedAt, &w.LastUsedAt); err != nil {
			return nil, err
		}
		out = append(out, w)
	}
	return out, rows.Err()
}

// SetWorkspaceState 更新一条工作区登记的状态（active / terminal / orphaned）。
func (s *Store) SetWorkspaceState(ctx context.Context, issueID, state string) error {
	return s.Write(ctx, func(tx *sql.Tx) error {
		_, err := tx.ExecContext(ctx, `UPDATE workspaces SET state = ? WHERE issue_id = ?`, state, issueID)
		return err
	})
}
