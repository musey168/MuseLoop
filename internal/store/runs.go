package store

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"time"
)

// ErrRunNotFound 表示按运行 ID 查不到运行记录。
var ErrRunNotFound = errors.New("运行不存在")

// 运行状态（docs/规格-数据表.md · runs.status）。
const (
	RunRunning  = "running"
	RunOK       = "ok"
	RunFailed   = "failed"
	RunCanceled = "canceled"
	RunStalled  = "stalled"
)

// runColumns 是 runs 表的列清单，查询与扫描共用，避免两处漂移。
const runColumns = "id, issue_id, project_id, attempt, role, thread_id, status, started_at, " +
	"finished_at, model, workspace, exit_reason, cost_usd, cost_cny"

// Run 是 runs 表的一行：一次 agent 回合的完整记录，用于运行历史回看。
type Run struct {
	ID         string  `json:"id"`
	IssueID    string  `json:"issue_id"`
	ProjectID  string  `json:"project_id"`
	Attempt    int     `json:"attempt"`
	Role       string  `json:"role"`
	ThreadID   string  `json:"thread_id"`
	Status     string  `json:"status"`
	StartedAt  string  `json:"started_at"`
	FinishedAt string  `json:"finished_at"`
	Model      string  `json:"model"`
	Workspace  string  `json:"workspace"`
	ExitReason string  `json:"exit_reason"`
	CostUSD    float64 `json:"cost_usd"`
	CostCNY    float64 `json:"cost_cny"`
}

// RunFinish 是一次运行收敛到终态时要写入的字段。
type RunFinish struct {
	Status     string
	ExitReason string
	Model      string
	Workspace  string
	CostUSD    float64
	CostCNY    float64
}

// RunFilter 是运行列表的过滤条件，空字段表示不过滤。
type RunFilter struct {
	IssueID   string
	ProjectID string
	Status    string
	Limit     int
}

