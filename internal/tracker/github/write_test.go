package github

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/store"
)

func writeClient(baseURL string) *Client {
	return &Client{BaseURL: baseURL, Token: "test-token", MaxRetries: 2, UserAgent: "museloop-test"}
}

// 验收①：状态写回走 PATCH /issues/{number}，closed 带 state_reason=completed，open 不带。
func TestWriteStateOverHTTP(t *testing.T) {
	var bodies []map[string]string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPatch {
			t.Errorf("状态写回应走 PATCH，实际 %s", r.Method)
		}
		if r.URL.Path != "/repos/o/r/issues/42" {
			t.Errorf("路径不对：%s", r.URL.Path)
		}
		if got := r.Header.Get("Authorization"); got != "Bearer test-token" {
			t.Errorf("认证头不对：%q", got)
		}
		var body map[string]string
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Errorf("解析请求体失败：%v", err)
		}
		bodies = append(bodies, body)
		_, _ = w.Write([]byte(`{"number":42}`))
	}))
	defer srv.Close()

	a := &Adapter{owner: "o", repo: "r", client: writeClient(srv.URL)}
	if err := a.WriteState(context.Background(), "42", "closed"); err != nil {
		t.Fatalf("关闭失败：%v", err)
	}
	if err := a.WriteState(context.Background(), "o/r#42", "OPEN"); err != nil {
		t.Fatalf("重开失败：%v", err)
	}

	if len(bodies) != 2 {
		t.Fatalf("应发 2 次请求，实际 %d", len(bodies))
	}
	if bodies[0]["state"] != "closed" || bodies[0]["state_reason"] != "completed" {
		t.Errorf("关闭请求体不对：%v", bodies[0])
	}
	if bodies[1]["state"] != "open" || bodies[1]["state_reason"] != "" {
		t.Errorf("重开请求体不对：%v", bodies[1])
	}
}

// 状态只接受 GitHub 原生 open / closed；未知状态在发请求前就报错。
func TestWriteStateRejectsUnknownState(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		atomic.AddInt32(&calls, 1)
	}))
	defer srv.Close()

	a := &Adapter{owner: "o", repo: "r", client: writeClient(srv.URL)}
	err := a.WriteState(context.Background(), "42", "running")
	if err == nil || !strings.Contains(err.Error(), "open") || !strings.Contains(err.Error(), "closed") {
		t.Fatalf("未知状态应报错并说明可选值，实际 %v", err)
	}
	if atomic.LoadInt32(&calls) != 0 {
		t.Fatal("未知状态不应发请求")
	}
}

// 验收②：评论写回走 POST /issues/{number}/comments，返回平台评论 ID。
func TestWriteCommentOverHTTP(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			t.Errorf("评论写回应走 POST，实际 %s", r.Method)
		}
		if r.URL.Path != "/repos/o/r/issues/42/comments" {
			t.Errorf("路径不对：%s", r.URL.Path)
		}
		if got := r.Header.Get("Content-Type"); got != "application/json" {
			t.Errorf("Content-Type 不对：%q", got)
		}
		var body map[string]string
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Errorf("解析请求体失败：%v", err)
		}
		if body["body"] != "验收通过" {
			t.Errorf("评论正文不对：%v", body)
		}
		w.WriteHeader(http.StatusCreated)
		_, _ = w.Write([]byte(`{"id":123456}`))
	}))
	defer srv.Close()

	a := &Adapter{owner: "o", repo: "r", client: writeClient(srv.URL)}
	id, err := a.WriteComment(context.Background(), "42", "验收通过")
	if err != nil {
		t.Fatalf("写评论失败：%v", err)
	}
	if id != "123456" {
		t.Fatalf("评论 ID = %q", id)
	}
}

// 空评论与空编号在发请求前就报错。
func TestWriteRejectsEmptyInput(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		atomic.AddInt32(&calls, 1)
	}))
	defer srv.Close()

	a := &Adapter{owner: "o", repo: "r", client: writeClient(srv.URL)}
	if _, err := a.WriteComment(context.Background(), "42", " \n\t"); err == nil {
		t.Fatal("空评论应报错")
	}
	if err := a.WriteState(context.Background(), " ", "closed"); err == nil {
		t.Fatal("空编号应报错")
	}
	if atomic.LoadInt32(&calls) != 0 {
		t.Fatal("空输入不应发请求")
	}
}

// 写请求不做重试：失败一次就报错，避免重复评论。
func TestWriteRequestsDoNotRetry(t *testing.T) {
	var calls int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		atomic.AddInt32(&calls, 1)
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()

	a := &Adapter{owner: "o", repo: "r", client: writeClient(srv.URL)}
	if _, err := a.WriteComment(context.Background(), "42", "x"); err == nil {
		t.Fatal("500 应报错")
	}
	if err := a.WriteState(context.Background(), "42", "closed"); err == nil {
		t.Fatal("500 应报错")
	}
	if got := atomic.LoadInt32(&calls); got != 2 {
		t.Fatalf("每次写请求只应发 1 次，两次写共 2 次，实际 %d", got)
	}
}

