package github

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/store"
)

func newFixtureServer(t *testing.T, issueBody, commentsBody []byte, commentCalls *int32) *httptest.Server {
	t.Helper()
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasSuffix(r.URL.Path, "/comments"):
			if commentCalls != nil {
				atomic.AddInt32(commentCalls, 1)
			}
			_, _ = w.Write(commentsBody)
		case strings.Contains(r.URL.Path, "/issues/"):
			_, _ = w.Write(issueBody)
		default:
			t.Errorf("意外请求路径：%s", r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
}

// 增量：FetchSince 请求必须带 since（updated_at 过滤）；只对本次返回的变更 issue 拉评论，
// 未变更的 issue 不再重复拉。
func TestFetchSinceOnlyFetchesChangedComments(t *testing.T) {
	fullList := []byte(`[
		{"number": 1, "title": "旧票", "state": "open", "comments": 1, "updated_at": "2024-05-01T09:00:00Z", "html_url": "u1"},
		{"number": 2, "title": "变更票", "state": "open", "comments": 1, "updated_at": "2024-05-01T10:00:00Z", "html_url": "u2"}
	]`)
	changedList := []byte(`[
		{"number": 2, "title": "变更票", "state": "open", "comments": 1, "updated_at": "2024-05-01T10:00:00Z", "html_url": "u2"}
	]`)

	var mu sync.Mutex
	commentHits := map[string]int{}
	var sawSince string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/comments") {
			mu.Lock()
			commentHits[r.URL.Path]++
			mu.Unlock()
			_, _ = w.Write([]byte(`[{"id":1,"body":"hi","user":{"login":"bob"}}]`))
			return
		}
		if since := r.URL.Query().Get("since"); since != "" {
			mu.Lock()
			sawSince = since
			mu.Unlock()
			_, _ = w.Write(changedList)
			return
		}
		_, _ = w.Write(fullList)
	}))
	defer srv.Close()

	a, _ := NewAdapter(Config{Owner: "o", Repo: "r", BaseURL: srv.URL})

	// 首次全量：两张有评论的票各拉一次评论。
	if _, err := a.Fetch(context.Background()); err != nil {
		t.Fatalf("全量拉取失败：%v", err)
	}
	mu.Lock()
	if commentHits["/repos/o/r/issues/1/comments"] != 1 || commentHits["/repos/o/r/issues/2/comments"] != 1 {
		t.Fatalf("全量应各拉一次评论，实际 %+v", commentHits)
	}
	mu.Unlock()

	// 增量：只返回 #2，请求带 since；只给 #2 再拉一次评论，#1 不再拉。
	tickets, err := a.FetchSince(context.Background(), time.Date(2024, 5, 1, 9, 59, 0, 0, time.UTC))
	if err != nil {
		t.Fatalf("增量拉取失败：%v", err)
	}
	if len(tickets) != 1 || tickets[0].ID != "o/r#2" {
		t.Fatalf("增量应只返回 #2，实际 %+v", tickets)
	}
	mu.Lock()
	defer mu.Unlock()
	if sawSince != "2024-05-01T09:59:00Z" {
		t.Fatalf("增量应带 since=2024-05-01T09:59:00Z，实际 %q", sawSince)
	}
	if got := commentHits["/repos/o/r/issues/1/comments"]; got != 1 {
		t.Fatalf("#1 未变更，不应重复拉评论，实际 %d", got)
	}
	if got := commentHits["/repos/o/r/issues/2/comments"]; got != 2 {
		t.Fatalf("#2 变更后应被再次拉评论，实际 %d", got)
	}
}

// 验收①②：经真实 HTTP 往返，把一张 issue 拉成统一工单，字段与 extra 都对。
func TestFetchOneOverHTTP(t *testing.T) {
	issueBody, err := os.ReadFile("testdata/issue_with_fields.json")
	if err != nil {
		t.Fatalf("读夹具失败：%v", err)
	}
	commentsBody, err := os.ReadFile("testdata/comments.json")
	if err != nil {
		t.Fatalf("读夹具失败：%v", err)
	}
	srv := newFixtureServer(t, issueBody, commentsBody, nil)
	defer srv.Close()

	a, err := NewAdapter(Config{Owner: "musey168", Repo: "museloop", BaseURL: srv.URL, Token: "test-token"})
	if err != nil {
		t.Fatalf("建适配器失败：%v", err)
	}
	tk, err := a.FetchOne(context.Background(), "123")
	if err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if tk.ID != "musey168/museloop#123" || tk.Assignee != "alice" || tk.Priority == nil || *tk.Priority != 1 {
		t.Fatalf("归一结果不对：%+v", tk)
	}
	if len(tk.Comments) != 2 {
		t.Fatalf("评论应 2 条，实际 %d", len(tk.Comments))
	}
	if _, ok := tk.Extra["milestone"].(map[string]any); !ok {
		t.Fatalf("extra 应保留原始 milestone")
	}
}

