// 成本刹车（docs/功能规格.md F11、docs/规格-架构.md 三·派工时序的 cost.检查刹车）。
//
// 分三层闸，全部按 UTC 窗口（日/周/月）从真实成本账本聚合：
//   - 单票：max_cost_usd / max_tokens，超限即停该票新回合（票标失败并说明）；
//   - 项目：项目预算的日/周/月成本与 token 上限，超限只停该项目派工；
//   - 全局：global_budget 的日/周/月成本与 token 上限，超限停全部派工。
//
// 警告百分比到点只告警、不停手；真正达到 100% 才刹车。阈值 0 表示该维度不限。
// 单票阈值来自工单 Extra（max_cost_usd / max_tokens），项目/全局阈值来自配置。
package scheduler

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/musey168/museloop/internal/store"
)

// 窗口名，同时用于刹车原因文案。
const (
	windowDay   = "今日"
	windowWeek  = "本周"
	windowMonth = "本月"
)

// BudgetLimits 是某个作用域（项目或全局）的预算阈值，0 表示不限。
type BudgetLimits struct {
	DailyUSD      float64
	WeeklyUSD     float64
	MonthlyUSD    float64
	DailyTokens   int
	WeeklyTokens  int
	MonthlyTokens int
	WarnPercent   int
}

// IssueLimits 是单票阈值，0 表示不限。
type IssueLimits struct {
	MaxCostUSD float64
	MaxTokens  int
}

// BrakeState 是一次刹车判定的结果：Braked 为真即拦下；Warning 非空表示到警告线但放行。
type BrakeState struct {
	Braked  bool
	Reason  string
	Warning string
}

// WindowUsage 是某窗口的已用/上限快照（状态展示用）。
type WindowUsage struct {
	UsedUSD     float64 `json:"used_usd"`
	LimitUSD    float64 `json:"limit_usd"`
	UsedTokens  int     `json:"used_tokens"`
	LimitTokens int     `json:"limit_tokens"`
}

// ScopeStatus 是一个作用域（全局或某项目）的刹车状态与三窗口用量。
type ScopeStatus struct {
	Braked  bool        `json:"braked"`
	Reason  string      `json:"reason,omitempty"`
	Warning string      `json:"warning,omitempty"`
	Day     WindowUsage `json:"day"`
	Week    WindowUsage `json:"week"`
	Month   WindowUsage `json:"month"`
}

// BrakeStatusReport 是成本刹车总览：全局 + 各 active 项目。
type BrakeStatusReport struct {
	Global   ScopeStatus            `json:"global"`
	Projects map[string]ScopeStatus `json:"projects"`
}

// CostBrake 用真实成本账本判定刹车；now 可注入时钟便于测试（默认 time.Now）。
type CostBrake struct {
	st     *store.Store
	global BudgetLimits
	now    func() time.Time
}

// BrakeBlockedError 表示一次派工被成本刹车拦下；接口据此返回 429。
type BrakeBlockedError struct{ Reason string }

func (e *BrakeBlockedError) Error() string { return "成本刹车：" + e.Reason }

// NewCostBrake 造一个刹车判定器。
func NewCostBrake(st *store.Store, global BudgetLimits) *CostBrake {
	return &CostBrake{st: st, global: global, now: time.Now}
}

// ProjectLimits 把项目预算转成判定阈值。
func ProjectLimits(pb store.ProjectBudget) BudgetLimits {
	return BudgetLimits{
		DailyUSD: pb.DailyUSD, WeeklyUSD: pb.WeeklyUSD, MonthlyUSD: pb.MonthlyUSD,
		DailyTokens: pb.DailyTokens, WeeklyTokens: pb.WeeklyTokens, MonthlyTokens: pb.MonthlyTokens,
		WarnPercent: pb.WarnPercent,
	}
}

// HasUSDBudget 判断某工单是否受任何 USD 预算约束：全局、所属项目、单票 max_cost_usd 任一 > 0 即为真。
// 缺价时用它决定安全策略——有 USD 预算必须显式失败/阻断（否则超支账盲），无 USD 预算才记事件后继续。
// 只看美元口径：纯 token 预算不依赖价格表，缺价时 token 已落账，token 刹车仍然有效。
func (b *CostBrake) HasUSDBudget(ctx context.Context, d store.IssueDetail) (bool, error) {
	if b == nil {
		return false, nil
	}
	if b.global.DailyUSD > 0 || b.global.WeeklyUSD > 0 || b.global.MonthlyUSD > 0 {
		return true, nil
	}
	if pid := projectIDOf(d.ProjectID); pid != "" {
		p, _, err := b.st.GetProject(ctx, pid)
		if err != nil && !errors.Is(err, store.ErrProjectNotFound) {
			return false, fmt.Errorf("读取项目 %s 预算失败：%w", pid, err)
		}
		if p.Budget.DailyUSD > 0 || p.Budget.WeeklyUSD > 0 || p.Budget.MonthlyUSD > 0 {
			return true, nil
		}
	}
	limits, err := IssueLimitsFromExtra(d.Extra)
	if err != nil {
		return false, err
	}
	return limits.MaxCostUSD > 0, nil
}

