//go:build e2e

// 真实端到端：拉起真 codex app-server + 真 MiniMax，把一张文件型票从认领跑到待确认。
// 运行：go test -tags e2e ./internal/scheduler/ -run TestRunOneE2E -v -timeout 15m
package scheduler

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/musey168/museloop/internal/repo"
	"github.com/musey168/museloop/internal/workspace"
)

// loadMinimaxEnv 从 .secrets/minimax.env 读凭据与网关配置；缺文件或缺 key 显式 skip。
func loadMinimaxEnv(t *testing.T) map[string]string {
	t.Helper()
	path := os.Getenv("MUSELOOP_MINIMAX_ENV")
	if path == "" {
		path = "/Users/csb/code.noindex/museloop/.secrets/minimax.env"
	}
	data, err := os.ReadFile(path)
	if err != nil {
		t.Skipf("缺少 MiniMax 凭据文件 %s：%v", path, err)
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

func TestRunOneE2E(t *testing.T) {
	secrets := loadMinimaxEnv(t)
	baseURL, model, wireAPI := secrets["MINIMAX_BASE_URL"], secrets["MINIMAX_MODEL"], secrets["MINIMAX_WIRE_API"]
	if baseURL == "" || model == "" || wireAPI == "" {
		t.Fatalf("凭据文件缺 base_url/model/wire_api")
	}
	codexPath := os.Getenv("MUSELOOP_CODEX")
	if codexPath == "" {
		p, err := exec.LookPath("codex")
		if err != nil {
			t.Skip("PATH 里没有 codex，跳过真实 e2e")
		}
		codexPath = p
	}

	ctx := context.Background()
	st := openStore(t)

	const remote = "https://example.com/museloop/e2e.git"
	repoDir := newRepoWithRemote(t, remote)
	tasksDir := t.TempDir()
	writeTask(t, tasksDir, "76", "实现登录", remote)

	loc, err := repo.Load(ctx, []repo.Spec{{Path: repoDir}}, nil)
	if err != nil {
		t.Fatalf("加载仓库定位失败：%v", err)
	}

	providerCfg := fmt.Sprintf(`model_providers.minimax={name="minimax",base_url="%s",wire_api="%s",env_key="MINIMAX_API_KEY"}`, baseURL, wireAPI)
	args := []string{
		"-c", `model_provider="minimax"`,
		"-c", `model="` + model + `"`,
		"-c", providerCfg,
	}
	env := []string{"MINIMAX_API_KEY=" + secrets["MINIMAX_API_KEY"]}

	cfg := RunOneConfig{
		Store:         st,
		Locator:       loc,
		TasksDir:      tasksDir,
		WorkspaceRoot: filepath.Join(t.TempDir(), "ws"),
		Provider: workspace.CodexProvider{
			Name: "minimax", BaseURL: baseURL, Model: model, WireAPI: wireAPI, EnvKey: "MINIMAX_API_KEY",
		},
		Holder:    "e2e",
		LeaseTTL:  time.Minute,
		NewDriver: CodexFactory(codexPath, env, args, st),
	}

	runCtx, cancel := context.WithTimeout(ctx, 10*time.Minute)
	defer cancel()
	res, err := RunOne(runCtx, cfg)
	if err != nil {
		t.Fatalf("RunOne 失败：%v", err)
	}
	t.Logf("工单=%s 线程=%s 工作区=%s 分支=%s", res.IssueID, res.ThreadID, res.Workspace.Path, res.Workspace.Branch)

	// ① 分支安全名、工作区建立。
	if strings.ContainsAny(res.Workspace.Branch, ":/ ") {
		t.Errorf("分支名含非法字符：%q", res.Workspace.Branch)
	}
	if _, err := os.Stat(res.Workspace.Path); err != nil {
		t.Errorf("工作区目录不存在：%v", err)
	}

	// ② agent 真实提交出现在该票自己的分支上。
	log := runGit(t, repoDir, "log", "--oneline", res.Workspace.Branch)
	t.Logf("分支 %s 提交历史：\n%s", res.Workspace.Branch, log)
	if !strings.Contains(log, "museloop: agent 提交") {
		t.Fatalf("分支 %s 上未看到 agent 提交", res.Workspace.Branch)
	}

	// ③ 交接文件被读到：PR 号 / 仓库 / 分支。
	t.Logf("交接：pr_number=%v repo=%q branch=%q", res.Handoff.PRNumber, res.Handoff.Repo, res.Handoff.Branch)
	if res.Handoff.PRNumber == nil {
		t.Errorf("交接缺失 PR 号")
	}
	if res.Handoff.Repo != remote {
		t.Errorf("交接仓库 %q 应为 %q", res.Handoff.Repo, remote)
	}
	if res.Handoff.Branch != res.Workspace.Branch {
		t.Errorf("交接分支 %q 应为 %q", res.Handoff.Branch, res.Workspace.Branch)
	}

	// ④ 票进入待确认状态。
	gi, err := st.GetIssue(ctx, "file:76")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	t.Logf("工单 file:76 状态=%s 认领人=%q", gi.Status, gi.ClaimedBy)
	if gi.Status != "waiting_human" {
		t.Fatalf("票状态应为 waiting_human，得到 %q", gi.Status)
	}
	if gi.ClaimedBy != "" {
		t.Errorf("进入待确认后不应再被占用，认领人=%q", gi.ClaimedBy)
	}
}
