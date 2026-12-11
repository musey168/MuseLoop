// @requires-live 真 SQLite：筛选规则在真实工单表上圈候选，不用 mock。
package scheduler

import (
	"context"
	"errors"
	"path/filepath"
	"reflect"
	"sort"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/store"
)

// seedIssue 落一张文件型票（指定状态、仓库、标签），返回主键。
func seedIssue(t *testing.T, st *store.Store, id, status, repoURL string, labels ...string) {
	t.Helper()
	tk := model.Ticket{
		ID: id, Title: "票" + id, Body: "正文 " + id, State: status,
		RepoURL: repoURL, Labels: labels, Comments: []model.Comment{}, Extra: map[string]any{},
	}
	if _, err := st.UpsertIssue(context.Background(), store.IssueInput{Ticket: tk, Source: fileSource, Status: status}); err != nil {
		t.Fatalf("落库 %s 失败：%v", id, err)
	}
}

// candidateIDs 把候选按主键排序后返回，便于逐条比对。
func candidateIDs(issues []store.Issue) []string {
	out := make([]string, 0, len(issues))
	for _, iss := range issues {
		out = append(out, iss.ID)
	}
	sort.Strings(out)
	return out
}

// 生效/终态状态生效：只圈 active_states 里的、跳过 terminal_states，其余在途/终态都不进候选。
func TestCandidatesActiveTerminalStates(t *testing.T) {
	st := openStore(t)
	ctx := context.Background()
	seedIssue(t, st, "1", "todo", "", "bug")
	seedIssue(t, st, "2", "todo", "", "docs")
	seedIssue(t, st, "3", "done", "", "bug")
	seedIssue(t, st, "4", "closed", "")
	seedIssue(t, st, "5", "failed", "")
	seedIssue(t, st, "6", "claimed", "")
	seedIssue(t, st, "7", "running", "")
	seedIssue(t, st, "8", "waiting_human", "")
	base := store.IssueFilter{Source: fileSource}

	cases := []struct {
		name string
		f    FilterConfig
		want []string
	}{
		{"默认（todo 生效，done/failed/closed 终态）", FilterConfig{}, []string{"file:1", "file:2"}},
		{"显式加 waiting_human 进生效", FilterConfig{ActiveStates: []string{"todo", "waiting_human"}}, []string{"file:1", "file:2", "file:8"}},
		{"todo 同时进终态则被跳过", FilterConfig{ActiveStates: []string{"todo", "waiting_human"}, TerminalStates: []string{"todo", "done"}}, []string{"file:8"}},
		{"生效为空则无候选", FilterConfig{ActiveStates: []string{}}, []string{}},
	}
	for _, c := range cases {
		got, err := Candidates(ctx, st, c.f, base)
		if err != nil {
			t.Fatalf("%s：查询候选失败：%v", c.name, err)
		}
		if g := candidateIDs(got); !reflect.DeepEqual(g, c.want) {
			t.Errorf("%s：候选 = %v，期望 %v", c.name, g, c.want)
		} else {
			t.Logf("%s：候选 = %v", c.name, g)
		}
	}
}

// 查询表达式支持 label:xxx，多个 label 之间是 AND。
func TestCandidatesQueryFilterLabel(t *testing.T) {
	st := openStore(t)
	ctx := context.Background()
	seedIssue(t, st, "1", "todo", "", "bug")
	seedIssue(t, st, "2", "todo", "", "bug", "frontend")
	seedIssue(t, st, "3", "todo", "", "docs")
	base := store.IssueFilter{Source: fileSource}

	cases := []struct {
		q    string
		want []string
	}{
		{"label:bug", []string{"file:1", "file:2"}},
		{"label:bug label:frontend", []string{"file:2"}},
		{"label:nope", []string{}},
		{"", []string{"file:1", "file:2", "file:3"}},
	}
	for _, c := range cases {
		got, err := Candidates(ctx, st, FilterConfig{QueryFilter: c.q}, base)
		if err != nil {
			t.Fatalf("query_filter=%q：%v", c.q, err)
		}
		if g := candidateIDs(got); !reflect.DeepEqual(g, c.want) {
			t.Errorf("query_filter=%q：候选 = %v，期望 %v", c.q, g, c.want)
		} else {
			t.Logf("query_filter=%q：候选 = %v", c.q, g)
		}
	}
}