type brakeWindow struct {
	name     string
	from, to time.Time
	usdLimit float64
	tokLimit int
}

func (b *CostBrake) windows(lim BudgetLimits, now time.Time) []brakeWindow {
	day := dayStart(now)
	week := weekStart(now)
	month := monthStart(now)
	return []brakeWindow{
		{windowDay, day, day.AddDate(0, 0, 1), lim.DailyUSD, lim.DailyTokens},
		{windowWeek, week, week.AddDate(0, 0, 7), lim.WeeklyUSD, lim.WeeklyTokens},
		{windowMonth, month, month.AddDate(0, 1, 0), lim.MonthlyUSD, lim.MonthlyTokens},
	}
}

// GlobalState 判定全局闸（跨所有项目聚合）。
func (b *CostBrake) GlobalState(ctx context.Context) (BrakeState, error) {
	s, err := b.scopeStatus(ctx, "全局", "", b.global)
	if err != nil {
		return BrakeState{}, err
	}
	return BrakeState{Braked: s.Braked, Reason: s.Reason, Warning: s.Warning}, nil
}

// ProjectState 判定项目闸（只该项目的成本）。
func (b *CostBrake) ProjectState(ctx context.Context, p store.Project) (BrakeState, error) {
	s, err := b.scopeStatus(ctx, "项目 "+p.ID, p.ID, ProjectLimits(p.Budget))
	if err != nil {
		return BrakeState{}, err
	}
	return BrakeState{Braked: s.Braked, Reason: s.Reason, Warning: s.Warning}, nil
}

// IssueState 判定单票闸（该工单历史累计成本与 token）。
func (b *CostBrake) IssueState(ctx context.Context, issueID string, limits IssueLimits, warnPercent int) (BrakeState, error) {
	if limits.MaxCostUSD <= 0 && limits.MaxTokens <= 0 {
		return BrakeState{}, nil
	}
	u, err := b.st.IssueCost(ctx, issueID)
	if err != nil {
		return BrakeState{}, err
	}
	if limits.MaxCostUSD > 0 && u.USD >= limits.MaxCostUSD {
		return BrakeState{Braked: true, Reason: fmt.Sprintf("单票成本 $%.4f 已达上限 $%.2f", u.USD, limits.MaxCostUSD)}, nil
	}
	if limits.MaxTokens > 0 && u.Tokens >= limits.MaxTokens {
		return BrakeState{Braked: true, Reason: fmt.Sprintf("单票 token %d 已达上限 %d", u.Tokens, limits.MaxTokens)}, nil
	}
	var warnings []string
	if s := warnUSD("单票成本", u.USD, limits.MaxCostUSD, warnPercent); s != "" {
		warnings = append(warnings, s)
	}
	if s := warnTokens("单票 token", u.Tokens, limits.MaxTokens, warnPercent); s != "" {
		warnings = append(warnings, s)
	}
	return BrakeState{Warning: strings.Join(warnings, "；")}, nil
}

// Status 汇总全局与各 active 项目的刹车状态（供接口展示「已刹车」及原因）。
func (b *CostBrake) Status(ctx context.Context) (BrakeStatusReport, error) {
	g, err := b.scopeStatus(ctx, "全局", "", b.global)
	if err != nil {
		return BrakeStatusReport{}, err
	}
	projects, err := b.st.ListActiveProjects(ctx)
	if err != nil {
		return BrakeStatusReport{}, err
	}
	rep := BrakeStatusReport{Global: g, Projects: make(map[string]ScopeStatus, len(projects))}
	for _, p := range projects {
		s, err := b.scopeStatus(ctx, "项目 "+p.ID, p.ID, ProjectLimits(p.Budget))
		if err != nil {
			return BrakeStatusReport{}, err
		}
		rep.Projects[p.ID] = s
	}
	return rep, nil
}

