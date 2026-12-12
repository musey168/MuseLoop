package client

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func addrOf(ts *httptest.Server) string {
	return strings.TrimPrefix(ts.URL, "http://")
}

func TestHealthParsesRealResponse(t *testing.T) {
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"status":"running","version":"1.2.3","last_tick":"2026-03-01T08:30:00Z"}`))
	}))
	defer ts.Close()

	h, err := New(addrOf(ts)).Health(context.Background())
	if err != nil {
		t.Fatalf("Health 出错：%v", err)
	}
	if h.Status != "running" || h.Version != "1.2.3" {
		t.Errorf("解析结果不对：%+v", h)
	}
	if !h.LastTick.Equal(time.Date(2026, 3, 1, 8, 30, 0, 0, time.UTC)) {
		t.Errorf("last_tick = %v", h.LastTick)
	}
}

func TestErrorParsedIntoAPIError(t *testing.T) {
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusNotFound)
		_, _ = w.Write([]byte(`{"error":{"code":"not_found","message":"工作区不存在：102","next":"先执行 musey dispatch 102"}}`))
	}))
	defer ts.Close()

	_, err := New(addrOf(ts)).Health(context.Background())
	var ae *APIError
	if !errors.As(err, &ae) {
		t.Fatalf("错误应为 *APIError，得到 %T：%v", err, err)
	}
	if ae.Status != http.StatusNotFound || ae.Code != "not_found" || ae.Message != "工作区不存在：102" || ae.Next == "" {
		t.Errorf("解析的错误体不对：%+v", ae)
	}
}

func TestUnreachableEngine(t *testing.T) {
	_, err := New("127.0.0.1:1").Health(context.Background())
	if err == nil {
		t.Fatal("连不上时应返回错误")
	}
	if !strings.Contains(err.Error(), "引擎不可用") {
		t.Errorf("错误应说明引擎不可用：%v", err)
	}
}
