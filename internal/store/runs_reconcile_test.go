package store

import (
	"context"
	"strings"
	"testing"
	"time"
)

// runningRun 落一张 todo 工单（可选认领成租约），再为它起一条 running 运行，返回运行 ID。
func runningRun(t *testing.T, st *Store, ident, holder string, ttl time.Duration) (issueID, runID string) {
	t.Helper()
	ctx := context.Background()
	issueID = seedTicket(t, st, ident)
	if holder != "" {
		if _, err := st.ClaimIssue(ctx, issueID, holder, ttl); err != nil {
			t.Fatalf("认领工单 %s 失败：%v", issueID, err)
		}
	}
	runID, err := st.StartRun(ctx, Run{IssueID: issueID, Attempt: 1})
	if err != nil {
		t.Fatalf("为工单 %s 建运行失败：%v", issueID, err)
	}
	return issueID, runID
}

// 启动对账：上次进程遗留的 running（租约持有人已死/无租约）标 stalled 并留可见事件；
// 当前进程刚建、仍有活租约的运行保持 running 不动。
func TestReconcileInterruptedRunsMarksLegacyAndKeepsLive(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	_, legacyRun := runningRun(t, st, "1", "engine:999999", 30*time.Minute)
	_, liveRun := runningRun(t, st, "2", "engine:alive", 30*time.Minute)

	stalled, err := st.ReconcileInterruptedRuns(ctx, OrphanRunOptions{
		// 只有 live 持有人算活着；legacy 持有人已死。
		LiveLease: func(holder string, _ time.Time) bool { return holder == "engine:alive" },
	})
	if err != nil {
		t.Fatalf("启动对账失败：%v", err)
	}
	if len(stalled) != 1 || stalled[0] != legacyRun {
		t.Fatalf("应只标记遗留运行 %s，实际 %v", legacyRun, stalled)
	}

	got, err := st.GetRun(ctx, legacyRun)
	if err != nil {
		t.Fatalf("查遗留运行失败：%v", err)
	}
	if got.Status != RunStalled {
		t.Errorf("遗留运行状态应为 %q，得到 %q", RunStalled, got.Status)
	}
	if got.FinishedAt == "" {
		t.Errorf("遗留运行应收尾，finished_at 仍为空")
	}
	if !strings.Contains(got.ExitReason, "引擎重启") {
		t.Errorf("遗留运行原因应写明引擎重启，得到 %q", got.ExitReason)
	}

	events, err := st.ListRunEventsByRun(ctx, legacyRun, 0)
	if err != nil {
		t.Fatalf("列遗留运行事件失败：%v", err)
	}
	if len(events) != 1 || events[0].Kind != RunEventStalled ||
		!strings.Contains(events[0].Message, "引擎重启") {
		t.Fatalf("应对遗留运行写一条 stall 事件，得到 %+v", events)
	}

	// 当前进程的活租约运行不受影响。
	kept, err := st.GetRun(ctx, liveRun)
	if err != nil {
		t.Fatalf("查活运行失败：%v", err)
	}
	if kept.Status != RunRunning {
		t.Errorf("活租约运行应保持 %q，得到 %q", RunRunning, kept.Status)
	}
	if liveEvents, _ := st.ListRunEventsByRun(ctx, liveRun, 0); len(liveEvents) != 0 {
		t.Errorf("活租约运行不应被写事件，得到 %+v", liveEvents)
	}
}

// 没有租约记录的遗留在跑运行（例如上次进程在认领落库前就崩了），也应按遗留处理。
func TestReconcileInterruptedRunsMarksRunsWithoutLease(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	_, runID := runningRun(t, st, "3", "", 0)
	stalled, err := st.ReconcileInterruptedRuns(ctx, OrphanRunOptions{})
	if err != nil {
		t.Fatalf("启动对账失败：%v", err)
	}
	if len(stalled) != 1 || stalled[0] != runID {
		t.Fatalf("无租约的 running 应被标记，实际 %v", stalled)
	}
}

// 默认判活（LiveLease 为 nil）时：持有人非空且租约未过期算活着，过期算遗留。
func TestReconcileInterruptedRunsDefaultLivenessByExpiry(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	_, expiredRun := runningRun(t, st, "4", "manual", 10*time.Millisecond)
	_, validRun := runningRun(t, st, "5", "manual", time.Hour)
	// 让 4 号租约过期。
	time.Sleep(20 * time.Millisecond)

	stalled, err := st.ReconcileInterruptedRuns(ctx, OrphanRunOptions{})
	if err != nil {
		t.Fatalf("启动对账失败：%v", err)
	}
	if len(stalled) != 1 || stalled[0] != expiredRun {
		t.Fatalf("应只标记过期租约的运行 %s，实际 %v", expiredRun, stalled)
	}
	if got, _ := st.GetRun(ctx, validRun); got.Status != RunRunning {
		t.Errorf("未过期租约运行应保持 running，得到 %q", got.Status)
	}
}

// 优雅停机兜底：把所有仍在 running 的运行标 stalled（引擎停机），并写可见事件。
func TestStallRunningRunsMarksAllWithShutdownReason(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	_, runA := runningRun(t, st, "6", "engine:alive", time.Hour)
	_, runB := runningRun(t, st, "7", "engine:alive", time.Hour)

	stalled, err := st.StallRunningRuns(ctx, RunInterruptEngineShutdown)
	if err != nil {
		t.Fatalf("停机兜底失败：%v", err)
	}
	if len(stalled) != 2 {
		t.Fatalf("应标记 2 条在跑运行，实际 %v", stalled)
	}
	for _, id := range []string{runA, runB} {
		got, err := st.GetRun(ctx, id)
		if err != nil {
			t.Fatalf("查运行 %s 失败：%v", id, err)
		}
		if got.Status != RunStalled || !strings.Contains(got.ExitReason, "引擎停机") {
			t.Errorf("运行 %s 应为 stalled/引擎停机，得到 %q/%q", id, got.Status, got.ExitReason)
		}
	}
	// 已收尾的运行不会被重复标记。
	if again, _ := st.StallRunningRuns(ctx, RunInterruptEngineShutdown); len(again) != 0 {
		t.Errorf("没有在跑运行时应标记 0 条，得到 %v", again)
	}
}

func TestReconcileInterruptedRunsNoopWhenNoneRunning(t *testing.T) {
	st := newIssueStore(t)
	stalled, err := st.ReconcileInterruptedRuns(context.Background(), OrphanRunOptions{})
	if err != nil {
		t.Fatalf("空库启动对账失败：%v", err)
	}
	if len(stalled) != 0 {
		t.Fatalf("空库不应标记任何运行，得到 %v", stalled)
	}
}