// scopeStatus 是一个作用域的完整判定：任一窗口成本或 token 达上限即刹车，否则收集警告。
func (b *CostBrake) scopeStatus(ctx context.Context, label, projectID string, lim BudgetLimits) (ScopeStatus, error) {
	var st ScopeStatus
	var warnings []string
	for _, w := range b.windows(lim, b.now()) {
		u, err := b.st.AggregateCost(ctx, projectID, w.from, w.to)
		if err != nil {
			return ScopeStatus{}, err
		}
		wu := WindowUsage{UsedUSD: u.USD, LimitUSD: w.usdLimit, UsedTokens: u.Tokens, LimitTokens: w.tokLimit}
		switch w.name {
		case windowDay:
			st.Day = wu
		case windowWeek:
			st.Week = wu
		case windowMonth:
			st.Month = wu
		}
		if !st.Braked && w.usdLimit > 0 && u.USD >= w.usdLimit {
			st.Braked = true
			st.Reason = fmt.Sprintf("%s %s成本 $%.4f 已达上限 $%.2f（UTC 窗口）", label, w.name, u.USD, w.usdLimit)
		}
		if !st.Braked && w.tokLimit > 0 && u.Tokens >= w.tokLimit {
			st.Braked = true
			st.Reason = fmt.Sprintf("%s %s token %d 已达上限 %d（UTC 窗口）", label, w.name, u.Tokens, w.tokLimit)
		}
		if s := warnUSD(label+" "+w.name+"成本", u.USD, w.usdLimit, lim.WarnPercent); s != "" {
			warnings = append(warnings, s)
		}
		if s := warnTokens(label+" "+w.name+" token", u.Tokens, w.tokLimit, lim.WarnPercent); s != "" {
			warnings = append(warnings, s)
		}
	}
	st.Warning = strings.Join(warnings, "；")
	return st, nil
}

// IssueLimitsFromExtra 从工单 Extra 读单票阈值；类型不对报错（不静默当没配）。
func IssueLimitsFromExtra(extra map[string]any) (IssueLimits, error) {
	var l IssueLimits
	if v, ok := extra["max_cost_usd"]; ok && v != nil {
		f, ok := coerceFloat(v)
		if !ok || f < 0 {
			return IssueLimits{}, fmt.Errorf("单票成本上限 max_cost_usd 必须是不小于 0 的数，实际是 %v", v)
		}
		l.MaxCostUSD = f
	}
	if v, ok := extra["max_tokens"]; ok && v != nil {
		n, ok := coerceInt(v)
		if !ok || n < 0 {
			return IssueLimits{}, fmt.Errorf("单票 token 上限 max_tokens 必须是不小于 0 的整数，实际是 %v", v)
		}
		l.MaxTokens = n
	}
	return l, nil
}

func coerceFloat(v any) (float64, bool) {
	switch n := v.(type) {
	case float64:
		return n, true
	case float32:
		return float64(n), true
	case int:
		return float64(n), true
	case int64:
		return float64(n), true
	}
	return 0, false
}

func coerceInt(v any) (int, bool) {
	switch n := v.(type) {
	case int:
		return n, true
	case int64:
		return int(n), true
	case float64:
		if n == float64(int64(n)) {
			return int(n), true
		}
	}
	return 0, false
}

func warnUSD(label string, used, limit float64, warnPercent int) string {
	if warnPercent <= 0 || limit <= 0 || used >= limit {
		return ""
	}
	if used < limit*float64(warnPercent)/100 {
		return ""
	}
	return fmt.Sprintf("%s 已用 $%.4f / 上限 $%.2f（%.0f%%，警告线 %d%%），只告警不停手",
		label, used, limit, used/limit*100, warnPercent)
}

func warnTokens(label string, used, limit, warnPercent int) string {
	if warnPercent <= 0 || limit <= 0 || used >= limit {
		return ""
	}
	if used < limit*warnPercent/100 {
		return ""
	}
	return fmt.Sprintf("%s 已用 %d / 上限 %d（%.0f%%，警告线 %d%%），只告警不停手",
		label, used, limit, float64(used)/float64(limit)*100, warnPercent)
}

// dayStart / weekStart / monthStart 计算 UTC 窗口起点。周以周一 00:00 为界（ISO 8601）。
func dayStart(t time.Time) time.Time {
	u := t.UTC()
	return time.Date(u.Year(), u.Month(), u.Day(), 0, 0, 0, 0, time.UTC)
}

func weekStart(t time.Time) time.Time {
	d := dayStart(t)
	wd := int(d.Weekday())
	if wd == 0 { // 周日回到本周一
		wd = 7
	}
	return d.AddDate(0, 0, -(wd - 1))
}

func monthStart(t time.Time) time.Time {
	u := t.UTC()
	return time.Date(u.Year(), u.Month(), 1, 0, 0, 0, 0, time.UTC)
}
