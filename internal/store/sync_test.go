package store

import (
	"context"
	"database/sql"
	"reflect"
	"testing"

	"github.com/musey168/museloop/internal/model"
)

func syncTicket() model.Ticket {
	p := 2
	return model.Ticket{
		ID:        "owner/repo#1",
		Title:     "原始标题",
		Body:      "原始正文",
		State:     "open",
		Labels:    []string{"bug"},
		Priority:  &p,
		Assignee:  "alice",
		RepoURL:   "https://github.com/owner/repo",
		URL:       "https://github.com/owner/repo/issues/1",
		CreatedAt: "2026-03-01T10:00:00Z",
		UpdatedAt: "2026-03-01T10:00:00Z",
		Comments:  []model.Comment{{ID: "9001", Author: "bob", Body: "hi"}},
		Extra:     map[string]any{"milestone": map[string]any{"title": "v1.0"}},
	}
}

// 验收①②：首次同步落库，字段与 extra 原样，且写入同步基线。
func TestSyncIssueInsertsAndStoresBaseline(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id, err := st.SyncIssue(ctx, IssueInput{Ticket: syncTicket(), Source: "github"})
	if err != nil {
		t.Fatalf("首次同步失败：%v", err)
	}
	if id != "github:owner/repo#1" {
		t.Fatalf("主键 = %q", id)
	}
	d, err := st.GetIssue(ctx, id)
	if err != nil {
		t.Fatalf("查详情失败：%v", err)
	}
	if d.Title != "原始标题" || d.Body != "原始正文" || d.Assignee != "alice" {
		t.Errorf("字段落库不对：%+v", d.Issue)
	}
	if d.Priority == nil || *d.Priority != 2 || !reflect.DeepEqual(d.Labels, []string{"bug"}) {
		t.Errorf("优先级/标签不对：%v / %v", d.Priority, d.Labels)
	}
	if _, ok := d.Extra["milestone"].(map[string]any); !ok {
		t.Errorf("extra 应原样保留 milestone：%v", d.Extra)
	}
	var baseline string
	if err := st.db.QueryRowContext(ctx, "SELECT sync_baseline FROM issues WHERE id=?", id).Scan(&baseline); err != nil {
		t.Fatalf("查基线失败：%v", err)
	}
	if baseline == "" || baseline == "{}" {
		t.Fatalf("应写入非空同步基线，实际 %q", baseline)
	}
}

// 验收③：本地改过的标题不被覆盖；本地没动的正文跟着远端更新。
func TestSyncIssuePreservesLocallyEditedField(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id, _ := st.SyncIssue(ctx, IssueInput{Ticket: syncTicket(), Source: "github"})

	// 模拟本地改标题
	if err := st.Write(ctx, func(tx *sql.Tx) error {
		_, e := tx.ExecContext(ctx, "UPDATE issues SET title='本地改的标题' WHERE id=?", id)
		return e
	}); err != nil {
		t.Fatalf("本地改标题失败：%v", err)
	}

	remote := syncTicket()
	remote.Title = "远端新标题" // 远端也改了，但本地改过，应保留本地
	remote.Body = "远端新正文"  // 本地没动，应跟着更新
	remote.UpdatedAt = "2026-03-05T00:00:00Z"
	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: remote, Source: "github"}); err != nil {
		t.Fatalf("再次同步失败：%v", err)
	}

	d, _ := st.GetIssue(ctx, id)
	if d.Title != "本地改的标题" {
		t.Errorf("本地改过的标题应保留，实际 %q", d.Title)
	}
	if d.Body != "远端新正文" {
		t.Errorf("本地没动的正文应更新为远端，实际 %q", d.Body)
	}
	if d.UpdatedAt != "2026-03-05T00:00:00Z" {
		t.Errorf("更新时间应更新，实际 %q", d.UpdatedAt)
	}
}

