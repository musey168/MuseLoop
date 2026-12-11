package server

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/scheduler"
	"github.com/musey168/museloop/internal/store"
)

// 真起回环 HTTP + 真 SQLite + 真账本：验证「已刹车」状态与原因能从接口查到。
func TestCostBrakeOverHTTP(t *testing.T) {
	ctx := context.Background()
	st, err := store.Open(ctx, filepath.Join(t.TempDir(), "musey.db"))
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	t.Cleanup(func() { _ = st.Close() })
	if err := st.Migrate(ctx); err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	if err := st.CreateProject(ctx, store.Project{ID: "p1", Budget: store.ProjectBudget{DailyUSD: 5, WarnPercent: 80}}); err != nil {
		t.Fatalf("建项目失败：%v", err)
	}
	if _, err := st.UpsertIssue(ctx, store.IssueInput{
		Ticket: model.Ticket{ID: "1", Title: "t", State: "todo", Labels: []string{}, Extra: map[string]any{}},
		Source: "file", ProjectID: "p1",
	}); err != nil {
		t.Fatalf("造工单失败：%v", err)
	}
	// 今日花 6 美元：同时超项目日上限（5）与全局日上限（5）。
	if _, err := st.RecordCost(ctx, store.CostEntry{
		IssueID: "file:1", Model: "m", CostUSD: 6, CostCNY: 43, PricingVersion: "v1",
	}); err != nil {
		t.Fatalf("落账失败：%v", err)
	}

	eng := NewEngine("test")
	eng.SetStore(st)
	eng.SetCostBrake(scheduler.NewCostBrake(st, scheduler.BudgetLimits{DailyUSD: 5, WarnPercent: 80}))
	ts := httptest.NewServer(eng.Handler())
	t.Cleanup(ts.Close)

	// 1) /api/v1/costs/brake：全局与项目都应显示已刹车与原因。
	resp, err := http.Get(ts.URL + "/api/v1/costs/brake")
	if err != nil {
		t.Fatalf("请求刹车状态失败：%v", err)
	}
	defer resp.Body.Close()
	var rep scheduler.BrakeStatusReport
	if err := json.NewDecoder(resp.Body).Decode(&rep); err != nil {
		t.Fatalf("解析刹车状态失败：%v", err)
	}
	if !rep.Global.Braked || !strings.Contains(rep.Global.Reason, "今日成本") {
		t.Fatalf("全局应已刹车且原因为今日成本，得到 %+v", rep.Global)
	}
	if !rep.Projects["p1"].Braked {
		t.Fatalf("项目 p1 应已刹车，得到 %+v", rep.Projects["p1"])
	}

	// 2) /api/v1/projects：项目列表回填已刹车状态。
	resp2, err := http.Get(ts.URL + "/api/v1/projects")
	if err != nil {
		t.Fatalf("请求项目列表失败：%v", err)
	}
	defer resp2.Body.Close()
	var body map[string]any
	if err := json.NewDecoder(resp2.Body).Decode(&body); err != nil {
		t.Fatalf("解析项目列表失败：%v", err)
	}
	p := projectByID(t, body, "p1")
	if braked, _ := p["braked"].(bool); !braked {
		t.Fatalf("项目列表应显示 p1 已刹车，得到 %#v", p)
	}
	if reason, _ := p["brake_reason"].(string); !strings.Contains(reason, "今日成本") {
		t.Fatalf("项目列表应带刹车原因，得到 %q", reason)
	}
}
