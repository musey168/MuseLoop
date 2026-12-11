// @requires-live 真 SQLite + 真成本账本，不用 mock：验证单票/日/周/月/全局各层刹车与告警。
package scheduler

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/store"
)

// seedBrakeIssue 造一张文件型票（可带单票阈值 Extra）。
func seedBrakeIssue(t *testing.T, st *store.Store, issueID, projectID string, extra map[string]any) {
	t.Helper()
	id := strings.TrimPrefix(issueID, "file:")
	if extra == nil {
		extra = map[string]any{}
	}
	if _, err := st.UpsertIssue(context.Background(), store.IssueInput{
		Ticket: model.Ticket{ID: id, Title: "刹车票", State: "todo", Labels: []string{}, Extra: extra},
		Source: "file", ProjectID: projectID,
	}); err != nil {
		t.Fatalf("造工单 %s 失败：%v", issueID, err)
	}
}

// recordBrakeCost 往真账本落一笔成本（可回填历史时刻，用于切 UTC 窗口）。
func recordBrakeCost(t *testing.T, st *store.Store, issueID string, usd float64, tokensIn, tokensOut int, at time.Time) {
	t.Helper()
	if _, err := st.RecordCost(context.Background(), store.CostEntry{
		IssueID: issueID, Model: "m", TokensIn: tokensIn, TokensOut: tokensOut,
		CostUSD: usd, CostCNY: usd * 7.2, PricingVersion: "v1",
		CreatedAt: at.UTC().Format("2006-01-02T15:04:05.000000000Z"),
	}); err != nil {
		t.Fatalf("落账失败：%v", err)
	}
}

// newBrakeLoop 造一个只用于派工准入判定、不真正起 agent 的 Loop（被刹车拦下时不会走到 launch）。
func newBrakeLoop(st *store.Store, brake *CostBrake) *Loop {
	return &Loop{
		cfg:     RunOneConfig{Store: st, Brake: brake},
		limiter: NewLimiter(LimiterConfig{GlobalMax: 10}),
		metrics: newMetrics(10),
	}
}

// 日/周/月按 UTC 窗口从真账本聚合：跨日、跨周、跨月的账落到正确窗口。
func TestCostBrakeUTCWindows(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	if err := st.CreateProject(ctx, store.Project{ID: "p1", Budget: store.ProjectBudget{}}); err != nil {
		t.Fatalf("建项目失败：%v", err)
	}
	seedBrakeIssue(t, st, "file:1", "p1", nil)

	now := time.Date(2026, 12, 16, 12, 0, 0, 0, time.UTC) // 星期三
	ds, ws, ms := dayStart(now), weekStart(now), monthStart(now)
	recordBrakeCost(t, st, "file:1", 1, 0, 0, ds.Add(30*time.Minute))  // 今日
	recordBrakeCost(t, st, "file:1", 2, 0, 0, ws.Add(30*time.Minute))  // 本周（周一，非今日）
	recordBrakeCost(t, st, "file:1", 4, 0, 0, ms.Add(30*time.Minute))  // 本月（月初，非本周）
	recordBrakeCost(t, st, "file:1", 8, 0, 0, ms.Add(-30*time.Minute)) // 上月

	b := NewCostBrake(st, BudgetLimits{})
	b.now = func() time.Time { return now }
	rep, err := b.Status(ctx)
	if err != nil {
		t.Fatalf("取刹车状态失败：%v", err)
	}
	p := rep.Projects["p1"]
	if !approxCost(p.Day.UsedUSD, 1) || !approxCost(p.Week.UsedUSD, 3) || !approxCost(p.Month.UsedUSD, 7) {
		t.Fatalf("窗口聚合应为 今日 1 / 本周 3 / 本月 7，得到 %v / %v / %v", p.Day.UsedUSD, p.Week.UsedUSD, p.Month.UsedUSD)
	}
	t.Logf("UTC 窗口：今日 $%.2f，本周 $%.2f，本月 $%.2f（上月 $8 已排除）", p.Day.UsedUSD, p.Week.UsedUSD, p.Month.UsedUSD)
}

