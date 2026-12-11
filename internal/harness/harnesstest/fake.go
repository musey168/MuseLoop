// Package harnesstest 提供内存态的假 harness driver，实现 harness.Driver。
//
// 它用于不需要真 Codex 的契约测试与闭环测试：线程、工作区映射都在内存里，
// 回合可脚本化地产出交接文件。它是测试替身，不是被测的抽象层。
package harnesstest

import (
	"context"
	"fmt"
	"sync"

	"github.com/musey168/museloop/internal/harness"
)

// Fake 是内存态的假 driver。
type Fake struct {
	mu      sync.Mutex
	started bool
	seq     int
	threads map[string]string // 线程 ID -> 工作区路径

	// ExitReason / Usage / Events 决定一回合的结果、用量与事件。
	ExitReason harness.ExitReason
	Usage      harness.Usage
	Events     []harness.Event
	// OnTurn 若设置，RunTurn 时以线程的工作区路径调用它（例如写交接文件）。
	OnTurn func(workspacePath string) error
	// ResumeTurns 控制 Resume 对已知线程返回的历史回合数；0 表示上下文丢失。
	ResumeTurns int
}

var _ harness.Driver = (*Fake)(nil)

// New 建一个 Fake：默认正常完成、有 1 回合历史。
func New() *Fake {
	return &Fake{
		threads:     map[string]string{},
		ExitReason:  harness.ExitCompleted,
		ResumeTurns: 1,
	}
}

func (f *Fake) Start(ctx context.Context) error {
	f.mu.Lock()
	f.started = true
	f.mu.Unlock()
	return nil
}

func (f *Fake) OpenThread(ctx context.Context, p harness.OpenThreadParams) (harness.Thread, error) {
	if err := ctx.Err(); err != nil {
		return harness.Thread{}, err
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	f.seq++
	id := fmt.Sprintf("fake-thread-%d", f.seq)
	f.threads[id] = p.WorkspacePath
	return harness.Thread{ID: id}, nil
}

func (f *Fake) RunTurn(ctx context.Context, t harness.Thread, p harness.RunTurnParams) (harness.TurnResult, error) {
	if err := ctx.Err(); err != nil {
		return harness.TurnResult{}, err
	}
	f.mu.Lock()
	ws, ok := f.threads[t.ID]
	reason := f.ExitReason
	usage := f.Usage
	events := append([]harness.Event(nil), f.Events...)
	onTurn := f.OnTurn
	f.mu.Unlock()
	if !ok {
		return harness.TurnResult{}, fmt.Errorf("未知线程 %s", t.ID)
	}
	if p.OnEvent != nil {
		for _, e := range events {
			p.OnEvent(e)
		}
	}
	if onTurn != nil {
		if err := onTurn(ws); err != nil {
			return harness.TurnResult{}, err
		}
	}
	return harness.TurnResult{ThreadID: t.ID, ExitReason: reason, Usage: usage}, nil
}

func (f *Fake) Resume(ctx context.Context, threadID string) (harness.Thread, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if _, ok := f.threads[threadID]; !ok {
		return harness.Thread{}, fmt.Errorf("线程 %s 不存在，上下文丢失", threadID)
	}
	if f.ResumeTurns == 0 {
		return harness.Thread{}, fmt.Errorf("线程 %s 历史回合为空，上下文丢失", threadID)
	}
	return harness.Thread{ID: threadID}, nil
}

func (f *Fake) Close(ctx context.Context) error {
	f.mu.Lock()
	f.started = false
	f.mu.Unlock()
	return nil
}

func (f *Fake) Health(ctx context.Context) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if !f.started {
		return fmt.Errorf("假 driver 未启动")
	}
	return nil
}
