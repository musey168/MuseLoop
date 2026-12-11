package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"sync/atomic"
	"time"
)

// costTimeLayout 是成本记账时间的固定宽度 UTC 格式。
// 定宽才能用字符串比较做 UTC 窗口聚合（RFC3339Nano 会截掉尾零导致定序错位）。
const costTimeLayout = "2006-01-02T15:04:05.000000000Z"

var costSeq atomic.Uint64

// CostEntry 是一条成本账本（costs 表）记录。USD/CNY 已由价格表算出，store 只负责落账。
// project_id 不在入参里：落账时从工单继承并固化，历史账不随工单改项目而搬家。
type CostEntry struct {
	IssueID        string
	RunID          string // 可空：runs 表由 #91 建，接进 runone 后可带 run 号
	Model          string
	TokensIn       int
	TokensOut      int
	CostUSD        float64
	CostCNY        float64
	PricingVersion string // 当时用的价格表版本，历史可复算（ADR 0015）
	CreatedAt      string // 空则取当前 UTC；仅测试回填历史账时显式给出
}

// CostSum 是一段时间内的成本合计。
type CostSum struct {
	USD float64
	CNY float64
}

// RecordCost 把一条成本写进账本，返回记录 id。
// project_id 在同一写事务内从工单读取并固化，保证「从工单继承、落账即定型」。
// 工单不存在直接报错，不写孤儿账；缺价格表版本也报错，否则历史无法复算。
func (s *Store) RecordCost(ctx context.Context, e CostEntry) (string, error) {
	issueID := strings.TrimSpace(e.IssueID)
	if issueID == "" {
		return "", fmt.Errorf("成本记录缺少工单号")
	}
	model := strings.TrimSpace(e.Model)
	if model == "" {
		return "", fmt.Errorf("成本记录缺少模型名")
	}
	version := strings.TrimSpace(e.PricingVersion)
	if version == "" {
		return "", fmt.Errorf("成本记录缺少价格表版本（历史成本无法复算）")
	}
	if e.TokensIn < 0 || e.TokensOut < 0 {
		return "", fmt.Errorf("token 数不能为负（in=%d out=%d）", e.TokensIn, e.TokensOut)
	}
	if e.CostUSD < 0 || e.CostCNY < 0 {
		return "", fmt.Errorf("成本不能为负（usd=%v cny=%v）", e.CostUSD, e.CostCNY)
	}
	createdAt := strings.TrimSpace(e.CreatedAt)
	if createdAt == "" {
		createdAt = time.Now().UTC().Format(costTimeLayout)
	}
	id := fmt.Sprintf("cost-%d-%d", time.Now().UnixNano(), costSeq.Add(1))

	err := s.Write(ctx, func(tx *sql.Tx) error {
		var projectID sql.NullString
		err := tx.QueryRowContext(ctx, "SELECT project_id FROM issues WHERE id = ?", issueID).Scan(&projectID)
		if errors.Is(err, sql.ErrNoRows) {
			return fmt.Errorf("落账失败：工单 %s 不存在", issueID)
		}
		if err != nil {
			return fmt.Errorf("查询工单所属项目失败：%w", err)
		}
		proj := ""
		if projectID.Valid {
			proj = projectID.String
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO costs
			(id, run_id, issue_id, project_id, model, tokens_in, tokens_out, cost_usd, cost_cny, pricing_version, created_at)
			VALUES (?,?,?,?,?,?,?,?,?,?,?)`,
			id, e.RunID, issueID, proj, model, e.TokensIn, e.TokensOut, e.CostUSD, e.CostCNY, version, createdAt,
		); err != nil {
			return fmt.Errorf("写入成本账失败：%w", err)
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	return id, nil
}

// AggregateProjectCost 直接从成本账本按 [from,to) 的 UTC 窗口聚合某项目成本，不靠报表层二次推算。
func (s *Store) AggregateProjectCost(ctx context.Context, projectID string, from, to time.Time) (CostSum, error) {
	var sum CostSum
	if err := s.db.QueryRowContext(ctx,
		`SELECT COALESCE(SUM(cost_usd),0), COALESCE(SUM(cost_cny),0)
		 FROM costs WHERE project_id = ? AND created_at >= ? AND created_at < ?`,
		projectID, from.UTC().Format(costTimeLayout), to.UTC().Format(costTimeLayout),
	).Scan(&sum.USD, &sum.CNY); err != nil {
		return CostSum{}, fmt.Errorf("聚合项目成本失败：%w", err)
	}
	return sum, nil
}

// ProjectDailyCost 是某项目某 UTC 自然日（当日 00:00–次日 00:00）的成本。
func (s *Store) ProjectDailyCost(ctx context.Context, projectID string, day time.Time) (CostSum, error) {
	u := day.UTC()
	start := time.Date(u.Year(), u.Month(), u.Day(), 0, 0, 0, 0, time.UTC)
	return s.AggregateProjectCost(ctx, projectID, start, start.AddDate(0, 0, 1))
}

// ProjectMonthlyCost 是某项目某 UTC 自然月（当月 1 日 00:00–次月 1 日 00:00）的成本。
func (s *Store) ProjectMonthlyCost(ctx context.Context, projectID string, month time.Time) (CostSum, error) {
	u := month.UTC()
	start := time.Date(u.Year(), u.Month(), 1, 0, 0, 0, 0, time.UTC)
	return s.AggregateProjectCost(ctx, projectID, start, start.AddDate(0, 1, 0))
}
