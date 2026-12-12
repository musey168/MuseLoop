package store

import (
	"context"
	"errors"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// seedTicket 落一张来源为 file 的 todo 工单并返回主键，编号用于区分多张票。
func seedTicket(t *testing.T, st *Store, ident string) string {
	t.Helper()
	id, err := st.UpsertIssue(context.Background(),
		IssueInput{Ticket: ticket(ident, "票"+ident, "正文"), Source: "file"})
	if err != nil {
		t.Fatalf("落库失败：%v", err)
	}
	return id
}

func mustParseTime(t *testing.T, s string) time.Time {
	t.Helper()
	v, err := time.Parse(time.RFC3339Nano, s)
	if err != nil {
		t.Fatalf("时间非法 %q：%v", s, err)
	}
	return v
}

// 续期把到期时间往后推，持有人与状态不变。
func TestRenewLeasePushesExpiryForward(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedTicket(t, st, "renew1")

	d, err := st.ClaimIssue(ctx, id, "agent:A", 50*time.Millisecond)
	if err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	before := mustParseTime(t, d.LeaseExpiresAt)

	time.Sleep(20 * time.Millisecond)

	d2, err := st.RenewLease(ctx, id, "agent:A", time.Hour)
	if err != nil {
		t.Fatalf("续期失败：%v", err)
	}
	after := mustParseTime(t, d2.LeaseExpiresAt)
	if !after.After(before) {
		t.Errorf("续期后到期时间 %v 应晚于续期前 %v", after, before)
	}
	if !after.After(time.Now().UTC()) {
		t.Errorf("续期后到期时间 %v 应在未来", after)
	}
	if d2.ClaimedBy != "agent:A" || d2.Status != "claimed" {
		t.Errorf("续期不应改变持有人/状态：%+v", d2)
	}
}

// 非持有人不能续期，避免替别人续命。
func TestRenewLeaseRejectsWrongHolder(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedTicket(t, st, "renew2")

	if _, err := st.ClaimIssue(ctx, id, "agent:A", time.Hour); err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	if _, err := st.RenewLease(ctx, id, "agent:B", time.Hour); !errors.Is(err, ErrLeaseLost) {
		t.Errorf("他人续期错误 = %v，期望 ErrLeaseLost", err)
	}
}

// 过期后即使原持有人也不能续期：一旦过期即视为丢失，防止双主。
func TestRenewLeaseRejectsExpired(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedTicket(t, st, "renew3")

	if _, err := st.ClaimIssue(ctx, id, "agent:A", 10*time.Millisecond); err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	time.Sleep(40 * time.Millisecond)

	if _, err := st.RenewLease(ctx, id, "agent:A", time.Hour); !errors.Is(err, ErrLeaseLost) {
		t.Errorf("过期后续期错误 = %v，期望 ErrLeaseLost", err)
	}
}

// 续期触发点：回合执行期间持续续期，租约在原 TTL 之后仍被持有。
func TestRunLeaseRenewalKeepsLeaseAlive(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedTicket(t, st, "keepalive")

	ttl := 200 * time.Millisecond
	if _, err := st.ClaimIssue(ctx, id, "agent:A", ttl); err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	cancel := st.RunLeaseRenewal(ctx, id, "agent:A", 40*time.Millisecond, ttl)
	defer cancel()

	// 睡过原 TTL 的两倍多：若没续期，租约早已过期。
	time.Sleep(500 * time.Millisecond)

	d, err := st.GetIssue(ctx, id)
	if err != nil {
		t.Fatalf("读工单失败：%v", err)
	}
	if d.ClaimedBy != "agent:A" || d.Status != "claimed" {
		t.Fatalf("续期期间应仍被持有：%+v", d)
	}
	if !mustParseTime(t, d.LeaseExpiresAt).After(time.Now().UTC()) {
		t.Errorf("续期后到期时间应在未来，得到 %q", d.LeaseExpiresAt)
	}
}

// 过期租约被回收：票回到 todo 无人持有；已释放（holder 为空）的行被跳过。
func TestReclaimExpiredReturnsToTodoAndSkipsReleased(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	expired := seedTicket(t, st, "expired")
	released := seedTicket(t, st, "released")

	if _, err := st.ClaimIssue(ctx, expired, "agent:A", 10*time.Millisecond); err != nil {
		t.Fatalf("认领过期票失败：%v", err)
	}
	if _, err := st.ClaimIssue(ctx, released, "agent:B", time.Hour); err != nil {
		t.Fatalf("认领待释放票失败：%v", err)
	}
	if _, err := st.ReleaseIssue(ctx, released); err != nil {
		t.Fatalf("释放失败：%v", err)
	}

	time.Sleep(40 * time.Millisecond)

	ids, err := st.ReclaimExpired(ctx, time.Now().UTC())
	if err != nil {
		t.Fatalf("扫描回收失败：%v", err)
	}
	if len(ids) != 1 || ids[0] != expired {
		t.Errorf("应只回收 %s，实际回收 %v", expired, ids)
	}

	d, err := st.GetIssue(ctx, expired)
	if err != nil {
		t.Fatalf("读回收票失败：%v", err)
	}
	if d.Status != "todo" || d.ClaimedBy != "" {
		t.Errorf("回收后应为 todo 无人持有：%+v", d)
	}
}

// 回收动作写进运行事件，能按工单查到，事件里记下原持有人。
func TestReclaimWritesRunEventQueryable(t *testing.T) {
	st := newIssueStore(t)
	ctx := context.Background()
	id := seedTicket(t, st, "event")

	if _, err := st.ClaimIssue(ctx, id, "agent:A", 10*time.Millisecond); err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	time.Sleep(40 * time.Millisecond)
	if _, err := st.ReclaimExpired(ctx, time.Now().UTC()); err != nil {
		t.Fatalf("扫描回收失败：%v", err)
	}

	events, err := st.ListRunEvents(ctx, id)
	if err != nil {
		t.Fatalf("查询运行事件失败：%v", err)
	}
	if len(events) != 1 {
		t.Fatalf("应写 1 条回收事件，得到 %d：%+v", len(events), events)
	}
	e := events[0]
	if e.Kind != "lease_reclaimed" {
		t.Errorf("事件类型 = %q，期望 lease_reclaimed", e.Kind)
	}
	if e.IssueID != id {
		t.Errorf("事件工单 = %q，期望 %q", e.IssueID, id)
	}
	if !strings.Contains(e.Data, "agent:A") {
		t.Errorf("事件应记下原持有人，得到 %q", e.Data)
	}
}

// 崩溃恢复：引擎一认领后不续期直接关闭，过期后引擎二（另一句柄连同一真库）扫描回收，
// 之后这张票能被另一个持有人重新认领，尝试次数 +1。
func TestCrashThenReclaimByAnotherEngine(t *testing.T) {
	ctx := context.Background()
	dbPath := filepath.Join(t.TempDir(), "musey.db")

	engineA := openMigrated(t, dbPath)
	id := seedTicket(t, engineA, "crash")
	if _, err := engineA.ClaimIssue(ctx, id, "agent:A", 100*time.Millisecond); err != nil {
		t.Fatalf("引擎一认领失败：%v", err)
	}
	// 模拟崩溃：不续期、不释放，直接断开。
	if err := engineA.Close(); err != nil {
		t.Fatalf("关闭引擎一失败：%v", err)
	}

	time.Sleep(180 * time.Millisecond) // 真实推进到过期

	engineB, err := Open(ctx, dbPath)
	if err != nil {
		t.Fatalf("引擎二打开真库失败：%v", err)
	}
	defer engineB.Close()
	if err := engineB.Migrate(ctx); err != nil {
		t.Fatalf("引擎二迁移失败：%v", err)
	}

	ids, err := engineB.ReclaimExpired(ctx, time.Now().UTC())
	if err != nil {
		t.Fatalf("引擎二回收失败：%v", err)
	}
	if len(ids) != 1 || ids[0] != id {
		t.Fatalf("引擎二应回收 %s，得到 %v", id, ids)
	}
	reclaimed, err := engineB.GetIssue(ctx, id)
	if err != nil {
		t.Fatalf("读回收后工单失败：%v", err)
	}
	if reclaimed.Status != "todo" || reclaimed.ClaimedBy != "" {
		t.Fatalf("回收后应回到 todo 无人持有：%+v", reclaimed)
	}

	d2, err := engineB.ClaimIssue(ctx, id, "agent:C", time.Hour)
	if err != nil {
		t.Fatalf("他人应能重新认领：%v", err)
	}
	if d2.ClaimedBy != "agent:C" || d2.Attempt != 2 {
		t.Errorf("重新认领结果不符：%+v", d2)
	}
}
