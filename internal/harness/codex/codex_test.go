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

// fakeSessionStore 记录映射落库调用，供验证 driver 的翻译层。
type fakeSessionStore struct {
	recorded []string // threadID|issueID|codexHome
	attempt  int
	lost     []string
}

func (f *fakeSessionStore) RecordSession(_ context.Context, threadID, issueID string, attempt int, codexHome string) error {
	f.recorded = append(f.recorded, threadID+"|"+issueID+"|"+codexHome)
	f.attempt = attempt
	return nil
}

func (f *fakeSessionStore) MarkSessionLost(_ context.Context, threadID string) error {
	f.lost = append(f.lost, threadID)
	return nil
}

// OpenThread 拿到线程 ID 后必须把线程↔工单映射落库（线程即会话身份）。
func TestOpenThreadRecordsSessionMapping(t *testing.T) {
	store := &fakeSessionStore{}
	drv := codex.NewWithClient(codex.Options{CodexHome: "/ws/73/home", Attempt: 2, Sessions: store}, &fakeClient{threadID: "th-9"})
	th, err := drv.OpenThread(context.Background(), harness.OpenThreadParams{IssueID: "github:x#73", WorkspacePath: "/ws/73"})
	if err != nil {
		t.Fatalf("OpenThread 失败：%v", err)
	}
	if th.ID != "th-9" {
		t.Fatalf("线程 ID 不符：%q", th.ID)
	}
	if len(store.recorded) != 1 || store.recorded[0] != "th-9|github:x#73|/ws/73/home" || store.attempt != 2 {
		t.Fatalf("映射未按预期落库：recorded=%v attempt=%d", store.recorded, store.attempt)
	}
}

// 续跑发现上下文丢失时，必须把线程标为 lost。
func TestResumeMarksSessionLost(t *testing.T) {
	store := &fakeSessionStore{}
	drv := codex.NewWithClient(codex.Options{Sessions: store}, &fakeClient{resumeTurns: 0})
	if _, err := drv.Resume(context.Background(), "th-lost"); err == nil {
		t.Fatal("上下文丢失应报错")
	}
	if len(store.lost) != 1 || store.lost[0] != "th-lost" {
		t.Fatalf("应把线程标 lost：%v", store.lost)
	}
}

// New 必须接真实客户端：未配置路径时 Start 在拉起阶段报错（指向进程），而非 #73 未接线占位。
func TestNewWiresRealClient(t *testing.T) {
	drv := codex.New(codex.Options{Path: "/nonexistent/codex-binary-xyz"})
	err := drv.Start(context.Background())
	if err == nil {
		t.Fatal("不存在的可执行文件应报错")
	}
	if strings.Contains(err.Error(), "#73") {
		t.Errorf("不应再报未接线 #73，实际：%v", err)
	}
	if !strings.Contains(err.Error(), "codex app-server") {
		t.Errorf("错误应指向拉起 codex app-server，实际：%v", err)
	}
}
