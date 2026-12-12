// @requires-live 依赖本机 git：真实 SQLite + 真实 worktree + 假 driver，验证资源刹车在真调度下
// 「超阈值本跳不派、日志写明原因、不崩；未超阈值正常派工」。阈值判定逻辑另见 concurrency_test。
package scheduler

import (
	"context"
	"log"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

// syncBuf 是并发安全的日志缓冲，供测试捕获主循环日志（loop 与派工 goroutine 都会写 log）。
type syncBuf struct {
	mu sync.Mutex
	b  strings.Builder
}

func (s *syncBuf) Write(p []byte) (int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.b.Write(p)
}

func (s *syncBuf) String() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.b.String()
}

// 资源刹车：ResourceOK 判不放行时，本跳一张都不派、工单留在 todo、日志写明原因，主循环不崩。
func TestLoopResourceBrakeSkipsDispatch(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	const remote = "https://example.com/museloop/brake.git"
	tasksDir := t.TempDir()
	writeTask(t, tasksDir, "1", "刹车票", remote)
	wsRoot := filepath.Join(t.TempDir(), "ws")

	var buf syncBuf
	prev := log.Writer()
	log.SetOutput(&buf)
	defer log.SetOutput(prev)

	loop, err := NewLoop(LoopConfig{
		RunOne:   loopTestConfig(t, st, remote, tasksDir, wsRoot, nil),
		Interval: 10 * time.Millisecond,
		Concurrency: LimiterConfig{
			GlobalMax:  10,
			ResourceOK: func() (bool, string) { return false, "swap 占用 4.0G，超过 3.5G 阈值" },
		},
	})
	if err != nil {
		t.Fatalf("NewLoop 失败：%v", err)
	}
	runCtx, cancel := context.WithTimeout(ctx, 80*time.Millisecond)
	defer cancel()
	loop.Run(runCtx)

	gi, err := st.GetIssue(ctx, "file:1")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	if gi.Status != "todo" {
		t.Errorf("资源刹车时工单应留在 todo，得到 %q", gi.Status)
	}
	if snap := loop.Metrics().Snapshot(); snap.Dispatches != 0 {
		t.Errorf("资源刹车时不应派工，得到派工 %d", snap.Dispatches)
	}
	logs := buf.String()
	if !strings.Contains(logs, "本跳不派") || !strings.Contains(logs, "swap 占用 4.0G") {
		t.Errorf("日志应写明因资源刹车没派及原因，实际日志：\n%s", logs)
	}
	t.Logf("主循环真实刹车日志：\n%s", strings.TrimSpace(logs))
}

// 资源未超阈值时正常派工，工单推进到 waiting_human。
func TestLoopResourceBrakeAllowsDispatch(t *testing.T) {
	ctx := context.Background()
	st := openStore(t)
	const remote = "https://example.com/museloop/brake-ok.git"
	tasksDir := t.TempDir()
	writeTask(t, tasksDir, "1", "健康票", remote)
	wsRoot := filepath.Join(t.TempDir(), "ws")

	loop, err := NewLoop(LoopConfig{
		RunOne:   loopTestConfig(t, st, remote, tasksDir, wsRoot, nil),
		Interval: 10 * time.Millisecond,
		Concurrency: LimiterConfig{
			GlobalMax:  10,
			ResourceOK: func() (bool, string) { return true, "" },
		},
	})
	if err != nil {
		t.Fatalf("NewLoop 失败：%v", err)
	}
	runCtx, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	loop.Run(runCtx)

	gi, err := st.GetIssue(ctx, "file:1")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	if gi.Status != "waiting_human" {
		t.Errorf("资源健康时应派工并推进到 waiting_human，得到 %q", gi.Status)
	}
	if snap := loop.Metrics().Snapshot(); snap.Dispatches != 1 {
		t.Errorf("资源健康时应派工 1 张，得到 %d", snap.Dispatches)
	}
}