// FetchOne 命中 PR 时应报错，不当成 issue。
func TestFetchOneRejectsPullRequest(t *testing.T) {
	pr := []byte(`{"number": 7, "title": "一个 PR", "state": "open", "pull_request": {"url": "x"}}`)
	srv := newFixtureServer(t, pr, []byte(`[]`), nil)
	defer srv.Close()
	a, _ := NewAdapter(Config{Owner: "o", Repo: "r", BaseURL: srv.URL})
	if _, err := a.FetchOne(context.Background(), "7"); err == nil {
		t.Fatal("PR 应报错")
	}
}

// Fetch：跳过 PR，且只对有评论的 issue 才拉评论。
func TestFetchSkipsPRAndOnlyFetchesCommentsWhenPresent(t *testing.T) {
	list := []byte(`[
		{"number": 1, "title": "有评论", "state": "open", "comments": 2, "html_url": "u1"},
		{"number": 2, "title": "是 PR", "state": "open", "pull_request": {"url": "x"}, "html_url": "u2"},
		{"number": 3, "title": "没评论", "state": "open", "comments": 0, "html_url": "u3"}
	]`)
	var commentCalls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/comments") {
			atomic.AddInt32(&commentCalls, 1)
			_, _ = w.Write([]byte(`[{"id":1,"body":"hi","user":{"login":"bob"}}]`))
			return
		}
		_, _ = w.Write(list)
	}))
	defer srv.Close()

	a, _ := NewAdapter(Config{Owner: "o", Repo: "r", BaseURL: srv.URL})
	tickets, err := a.Fetch(context.Background())
	if err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if len(tickets) != 2 {
		t.Fatalf("应得 2 张非 PR 工单，实际 %d", len(tickets))
	}
	if got := atomic.LoadInt32(&commentCalls); got != 1 {
		t.Fatalf("只有 1 张有评论，评论接口应只调用 1 次，实际 %d", got)
	}
	if len(tickets[0].Comments) != 1 {
		t.Fatalf("有评论的票应有 1 条评论，实际 %d", len(tickets[0].Comments))
	}
}

// 验收①：@requires-live —— 真连 GitHub 拉本仓真实 issue（只读）。
// 默认跳过；用 MUSELOOP_LIVE_GITHUB=1 go test -run TestFetchOneLive 开启。
func TestFetchOneLive(t *testing.T) {
	if os.Getenv("MUSELOOP_LIVE_GITHUB") == "" {
		t.Skip("设 MUSELOOP_LIVE_GITHUB=1 才跑真实 GitHub 拉取")
	}
	a, err := NewAdapter(Config{Owner: "musey168", Repo: "museloop"})
	if err != nil {
		t.Fatalf("建适配器失败：%v", err)
	}
	tk, err := a.FetchOne(context.Background(), "80")
	if err != nil {
		t.Fatalf("真实拉取 issue 80 失败：%v", err)
	}
	if tk.ID != "musey168/museloop#80" {
		t.Errorf("工单号 = %q", tk.ID)
	}
	if tk.Title == "" {
		t.Error("标题为空")
	}
	if tk.State != "open" {
		t.Errorf("状态 = %q", tk.State)
	}
	if tk.URL == "" || tk.RepoURL != "https://github.com/musey168/museloop" {
		t.Errorf("链接/仓库地址不对：%q / %q", tk.URL, tk.RepoURL)
	}
	if _, ok := tk.Extra["html_url"]; !ok {
		t.Error("extra 应保留原始 html_url")
	}
	var found bool
	for _, l := range tk.Labels {
		if l == "ready-for-agent" {
			found = true
		}
	}
	if !found {
		t.Errorf("标签应含 ready-for-agent，实际 %v", tk.Labels)
	}

	// 真落库：把真实拉到的工单写进临时 SQLite，再读回验证。
	st, err := store.Open(context.Background(), t.TempDir()+"/musey.db")
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	defer st.Close()
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("建库失败：%v", err)
	}
	id, err := st.SyncIssue(context.Background(), store.IssueInput{Ticket: tk, Source: "github"})
	if err != nil {
		t.Fatalf("落库失败：%v", err)
	}
	persisted, err := st.GetIssue(context.Background(), id)
	if err != nil {
		t.Fatalf("读回失败：%v", err)
	}
	if persisted.Title != tk.Title || persisted.Source != "github" || persisted.Status != "todo" {
		t.Errorf("落库读回不一致：%+v", persisted.Issue)
	}

	pretty, _ := json.MarshalIndent(map[string]any{
		"id": tk.ID, "title": tk.Title, "state": tk.State, "labels": tk.Labels,
		"assignee": tk.Assignee, "priority": tk.Priority, "url": tk.URL,
		"comments": len(tk.Comments), "extra_keys": len(tk.Extra),
		"db_status": persisted.Status, "db_first_seen": persisted.FirstSeenAt,
	}, "", "  ")
	t.Logf("真实拉取结果：\n%s", pretty)
}
