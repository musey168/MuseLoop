package server

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

// 真起一个回环 HTTP 服务，用真实网络请求验证路由与错误体，不 mock。
func newTestServer(t *testing.T) *httptest.Server {
	t.Helper()
	ts := httptest.NewServer(NewEngine("test").Handler())
	t.Cleanup(ts.Close)
	return ts
}

func getJSON(t *testing.T, url string) (int, map[string]any) {
	t.Helper()
	resp, err := http.Get(url)
	if err != nil {
		t.Fatalf("GET %s 失败：%v", url, err)
	}
	defer func() { _ = resp.Body.Close() }()
	var body map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&body); err != nil {
		t.Fatalf("响应不是合法 JSON：%v", err)
	}
	return resp.StatusCode, body
}

func errorField(t *testing.T, body map[string]any) map[string]any {
	t.Helper()
	e, ok := body["error"].(map[string]any)
	if !ok {
		t.Fatalf("响应缺少 error 对象：%#v", body)
	}
	for _, k := range []string{"code", "message", "next"} {
		s, _ := e[k].(string)
		if s == "" {
			t.Errorf("错误体缺少 %s：%#v", k, e)
		}
	}
	return e
}

func TestHealthOverRealHTTP(t *testing.T) {
	ts := newTestServer(t)
	status, body := getJSON(t, ts.URL+"/api/v1/health")
	if status != http.StatusOK {
		t.Fatalf("健康探针状态码 = %d，期望 200", status)
	}
	// 健康探针只暴露引擎自身状态，不得出现任何业务字段。
	allowed := map[string]bool{"status": true, "version": true, "last_tick": true}
	for k := range body {
		if !allowed[k] {
			t.Errorf("健康探针泄露了业务字段：%q", k)
		}
	}
	for _, k := range []string{"issues", "runs", "projects", "cost", "tickets", "leases"} {
		if _, present := body[k]; present {
			t.Errorf("健康探针不应包含 %q", k)
		}
	}
}

func TestUnknownPathReturnsUnified404(t *testing.T) {
	ts := newTestServer(t)
	status, body := getJSON(t, ts.URL+"/api/v1/does-not-exist")
	if status != http.StatusNotFound {
		t.Fatalf("未知路径状态码 = %d，期望 404", status)
	}
	if e := errorField(t, body); e["code"] != "not_found" {
		t.Errorf("错误码 = %v，期望 not_found", e["code"])
	}
}

func TestWrongMethodReturnsUnified405(t *testing.T) {
	ts := newTestServer(t)
	resp, err := http.Post(ts.URL+"/api/v1/health", "application/json", nil)
	if err != nil {
		t.Fatalf("POST 失败：%v", err)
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

func TestBadQueryReturnsUnified400(t *testing.T) {
	ts := newTestServer(t)
	status, body := getJSON(t, ts.URL+"/api/v1/health?bogus=1")
	if status != http.StatusBadRequest {
		t.Fatalf("带非法参数状态码 = %d，期望 400", status)
	}
	if e := errorField(t, body); e["code"] != "bad_request" {
		t.Errorf("错误码 = %v，期望 bad_request", e["code"])
	}
}

// 五类状态码经真实网络逐个验证（409/422/503 尚无业务路由，用生产 WriteError 挂测试路由演示）。
func TestErrorCategoriesOverRealHTTP(t *testing.T) {
	mux := http.NewServeMux()
	register := func(path string, cat Category, code string) {
		mux.HandleFunc(path, func(w http.ResponseWriter, _ *http.Request) {
			WriteError(w, NewAPIError(cat, code, "中文说明：错在哪", "下一步：照做这个"))
		})
	}
	register("/t/400", CatBadRequest, "bad_request")
	register("/t/404", CatNotFound, "not_found")
	register("/t/409", CatConflict, "conflict")
	register("/t/422", CatUnprocessable, "unprocessable")
	register("/t/503", CatUnavailable, "engine_unavailable")
	ts := httptest.NewServer(mux)
	defer ts.Close()

	cases := map[string]int{
		"/t/400": http.StatusBadRequest,
		"/t/404": http.StatusNotFound,
		"/t/409": http.StatusConflict,
		"/t/422": http.StatusUnprocessableEntity,
		"/t/503": http.StatusServiceUnavailable,
	}
	for path, want := range cases {
		status, body := getJSON(t, ts.URL+path)
		if status != want {
			t.Errorf("%s 状态码 = %d，期望 %d", path, status, want)
		}
		errorField(t, body)
	}
}