// StartRun 建一条运行记录（默认状态 running），返回生成的运行 ID。运行历史永久保留，不清理。
func (s *Store) StartRun(ctx context.Context, r Run) (string, error) {
	id := strings.TrimSpace(r.ID)
	if id == "" {
		id = newRunID()
	}
	if strings.TrimSpace(r.IssueID) == "" {
		return "", fmt.Errorf("运行必须关联工单")
	}
	status := strings.TrimSpace(r.Status)
	if status == "" {
		status = RunRunning
	}
	attempt := r.Attempt
	if attempt <= 0 {
		attempt = 1
	}
	started := strings.TrimSpace(r.StartedAt)
	if started == "" {
		started = time.Now().UTC().Format(time.RFC3339Nano)
	}
	err := s.Write(ctx, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(ctx, `INSERT INTO runs
			(id, issue_id, project_id, attempt, role, thread_id, status, started_at, finished_at,
			 model, workspace, exit_reason, cost_usd, cost_cny)
			VALUES (?,?,?,?,?,?,?,?,'',?,?,?,?,?)`,
			id, r.IssueID, r.ProjectID, attempt, r.Role, r.ThreadID, status, started,
			r.Model, r.Workspace, r.ExitReason, r.CostUSD, r.CostCNY,
		); err != nil {
			return fmt.Errorf("写入运行记录失败：%w", err)
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	return id, nil
}

// SetRunThread 记录回合开线程后拿到的线程 ID 与模型，让 runs.thread_id 与 sessions.thread_id 对得上。
func (s *Store) SetRunThread(ctx context.Context, id, threadID, model string) error {
	return s.Write(ctx, func(tx *sql.Tx) error {
		res, err := tx.ExecContext(ctx, `UPDATE runs SET thread_id = ?, model = ? WHERE id = ?`,
			threadID, model, id)
		if err != nil {
			return fmt.Errorf("更新运行线程失败：%w", err)
		}
		if n, _ := res.RowsAffected(); n == 0 {
			return ErrRunNotFound
		}
		return nil
	})
}

// FinishRun 把运行收敛到终态：状态、结束时间、失败原因、工作区与成本一次写清，绝不留 running 悬挂。
func (s *Store) FinishRun(ctx context.Context, id string, f RunFinish) error {
	status := strings.TrimSpace(f.Status)
	if status == "" {
		status = RunFailed
	}
	now := time.Now().UTC().Format(time.RFC3339Nano)
	return s.Write(ctx, func(tx *sql.Tx) error {
		res, err := tx.ExecContext(ctx, `UPDATE runs SET
			status = ?, finished_at = ?, exit_reason = ?, model = ?, workspace = ?, cost_usd = ?, cost_cny = ?
			WHERE id = ?`,
			status, now, f.ExitReason, f.Model, f.Workspace, f.CostUSD, f.CostCNY, id,
		)
		if err != nil {
			return fmt.Errorf("收敛运行状态失败：%w", err)
		}
		if n, _ := res.RowsAffected(); n == 0 {
			return ErrRunNotFound
		}
		return nil
	})
}

// ListRuns 按过滤条件列出运行，最近开始的在前；Limit>0 时截断。
func (s *Store) ListRuns(ctx context.Context, f RunFilter) ([]Run, error) {
	var where []string
	var args []any
	if f.IssueID != "" {
		where = append(where, "issue_id = ?")
		args = append(args, f.IssueID)
	}
	if f.ProjectID != "" {
		where = append(where, "project_id = ?")
		args = append(args, f.ProjectID)
	}
	if f.Status != "" {
		where = append(where, "status = ?")
		args = append(args, f.Status)
	}
	query := "SELECT " + runColumns + " FROM runs"
	if len(where) > 0 {
		query += " WHERE " + strings.Join(where, " AND ")
	}
	query += " ORDER BY started_at DESC, id DESC"
	if f.Limit > 0 {
		query += " LIMIT ?"
		args = append(args, f.Limit)
	}

	rows, err := s.db.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, fmt.Errorf("查询运行列表失败：%w", err)
	}
	defer rows.Close() //nolint:errcheck // 只读查询，关闭错误无关紧要

	runs := []Run{}
	for rows.Next() {
		r, err := scanRun(rows)
		if err != nil {
			return nil, err
		}
		runs = append(runs, r)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("遍历运行列表失败：%w", err)
	}
	return runs, nil
}

// GetRun 按运行 ID 取一行；不存在返回 ErrRunNotFound。
func (s *Store) GetRun(ctx context.Context, id string) (Run, error) {
	row := s.db.QueryRowContext(ctx, "SELECT "+runColumns+" FROM runs WHERE id = ?", id)
	r, err := scanRun(row)
	if errors.Is(err, sql.ErrNoRows) {
		return Run{}, ErrRunNotFound
	}
	if err != nil {
		return Run{}, err
	}
	return r, nil
}

// rowScanner 抽象 *sql.Row 与 *sql.Rows 的共同 Scan，让 scanRun 两处复用。
type rowScanner interface {
	Scan(dest ...any) error
}

func scanRun(row rowScanner) (Run, error) {
	var r Run
	if err := row.Scan(&r.ID, &r.IssueID, &r.ProjectID, &r.Attempt, &r.Role, &r.ThreadID,
		&r.Status, &r.StartedAt, &r.FinishedAt, &r.Model, &r.Workspace, &r.ExitReason,
		&r.CostUSD, &r.CostCNY); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return Run{}, err
		}
		return Run{}, fmt.Errorf("读取运行记录失败：%w", err)
	}
	return r, nil
}

// newRunID 生成运行 ID：可读时间前缀 + 随机后缀，唯一且能一眼看出大概时间。
func newRunID() string {
	var b [4]byte
	_, _ = rand.Read(b[:])
	return "run-" + time.Now().UTC().Format("20060102T150405") + "-" + hex.EncodeToString(b[:])
}
