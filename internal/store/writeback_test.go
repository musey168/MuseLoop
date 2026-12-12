package store

import (
	"context"
	"testing"
	"time"
)

func newWritebackItem(issueID string) WritebackOutbox {
	return WritebackOutbox{
		IssueID:         issueID,
		Source:          "github",
		Repo:            "https://github.com/o/r",
		IssueIdentifier: "#42",
		State:           "waiting_human",
		Detail:          "PR #7",
		NextAttemptAt:   time.Now().UTC(),
	}
}

// TestWritebackOutboxEnqueueIdempotent：同状态重复入队不新增、不重置重试次数；换状态才重置。
func TestWritebackOutboxEnqueueIdempotent(t *testing.T) {
	ctx := context.Background()
	st := openMigrated(t, t.TempDir()+"/musey.db")

	if err := st.EnqueueWriteback(ctx, newWritebackItem("github:o/r#42")); err != nil {
		t.Fatalf("首次入队失败：%v", err)
	}
	// 模拟一次失败重试后 attempts=2。
	if err := st.UpdateWritebackRetry(ctx, "github:o/r#42", 2, time.Now().UTC().Add(time.Minute), WritebackPending, "网络错误"); err != nil {
		t.Fatalf("更新重试失败：%v", err)
	}
	// 同状态再次入队：应保留 attempts=2。
	if err := st.EnqueueWriteback(ctx, newWritebackItem("github:o/r#42")); err != nil {
		t.Fatalf("重复入队失败：%v", err)
	}
	got, ok, err := st.GetWriteback(ctx, "github:o/r#42")
	if err != nil || !ok {
		t.Fatalf("应能读到条目：ok=%v err=%v", ok, err)
	}
	if got.Attempts != 2 {
		t.Fatalf("同状态重复入队应保留 attempts=2，得到 %d", got.Attempts)
	}

	// 换状态（failed）：应重置为全新 pending，attempts 归零。
	item := newWritebackItem("github:o/r#42")
	item.State = "failed"
	item.Detail = "门禁失败"
	if err := st.EnqueueWriteback(ctx, item); err != nil {
		t.Fatalf("换状态入队失败：%v", err)
	}
	got, _, _ = st.GetWriteback(ctx, "github:o/r#42")
	if got.State != "failed" || got.Attempts != 0 || got.Status != WritebackPending {
		t.Fatalf("换状态应重置为 pending/failed/0，得到 %+v", got)
	}
}

// TestWritebackOutboxDueAndDone：到期查询按 next_attempt_at 命中；done 后不再出现在到期列表。
func TestWritebackOutboxDueAndDone(t *testing.T) {
	ctx := context.Background()
	st := openMigrated(t, t.TempDir()+"/musey.db")
	now := time.Now().UTC()

	later := newWritebackItem("github:o/r#1")
	later.NextAttemptAt = now.Add(time.Hour)
	if err := st.EnqueueWriteback(ctx, later); err != nil {
		t.Fatalf("入队失败：%v", err)
	}
	if due, err := st.ListDueWritebacks(ctx, now, 10); err != nil || len(due) != 0 {
		t.Fatalf("未到期不应出现在列表：len=%d err=%v", len(due), err)
	}

	dueItem := newWritebackItem("github:o/r#2")
	dueItem.NextAttemptAt = now.Add(-time.Minute)
	if err := st.EnqueueWriteback(ctx, dueItem); err != nil {
		t.Fatalf("入队失败：%v", err)
	}
	due, err := st.ListDueWritebacks(ctx, now, 10)
	if err != nil || len(due) != 1 || due[0].IssueID != "github:o/r#2" {
		t.Fatalf("到期条目应只有 github:o/r#2，得到 %+v err=%v", due, err)
	}

	if err := st.MarkWritebackDone(ctx, "github:o/r#2"); err != nil {
		t.Fatalf("标记 done 失败：%v", err)
	}
	if due, _ := st.ListDueWritebacks(ctx, now, 10); len(due) != 0 {
		t.Fatalf("done 后不应再出现在到期列表，得到 %+v", due)
	}
	got, _, _ := st.GetWriteback(ctx, "github:o/r#2")
	if got.Status != WritebackDone {
		t.Fatalf("状态应为 done，得到 %q", got.Status)
	}
}

// TestEnsureWritebackNoDuplicate：补偿入队同状态幂等跳过；票迁移到新状态时重置为新的 pending。
func TestEnsureWritebackNoDuplicate(t *testing.T) {
	ctx := context.Background()
	st := openMigrated(t, t.TempDir()+"/musey.db")

	inserted, err := st.EnsureWriteback(ctx, newWritebackItem("github:o/r#9"))
	if err != nil || !inserted {
		t.Fatalf("首次补偿应插入：inserted=%v err=%v", inserted, err)
	}
	// 同状态再次补偿：幂等跳过，不新增、不重置。
	same := newWritebackItem("github:o/r#9")
	inserted, err = st.EnsureWriteback(ctx, same)
	if err != nil || inserted {
		t.Fatalf("同状态补偿应幂等跳过：inserted=%v err=%v", inserted, err)
	}
	got, _, _ := st.GetWriteback(ctx, "github:o/r#9")
	if got.State != "waiting_human" {
		t.Fatalf("已有行状态不应被补偿覆盖，得到 %q", got.State)
	}

	// 票迁移到新状态（failed）：补偿应重置为新的 pending/failed/attempts=0。
	other := newWritebackItem("github:o/r#9")
	other.State = "failed"
	inserted, err = st.EnsureWriteback(ctx, other)
	if err != nil || !inserted {
		t.Fatalf("状态变化时补偿应重置：inserted=%v err=%v", inserted, err)
	}
	got, _, _ = st.GetWriteback(ctx, "github:o/r#9")
	if got.State != "failed" || got.Status != WritebackPending || got.Attempts != 0 {
		t.Fatalf("状态变化应重置为 pending/failed/0，得到 %+v", got)
	}
}
