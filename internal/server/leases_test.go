package server

import (
	"bytes"
	"encoding/json"
	"net/http"
	"strings"
	"testing"
)

// postJSON 发一个真实 HTTP POST（可带 JSON 体），返回状态码与解析后的对象。
func postJSON(t *testing.T, url string, body string) (int, map[string]any) {
	t.Helper()
	var r *http.Request
	var err error
	if body == "" {
		r, err = http.NewRequest(http.MethodPost, url, nil)
	} else {
		r, err = http.NewRequest(http.MethodPost, url, bytes.NewBufferString(body))
		r.Header.Set("Content-Type", "application/json")
	}
	if err != nil {
		t.Fatalf("构造请求失败：%v", err)
	}
	resp, err := http.DefaultClient.Do(r)
	if err != nil {
		t.Fatalf("POST %s 失败：%v", url, err)
	}
	defer func() { _ = resp.Body.Close() }()
	var out map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		t.Fatalf("响应不是合法 JSON：%v", err)
	}
	return resp.StatusCode, out
}

// 认领经真实 HTTP+SQLite：记下持有人、尝试次数、起止时间，状态变 claimed。
func TestClaimOverHTTP(t *testing.T) {
	ts, st := newIssueServer(t)
	seedIssue(t, st, "1", "认领票", "", "todo", nil)

	status, body := postJSON(t, ts.URL+"/api/v1/issues/file:1/claim", `{"holder":"cli:1"}`)
	if status != http.StatusOK {
		t.Fatalf("认领状态码 = %d，期望 200：%#v", status, body)
	}
	if body["claimed_by"] != "cli:1" || body["status"] != "claimed" {
		t.Errorf("认领返回不符：%#v", body)
	}
	if attempt, _ := body["attempt"].(float64); attempt != 1 {
		t.Errorf("attempt = %v，期望 1", body["attempt"])
	}
	for _, k := range []string{"lease_acquired_at", "lease_expires_at"} {
		if s, _ := body[k].(string); s == "" {
			t.Errorf("认领响应缺少 %s：%#v", k, body)
		}
	}
}

// 重复认领返回 409，并说清已被谁认领。
func TestDuplicateClaimOverHTTP409(t *testing.T) {
	ts, st := newIssueServer(t)
	seedIssue(t, st, "1", "认领票", "", "todo", nil)

	if status, _ := postJSON(t, ts.URL+"/api/v1/issues/file:1/claim", `{"holder":"agent:AAA"}`); status != http.StatusOK {
		t.Fatalf("首次认领失败，状态码 %d", status)
	}
	status, body := postJSON(t, ts.URL+"/api/v1/issues/file:1/claim", `{"holder":"agent:BBB"}`)
	if status != http.StatusConflict {
		t.Fatalf("重复认领状态码 = %d，期望 409", status)
	}
	e := errorField(t, body)
	if e["code"] != "issue_already_claimed" {
		t.Errorf("错误码 = %v，期望 issue_already_claimed", e["code"])
	}
	if msg, _ := e["message"].(string); !strings.Contains(msg, "agent:AAA") {
		t.Errorf("错误说明应报出持有人 agent:AAA，得到 %q", msg)
	}
}

// 释放经真实 HTTP：状态回到 todo，持有人清空。
func TestReleaseOverHTTP(t *testing.T) {
	ts, st := newIssueServer(t)
	seedIssue(t, st, "1", "认领票", "", "todo", nil)

	if status, _ := postJSON(t, ts.URL+"/api/v1/issues/file:1/claim", `{"holder":"cli:1"}`); status != http.StatusOK {
		t.Fatalf("认领失败")
	}
	status, body := postJSON(t, ts.URL+"/api/v1/issues/file:1/release", "")
	if status != http.StatusOK {
		t.Fatalf("释放状态码 = %d，期望 200：%#v", status, body)
	}
	if body["status"] != "todo" {
		t.Errorf("释放后状态 = %v，期望 todo", body["status"])
	}
	if cb, _ := body["claimed_by"].(string); cb != "" {
		t.Errorf("释放后不应有持有人，得到 %q", cb)
	}
}

// 认领不存在的票 → 404；释放未认领的票 → 409；错误方法 → 405。
func TestClaimReleaseErrorPaths(t *testing.T) {
	ts, st := newIssueServer(t)
	seedIssue(t, st, "1", "认领票", "", "todo", nil)

	var out map[string]any
	{
		status, body := postJSON(t, ts.URL+"/api/v1/issues/file:nope/claim", `{"holder":"cli:1"}`)
		if status != http.StatusNotFound {
			t.Fatalf("认领不存在票状态码 = %d，期望 404", status)
		}
		if e := errorField(t, body); e["code"] != "issue_not_found" {
			t.Errorf("错误码 = %v，期望 issue_not_found", e["code"])
		}
	}
	{
		status, body := postJSON(t, ts.URL+"/api/v1/issues/file:1/release", "")
		if status != http.StatusConflict {
			t.Fatalf("释放未认领票状态码 = %d，期望 409", status)
		}
		if e := errorField(t, body); e["code"] != "issue_not_claimed" {
			t.Errorf("错误码 = %v，期望 issue_not_claimed", e["code"])
		}
	}
	{
		status, body := getJSON(t, ts.URL+"/api/v1/issues/file:1/claim")
		if status != http.StatusMethodNotAllowed {
			t.Fatalf("GET 认领状态码 = %d，期望 405", status)
		}
		out = body
		if e := errorField(t, out); e["code"] != "method_not_allowed" {
			t.Errorf("错误码 = %v，期望 method_not_allowed", e["code"])
		}
	}
}