// 项目层：日/周/月成本与 token 上限各自达线即刹车，未达线不刹车。
func TestCostBrakeProjectPeriodLimits(t *testing.T) {
	ctx := context.Background()
	now := time.Date(2026, 12, 16, 12, 0, 0, 0, time.UTC)
	ds := dayStart(now)

	cases := []struct {
		name   string
		budget store.ProjectBudget
		braker bool
		sub    string
	}{
		{"日成本达线", store.ProjectBudget{DailyUSD: 5}, true, "今日成本"},
		{"日成本未达线", store.ProjectBudget{DailyUSD: 6}, false, ""},
		{"周成本达线", store.ProjectBudget{WeeklyUSD: 5}, true, "本周成本"},
		{"月成本达线", store.ProjectBudget{MonthlyUSD: 5}, true, "本月成本"},
		{"日 token 达线", store.ProjectBudget{DailyTokens: 500}, true, "今日 token"},
		{"月 token 达线", store.ProjectBudget{MonthlyTokens: 500}, true, "本月 token"},
		{"周 token 未达线", store.ProjectBudget{WeeklyTokens: 600}, false, ""},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			st := openStore(t)
			pid := "p1"
			if err := st.CreateProject(ctx, store.Project{ID: pid, Budget: c.budget}); err != nil {
				t.Fatalf("建项目失败：%v", err)
			}
			seedBrakeIssue(t, st, "file:1", pid, nil)
			// 今日花 5 美元、用 500 token（同时落在日/周/月窗口内）。
			recordBrakeCost(t, st, "file:1", 5, 300, 200, ds.Add(time.Hour))

			b := NewCostBrake(st, BudgetLimits{}) // 全局不限，专测项目层
			b.now = func() time.Time { return now }
			proj, _, _ := st.GetProject(ctx, pid)
			stt, err := b.ProjectState(ctx, proj)
			if err != nil {
				t.Fatalf("判定失败：%v", err)
			}
			if stt.Braked != c.braker {
				t.Fatalf("%s：期望 braked=%v，得到 %v（原因 %q）", c.name, c.braker, stt.Braked, stt.Reason)
			}
			if c.braker && !strings.Contains(stt.Reason, c.sub) {
				t.Fatalf("%s：原因应含 %q，得到 %q", c.name, c.sub, stt.Reason)
			}
		})
	}
}

// 单票层：累计成本 / token 达单票上限即刹车，并给出原因。
func TestCostBrakeSingleTicketLimits(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	seedBrakeIssue(t, st, "file:1", "p1", nil)
	recordBrakeCost(t, st, "file:1", 2, 400, 100, time.Now().UTC()) // 累计 $2、500 token

	b := NewCostBrake(st, BudgetLimits{})
	if stt, err := b.IssueState(ctx, "file:1", IssueLimits{MaxCostUSD: 2}, 0); err != nil {
		t.Fatalf("判定失败：%v", err)
	} else if !stt.Braked || !strings.Contains(stt.Reason, "单票成本") {
		t.Fatalf("单票成本达上限应刹车，得到 %+v", stt)
	}
	if stt, err := b.IssueState(ctx, "file:1", IssueLimits{MaxTokens: 500}, 0); err != nil {
		t.Fatalf("判定失败：%v", err)
	} else if !stt.Braked || !strings.Contains(stt.Reason, "单票 token") {
		t.Fatalf("单票 token 达上限应刹车，得到 %+v", stt)
	}
	if stt, err := b.IssueState(ctx, "file:1", IssueLimits{MaxCostUSD: 3, MaxTokens: 600}, 0); err != nil {
		t.Fatalf("判定失败：%v", err)
	} else if stt.Braked {
		t.Fatalf("未达上限不应刹车，得到 %+v", stt)
	}
}