// 验收③：本地跑起来的票，重复同步不被远端 open 重置为待办。
func TestSyncIssueKeepsLocalStatus(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id, _ := st.SyncIssue(ctx, IssueInput{Ticket: syncTicket(), Source: "github"})

	if err := st.Write(ctx, func(tx *sql.Tx) error {
		_, e := tx.ExecContext(ctx, "UPDATE issues SET status='running' WHERE id=?", id)
		return e
	}); err != nil {
		t.Fatalf("本地改状态失败：%v", err)
	}

	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: syncTicket(), Source: "github"}); err != nil {
		t.Fatalf("再次同步失败：%v", err)
	}
	d, _ := st.GetIssue(ctx, id)
	if d.Status != "running" {
		t.Errorf("本地 running 状态应保留，实际 %q", d.Status)
	}
}

// 远端关闭能让「待办」变「关闭」，但不会把已在跑的票拉去关闭。
func TestSyncIssueReflectsRemoteClose(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id, _ := st.SyncIssue(ctx, IssueInput{Ticket: syncTicket(), Source: "github"})

	closed := syncTicket()
	closed.State = "closed"
	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: closed, Source: "github"}); err != nil {
		t.Fatalf("同步关闭失败：%v", err)
	}
	d, _ := st.GetIssue(ctx, id)
	if d.Status != "closed" {
		t.Errorf("待办票遇远端关闭应变 closed，实际 %q", d.Status)
	}

	// 已在跑的票不被远端关闭拉走
	id2 := "owner/repo#2"
	t2 := syncTicket()
	t2.ID = id2
	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: t2, Source: "github"}); err != nil {
		t.Fatalf("同步失败：%v", err)
	}
	_ = st.Write(ctx, func(tx *sql.Tx) error {
		_, e := tx.ExecContext(ctx, "UPDATE issues SET status='running' WHERE id='github:"+id2+"'")
		return e
	})
	closed2 := t2
	closed2.State = "closed"
	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: closed2, Source: "github"}); err != nil {
		t.Fatalf("同步关闭失败：%v", err)
	}
	d2, _ := st.GetIssue(ctx, "github:"+id2)
	if d2.Status != "running" {
		t.Errorf("在跑的票不应被远端关闭重置，实际 %q", d2.Status)
	}
}

// 增量游标读的是远端 updated_at（存于 sync_baseline），不是 issues.updated_at：
// 后者在本地状态流转（如 MarkWaitingHuman）时会被改成本地当前时间，直接拿它当游标会跳到未来。
func TestMaxIssueUpdatedAtUsesRemoteBaselineNotLocalTime(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	mk := func(id, updated string) model.Ticket {
		return model.Ticket{
			ID: id, Title: id, State: "open", RepoURL: "https://github.com/owner/repo",
			CreatedAt: "2026-03-01T10:00:00Z", UpdatedAt: updated,
			Labels: []string{}, Comments: []model.Comment{}, Extra: map[string]any{},
		}
	}
	if _, err := st.SyncIssue(ctx, IssueInput{Ticket: mk("owner/repo#1", "2026-03-01T10:00:00Z"), Source: "github"}); err != nil {
		t.Fatalf("同步 #1 失败：%v", err)
	}
	idB, err := st.SyncIssue(ctx, IssueInput{Ticket: mk("owner/repo#2", "2026-03-05T10:00:00Z"), Source: "github"})
	if err != nil {
		t.Fatalf("同步 #2 失败：%v", err)
	}

	// 本地状态流转把 #2 的 issues.updated_at 改成"现在"，污染原始列。
	if err := st.MarkWaitingHuman(ctx, idB); err != nil {
		t.Fatalf("推进待确认失败：%v", err)
	}
	var localUpdated string
	if err := st.db.QueryRowContext(ctx, "SELECT updated_at FROM issues WHERE id=?", idB).Scan(&localUpdated); err != nil {
		t.Fatalf("查本地 updated_at 失败：%v", err)
	}
	if localUpdated == "2026-03-05T10:00:00Z" {
		t.Fatal("前提不成立：MarkWaitingHuman 应已把 issues.updated_at 改成当前时间")
	}

	got, err := st.MaxIssueUpdatedAt(ctx, "github", "https://github.com/owner/repo")
	if err != nil {
		t.Fatalf("查游标失败：%v", err)
	}
	if got != "2026-03-05T10:00:00Z" {
		t.Fatalf("游标应取远端基线最大值 2026-03-05T10:00:00Z，实际 %q（本地 updated_at=%q）", got, localUpdated)
	}
}
