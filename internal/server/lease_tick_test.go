package server

import (
	"context"
	"testing"
	"time"
)

// 引擎每跳扫描回收过期租约：认领后不续期睡过 TTL，跳一次即回到 todo。
func TestTickReclaimsExpiredLease(t *testing.T) {
	_, st := newIssueServer(t)
	ctx := context.Background()
	seedIssue(t, st, "tick1", "过期票", "正文", "todo", nil)
	id := "file:tick1"

	if _, err := st.ClaimIssue(ctx, id, "agent:A", 10*time.Millisecond); err != nil {
		t.Fatalf("认领失败：%v", err)
	}
	time.Sleep(40 * time.Millisecond)

	eng := NewEngine("test")
	eng.SetStore(st)
	eng.Tick()

	d, err := st.GetIssue(ctx, id)
	if err != nil {
		t.Fatalf("读工单失败：%v", err)
	}
	if d.Status != "todo" || d.ClaimedBy != "" {
		t.Errorf("跳一次后应回收为 todo 无人持有：%+v", d)
	}
}
