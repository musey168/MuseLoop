package store

import (
	"context"
	"errors"
	"path/filepath"
	"strings"
	"testing"
)

func newSessionStore(t *testing.T) *Store {
	t.Helper()
	return openMigrated(t, filepath.Join(t.TempDir(), "musey.db"))
}

// 线程↔工单映射必须落库且可按线程查回（会话身份 = 线程 ID）。
func TestSaveAndGetSession(t *testing.T) {
	st := newSessionStore(t)
	ctx := context.Background()

	in := Session{
		ThreadID:  "th-abc",
		IssueID:   "github:musey168/museloop#73",
		Attempt:   2,
		CodexHome: "/ws/73/.museloop/private-home",
		State:     SessionLive,
	}
	if err := st.SaveSession(ctx, in); err != nil {
		t.Fatalf("落库线程映射失败：%v", err)
	}
	got, err := st.GetSession(ctx, "th-abc")
	if err != nil {
		t.Fatalf("按线程查映射失败：%v", err)
	}
	if got.IssueID != in.IssueID || got.Attempt != 2 || got.CodexHome != in.CodexHome || got.State != SessionLive {
		t.Fatalf("落库内容与写入不一致：%+v", got)
	}
	if got.CreatedAt == "" {
		t.Errorf("created_at 不应为空")
	}
}

// 同一线程重复落库走更新（幂等），不报主键冲突。
func TestSaveSessionUpserts(t *testing.T) {
	st := newSessionStore(t)
	ctx := context.Background()
	if err := st.SaveSession(ctx, Session{ThreadID: "th-1", IssueID: "issue-a"}); err != nil {
		t.Fatalf("首次落库失败：%v", err)
	}
	if err := st.SaveSession(ctx, Session{ThreadID: "th-1", IssueID: "issue-a", State: SessionLost}); err != nil {
		t.Fatalf("重复落库应更新而非报错：%v", err)
	}
	got, err := st.GetSession(ctx, "th-1")
	if err != nil {
		t.Fatalf("查回失败：%v", err)
	}
	if got.State != SessionLost {
		t.Fatalf("重复落库应更新状态为 lost，得到 %q", got.State)
	}
}

func TestSaveSessionValidates(t *testing.T) {
	st := newSessionStore(t)
	ctx := context.Background()
	if err := st.SaveSession(ctx, Session{ThreadID: "", IssueID: "x"}); err == nil {
		t.Error("线程 ID 为空应报错")
	}
	if err := st.SaveSession(ctx, Session{ThreadID: "t", IssueID: ""}); err == nil {
		t.Error("工单 ID 为空应报错")
	}
}

func TestGetSessionNotFound(t *testing.T) {
	st := newSessionStore(t)
	if _, err := st.GetSession(context.Background(), "nope"); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("查不存在的线程应得 ErrSessionNotFound，得到 %v", err)
	}
}

func TestSetSessionState(t *testing.T) {
	st := newSessionStore(t)
	ctx := context.Background()
	if err := st.SaveSession(ctx, Session{ThreadID: "th-2", IssueID: "issue-b"}); err != nil {
		t.Fatalf("落库失败：%v", err)
	}
	if err := st.SetSessionState(ctx, "th-2", SessionClosed); err != nil {
		t.Fatalf("改状态失败：%v", err)
	}
	got, err := st.GetSession(ctx, "th-2")
	if err != nil {
		t.Fatalf("查回失败：%v", err)
	}
	if got.State != SessionClosed {
		t.Fatalf("状态应为 closed，得到 %q", got.State)
	}
	if err := st.SetSessionState(ctx, "ghost", SessionLost); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("改不存在线程的状态应得 ErrSessionNotFound，得到 %v", err)
	}
}

func TestSessionsMigrationVersion(t *testing.T) {
	st := newSessionStore(t)
	v, err := st.CurrentVersion(context.Background())
	if err != nil {
		t.Fatalf("查版本失败：%v", err)
	}
	if v < 8 {
		t.Fatalf("sessions 迁移应使版本 ≥ 8，得到 %d", v)
	}
}

// 上下文丢失必须同时落在会话状态与运行历史里：sessions.state=lost + 一条 context_lost 事件，
// 且事件带明确原因与工单号，运行历史可查（#75 验收④）。
func TestMarkSessionLostRecordsRunEvent(t *testing.T) {
	st := newSessionStore(t)
	ctx := context.Background()
	const issue = "github:musey168/museloop#75"
	if err := st.SaveSession(ctx, Session{ThreadID: "th-lost", IssueID: issue}); err != nil {
		t.Fatalf("落库失败：%v", err)
	}
	if err := st.MarkSessionLost(ctx, "th-lost"); err != nil {
		t.Fatalf("标记丢失失败：%v", err)
	}

	got, err := st.GetSession(ctx, "th-lost")
	if err != nil {
		t.Fatalf("查回失败：%v", err)
	}
	if got.State != SessionLost {
		t.Fatalf("会话状态应为 lost，得到 %q", got.State)
	}

	events, err := st.ListRunEvents(ctx, issue)
	if err != nil {
		t.Fatalf("列运行事件失败：%v", err)
	}
	var found *RunEvent
	for i := range events {
		if events[i].Kind == RunEventContextLost {
			found = &events[i]
		}
	}
	if found == nil {
		t.Fatalf("运行历史里应有一条 %s 事件，实际：%+v", RunEventContextLost, events)
	}
	if !strings.Contains(found.Message, "上下文丢失") {
		t.Errorf("事件原因应写明上下文丢失，得到 %q", found.Message)
	}
	if !strings.Contains(found.Data, "th-lost") || !strings.Contains(found.Data, issue) {
		t.Errorf("事件数据应含线程与工单，得到 %q", found.Data)
	}
}

// 线程映射不存在时标记丢失要报 ErrSessionNotFound，不能静默当作已记录。
func TestMarkSessionLostUnknownThread(t *testing.T) {
	st := newSessionStore(t)
	if err := st.MarkSessionLost(context.Background(), "ghost"); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("标记不存在线程应得 ErrSessionNotFound，得到 %v", err)
	}
}
