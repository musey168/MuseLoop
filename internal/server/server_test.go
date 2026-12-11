package server

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func getHealth(t *testing.T, h http.Handler) map[string]any {
	t.Helper()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/health", nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("健康探针应返回 200，得到 %d", rec.Code)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("响应不是合法 JSON：%v", err)
	}
	return body
}

func TestHealthReportsStatusVersionLastTick(t *testing.T) {
	engine := NewEngine("1.2.3")
	body := getHealth(t, engine.Handler())

	if body["status"] != "running" {
		t.Errorf("引擎状态应为 running，得到 %v", body["status"])
	}
	if body["version"] != "1.2.3" {
		t.Errorf("版本应为 1.2.3，得到 %v", body["version"])
	}
	raw, ok := body["last_tick"].(string)
	if !ok {
		t.Fatalf("last_tick 应为时间字符串，得到 %T", body["last_tick"])
	}
	if _, err := time.Parse(time.RFC3339Nano, raw); err != nil {
		t.Errorf("last_tick 应是 RFC3339 时间，得到 %q（%v）", raw, err)
	}
}

func TestTickAdvancesLastTick(t *testing.T) {
	engine := NewEngine("dev")
	first, _ := time.Parse(time.RFC3339Nano, getHealth(t, engine.Handler())["last_tick"].(string))

	time.Sleep(2 * time.Millisecond)
	engine.Tick()
	second, _ := time.Parse(time.RFC3339Nano, getHealth(t, engine.Handler())["last_tick"].(string))

	if !second.After(first) {
		t.Errorf("心跳后 last_tick 应前进：first=%v second=%v", first, second)
	}
}

func TestListenAddrIsLoopbackOnly(t *testing.T) {
	if ListenAddr != "127.0.0.1:7878" {
		t.Fatalf("监听地址必须固定为回环 127.0.0.1:7878，得到 %q", ListenAddr)
	}
}
