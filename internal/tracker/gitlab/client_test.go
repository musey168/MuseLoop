package gitlab

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func fastClient(baseURL string) *Client {
	return &Client{
		BaseURL:    baseURL,
		MaxRetries: intp(2),
		Backoff:    []time.Duration{time.Millisecond},
	}
}

// MaxRetries 指向 0 应关闭重试：只打 1 次就放弃（不能被当成默认 3 次）。
func TestMaxRetriesZeroDisablesRetries(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		atomic.AddInt32(&calls, 1)
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL, MaxRetries: intp(0), Backoff: []time.Duration{time.Millisecond}}
	if _, err := c.get(context.Background(), "/x", nil); err == nil {
		t.Fatal("持续 500 应最终报错")
	}
	if got := atomic.LoadInt32(&calls); got != 1 {
		t.Fatalf("MaxRetries=0 应只请求 1 次，实际 %d", got)
	}

	// nil 才用默认（defaultMaxRetries）。
	if got := (&Client{}).maxRetries(); got != defaultMaxRetries {
		t.Fatalf("nil MaxRetries 应回默认 %d，实际 %d", defaultMaxRetries, got)
	}
}

// 5xx 重试有上限，打完 1+MaxRetries 次就放弃，不无限打接口。
func TestGetRetriesAreBounded(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		atomic.AddInt32(&calls, 1)
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()

	c := fastClient(srv.URL)
	if _, err := c.get(context.Background(), "/x", nil); err == nil {
		t.Fatal("持续 500 应最终报错")
	}
	if got := atomic.LoadInt32(&calls); got != 3 {
		t.Fatalf("应请求 1+MaxRetries=3 次，实际 %d", got)
	}
}

// 认证失败、404 这类错误不重试，一次就停。
func TestGetDoesNotRetryAuthOrNotFound(t *testing.T) {
	for _, status := range []int{http.StatusUnauthorized, http.StatusNotFound} {
		var calls int32
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			atomic.AddInt32(&calls, 1)
			w.WriteHeader(status)
		}))
		c := fastClient(srv.URL)
		if _, err := c.get(context.Background(), "/x", nil); err == nil {
			t.Fatalf("状态 %d 应报错", status)
		}
		if got := atomic.LoadInt32(&calls); got != 1 {
			t.Fatalf("状态 %d 不应重试，实际请求 %d 次", status, got)
		}
		srv.Close()
	}
}

// 限流（429）可重试，重试成功即返回。
func TestGetRetriesRateLimitThenSucceeds(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		if atomic.AddInt32(&calls, 1) == 1 {
			w.WriteHeader(http.StatusTooManyRequests)
			return
		}
		_, _ = w.Write([]byte(`[]`))
	}))
	defer srv.Close()

	c := fastClient(srv.URL)
	if _, err := c.get(context.Background(), "/x", nil); err != nil {
		t.Fatalf("限流后重试应成功：%v", err)
	}
	if got := atomic.LoadInt32(&calls); got != 2 {
		t.Fatalf("应请求 2 次，实际 %d", got)
	}
}

// 403 带 RateLimit-Remaining: 0 归为限流；普通 403 归为权限不足；文案要能看懂。
func TestClassifyForbidden(t *testing.T) {
	rl := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("RateLimit-Remaining", "0")
		w.WriteHeader(http.StatusForbidden)
	}))
	defer rl.Close()
	_, err := fastClient(rl.URL).get(context.Background(), "/x", nil)
	var apiErr *APIError
	if !errors.As(err, &apiErr) || apiErr.Kind != "rate_limited" {
		t.Fatalf("403 + 剩余 0 应判为限流，实际 %v", err)
	}

	denied := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusForbidden)
	}))
	defer denied.Close()
	_, err = fastClient(denied.URL).get(context.Background(), "/x", nil)
	if !errors.As(err, &apiErr) || apiErr.Kind != "auth" {
		t.Fatalf("普通 403 应判为权限不足，实际 %v", err)
	}
}

// PRIVATE-TOKEN 头必须带上；Accept 走 JSON。
func TestRequestSetsPrivateToken(t *testing.T) {
	var token, accept string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		token = r.Header.Get("PRIVATE-TOKEN")
		accept = r.Header.Get("Accept")
		_, _ = w.Write([]byte(`[]`))
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL, Token: "glpat-test"}
	if _, err := c.get(context.Background(), "/x", nil); err != nil {
		t.Fatalf("请求失败：%v", err)
	}
	if token != "glpat-test" {
		t.Fatalf("PRIVATE-TOKEN = %q", token)
	}
	if !strings.Contains(accept, "application/json") {
		t.Fatalf("Accept = %q", accept)
	}
}

