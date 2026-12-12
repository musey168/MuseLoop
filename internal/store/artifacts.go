package store

import (
	"context"
	"database/sql"
	"fmt"
	"time"
)

// Artifact 是一条产物快照（artifacts 表一行）：门禁命令的 stdout / stderr 与退出码按运行归集。
// 成功与失败的输出都留痕，供运行详情复盘（#77）。
type Artifact struct {
	ID        int64  `json:"id"`
	RunID     string `json:"run_id"`
	IssueID   string `json:"issue_id"`
	Kind      string `json:"kind"` // 产物来源，当前为 gate
	Command   string `json:"command"`
	ExitCode  int    `json:"exit_code"`
	Stdout    string `json:"stdout"`
	Stderr    string `json:"stderr"`
	CreatedAt string `json:"created_at"`
}

// RecordArtifact 落一条产物快照并返回自增 ID。写入走唯一写入口；失败明确报错，绝不静默丢审计。
func (s *Store) RecordArtifact(ctx context.Context, a Artifact) (int64, error) {
	if a.IssueID == "" {
		return 0, fmt.Errorf("产物快照缺少工单号（issue_id）")
	}
	now := time.Now().UTC().Format(time.RFC3339Nano)
	var id int64
	err := s.Write(ctx, func(tx *sql.Tx) error {
		res, err := tx.ExecContext(ctx, `INSERT INTO artifacts
			(run_id, issue_id, kind, command, exit_code, stdout, stderr, created_at)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
			a.RunID, a.IssueID, a.Kind, a.Command, a.ExitCode, a.Stdout, a.Stderr, now,
		)
		if err != nil {
			return fmt.Errorf("写入产物快照失败：%w", err)
		}
		id, err = res.LastInsertId()
		if err != nil {
			return fmt.Errorf("取产物快照 ID 失败：%w", err)
		}
		return nil
	})
	if err != nil {
		return 0, err
	}
	return id, nil
}

// ListArtifacts 按工单列出产物快照，按写入顺序稳定排序（最新在最后）。
func (s *Store) ListArtifacts(ctx context.Context, issueID string) ([]Artifact, error) {
	return s.queryArtifacts(ctx,
		"SELECT id, run_id, issue_id, kind, command, exit_code, stdout, stderr, created_at FROM artifacts WHERE issue_id = ? ORDER BY id",
		issueID)
}

// ListArtifactsByRun 按运行列出产物快照，按写入顺序稳定排序。
func (s *Store) ListArtifactsByRun(ctx context.Context, runID string) ([]Artifact, error) {
	return s.queryArtifacts(ctx,
		"SELECT id, run_id, issue_id, kind, command, exit_code, stdout, stderr, created_at FROM artifacts WHERE run_id = ? ORDER BY id",
		runID)
}

func (s *Store) queryArtifacts(ctx context.Context, query string, arg string) ([]Artifact, error) {
	rows, err := s.db.QueryContext(ctx, query, arg)
	if err != nil {
		return nil, fmt.Errorf("查询产物快照失败：%w", err)
	}
	defer rows.Close() //nolint:errcheck // 只读查询，关闭错误无关紧要
	out := []Artifact{}
	for rows.Next() {
		var a Artifact
		if err := rows.Scan(&a.ID, &a.RunID, &a.IssueID, &a.Kind, &a.Command, &a.ExitCode, &a.Stdout, &a.Stderr, &a.CreatedAt); err != nil {
			return nil, fmt.Errorf("读取产物快照失败：%w", err)
		}
		out = append(out, a)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("遍历产物快照失败：%w", err)
	}
	return out, nil
}
