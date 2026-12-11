package codex_test

import (
	"context"
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/harness/codex"
)

// fakeClient 是 AppServerClient 接缝的测试替身：记录调用、按脚本回结果。
// 真实协议实现由 #73 提供，这里只验 codex driver 的翻译逻辑。
type fakeClient struct {
	threadWorkspace string
	threadID        string
	resumeTurns     int
	lastPrompt      string
	turnResult      harness.TurnResult
}

func (c *fakeClient) Start(context.Context) error { return nil }
func (c *fakeClient) ThreadStart(_ context.Context, workspacePath string) (string, error) {
	c.threadWorkspace = workspacePath
	return c.threadID, nil
}
func (c *fakeClient) TurnStart(_ context.Context, threadID, prompt string, onEvent func(harness.Event)) (harness.TurnResult, error) {
	c.lastPrompt = prompt
	if onEvent != nil {
		onEvent(harness.Event{Type: harness.EventText, Text: "干完了"})
	}
	c.turnResult.ThreadID = threadID
	return c.turnResult, nil
}
func (c *fakeClient) ThreadResume(context.Context, string) (int, error) { return c.resumeTurns, nil }
func (c *fakeClient) Close(context.Context) error                       { return nil }
func (c *fakeClient) Health(context.Context) error                      { return nil }

func TestOpenThreadDelegatesWorkspace(t *testing.T) {
	c := &fakeClient{threadID: "th-1"}
	drv := codex.NewWithClient(codex.Options{Path: "codex"}, c)
	th, err := drv.OpenThread(context.Background(), harness.OpenThreadParams{IssueID: "1", WorkspacePath: "/ws/x"})
	if err != nil {
		t.Fatalf("OpenThread 失败：%v", err)
	}
	if th.ID != "th-1" || c.threadWorkspace != "/ws/x" {
		t.Errorf("OpenThread 未把工作区传给 ThreadStart：id=%q ws=%q", th.ID, c.threadWorkspace)
	}
}

func TestRunTurnForwardsPromptAndEvents(t *testing.T) {
	c := &fakeClient{turnResult: harness.TurnResult{ExitReason: harness.ExitCompleted}}
	drv := codex.NewWithClient(codex.Options{}, c)
	var got []harness.Event
	res, err := drv.RunTurn(context.Background(), harness.Thread{ID: "th-2"}, harness.RunTurnParams{
		Prompt:  "实现登录",
		OnEvent: func(e harness.Event) { got = append(got, e) },
	})
	if err != nil {
		t.Fatalf("RunTurn 失败：%v", err)
	}
	if c.lastPrompt != "实现登录" || len(got) != 1 || res.ThreadID != "th-2" {
		t.Errorf("RunTurn 未正确转发：prompt=%q events=%d res.ThreadID=%q", c.lastPrompt, len(got), res.ThreadID)
	}
}

func TestResumeRejectsLostContext(t *testing.T) {
	lost := codex.NewWithClient(codex.Options{}, &fakeClient{resumeTurns: 0})
	if _, err := lost.Resume(context.Background(), "th-3"); err == nil || !strings.Contains(err.Error(), "上下文丢失") {
		t.Fatalf("历史回合为 0 应报上下文丢失，得到：%v", err)
	}
	ok := codex.NewWithClient(codex.Options{}, &fakeClient{resumeTurns: 2})
	if _, err := ok.Resume(context.Background(), "th-3"); err != nil {
		t.Fatalf("有历史回合应续跑成功，得到：%v", err)
	}
}

func TestNotWiredClientFailsLoudly(t *testing.T) {
	drv := codex.New(codex.Options{Path: "codex"})
	if err := drv.Start(context.Background()); err == nil || !strings.Contains(err.Error(), "#73") {
		t.Errorf("未接线客户端 Start 应报错并指向 #73，得到：%v", err)
	}
}
