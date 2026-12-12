package github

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
		MaxRetries: 2,
		Backoff:    []time.Duration{time.Millisecond},
	}
}

// 验收④：5xx 重试有上限，打完 1+MaxRetries 次就放弃，不无限打接口。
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

// 验收④：认证失败、404 这类错误不重试，一次就停。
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

// 验收④：限流（429）可重试，重试成功即返回。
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

// 验收④：分页有上限，翻到 MaxPages 就停，不无限翻页；但达上限时不能静默截断，
// 必须返回可见的 PaginationWarning，同时把已拉到的数据带回。
func TestListIssuesPaginationCapped(t *testing.T) {
	items := make([]map[string]any, perPage)
	for i := range items {
		items[i] = map[string]any{"number": i, "title": fmt.Sprintf("票 %d", i)}
	}
	pageBody, _ := json.Marshal(items)

	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		atomic.AddInt32(&calls, 1)
		if !strings.HasPrefix(r.URL.Path, "/repos/o/r/issues") {
			t.Errorf("路径异常：%s", r.URL.Path)
		}
		_, _ = w.Write(pageBody)
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL, MaxPages: 3}
	got, err := c.listIssues(context.Background(), "o", "r", "all", time.Time{})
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
}

// since 非零时，请求必须带上 GitHub 的 since（updated_at 过滤）参数。
func TestListIssuesSendsSince(t *testing.T) {
	var gotSince string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotSince = r.URL.Query().Get("since")
		_, _ = w.Write([]byte(`[]`))
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL}
	since := time.Date(2024, 5, 1, 9, 59, 0, 0, time.UTC)
	if _, err := c.listIssues(context.Background(), "o", "r", "all", since); err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if gotSince != "2024-05-01T09:59:00Z" {
		t.Fatalf("请求应带 since=2024-05-01T09:59:00Z，实际 %q", gotSince)
	}
}

// 最后一页不满 per_page 时正常停止，不多翻。
func TestListIssuesStopsOnShortPage(t *testing.T) {
	items := make([]map[string]any, 7)
	for i := range items {
		items[i] = map[string]any{"number": i}
	}
	body, _ := json.Marshal(items)
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		atomic.AddInt32(&calls, 1)
		_, _ = w.Write(body)
	}))
	defer srv.Close()

	c := &Client{BaseURL: srv.URL, MaxPages: 5}
	if _, err := c.listIssues(context.Background(), "o", "r", "all", time.Time{}); err != nil {
		t.Fatalf("拉取失败：%v", err)
	}
	if int(atomic.LoadInt32(&calls)) != 1 {
		t.Fatalf("不满一页应只请求 1 次，实际 %d", atomic.LoadInt32(&calls))
	}
}