// 查询表达式报错：未知键、status:（归 active/terminal 管）、空取值都直接报错，不静默。
func TestQueryFilterRejectsBadExpressions(t *testing.T) {
	st := openStore(t)
	ctx := context.Background()
	seedIssue(t, st, "1", "todo", "", "bug")
	base := store.IssueFilter{Source: fileSource}
	for _, q := range []string{"milestone:v1", "status:done", "label:", "priority:2"} {
		if _, err := Candidates(ctx, st, FilterConfig{QueryFilter: q}, base); err == nil {
			t.Errorf("query_filter=%q 应报错，实际通过", q)
		}
	}
}

// 候选与人工预期逐条一致：混合数据集 + 状态集合 + 标签查询，结果按主键稳定有序。
func TestCandidatesMatchExpectedExactly(t *testing.T) {
	st := openStore(t)
	ctx := context.Background()
	for _, id := range []string{"1", "2", "3", "4", "5"} {
		seedIssue(t, st, id, "todo", "", "agent-ready", "p1")
	}
	seedIssue(t, st, "6", "todo", "", "agent-ready")
	seedIssue(t, st, "7", "todo", "", "p1")
	seedIssue(t, st, "8", "done", "", "agent-ready", "p1")
	seedIssue(t, st, "9", "claimed", "", "agent-ready", "p1")

	got, err := Candidates(ctx, st, FilterConfig{QueryFilter: "label:agent-ready label:p1"}, store.IssueFilter{Source: fileSource})
	if err != nil {
		t.Fatalf("查询候选失败：%v", err)
	}
	want := []string{"file:1", "file:2", "file:3", "file:4", "file:5"}
	if g := candidateIDs(got); !reflect.DeepEqual(g, want) {
		t.Fatalf("候选与预期不一致：得到 %v，期望 %v", g, want)
	} else {
		t.Logf("候选与预期逐条一致：%v", g)
	}
}

// 筛选接到认领阶段：只认领匹配 query_filter 的那张，未匹配的保持 todo。
func TestClaimNextCandidateRespectsFilter(t *testing.T) {
	st := openStore(t)
	ctx := context.Background()
	seedIssue(t, st, "1", "todo", "", "bug")
	seedIssue(t, st, "2", "todo", "", "docs")

	id, err := claimNextCandidate(ctx, st, "holder", time.Minute, FilterConfig{QueryFilter: "label:bug"})
	if err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	if id != "file:1" {
		t.Fatalf("应认领匹配 label:bug 的 file:1，实际 %q", id)
	}
	gi2, err := st.GetIssue(ctx, "file:2")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	if gi2.Status != "todo" {
		t.Errorf("未匹配的 file:2 应保持 todo，得到 %q", gi2.Status)
	}
}

// 只有终态票时认领返回「无候选」，不误领。
func TestClaimNextCandidateSkipsTerminal(t *testing.T) {
	st := openStore(t)
	ctx := context.Background()
	seedIssue(t, st, "9", "done", "", "bug")
	if _, err := claimNextCandidate(ctx, st, "holder", time.Minute, FilterConfig{}); !errors.Is(err, ErrNoTodoIssue) {
		t.Fatalf("终态票不应被认领，期望 ErrNoTodoIssue，得到 %v", err)
	}
}

// 筛选接到主循环：Tick 只派发命中 query_filter 的票，未命中的保持 todo。
func TestLoopFilterHonorsQueryFilter(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	const remote = "https://example.com/museloop/filter-loop.git"
	tasksDir := t.TempDir()
	wsRoot := filepath.Join(t.TempDir(), "ws")
	seedIssue(t, st, "1", "todo", remote, "agent-ready")
	seedIssue(t, st, "2", "todo", remote, "docs")

	cfg := loopTestConfig(t, st, remote, tasksDir, wsRoot, nil)
	cfg.Filter = FilterConfig{QueryFilter: "label:agent-ready"}
	loop, err := NewLoop(LoopConfig{RunOne: cfg})
	if err != nil {
		t.Fatalf("NewLoop 失败：%v", err)
	}
	loop.Tick(ctx) // 同步 + 筛选认领派工
	loop.wg.Wait()
	loop.Tick(ctx) // 回收读交接推进

	gi1, err := st.GetIssue(ctx, "file:1")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	if gi1.Status != "waiting_human" {
		t.Errorf("命中 label 的 file:1 应被派工并推进到 waiting_human，得到 %q", gi1.Status)
	}
	gi2, err := st.GetIssue(ctx, "file:2")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	if gi2.Status != "todo" {
		t.Errorf("未命中 label 的 file:2 不应被派工，应保持 todo，得到 %q", gi2.Status)
	}
}
