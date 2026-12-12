//go:build e2e

// 真实端到端：拉起真 codex app-server 子进程 + 真 MiniMax 模型跑一回合，覆盖 #73 全部验收点。
// 运行：go test -tags e2e ./internal/harness/codex/ -run TestAppServerE2E -v -timeout 10m
package codex

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/store"
)

// loadMinimaxEnv 从仓库根 .secrets/minimax.env 读凭据与网关配置；可用 MUSELOOP_MINIMAX_ENV 覆盖路径。
func loadMinimaxEnv(t *testing.T) map[string]string {
	t.Helper()
	path := os.Getenv("MUSELOOP_MINIMAX_ENV")
	if path == "" {
		path = "/Users/csb/code.noindex/museloop/.secrets/minimax.env"
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Skipf("缺少 MiniMax 凭据文件 %s（真实 e2e 需要真模型）：%v", path, err)
	}
	env := map[string]string{}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") || !strings.Contains(line, "=") {
			continue
		}
		k, v, _ := strings.Cut(line, "=")
		env[strings.TrimSpace(k)] = strings.TrimSpace(v)
	}
	if env["MINIMAX_API_KEY"] == "" {
		t.Skip("凭据文件里没有 MINIMAX_API_KEY，跳过真实 e2e")
	}
	return env
}

// appServerChildren 返回「本测试进程直属、命令含 codex app-server」的子进程 PID。
func appServerChildren(t *testing.T) []int {
	t.Helper()
	out, err := exec.Command("ps", "-ax", "-o", "pid=,ppid=,command=").Output()
	if err != nil {
		t.Fatalf("列进程失败：%v", err)
	}
	me := os.Getpid()
	var pids []int
	for _, line := range strings.Split(string(out), "\n") {
		fields := strings.Fields(line)
		if len(fields) < 3 {
			continue
		}
		pid, _ := strconv.Atoi(fields[0])
		ppid, _ := strconv.Atoi(fields[1])
		cmd := strings.Join(fields[2:], " ")
		if ppid == me && strings.Contains(cmd, "app-server") && strings.Contains(cmd, "codex") {
			pids = append(pids, pid)
		}
	}
	return pids
}

