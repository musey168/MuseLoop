package server

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/model"
	"github.com/musey168/museloop/internal/store"
)

// 真起回环 HTTP + 真 SQLite，验证工单列表与详情，不 mock。
func newIssueServer(t *testing.T) (*httptest.Server, *store.Store) {
	t.Helper()
	st, err := store.Open(context.Background(), filepath.Join(t.TempDir(), "musey.db"))
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	t.Cleanup(func() { st.Close() })
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	eng := NewEngine("test")
	eng.SetStore(st)
	ts := httptest.NewServer(eng.Handler())
	t.Cleanup(ts.Close)
	return ts, st
}

func seedIssue(t *testing.T, st *store.Store, id, title, body, status string, labels []string) {
	t.Helper()
	tk := model.Ticket{ID: id, Title: title, Body: body, State: "todo", Labels: labels, Extra: map[string]any{}}
	if _, err := st.UpsertIssue(context.Background(), store.IssueInput{
		Ticket: tk, Source: "file", Status: status,
	}); err != nil {
		t.Fatalf("落库失败：%v", err)
	}
}

func TestIssueListOverHTTP(t *testing.T) {
	ts, st := newIssueServer(t)
	seedIssue(t, st, "1", "调度层同步工单", "认领与派工的闭环", "todo", []string{"bug"})
	seedIssue(t, st, "2", "无关的票", "hello world", "done", []string{"feature"})

	status, body := getJSON(t, ts.URL+"/api/v1/issues")
	if status != http.StatusOK {
		t.Fatalf("列表状态码 = %d，期望 200", status)
	}
	issues, ok := body["issues"].([]any)
	if !ok {
		t.Fatalf("响应缺少 issues 数组：%#v", body)
	}
	if len(issues) != 2 {
		t.Fatalf("应有 2 张工单，得到 %d", len(issues))
	}

	// 中文关键词检索（2 字）。
	_, body = getJSON(t, ts.URL+"/api/v1/issues?q=%E8%B0%83%E5%BA%A6")
	if got := len(body["issues"].([]any)); got != 1 {
		t.Fatalf("检索『调度』应命中 1 张，得到 %d", got)
	}
	// 按状态过滤。
	_, body = getJSON(t, ts.URL+"/api/v1/issues?status=done")
	if got := len(body["issues"].([]any)); got != 1 {
		t.Fatalf("按状态 done 应命中 1 张，得到 %d", got)
	}
}

func TestIssueDetailOverHTTP(t *testing.T) {
	ts, st := newIssueServer(t)
	seedIssue(t, st, "1", "详情票", "", "todo", nil)

	status, body := getJSON(t, ts.URL+"/api/v1/issues/file:1")
	if status != http.StatusOK {
		t.Fatalf("详情状态码 = %d，期望 200", status)
	}
	if body["id"] != "file:1" || body["status"] != "todo" {
		t.Fatalf("详情字段不符：%#v", body)
	}
	// 详情必须暴露认领/尝试/运行/成本字段（缺表时为空/0）。
	for _, k := range []string{"claimed_by", "attempt", "runs", "cost_usd", "cost_cny", "url"} {
		if _, ok := body[k]; !ok {
			t.Errorf("详情缺少字段 %q", k)
		}
	}

	// 不存在的工单 → 404 统一错误体。
	status, body = getJSON(t, ts.URL+"/api/v1/issues/file:nope")
	if status != http.StatusNotFound {
		t.Fatalf("不存在工单状态码 = %d，期望 404", status)
	}
	if e := errorField(t, body); e["code"] != "issue_not_found" {
		t.Errorf("错误码 = %v，期望 issue_not_found", e["code"])
	}
}

func TestIssuesUnavailableWithoutStore(t *testing.T) {
	ts := newTestServer(t) // NewEngine 不带 store
	status, body := getJSON(t, ts.URL+"/api/v1/issues")
	if status != http.StatusServiceUnavailable {
		t.Fatalf("无状态库时状态码 = %d，期望 503", status)
	}
	if e := errorField(t, body); e["code"] != "engine_unavailable" {
		t.Errorf("错误码 = %v，期望 engine_unavailable", e["code"])
	}
}

func TestIssueListWrongMethod(t *testing.T) {
	ts, _ := newIssueServer(t)
	req, err := http.NewRequest(http.MethodPut, ts.URL+"/api/v1/issues", nil)
	if err != nil {
		t.Fatalf("构造请求失败：%v", err)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("PUT 失败：%v", err)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusMethodNotAllowed {
		t.Fatalf("错误方法状态码 = %d，期望 405", resp.StatusCode)
	}
	var body map[string]any
	_ = json.NewDecoder(resp.Body).Decode(&body)
	if e := errorField(t, body); e["code"] != "method_not_allowed" {
		t.Errorf("错误码 = %v，期望 method_not_allowed", e["code"])
	}
}

// 建票经真实 HTTP+SQLite：POST /api/v1/issues 建出 board 票，详情可见、可被认领捡起。
func TestIssueCreateOverHTTP(t *testing.T) {
	ts, _ := newIssueServer(t)

	status, body := postJSON(t, ts.URL+"/api/v1/issues", `{"title":"内建需求板建的票","body":"正文"}`)
	if status != http.StatusCreated {
		t.Fatalf("建票状态码 = %d，期望 201：%#v", status, body)
	}
	id, _ := body["id"].(string)
	if !strings.HasPrefix(id, "board:") {
		t.Fatalf("工单号应以 board: 开头，得到 %q", id)
	}
	if body["source"] != "board" || body["title"] != "内建需求板建的票" || body["status"] != "todo" {
		t.Fatalf("建票返回不符：%#v", body)
	}

	// 详情能看到这张票。
	status, detail := getJSON(t, ts.URL+"/api/v1/issues/"+id)
	if status != http.StatusOK || detail["source"] != "board" || detail["body"] != "正文" {
		t.Fatalf("详情不符：%d %#v", status, detail)
	}

	// 与 file/github 票同构，能被认领流程捡起。
	status, claimed := postJSON(t, ts.URL+"/api/v1/issues/"+id+"/claim", `{"holder":"scheduler:1"}`)
	if status != http.StatusOK || claimed["status"] != "claimed" || claimed["claimed_by"] != "scheduler:1" {
		t.Fatalf("内建板票应能被认领，得到 %d %#v", status, claimed)
	}
}

// 空标题 → 422 校验错，并给出下一步。
func TestIssueCreateEmptyTitle(t *testing.T) {
	ts, _ := newIssueServer(t)
	status, body := postJSON(t, ts.URL+"/api/v1/issues", `{"title":"   "}`)
	if status != http.StatusUnprocessableEntity {
		t.Fatalf("空标题状态码 = %d，期望 422：%#v", status, body)
	}
	if e := errorField(t, body); e["code"] != "title_required" {
		t.Errorf("错误码 = %v，期望 title_required", e["code"])
	}
}