// 分页有上限，翻到 MaxPages 就停，不无限翻页；达上限时不能静默截断，
// 必须返回可见的 PaginationWarning，同时把已拉到的数据带回。
func TestListIssuesPaginationCapped(t *testing.T) {
	items := make([]map[string]any, perPage)
	for i := range items {
		items[i] = map[string]any{"iid": i, "title": fmt.Sprintf("票 %d", i)}
	}
	pageBody, _ := json.Marshal(items)

	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddInt32(&calls, 1)
		if !strings.Contains(r.URL.Path, "/issues") {
			t.Errorf("路径异常：%s", r.URL.Path)
		}
		_, _ = w.Write(pageBody)
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL, MaxPages: 3}
	got, err := c.listIssues(context.Background(), "o%2Fr", "all", time.Time{})
	if int(atomic.LoadInt32(&calls)) != 3 {
		t.Fatalf("应翻 3 页即停，实际 %d", atomic.LoadInt32(&calls))
	}
	if len(got) != 3*perPage {
		t.Fatalf("应累计 %d 条，实际 %d", 3*perPage, len(got))
	}
	var warn *PaginationWarning
	if !errors.As(err, &warn) {
		t.Fatalf("达分页上限应返回可见的 PaginationWarning，实际 err=%v", err)
	}
	if warn.Pages != 3 || warn.PerPage != perPage {
		t.Fatalf("告警应写明翻到第 %d 页 × 每页 %d 条，实际 %+v", 3, perPage, warn)
	}
	if warn.Project != "o/r" {
		t.Fatalf("告警应带项目，实际 Project=%q", warn.Project)
	}
	if !strings.Contains(warn.Error(), "o/r") || !strings.Contains(warn.Error(), "3 页") {
		t.Fatalf("告警文案应含项目与页码，实际 %q", warn.Error())
	}
}

// 默认分页预算要足够大（≥ 10000 张），别用 10×100 那种必截断的默认。
func TestDefaultPaginationBudget(t *testing.T) {
	if defaultMaxPages*perPage < 10000 {
		t.Fatalf("默认分页预算 %d×%d=%d 太小，对大项目会截断", defaultMaxPages, perPage, defaultMaxPages*perPage)
	}
}

// notes 分页达上限的告警要带工单号，便于定位是哪张票漏了评论。
func TestListNotesPaginationWarningIncludesIID(t *testing.T) {
	items := make([]map[string]any, perPage)
	for i := range items {
		items[i] = map[string]any{"id": i, "body": "x", "system": false}
	}
	body, _ := json.Marshal(items)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write(body)
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL, MaxPages: 2}
	_, err := c.listNotes(context.Background(), "o%2Fr", "42")
	var warn *PaginationWarning
	if !errors.As(err, &warn) {
		t.Fatalf("达上限应返回 PaginationWarning，实际 %v", err)
	}
	if warn.IID != "42" || warn.Project != "o/r" {
		t.Fatalf("告警应带工单号与项目，实际 %+v", warn)
	}
	if !strings.Contains(warn.Error(), "工单 #42") {
		t.Fatalf("告警文案应含工单号，实际 %q", warn.Error())
	}
}

// since 非零时，请求必须带 GitLab 的 updated_after（updated_at 过滤）参数，且只取 issue 类型。
func TestListIssuesSendsUpdatedAfter(t *testing.T) {
	var gotUpdatedAfter, issueType string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		gotUpdatedAfter = q.Get("updated_after")
		issueType = q.Get("issue_type")
		_, _ = w.Write([]byte(`[]`))
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL}
	since := time.Date(2024, 5, 1, 9, 59, 0, 0, time.UTC)
	if _, err := c.listIssues(context.Background(), "o%2Fr", "all", since); err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if gotUpdatedAfter != "2024-05-01T09:59:00Z" {
		t.Fatalf("请求应带 updated_after=2024-05-01T09:59:00Z，实际 %q", gotUpdatedAfter)
	}
	if issueType != "issue" {
		t.Fatalf("应只取 issue 类型，实际 issue_type=%q", issueType)
	}
}

// 最后一页不满 per_page 时正常停止，不多翻。
func TestListIssuesStopsOnShortPage(t *testing.T) {
	items := make([]map[string]any, 7)
	for i := range items {
		items[i] = map[string]any{"iid": i}
	}
	body, _ := json.Marshal(items)
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		atomic.AddInt32(&calls, 1)
		_, _ = w.Write(body)
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL, MaxPages: 5}
	if _, err := c.listIssues(context.Background(), "o%2Fr", "all", time.Time{}); err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if int(atomic.LoadInt32(&calls)) != 1 {
		t.Fatalf("不满一页应只请求 1 次，实际 %d", atomic.LoadInt32(&calls))
	}
}
