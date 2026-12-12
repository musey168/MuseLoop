package gitlab

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func hostOf(t *testing.T, raw string) string {
	t.Helper()
	u, err := url.Parse(raw)
	if err != nil {
		t.Fatalf("解析 URL 失败：%v", err)
	}
	return u.Host
}

// 增量：FetchSince 请求必须带 updated_after；只对本次返回的变更 issue 拉 notes，
// 未变更的 issue 不再重复拉。
func TestFetchSinceOnlyFetchesChangedNotes(t *testing.T) {
	fullList := []byte(`[
		{"iid": 1, "title": "旧票", "state": "opened", "issue_type": "issue", "user_notes_count": 1, "updated_at": "2024-05-01T09:00:00Z", "web_url": "u1"},
		{"iid": 2, "title": "变更票", "state": "opened", "issue_type": "issue", "user_notes_count": 1, "updated_at": "2024-05-01T10:00:00Z", "web_url": "u2"}
	]`)
	changedList := []byte(`[
		{"iid": 2, "title": "变更票", "state": "opened", "issue_type": "issue", "user_notes_count": 1, "updated_at": "2024-05-01T10:00:00Z", "web_url": "u2"}
	]`)

	var mu sync.Mutex
	noteHits := map[string]int{}
	var sawUpdatedAfter string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/notes") {
			mu.Lock()
			noteHits[r.URL.Path]++
			mu.Unlock()
			_, _ = w.Write([]byte(`[{"id":1,"body":"hi","system":false,"author":{"username":"bob"}}]`))
			return
		}
		if ua := r.URL.Query().Get("updated_after"); ua != "" {
			mu.Lock()
			sawUpdatedAfter = ua
			mu.Unlock()
			_, _ = w.Write(changedList)
			return
		}
		_, _ = w.Write(fullList)
	}))
	defer srv.Close()

	a, _ := NewAdapter(Config{Project: "o/r", BaseURL: srv.URL})

	if _, err := a.Fetch(context.Background()); err != nil {
		t.Fatalf("全量拉取失败：%v", err)
	}
	mu.Lock()
	if noteHits["/api/v4/projects/o/r/issues/1/notes"] != 1 || noteHits["/api/v4/projects/o/r/issues/2/notes"] != 1 {
		t.Fatalf("全量应各拉一次 notes，实际 %+v", noteHits)
	}
	mu.Unlock()

	tickets, err := a.FetchSince(context.Background(), time.Date(2024, 5, 1, 9, 59, 0, 0, time.UTC))
	if err != nil {
		t.Fatalf("增量拉取失败：%v", err)
	}
	if len(tickets) != 1 || !strings.HasSuffix(tickets[0].ID, "/o/r#2") {
		t.Fatalf("增量应只返回 #2，实际 %+v", tickets)
	}
	mu.Lock()
	defer mu.Unlock()
	if sawUpdatedAfter != "2024-05-01T09:59:00Z" {
		t.Fatalf("增量应带 updated_after=2024-05-01T09:59:00Z，实际 %q", sawUpdatedAfter)
	}
	if got := noteHits["/api/v4/projects/o/r/issues/1/notes"]; got != 1 {
		t.Fatalf("#1 未变更，不应重复拉 notes，实际 %d", got)
	}
	if got := noteHits["/api/v4/projects/o/r/issues/2/notes"]; got != 2 {
		t.Fatalf("#2 变更后应被再次拉 notes，实际 %d", got)
	}
}

// 经真实 HTTP 往返，把一张 issue 拉成统一工单，字段与 extra 都对。
func TestFetchOneOverHTTP(t *testing.T) {
	issueBody, err := os.ReadFile("testdata/issue_with_fields.json")
	if err != nil {
		t.Fatalf("读夹具失败：%v", err)
	}
	notesBody, err := os.ReadFile("testdata/notes.json")
	if err != nil {
		t.Fatalf("读夹具失败：%v", err)
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/notes") {
			_, _ = w.Write(notesBody)
			return
		}
		if strings.HasSuffix(r.URL.Path, "/issues/123") {
			_, _ = w.Write(issueBody)
			return
		}
		t.Errorf("意外请求路径：%s", r.URL.Path)
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	a, err := NewAdapter(Config{Project: "musey168/museloop", BaseURL: srv.URL, Token: "test-token"})
	if err != nil {
		t.Fatalf("建适配器失败：%v", err)
	}
	tk, err := a.FetchOne(context.Background(), "123")
	if err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if tk.ID != hostOf(t, srv.URL)+"/musey168/museloop#123" {
		t.Errorf("工单号 = %q", tk.ID)
	}
	if tk.State != "open" || tk.Assignee != "alice" || tk.Priority == nil || *tk.Priority != 1 {
		t.Fatalf("归一结果不对：%+v", tk)
	}
	if len(tk.Comments) != 2 {
		t.Fatalf("评论应 2 条（system note 剔除），实际 %d", len(tk.Comments))
	}
	if _, ok := tk.Extra["milestone"].(map[string]any); !ok {
		t.Fatalf("extra 应保留原始 milestone")
	}
}

// FetchOne 命中 task/incident 时应报错，不当成 issue。
func TestFetchOneRejectsNonIssue(t *testing.T) {
	body := []byte(`{"iid": 7, "title": "一个任务", "state": "opened", "issue_type": "task"}`)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write(body)
	}))
	defer srv.Close()
	a, _ := NewAdapter(Config{Project: "o/r", BaseURL: srv.URL})
	if _, err := a.FetchOne(context.Background(), "7"); err == nil {
		t.Fatal("task 应报错")
	}
}

