// Package server 提供 museloop 的 HTTP 服务，目前只有健康探针。
// 监听地址固定为回环 127.0.0.1:7878，不接受配置覆盖（规格-总览 · 硬约束）。
package server

import (
	"encoding/json"
	"net/http"
	"sync"
	"time"
)

// ListenAddr 是固定的监听地址：只绑本机回环，配置文件改不动它。
const ListenAddr = "127.0.0.1:7878"

// Engine 持有引擎的运行时状态，供健康探针读取。
type Engine struct {
	version string

	mu       sync.Mutex
	status   string
	lastTick time.Time
}

// NewEngine 创建一个处于 running 状态的引擎状态持有者。
func NewEngine(version string) *Engine {
	return &Engine{
		version:  version,
		status:   "running",
		lastTick: time.Now(),
	}
}

// Tick 记录一次心跳（主循环每跳调用一次）。
func (e *Engine) Tick() {
	e.mu.Lock()
	e.lastTick = time.Now()
	e.mu.Unlock()
}

// TickEvery 每隔 d 让引擎心跳一次，用于占位的主循环。
func TickEvery(e *Engine, d time.Duration) {
	t := time.NewTicker(d)
	defer t.Stop()
	for range t.C {
		e.Tick()
	}
}

type healthResponse struct {
	Status   string    `json:"status"`
	Version  string    `json:"version"`
	LastTick time.Time `json:"last_tick"`
}

// Handler 返回带健康探针的 HTTP 处理器。
func (e *Engine) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/v1/health", func(w http.ResponseWriter, _ *http.Request) {
		e.mu.Lock()
		resp := healthResponse{Status: e.status, Version: e.version, LastTick: e.lastTick}
		e.mu.Unlock()
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		_ = json.NewEncoder(w).Encode(resp)
	})
	return mux
}
