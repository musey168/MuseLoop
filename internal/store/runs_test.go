package store

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"
)

// 运行历史落库与回查：真 SQLite，不 mock。验证列表/详情/事件/终态收敛/永久可查。
func TestRunHistoryLifecycle(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	runID, err := st.StartRun(ctx, Run{IssueID: "file:91", ProjectID: "museloop", Attempt: 2, Model: "MiniMax-M2.7-highspeed"})
	if err != nil {
		t.Fatalf("建运行失败：%v", err)
	}
	if !strings.HasPrefix(runID, "run-") {
		t.Errorf("运行 ID 应以 run- 开头，得到 %q", runID)
	}

	// 起线程后补写线程 ID。
	if err := st.SetRunThread(ctx, runID, "thread-abc", "MiniMax-M2.7-highspeed"); err != nil {
		t.Fatalf("补写线程失败：%v", err)
	}

	// 运行中的事件按 run_id 归集，可增量拉取。
	if err := st.AppendRunEventForRun(ctx, runID, "file:91", RunEventText, "开始干活", nil); err != nil {
		t.Fatal(err)
	}
	if err := st.AppendRunEventForRun(ctx, runID, "file:91", RunEventTool, "commandExecution", nil); err != nil {
		t.Fatal(err)
	}

	got, err := st.GetRun(ctx, runID)
	if err != nil {
		t.Fatalf("查运行失败：%v", err)
	}
	if got.Status != RunRunning || got.ThreadID != "thread-abc" || got.Attempt != 2 {
		t.Fatalf("运行中字段不对：%+v", got)
	}
	if got.FinishedAt != "" {
		t.Errorf("未结束的运行 finished_at 应为空，得到 %q", got.FinishedAt)
	}

	events, err := st.ListRunEventsByRun(ctx, runID, 0)
	if err != nil {
		t.Fatalf("列事件失败：%v", err)
	}
	if len(events) != 2 || events[0].Kind != RunEventText || events[1].Kind != RunEventTool {
		t.Fatalf("事件不对：%+v", events)
	}
	// since 只取新事件。
	more, err := st.ListRunEventsByRun(ctx, runID, events[0].ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(more) != 1 || more[0].Kind != RunEventTool {
		t.Fatalf("since 增量应只返回后一条，得到 %+v", more)
	}

	// 收敛到终态：状态、结束时间、失败原因、成本一次写清。
	if err := st.FinishRun(ctx, runID, RunFinish{Status: RunOK, ExitReason: "", Workspace: "/w/91", CostUSD: 0, CostCNY: 0}); err != nil {
		t.Fatalf("收敛运行失败：%v", err)
	}
	got, err = st.GetRun(ctx, runID)
	if err != nil {
		t.Fatal(err)
	}
	if got.Status != RunOK || got.FinishedAt == "" || got.Workspace != "/w/91" {
		t.Fatalf("终态字段不对：%+v", got)
	}

	// 运行历史永久在：清掉工作区目录与本次进程重启都不删它（无任何删除路径）。重开库仍查得到。
	if err := st.Close(); err != nil {
		t.Fatalf("关库失败：%v", err)
	}
	st2 := openMigrated(t, st.Path())
	defer st2.Close()
	if _, err := st2.GetRun(ctx, runID); err != nil {
		t.Fatalf("重开库后运行历史应仍在，得到错误：%v", err)
	}
}

// 列表过滤与排序：按 issue_id / status 过滤，最近的在前。
func TestListRunsFilterAndOrder(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	old, err := st.StartRun(ctx, Run{IssueID: "file:1", Status: RunOK, StartedAt: "2026-01-01T00:00:00Z"})
	if err != nil {
		t.Fatal(err)
	}
	_ = old
	recent, err := st.StartRun(ctx, Run{IssueID: "file:1", Status: RunRunning, StartedAt: "2026-02-01T00:00:00Z"})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := st.StartRun(ctx, Run{IssueID: "file:2", Status: RunOK, StartedAt: "2026-01-15T00:00:00Z"}); err != nil {
		t.Fatal(err)
	}

	all, err := st.ListRuns(ctx, RunFilter{IssueID: "file:1"})
	if err != nil {
		t.Fatal(err)
	}
	if len(all) != 2 || all[0].ID != recent {
		t.Fatalf("按工单过滤/排序不对：%+v", all)
	}
	running, err := st.ListRuns(ctx, RunFilter{Status: RunRunning})
	if err != nil {
		t.Fatal(err)
	}
	if len(running) != 1 || running[0].ID != recent {
		t.Fatalf("按状态过滤不对：%+v", running)
	}
	limited, err := st.ListRuns(ctx, RunFilter{Limit: 1})
	if err != nil || len(limited) != 1 {
		t.Fatalf("limit 生效不对：%+v err=%v", limited, err)
	}
}

// 不存在的运行返回 ErrRunNotFound，便于接口层转 404。
func TestGetRunNotFound(t *testing.T) {
	st := newIssueStore(t)
	if _, err := st.GetRun(context.Background(), "run-nope"); !errors.Is(err, ErrRunNotFound) {
		t.Fatalf("应返回 ErrRunNotFound，得到 %v", err)
	}
	if err := st.FinishRun(context.Background(), "run-nope", RunFinish{Status: RunOK}); !errors.Is(err, ErrRunNotFound) {
		t.Fatalf("收敛不存在运行应返回 ErrRunNotFound，得到 %v", err)
	}
}

// 未传 started_at 时自动补当前时间，保证 NOT NULL。
func TestStartRunDefaultsStartedAt(t *testing.T) {
	st := newIssueStore(t)
	id, err := st.StartRun(context.Background(), Run{IssueID: "file:x"})
	if err != nil {
		t.Fatal(err)
	}
	r, err := st.GetRun(context.Background(), id)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := time.Parse(time.RFC3339Nano, r.StartedAt); err != nil {
		t.Fatalf("started_at 应是 RFC3339 时间，得到 %q（%v）", r.StartedAt, err)
	}
	if r.Attempt != 1 || r.Status != RunRunning {
		t.Fatalf("默认值不对：%+v", r)
	}
}