// Fetch：跳过非 issue，且只对有评论的 issue 才拉 notes。
func TestFetchSkipsNonIssueAndOnlyFetchesNotesWhenPresent(t *testing.T) {
	list := []byte(`[
		{"iid": 1, "title": "有评论", "state": "opened", "issue_type": "issue", "user_notes_count": 2, "web_url": "u1"},
		{"iid": 2, "title": "是 task", "state": "opened", "issue_type": "task", "user_notes_count": 5, "web_url": "u2"},
		{"iid": 3, "title": "没评论", "state": "opened", "issue_type": "issue", "user_notes_count": 0, "web_url": "u3"}
	]`)
	var noteCalls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/notes") {
			atomic.AddInt32(&noteCalls, 1)
			_, _ = w.Write([]byte(`[{"id":1,"body":"hi","system":false,"author":{"username":"bob"}}]`))
			return
		}
		_, _ = w.Write(list)
	}))
	defer srv.Close()

	a, _ := NewAdapter(Config{Project: "o/r", BaseURL: srv.URL})
	tickets, err := a.Fetch(context.Background())
	if err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if len(tickets) != 2 {
		t.Fatalf("应得 2 张非 task 工单，实际 %d", len(tickets))
	}
	if got := atomic.LoadInt32(&noteCalls); got != 1 {
		t.Fatalf("只有 1 张有评论，notes 接口应只调用 1 次，实际 %d", got)
	}
	if len(tickets[0].Comments) != 1 {
		t.Fatalf("有评论的票应有 1 条评论，实际 %d", len(tickets[0].Comments))
	}
}

// 分页达上限时 Fetch 不静默截断：仍按已拉到的数据继续产出工单。
func TestFetchContinuesPastPaginationWarning(t *testing.T) {
	items := make([]map[string]any, perPage)
	for i := range items {
		items[i] = map[string]any{
			"iid": i + 1, "title": "票", "state": "opened", "issue_type": "issue",
			"user_notes_count": 0, "web_url": "u",
		}
	}
	body, _ := json.Marshal(items)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write(body)
	}))
	defer srv.Close()

	a, _ := NewAdapter(Config{Project: "o/r", BaseURL: srv.URL, MaxPages: 2})
	tickets, err := a.Fetch(context.Background())
	if err != nil {
		t.Fatalf("分页告警不应让 Fetch 失败：%v", err)
	}
	if len(tickets) != 2*perPage {
		t.Fatalf("应返回已达上限的全部 %d 条，实际 %d", 2*perPage, len(tickets))
	}
}

// @requires-live 真连 gitlab.com 公共项目匿名拉 1 条 issue 并归一。
// 默认运行；网络不可用 / 401 时 skip（不把网络问题当产品失败）。
// 注意：notes 接口需登录，故这里只验列表 + 归一，不拉 notes。
func TestFetchLiveRead(t *testing.T) {
	if testing.Short() {
		t.Skip("-short 模式跳过真实 GitLab 拉取")
	}
	a, err := NewAdapter(Config{Project: "gitlab-org/gitlab", HTTP: &http.Client{Timeout: 25 * time.Second}, MaxPages: 1})
	if err != nil {
		t.Fatalf("建适配器失败：%v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	raws, err := a.client.listIssues(ctx, a.projectPath(), "all", time.Time{})
	if err != nil {
		var warn *PaginationWarning
		if errors.As(err, &warn) {
			// 达到 MaxPages=1 属正常：本用例只取第 1 页第 1 条。
		} else if liveSkip(t, err) {
			return
		} else {
			t.Fatalf("真实拉取失败：%v", err)
		}
	}
	if len(raws) == 0 {
		t.Skip("真实接口返回空列表，跳过")
	}
	issueMap, issue, err := decodeIssue(raws[0])
	if err != nil {
		t.Fatalf("真实数据解析失败：%v", err)
	}
	tk := Normalize(a.host(), a.project, issueMap, issue, nil)

	if tk.Title == "" {
		t.Error("标题为空")
	}
	if !strings.HasPrefix(tk.ID, "gitlab.com/gitlab-org/gitlab#") {
		t.Errorf("工单号 = %q，应以 gitlab.com/gitlab-org/gitlab# 开头", tk.ID)
	}
	if tk.Labels == nil {
		t.Error("标签不应为 nil")
	}
	if tk.RepoURL != "https://gitlab.com/gitlab-org/gitlab" {
		t.Errorf("仓库地址 = %q", tk.RepoURL)
	}
	pretty, _ := json.MarshalIndent(map[string]any{
		"id": tk.ID, "title": tk.Title, "state": tk.State, "labels": tk.Labels,
		"assignee": tk.Assignee, "priority": tk.Priority, "url": tk.URL,
		"repo_url": tk.RepoURL, "extra_keys": len(tk.Extra),
	}, "", "  ")
	t.Logf("真实拉取结果：\n%s", pretty)
}

// liveSkip 判断真实网络的失败是否该按 skip 处理（网络不可用 / 401 / 限流），返回是否已 skip。
func liveSkip(t *testing.T, err error) bool {
	t.Helper()
	if errors.Is(err, context.DeadlineExceeded) || errors.Is(err, context.Canceled) {
		t.Skipf("GitLab 真实接口超时，跳过 live 用例：%v", err)
		return true
	}
	var apiErr *APIError
	if errors.As(err, &apiErr) {
		switch apiErr.Kind {
		case "transport", "auth", "rate_limited":
			t.Skipf("GitLab 真实接口暂不可用（%s），跳过 live 用例：%v", apiErr.Kind, err)
			return true
		}
	}
	return false
}