// 验收③：写回失败不影响引擎自身状态，错误可见。
func TestWriteFailureKeepsLocalStateAndReturnsError(t *testing.T) {
	ctx := context.Background()
	st, err := store.Open(ctx, t.TempDir()+"/musey.db")
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	defer st.Close()
	if err := st.Migrate(ctx); err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	const issueID = "github:o/r#42"
	if _, err := st.SyncIssue(ctx, store.IssueInput{
		Ticket: model.Ticket{ID: "o/r#42", Title: "正在跑", State: "open", Extra: map[string]any{}},
		Source: "github", Status: "running",
	}); err != nil {
		t.Fatalf("落库失败：%v", err)
	}

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()
	a := &Adapter{owner: "o", repo: "r", client: writeClient(srv.URL)}

	stateErr := a.WriteState(ctx, "42", "closed")
	_, commentErr := a.WriteComment(ctx, "42", "修好了")
	if stateErr == nil || commentErr == nil {
		t.Fatalf("500 应两次都报错，实际 state=%v comment=%v", stateErr, commentErr)
	}
	if !strings.Contains(stateErr.Error(), "500") || !strings.Contains(commentErr.Error(), "500") {
		t.Errorf("错误应能看到 500，实际 %v / %v", stateErr, commentErr)
	}
	d, err := st.GetIssue(ctx, issueID)
	if err != nil {
		t.Fatalf("读本地工单失败：%v", err)
	}
	if d.Status != "running" {
		t.Fatalf("写回失败不应改本地状态，实际 %q", d.Status)
	}
}

// 成功响应缺少评论 ID 时按解析失败报错，不返回空 ID 冒充成功。
func TestWriteCommentRejectsMissingID(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusCreated)
		_, _ = w.Write([]byte(`{}`))
	}))
	defer srv.Close()

	a := &Adapter{owner: "o", repo: "r", client: writeClient(srv.URL)}
	id, err := a.WriteComment(context.Background(), "42", "x")
	if err == nil || id != "" {
		t.Fatalf("缺少评论 ID 应报错，实际 id=%q err=%v", id, err)
	}
}

// @requires-live 验收①②：对真实测试 issue 写评论与关闭状态，再用读接口读回核对。
// 用法：MUSELOOP_LIVE_GITHUB=1 MUSELOOP_LIVE_ISSUE=<测试 issue 号> go test -run TestWriteBackLive ./internal/tracker/github
func TestWriteBackLive(t *testing.T) {
	if os.Getenv("MUSELOOP_LIVE_GITHUB") == "" {
		t.Skip("设 MUSELOOP_LIVE_GITHUB=1 才跑真实 GitHub 写回")
	}
	number := strings.TrimSpace(os.Getenv("MUSELOOP_LIVE_ISSUE"))
	if number == "" {
		t.Fatal("真实写回需要 MUSELOOP_LIVE_ISSUE（测试 issue 号）")
	}
	a, err := NewAdapter(Config{Owner: "musey168", Repo: "museloop"})
	if err != nil {
		t.Fatalf("建适配器失败：%v", err)
	}
	ctx := context.Background()
	marker := fmt.Sprintf("museloop #81 写回验收：%d", os.Getpid())

	commentID, err := a.WriteComment(ctx, number, marker)
	if err != nil {
		t.Fatalf("写评论失败：%v", err)
	}
	if _, err := strconv.ParseInt(commentID, 10, 64); err != nil {
		t.Fatalf("评论 ID 不是数字：%q", commentID)
	}
	if err := a.WriteState(ctx, number, "closed"); err != nil {
		t.Fatalf("关闭失败：%v", err)
	}
	t.Cleanup(func() {
		if err := a.WriteState(context.Background(), number, "closed"); err != nil {
			t.Logf("收尾关闭测试 issue 失败：%v", err)
		}
	})

	tk, err := a.FetchOne(ctx, number)
	if err != nil {
		t.Fatalf("读回失败：%v", err)
	}
	if tk.State != "closed" {
		t.Fatalf("读回状态 = %q", tk.State)
	}
	var found bool
	for _, c := range tk.Comments {
		if c.ID == commentID && c.Body == marker {
			found = true
		}
	}
	if !found {
		t.Fatalf("读回评论未找到 %s：%+v", commentID, tk.Comments)
	}
	t.Logf("真实写回成功：issue #%s，评论 ID %s，状态 %s", number, commentID, tk.State)
}
