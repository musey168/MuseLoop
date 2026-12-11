// @requires-live 真 SQLite：派工规则在真实工单表上判定，不用 mock。
package scheduler

import (
	"context"
	"os"
	"path/filepath"
	"reflect"
	"sort"
	"testing"

	"github.com/musey168/museloop/internal/config"
	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/store"
)

// 声明式配置端到端生效：写一份 museloop.yaml，经 config.Load 得到规则集，
// 原样喂给筛选就改变派工候选——证明规则全在 YAML 里、引擎无规则专用分支。
func TestDispatchRulesFromConfigFile(t *testing.T) {
	dir := t.TempDir()
	yamlPath := filepath.Join(dir, "museloop.yaml")
	body := `
dispatch:
  rules:
    - name: 只派调研
      match:
        issue_type: [research]
    - name: 或者高优
      match:
        priority: { lte: 1 }
`
	if err := os.WriteFile(yamlPath, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
	cfg, err := config.Load(filepath.Join(dir, "none.yaml"), yamlPath)
	if err != nil {
		t.Fatalf("加载配置失败：%v", err)
	}

	st := openStore(t)
	seedRuleIssue(t, st, "A", "urgent fix", "code", "", intp(1), nil)     // 高优，命中第二条规则
	seedRuleIssue(t, st, "B", "write docs", "research", "", intp(3), nil) // 调研，命中第一条规则
	seedRuleIssue(t, st, "C", "low cleanup", "code", "", intp(5), nil)    // 都不命中，被挡下

	got, err := Candidates(context.Background(), st,
		FilterConfig{Rules: cfg.Dispatch.Rules}, store.IssueFilter{Source: fileSource})
	if err != nil {
		t.Fatalf("筛选失败：%v", err)
	}
	want := []string{"file:A", "file:B"}
	if g := candidateIDs(got); !reflect.DeepEqual(g, want) {
		t.Errorf("声明式配置命中 = %v，期望 %v", g, want)
	} else {
		t.Logf("声明式配置命中 = %v（C 被规则挡下）", g)
	}
}

// seedRuleIssue 落一张带完整属性的文件型票，用于规则判定。
func seedRuleIssue(t *testing.T, st *store.Store, id, title, workType, assignee string, prio *int, labels []string) {
	t.Helper()
	tk := model.Ticket{
		ID: id, Title: title, Body: "", State: "todo",
		Labels: labels, Priority: prio, Assignee: assignee,
		Comments: []model.Comment{}, Extra: map[string]any{},
	}
	if _, err := st.UpsertIssue(context.Background(), store.IssueInput{
		Ticket: tk, Source: fileSource, Status: "todo", WorkType: workType,
	}); err != nil {
		t.Fatalf("落库 %s 失败：%v", id, err)
	}
}

func intp(n int) *int { return &n }

// 六类匹配各命中一次，外加「无规则不过滤」。
func TestDispatchRulesSixDimensions(t *testing.T) {
	st := openStore(t)
	// A 高优前端 bug；B 后端调研；C ops 安全票；D 杂项无优先级。
	seedRuleIssue(t, st, "A", "Fix login crash", "code", "alice", intp(1), []string{"bug", "p0"})
	seedRuleIssue(t, st, "B", "Write docs", "research", "bob", intp(3), []string{"docs"})
	seedRuleIssue(t, st, "C", "Urgent security hole", "ops", "carol", intp(5), []string{"bug"})
	seedRuleIssue(t, st, "D", "misc cleanup", "code", "", nil, nil)

	base := store.IssueFilter{Source: fileSource}
	cases := []struct {
		name  string
		rules []config.DispatchRule
		want  []string
	}{
		{"标签通配 bug", []config.DispatchRule{{Name: "l", Match: config.RuleMatch{Labels: []string{"bug"}}}},
			[]string{"file:A", "file:C"}},
		{"标签通配 p0*", []config.DispatchRule{{Match: config.RuleMatch{Labels: []string{"p0*"}}}},
			[]string{"file:A"}},
		{"issue 类型 research", []config.DispatchRule{{Match: config.RuleMatch{IssueType: []string{"RESEARCH"}}}},
			[]string{"file:B"}},
		{"优先级 lte 2", []config.DispatchRule{{Match: config.RuleMatch{Priority: &config.PriorityPredicate{Op: "lte", Values: []int{2}}}}},
			[]string{"file:A"}},
		{"编号通配 A*", []config.DispatchRule{{Match: config.RuleMatch{Identifier: []string{"A*"}}}},
			[]string{"file:A"}},
		{"负责人 alice", []config.DispatchRule{{Match: config.RuleMatch{Assignee: []string{"Alice"}}}},
			[]string{"file:A"}},
		{"标题整词 urgent", []config.DispatchRule{{Match: config.RuleMatch{Title: []string{"urgent"}}}},
			[]string{"file:C"}},
		{"无规则：不过滤，全部候选", nil,
			[]string{"file:A", "file:B", "file:C", "file:D"}},
		{"规则都不命中：全挡下", []config.DispatchRule{{Match: config.RuleMatch{Labels: []string{"nope"}}}},
			[]string{}},
	}
	for _, c := range cases {
		got, err := Candidates(context.Background(), st, FilterConfig{Rules: c.rules}, base)
		if err != nil {
			t.Fatalf("%s：%v", c.name, err)
		}
		if g := candidateIDs(got); !reflect.DeepEqual(g, c.want) {
			t.Errorf("%s：命中 = %v，期望 %v", c.name, g, c.want)
		} else {
			t.Logf("%s：命中 = %v", c.name, g)
		}
	}
}

// 组合关系：一条规则内多键 AND；同键多值 OR；多条规则之间取并集（按顺序首条命中）。
func TestDispatchRulesCombination(t *testing.T) {
	st := openStore(t)
	seedRuleIssue(t, st, "A", "Fix login crash", "code", "alice", intp(1), []string{"bug", "p0"})
	seedRuleIssue(t, st, "B", "Write docs", "research", "bob", intp(3), []string{"docs"})
	seedRuleIssue(t, st, "C", "Urgent security hole", "ops", "carol", intp(5), []string{"bug"})
	seedRuleIssue(t, st, "D", "misc cleanup", "code", "", nil, nil)

	base := store.IssueFilter{Source: fileSource}
	cases := []struct {
		name  string
		rules []config.DispatchRule
		want  []string
	}{
		// 同一条规则：labels 命中 AND priority<=2 → 只剩 A（C 是 bug 但 priority 5）。
		{"单规则内 AND", []config.DispatchRule{{Match: config.RuleMatch{
			Labels: []string{"bug"}, Priority: &config.PriorityPredicate{Op: "lte", Values: []int{2}}}}},
			[]string{"file:A"}},
		// 同键多值 OR：bug 或 docs → A、B、C。
		{"同键多值 OR", []config.DispatchRule{{Match: config.RuleMatch{Labels: []string{"bug", "docs"}}}},
			[]string{"file:A", "file:B", "file:C"}},
		// 多条规则之间并集：BE 编号 or carol → B、C。
		{"多规则并集", []config.DispatchRule{
			{Match: config.RuleMatch{Identifier: []string{"B"}}},
			{Match: config.RuleMatch{Assignee: []string{"carol"}}},
		}, []string{"file:B", "file:C"}},
		// 兜底规则（无 match）匹配所有，放最后；前面命中的先返回，等价于全命中。
		{"兜底规则", []config.DispatchRule{
			{Match: config.RuleMatch{Identifier: []string{"A"}}},
			{Match: config.RuleMatch{}},
		}, []string{"file:A", "file:B", "file:C", "file:D"}},
		// nil 优先级不满足任何数值谓词。
		{"nil 优先级不命中", []config.DispatchRule{{Match: config.RuleMatch{
			Priority: &config.PriorityPredicate{Op: "gte", Values: []int{0}}}}},
			[]string{"file:A", "file:B", "file:C"}},
	}
	for _, c := range cases {
		got, err := Candidates(context.Background(), st, FilterConfig{Rules: c.rules}, base)
		if err != nil {
			t.Fatalf("%s：%v", c.name, err)
		}
		g := candidateIDs(got)
		sort.Strings(c.want)
		if !reflect.DeepEqual(g, c.want) {
			t.Errorf("%s：命中 = %v，期望 %v", c.name, g, c.want)
		} else {
			t.Logf("%s：命中 = %v", c.name, g)
		}
	}
}

// 标题整词：整词命中，但子串不算（debugging 里的 bug 不算）。
func TestWholeWordTitle(t *testing.T) {
	cases := []struct {
		terms []string
		title string
		want  bool
	}{
		{[]string{"bug"}, "fix bug now", true},
		{[]string{"bug"}, "debugging issues", false},
		{[]string{"Bug"}, "BUG: crash", true},
		{[]string{"login"}, "修复登录 bug", false}, // 中文连续段是一个词，login 不整词命中
		{[]string{"bug"}, "修复登录 bug", true},    // 空格分隔的 bug 是独立词
	}
	for _, c := range cases {
		got := wholeWordAnyFold(c.terms, c.title)
		if got != c.want {
			t.Errorf("整词 %v × 标题 %q = %v，期望 %v", c.terms, c.title, got, c.want)
		} else {
			t.Logf("整词 %v × 标题 %q = %v", c.terms, c.title, got)
		}
	}
}
