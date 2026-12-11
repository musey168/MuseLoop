package store

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/model"
)

func seedCostIssue(t *testing.T, st *Store, issueID, projectID string) {
	t.Helper()
	identifier := strings.TrimPrefix(issueID, "file:")
	if _, err := st.UpsertIssue(context.Background(), IssueInput{
		Ticket: model.Ticket{ID: identifier, Title: "成本票", State: "todo", Labels: []string{}, Extra: map[string]any{}},
		Source: "file", ProjectID: projectID,
	}); err != nil {
		t.Fatalf("造工单失败：%v", err)
	}
}

// project_id 落账时从工单继承并固化：事后把工单改到别的项目，旧账不搬家。
func TestRecordCostSnapshotsProjectID(t *testing.T) {
	st := openMigrated(t, t.TempDir()+"/musey.db")
	ctx := context.Background()
	seedCostIssue(t, st, "file:1", "p1")

	id, err := st.RecordCost(ctx, CostEntry{
		IssueID: "file:1", Model: "m", TokensIn: 100, TokensOut: 200,
		CostUSD: 0.5, CostCNY: 3.6, PricingVersion: "v1",
	})
	if err != nil {
		t.Fatalf("落账失败：%v", err)
	}

	// 把工单改到 p2：历史账不应跟着搬。
	seedCostIssue(t, st, "file:1", "p2")

	var proj, ver string
	if err := st.db.QueryRowContext(ctx,
		"SELECT project_id, pricing_version FROM costs WHERE id = ?", id).Scan(&proj, &ver); err != nil {
		t.Fatalf("读回成本记录失败：%v", err)
	}
	if proj != "p1" {
		t.Fatalf("成本记录 project_id 应固化为 p1，得到 %q", proj)
	}
	if ver != "v1" {
		t.Fatalf("成本记录应带价格表版本 v1，得到 %q", ver)
	}
	t.Logf("落账 project_id 固化：%s；价格表版本：%s", proj, ver)
}

// 工单不存在时拒绝落孤儿账。
func TestRecordCostMissingIssueErrors(t *testing.T) {
	st := openMigrated(t, t.TempDir()+"/musey.db")
	_, err := st.RecordCost(context.Background(), CostEntry{
		IssueID: "file:nope", Model: "m", CostUSD: 1, CostCNY: 7, PricingVersion: "v1",
	})
	if err == nil || !strings.Contains(err.Error(), "不存在") {
		t.Fatalf("工单不存在应报错，得到 %v", err)
	}
}

// 缺价格表版本拒绝落账：否则历史成本无法复算。
func TestRecordCostRequiresPricingVersion(t *testing.T) {
	st := openMigrated(t, t.TempDir()+"/musey.db")
	seedCostIssue(t, st, "file:1", "p1")
	_, err := st.RecordCost(context.Background(), CostEntry{
		IssueID: "file:1", Model: "m", CostUSD: 1, CostCNY: 7,
	})
	if err == nil || !strings.Contains(err.Error(), "价格表版本") {
		t.Fatalf("缺版本应报错，得到 %v", err)
	}
}

// 项目日/月成本直接从账本按 UTC 窗口聚合：跨日、跨月、跨项目的账要正确分桶。
func TestProjectDailyAndMonthlyAggregation(t *testing.T) {
	st := openMigrated(t, t.TempDir()+"/musey.db")
	ctx := context.Background()
	seedCostIssue(t, st, "file:1", "p1")
	seedCostIssue(t, st, "file:2", "p2")

	record := func(issueID, createdAt string, usd, cny float64) {
		if _, err := st.RecordCost(ctx, CostEntry{
			IssueID: issueID, Model: "m", CostUSD: usd, CostCNY: cny, PricingVersion: "v1", CreatedAt: createdAt,
		}); err != nil {
			t.Fatalf("落账 %s 失败：%v", createdAt, err)
		}
	}
	// p1：本月 12 日两笔 + 11 日一笔 + 上月一笔；p2：本月 12 日一笔（不该算进 p1）。
	record("file:1", "2026-12-12T10:00:00.000000000Z", 1, 7)
	record("file:1", "2026-12-12T23:59:59.000000000Z", 1, 7)
	record("file:1", "2026-12-11T12:00:00.000000000Z", 1, 7)
	record("file:1", "2026-11-30T12:00:00.000000000Z", 1, 7)
	record("file:2", "2026-12-12T12:00:00.000000000Z", 100, 700)

	day := time.Date(2026, 12, 12, 15, 30, 0, 0, time.UTC)
	month := time.Date(2026, 12, 20, 0, 0, 0, 0, time.UTC)

	daily, err := st.ProjectDailyCost(ctx, "p1", day)
	if err != nil {
		t.Fatalf("日聚合失败：%v", err)
	}
	if !roughly(daily.USD, 2) || !roughly(daily.CNY, 14) {
		t.Fatalf("p1 当日应为 2 USD / 14 CNY（排除 11 日、上月、p2），得到 %v / %v", daily.USD, daily.CNY)
	}
	monthly, err := st.ProjectMonthlyCost(ctx, "p1", month)
	if err != nil {
		t.Fatalf("月聚合失败：%v", err)
	}
	if !roughly(monthly.USD, 3) || !roughly(monthly.CNY, 21) {
		t.Fatalf("p1 当月应为 3 USD / 21 CNY（排除上月、p2），得到 %v / %v", monthly.USD, monthly.CNY)
	}
	t.Logf("p1 日成本 %v USD/%v CNY，月成本 %v USD/%v CNY（p2 独立不受影响）", daily.USD, daily.CNY, monthly.USD, monthly.CNY)
}

func roughly(a, b float64) bool {
	d := a - b
	return d < 1e-9 && d > -1e-9
}
