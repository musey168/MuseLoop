//go:build e2e

// 真实端到端：#75 续跑与上下文丢失判定。
// 真 codex app-server + 真 MiniMax：先跑一回合产生真实 rollout，再续跑接回同线程；
// 然后用一个无 rollout 的线程 id 真造出上下文丢失，断言判 lost、会话状态与运行历史都记下原因。
// 运行：go test -tags e2e ./internal/harness/codex/ -run TestResumeContextLostE2E -v -timeout 10m
package codex

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/store"
)

func TestResumeContextLostE2E(t *testing.T) {
	secrets := loadMinimaxEnv(t)
	baseURL, model, wireAPI := secrets["MINIMAX_BASE_URL"], secrets["MINIMAX_MODEL"], secrets["MINIMAX_WIRE_API"]
	if baseURL == "" || model == "" || wireAPI == "" {
		t.Fatalf("凭据文件缺 base_url/model/wire_api：%v", secrets["MINIMAX_BASE_URL"])
	}
	codexPath := os.Getenv("MUSELOOP_CODEX")
	if codexPath == "" {
		p, err := exec.LookPath("codex")
		if err != nil {
			t.Skip("PATH 里没有 codex，跳过真实 e2e")
		}
		codexPath = p
	}

	st, err := store.Open(context.Background(), filepath.Join(t.TempDir(), "musey.db"))
	if err != nil {
		t.Fatalf("打开 store 失败：%v", err)
	}
	defer st.Close()
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("store 迁移失败：%v", err)
	}

	providerCfg := `model_providers.minimax={name="minimax",base_url="` + baseURL +
		`",wire_api="` + wireAPI + `",env_key="MINIMAX_API_KEY"}`
	opts := Options{
		Path:      codexPath,
		CodexHome: t.TempDir(),
		Args: []string{
			"-c", `model_provider="minimax"`,
			"-c", `model="` + model + `"`,
			"-c", providerCfg,
		},
		Env:      []string{"MINIMAX_API_KEY=" + secrets["MINIMAX_API_KEY"]},
		Attempt:  1,
		Sessions: st,
	}

	drv := New(opts)
	startCtx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	if err := drv.Start(startCtx); err != nil {
		cancel()
		t.Fatalf("启动 codex app-server 失败：%v", err)
	}
	cancel()
	defer drv.Close(context.Background())

	const issueID = "github:musey168/museloop#75"

	// 先开线程并跑一回合，产生真实 rollout（没有历史就无法验证“接回原线程”）。
	thread, err := drv.OpenThread(context.Background(), harness.OpenThreadParams{IssueID: issueID, WorkspacePath: t.TempDir()})
	if err != nil {
		t.Fatalf("开线程失败：%v", err)
	}
	turnCtx, turnCancel := context.WithTimeout(context.Background(), 180*time.Second)
	res, err := drv.RunTurn(turnCtx, thread, harness.RunTurnParams{
		Prompt:  "只回答一个数字：1+1等于几？",
		OnEvent: func(harness.Event) {},
	})
	turnCancel()
	if err != nil || res.ExitReason != harness.ExitCompleted {
		t.Fatalf("首回合应完成以产生 rollout：err=%v exit=%q", err, res.ExitReason)
	}
	t.Logf("已跑首回合，线程 %s 产生真实 rollout（exit=%s）", thread.ID, res.ExitReason)

	// ① 续跑接回原线程；② 内部校验回合列表非空（turns==0 不走这条成功路径）。
	resumed, err := drv.Resume(context.Background(), thread.ID)
	if err != nil {
		t.Fatalf("① 续跑有历史的线程应成功，得到：%v", err)
	}
	if resumed.ID != thread.ID {
		t.Fatalf("① 续跑应接回同一线程 id：期望 %s，得到 %s", thread.ID, resumed.ID)
	}
	t.Logf("验收①②：续跑接回同一线程 %s，回合列表非空（成功返回即校验通过）", resumed.ID)

	// ③④ 真造上下文丢失：给一个 app-server 上无 rollout 的线程 id 写一条 live 映射，再 resume。
	// app-server 会对它返回 -32600 "no rollout found"，driver 应判 lost 而不是静默开新线程。
	lostID := "00000000-0000-0000-0000-000000000075"
	if err := st.SaveSession(context.Background(), store.Session{ThreadID: lostID, IssueID: issueID}); err != nil {
		t.Fatalf("预置丢失线程映射失败：%v", err)
	}
	_, err = drv.Resume(context.Background(), lostID)
	if !errors.Is(err, ErrContextLost) {
		t.Fatalf("③ 无 rollout 的线程续跑应判上下文丢失，得到：%v", err)
	}
	t.Logf("验收③：续跑无 rollout 线程按失败处理，错误=%v", err)

	sess, err := st.GetSession(context.Background(), lostID)
	if err != nil {
		t.Fatalf("查会话状态失败：%v", err)
	}
	if sess.State != store.SessionLost {
		t.Fatalf("③ 会话状态应为 lost，得到 %q", sess.State)
	}
	t.Logf("验收④：会话状态 state=%s", sess.State)

	events, err := st.ListRunEvents(context.Background(), issueID)
	if err != nil {
		t.Fatalf("列运行历史失败：%v", err)
	}
	var msg, data string
	for _, e := range events {
		if e.Kind == store.RunEventContextLost {
			msg, data = e.Message, e.Data
		}
	}
	if msg == "" {
		t.Fatalf("④ 运行历史里应有 %s 事件，实际：%+v", store.RunEventContextLost, events)
	}
	if !strings.Contains(msg, "上下文丢失") || !strings.Contains(data, lostID) {
		t.Fatalf("④ 事件应写明上下文丢失且带线程号：message=%q data=%q", msg, data)
	}
	t.Logf("验收④：运行历史可见 context_lost 事件：message=%q data=%s", msg, data)
}
