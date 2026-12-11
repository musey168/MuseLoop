package harnesstest_test

import (
	"context"
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/harness/harnesstest"
)

// TestFakeDriverContract 用同一组契约断言校验假 driver，证明它满足 harness.Driver 的行为契约。
// #73 会用同一组断言对真 Codex app-server 再跑一遍，防止假 driver 通过、真实现不通过。
func TestFakeDriverContract(t *testing.T) {
	ctx := context.Background()
	drv := harnesstest.New()

	if err := drv.Health(ctx); err == nil {
		t.Fatalf("未 Start 时 Health 应报错")
	}
	if err := drv.Start(ctx); err != nil {
		t.Fatalf("Start 失败：%v", err)
	}
	if err := drv.Health(ctx); err != nil {
		t.Fatalf("Start 后 Health 应通过，得到：%v", err)
	}

	th, err := drv.OpenThread(ctx, harness.OpenThreadParams{IssueID: "1", WorkspacePath: "/tmp/ws"})
	if err != nil {
		t.Fatalf("OpenThread 失败：%v", err)
	}
	if th.ID == "" {
		t.Fatalf("OpenThread 应返回非空线程 ID")
	}

	var seen int
	res, err := drv.RunTurn(ctx, th, harness.RunTurnParams{
		Prompt:  "干活",
		OnEvent: func(harness.Event) { seen++ },
	})
	if err != nil {
		t.Fatalf("RunTurn 失败：%v", err)
	}
	if res.ThreadID != th.ID {
		t.Errorf("TurnResult.ThreadID=%q，期望 %q", res.ThreadID, th.ID)
	}
	if res.ExitReason != harness.ExitCompleted {
		t.Errorf("ExitReason=%q，期望 completed", res.ExitReason)
	}

	if _, err := drv.Resume(ctx, th.ID); err != nil {
		t.Errorf("Resume 已知线程应通过，得到：%v", err)
	}
	if _, err := drv.Resume(ctx, "不存在"); err == nil || !strings.Contains(err.Error(), "上下文丢失") {
		t.Errorf("Resume 未知线程应报上下文丢失，得到：%v", err)
	}

	if err := drv.Close(ctx); err != nil {
		t.Errorf("Close 失败：%v", err)
	}
}