// 警告百分比到点只告警不停手：85% 用量、80% 警告线 → 有警告但未刹车。
func TestCostBrakeWarningDoesNotBlock(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	if err := st.CreateProject(ctx, store.Project{ID: "p1", Budget: store.ProjectBudget{DailyUSD: 10, WarnPercent: 80}}); err != nil {
		t.Fatalf("建项目失败：%v", err)
	}
	seedBrakeIssue(t, st, "file:1", "p1", nil)
	now := time.Date(2026, 12, 16, 8, 0, 0, 0, time.UTC)
	recordBrakeCost(t, st, "file:1", 8.5, 0, 0, dayStart(now).Add(time.Hour)) // 85%

	b := NewCostBrake(st, BudgetLimits{DailyUSD: 100, WarnPercent: 80}) // 全局也设警告线
	b.now = func() time.Time { return now }
	proj, _, _ := st.GetProject(ctx, "p1")
	stt, err := b.ProjectState(ctx, proj)
	if err != nil {
		t.Fatalf("判定失败：%v", err)
	}
	if stt.Braked {
		t.Fatalf("仅到警告线不应刹车，得到 %+v", stt)
	}
	if stt.Warning == "" || !strings.Contains(stt.Warning, "警告线 80%") {
		t.Fatalf("应产生警告但不停手，得到警告 %q", stt.Warning)
	}
	t.Logf("警告：%s", stt.Warning)
}

// 全局刹车：账本超全局日上限时，本跳一张都不派（票保持 todo，不误标失败）。
func TestCostBrakeGlobalStopsLoop(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	seedBrakeIssue(t, st, "file:1", "", nil)
	now := time.Date(2026, 12, 16, 8, 0, 0, 0, time.UTC)
	recordBrakeCost(t, st, "file:1", 10, 0, 0, dayStart(now).Add(time.Hour))

	b := NewCostBrake(st, BudgetLimits{DailyUSD: 10})
	b.now = func() time.Time { return now }
	l := newBrakeLoop(st, b)
	if n := l.dispatch(ctx); n != 0 {
		t.Fatalf("全局刹车时应派 0 张，得到 %d", n)
	}
	d, err := st.GetIssue(ctx, "file:1")
	if err != nil {
		t.Fatalf("读工单失败：%v", err)
	}
	if d.Status != "todo" {
		t.Fatalf("全局刹车只跳过、不应改票状态，得到 %s", d.Status)
	}
}

// 单票刹车：某票累计成本超单票上限时，本跳不派并把该票标失败，失败原因可查。
func TestCostBrakeSingleTicketMarksFailed(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	seedBrakeIssue(t, st, "file:1", "p1", map[string]any{"max_cost_usd": 1.0})
	recordBrakeCost(t, st, "file:1", 2, 0, 0, time.Now().UTC())

	b := NewCostBrake(st, BudgetLimits{}) // 全局不限
	l := newBrakeLoop(st, b)
	if n := l.dispatch(ctx); n != 0 {
		t.Fatalf("单票超预算时应派 0 张，得到 %d", n)
	}
	d, err := st.GetIssue(ctx, "file:1")
	if err != nil {
		t.Fatalf("读工单失败：%v", err)
	}
	if d.Status != "failed" {
		t.Fatalf("单票超预算应标失败，得到 %s", d.Status)
	}
	var reason string
	if err := readRaw(t, st).QueryRowContext(ctx,
		"SELECT message FROM run_events WHERE issue_id = ? AND kind = 'failed' ORDER BY id DESC LIMIT 1", "file:1").
		Scan(&reason); err != nil {
		t.Fatalf("查失败事件失败：%v", err)
	}
	if !strings.Contains(reason, "单票成本") {
		t.Fatalf("失败原因应写明单票成本超限，得到 %q", reason)
	}
	t.Logf("单票刹车已落失败原因：%s", reason)
}
