package store

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// seedClaimable 落一张 todo 工单并返回主键。
func seedClaimable(t *testing.T, st *Store) string {
	t.Helper()
	id, err := st.UpsertIssue(context.Background(), IssueInput{Ticket: ticket("7", "认领票", "认领与租约"), Source: "file"})
	if err != nil {
		t.Fatalf("落库失败：%v", err)
	}
	return id
}

// 认领记下持有人、第几次尝试、起止时间，并把工单状态改成 claimed。
func TestClaimRecordsHolderAttemptAndWindow(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedClaimable(t, st)

	d, err := st.ClaimIssue(ctx, id, "cli:1234", time.Hour)
	if err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	if d.ClaimedBy != "cli:1234" {
		t.Errorf("持有人 = %q，期望 cli:1234", d.ClaimedBy)
	}
	if d.Attempt != 1 {
		t.Errorf("首次认领 attempt = %d，期望 1", d.Attempt)
	}
	if d.Status != "claimed" {
		t.Errorf("认领后状态 = %q，期望 claimed", d.Status)
	}
	acq, err := time.Parse(time.RFC3339Nano, d.LeaseAcquiredAt)
	if err != nil {
		t.Fatalf("起租时间非法：%q（%v）", d.LeaseAcquiredAt, err)
	}
	exp, err := time.Parse(time.RFC3339Nano, d.LeaseExpiresAt)
	if err != nil {
		t.Fatalf("到期时间非法：%q（%v）", d.LeaseExpiresAt, err)
	}
	if !exp.After(acq) {
		t.Errorf("到期时间 %v 应晚于起租时间 %v", exp, acq)
	}

	// 租约行真实落库：主键、持有人、尝试次数、起止都在。
	var holder, acquired, expires string
	var attempt int
	if err := st.db.QueryRowContext(ctx,
		"SELECT holder, attempt, acquired_at, expires_at FROM leases WHERE issue_id = ?", id,
	).Scan(&holder, &attempt, &acquired, &expires); err != nil {
		t.Fatalf("读租约行失败：%v", err)
	}
	if holder != "cli:1234" || attempt != 1 || acquired == "" || expires == "" {
		t.Errorf("租约行不符：holder=%q attempt=%d acquired=%q expires=%q", holder, attempt, acquired, expires)
	}
}

// 重复认领被拒，错误里说清已被谁认领。
func TestClaimRejectedWhenHeld(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedClaimable(t, st)

	if _, err := st.ClaimIssue(ctx, id, "agent:AAA", time.Hour); err != nil {
		t.Fatalf("首次认领失败：%v", err)
	}
	_, err := st.ClaimIssue(ctx, id, "agent:BBB", time.Hour)
	var conflict *ClaimConflict
	if !errors.As(err, &conflict) {
		t.Fatalf("重复认领应返回 *ClaimConflict，得到 %T：%v", err, err)
	}
	if conflict.Holder != "agent:AAA" {
		t.Errorf("冲突信息持有人 = %q，期望 agent:AAA", conflict.Holder)
	}

	// 二次认领不得篡改租约行。
	var holder string
	var attempt int
	st.db.QueryRowContext(ctx, "SELECT holder, attempt FROM leases WHERE issue_id = ?", id).Scan(&holder, &attempt)
	if holder != "agent:AAA" || attempt != 1 {
		t.Errorf("被拒的认领改动了租约：holder=%q attempt=%d", holder, attempt)
	}
}

// 释放后票回到 todo，持有人清空；再次认领记成第 2 次尝试。
func TestReleaseReturnsToTodoAndKeepsAttempt(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedClaimable(t, st)

	if _, err := st.ClaimIssue(ctx, id, "cli:1", time.Hour); err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	d, err := st.ReleaseIssue(ctx, id)
	if err != nil {
		t.Fatalf("释放失败：%v", err)
	}
	if d.Status != "todo" {
		t.Errorf("释放后状态 = %q，期望 todo", d.Status)
	}
	if d.ClaimedBy != "" {
		t.Errorf("释放后不应有持有人，得到 %q", d.ClaimedBy)
	}

	// 释放不抹掉尝试计数：再次认领是第 2 次。
	d, err = st.ClaimIssue(ctx, id, "cli:2", time.Hour)
	if err != nil {
		t.Fatalf("再次认领失败：%v", err)
	}
	if d.Attempt != 2 {
		t.Errorf("释放后再认领 attempt = %d，期望 2", d.Attempt)
	}
	if d.ClaimedBy != "cli:2" {
		t.Errorf("再次认领持有人 = %q，期望 cli:2", d.ClaimedBy)
	}
}

// 认领不存在的工单报 ErrIssueNotFound；未认领就释放报 ErrNotClaimed。
func TestClaimReleaseErrors(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()

	if _, err := st.ClaimIssue(ctx, "file:nope", "cli:1", time.Hour); !errors.Is(err, ErrIssueNotFound) {
		t.Errorf("认领不存在工单错误 = %v，期望 ErrIssueNotFound", err)
	}

	id := seedClaimable(t, st)
	if _, err := st.ReleaseIssue(ctx, id); !errors.Is(err, ErrNotClaimed) {
		t.Errorf("未认领就释放错误 = %v，期望 ErrNotClaimed", err)
	}
	if _, err := st.ReleaseIssue(ctx, "file:nope"); !errors.Is(err, ErrIssueNotFound) {
		t.Errorf("释放不存在工单错误 = %v，期望 ErrIssueNotFound", err)
	}
}

// 并发认领：一张票同时只有一个主人，恰好一个成功、其余全部冲突。
func TestConcurrentClaimExactlyOneWinner(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedClaimable(t, st)

	const n = 8
	var wins, conflicts int32
	var wg sync.WaitGroup
	start := make(chan struct{})
	for i := 0; i < n; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			_, err := st.ClaimIssue(ctx, id, "agent:"+string(rune('A'+i)), time.Hour)
			var conflict *ClaimConflict
			switch {
			case err == nil:
				atomic.AddInt32(&wins, 1)
			case errors.As(err, &conflict):
				atomic.AddInt32(&conflicts, 1)
			default:
				t.Errorf("并发认领出现意外错误：%v", err)
			}
		}(i)
	}
	close(start)
	wg.Wait()
	if wins != 1 {
		t.Errorf("并发认领成功数 = %d，期望恰好 1", wins)
	}
	if conflicts != n-1 {
		t.Errorf("并发认领冲突数 = %d，期望 %d", conflicts, n-1)
	}
}