func TestAppServerE2E(t *testing.T) {
	secrets := loadMinimaxEnv(t)
	baseURL := secrets["MINIMAX_BASE_URL"]
	model := secrets["MINIMAX_MODEL"]
	wireAPI := secrets["MINIMAX_WIRE_API"]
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

	codexHome := t.TempDir()
	workspace := t.TempDir()

	// 线程↔工单映射用真实 store。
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
		CodexHome: codexHome,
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
	app := drv.client.(*AppServer)

	startCtx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	if err := drv.Start(startCtx); err != nil {
		cancel()
		t.Fatalf("启动 codex app-server 失败：%v", err)
	}
	cancel()
	if err := drv.Health(context.Background()); err != nil {
		t.Fatalf("启动后健康检查失败：%v", err)
	}

	// ① 常驻子进程，进程数恒为 1。
	if pids := appServerChildren(t); len(pids) != 1 {
		t.Fatalf("应有且仅有 1 个 codex app-server 子进程，实际 %v", pids)
	} else {
		t.Logf("验收①：codex app-server 子进程数 = 1（pid %d）", pids[0])
	}

	// ③ 开线程 → 线程↔工单映射落库。
	const issueID = "github:musey168/museloop#73"
	thread, err := drv.OpenThread(context.Background(), harness.OpenThreadParams{IssueID: issueID, WorkspacePath: workspace})
	if err != nil {
		t.Fatalf("开线程失败：%v", err)
	}
	sess, err := st.GetSession(context.Background(), thread.ID)
	if err != nil {
		t.Fatalf("线程映射未落库：%v", err)
	}
	if sess.IssueID != issueID || sess.State != store.SessionLive {
		t.Fatalf("映射内容不符：%+v", sess)
	}
	t.Logf("验收③：线程 %s → 工单 %s（state=%s）已落库", sess.ThreadID, sess.IssueID, sess.State)

	// ④ 跑一回合，拿结果、退出原因、用量、事件。
	var mu sync.Mutex
	var text strings.Builder
	var toolEvents int
	turnCtx, turnCancel := context.WithTimeout(context.Background(), 180*time.Second)
	res, err := drv.RunTurn(turnCtx, thread, harness.RunTurnParams{
		Prompt: "用一句话回答：1+1等于几？只回答数字。",
		OnEvent: func(e harness.Event) {
			mu.Lock()
			defer mu.Unlock()
			if e.Type == harness.EventText {
				text.WriteString(e.Text)
			} else if e.Type == harness.EventTool {
				toolEvents++
			}
		},
	})
	turnCancel()
	if err != nil {
		t.Fatalf("跑回合失败：%v", err)
	}
	if res.ExitReason != harness.ExitCompleted {
		t.Fatalf("回合退出原因应为 completed，得到 %q", res.ExitReason)
	}
	if res.Usage.InputTokens <= 0 {
		t.Fatalf("回合用量应大于 0，得到 %+v", res.Usage)
	}
	answer := strings.TrimSpace(text.String())
	if !strings.Contains(answer, "2") {
		t.Fatalf("模型回答里应包含 2，得到 %q", answer)
	}
	t.Logf("验收④：回合退出原因=%s，用量 in=%d out=%d，回答=%q，工具事件=%d",
		res.ExitReason, res.Usage.InputTokens, res.Usage.OutputTokens, answer, toolEvents)

	// ② 握手顺序：真实发出的 JSON-RPC 方法序列必须是 initialize → (initialized) → thread/start → turn/start。
	methods := app.SentMethods()
	t.Logf("验收②：已发方法序列 = %v", methods)
	wantPrefix := []string{"initialize", "initialized", "thread/start", "turn/start"}
	if len(methods) < len(wantPrefix) {
		t.Fatalf("方法序列太短：%v", methods)
	}
	for i, m := range wantPrefix {
		if methods[i] != m {
			t.Fatalf("第 %d 个方法应为 %s，实际序列 %v", i+1, m, methods)
		}
	}

	// ⑤ 杀掉子进程：应被发现并自动重启；重启进程数仍为 1；映射与线程上下文不丢。
	pids := appServerChildren(t)
	oldPID := pids[0]
	if err := syscall.Kill(oldPID, syscall.SIGKILL); err != nil {
		t.Fatalf("杀子进程失败：%v", err)
	}
	t.Logf("验收⑤：已 SIGKILL 子进程 pid %d，等待自动重启…", oldPID)

	var newPID int
	restarted := false
	deadline := time.Now().Add(30 * time.Second)
	for time.Now().Before(deadline) {
		if err := drv.Health(context.Background()); err == nil {
			if got := appServerChildren(t); len(got) == 1 && got[0] != oldPID {
				newPID = got[0]
				restarted = true
				break
			}
		}
		time.Sleep(200 * time.Millisecond)
	}
	if !restarted {
		t.Fatalf("子进程未被自动重启，当前进程：%v", appServerChildren(t))
	}
	t.Logf("验收⑤：已自动重启，新 pid %d，进程数 = 1", newPID)

	// 映射仍在（store 不随进程消失）。
	if _, err := st.GetSession(context.Background(), thread.ID); err != nil {
		t.Fatalf("重启后线程映射丢失：%v", err)
	}
	// 线程上下文不丢：resume 能从同盘 rollout 接回历史回合。
	resumed, err := drv.Resume(context.Background(), thread.ID)
	if err != nil {
		t.Fatalf("重启后续跑（thread/resume）失败，上下文丢失：%v", err)
	}
	if resumed.ID != thread.ID {
		t.Fatalf("续跑线程 ID 不符：%q", resumed.ID)
	}
	t.Logf("验收⑤：重启后 thread/resume 成功接回线程 %s（历史回合仍在），映射未丢", resumed.ID)

	// 再跑一回合，确认重启后仍可正常对话。
	turn2Ctx, turn2Cancel := context.WithTimeout(context.Background(), 120*time.Second)
	res2, err := drv.RunTurn(turn2Ctx, resumed, harness.RunTurnParams{
		Prompt:  "只回答一个词：继续。",
		OnEvent: func(harness.Event) {},
	})
	turn2Cancel()
	if err != nil {
		t.Fatalf("重启后第二回合失败：%v", err)
	}
	if res2.ExitReason != harness.ExitCompleted {
		t.Fatalf("重启后第二回合应 completed，得到 %q", res2.ExitReason)
	}
	t.Logf("验收⑤：重启后再跑一回合成功（exit=%s），闭环完整", res2.ExitReason)

	if err := drv.Close(context.Background()); err != nil {
		t.Fatalf("关闭失败：%v", err)
	}
	if got := appServerChildren(t); len(got) != 0 {
		t.Fatalf("关闭后不应残留子进程，残留 %v", got)
	}
	t.Log("关闭后子进程数为 0，清理干净")
}
