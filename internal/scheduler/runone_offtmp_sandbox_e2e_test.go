//go:build e2e

// 真实端到端：#76 沙箱内 git 提交。仓库与工作区必须放在 $TMPDIR 之外才能复现本 bug——
// codex 的 workspace-write 默认把 TMPDIR 当可写，放在其中的临时仓库即使不加 writable_roots
// 也能提交，因而测不出问题；真实 checkout 在普通路径（如 ~/code）时，链接 worktree 的 git
// 元数据落在沙箱外，agent 的 git commit 会被拒。本用例验证：museloop 生成的 config.toml 把
// git 公共目录与 worktree git 目录都放进 writable_roots 后，真 codex + 真 MiniMax 能提交并进入待确认。
// 运行：go test -tags e2e ./internal/scheduler/ -run TestSandboxGitCommitOutsideTmpdir -v -timeout 20m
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

// offTmpBase 造一个不在 $TMPDIR 内的临时根目录（因为 workspace-write 默认放行 TMPDIR，放里面测不出 bug），
// 用例结束自动清理。若 HOME 本身落在 TMPDIR 内则跳过，避免假绿。
func offTmpBase(t *testing.T) string {
	t.Helper()
	home, err := os.UserHomeDir()
	if err != nil {
		t.Fatalf("取用户目录失败：%v", err)
	}
	parent := filepath.Join(home, ".cache", "museloop-e2e")
	if err := os.MkdirAll(parent, 0o755); err != nil {
		t.Fatalf("建实验父目录失败：%v", err)
	}
	base, err := os.MkdirTemp(parent, "run-")
	if err != nil {
		t.Fatalf("建实验根目录失败：%v", err)
	}
	if rel, rerr := filepath.Rel(os.TempDir(), base); rerr == nil && (rel == "." || !strings.HasPrefix(rel, "..")) {
		os.RemoveAll(base)
		t.Skipf("实验根目录 %q 落在 $TMPDIR 内，无法复现沙箱外 git 提交，跳过", base)
	}
	t.Cleanup(func() { _ = os.RemoveAll(base) })
	return base
}

func TestSandboxGitCommitOutsideTmpdir(t *testing.T) {
	secrets := loadMinimaxEnv(t)
	baseURL, model, wireAPI := secrets["MINIMAX_BASE_URL"], secrets["MINIMAX_MODEL"], secrets["MINIMAX_WIRE_API"]
	if baseURL == "" || model == "" || wireAPI == "" {
		t.Fatalf("凭据文件缺 base_url/model/wire_api")
	}
	codexPath := os.Getenv("MUSELOOP_CODEX")
	if codexPath == "" {
		p, err := exec.LookPath("codex")
		if err != nil {
			t.Skip("PATH 里没有 codex，跳过")
		}
		codexPath = p
	}

	base := offTmpBase(t)
	repoDir := filepath.Join(base, "repo")
	if err := os.MkdirAll(repoDir, 0o755); err != nil {
		t.Fatalf("建仓库目录失败：%v", err)
	}
	const remote = "https://example.com/museloop/e2e.git"
	runGit(t, repoDir, "init", "-q")
	runGit(t, repoDir, "config", "user.email", "t@example.com")
	runGit(t, repoDir, "config", "user.name", "t")
	if err := os.WriteFile(filepath.Join(repoDir, "README.md"), []byte("hi\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	runGit(t, repoDir, "add", ".")
	runGit(t, repoDir, "commit", "-q", "-m", "init")
	runGit(t, repoDir, "remote", "add", "origin", remote)
	tasksDir := filepath.Join(base, "tasks")
	if err := os.MkdirAll(tasksDir, 0o755); err != nil {
		t.Fatal(err)
	}
	writeTask(t, tasksDir, "76", "实现登录", remote)
	t.Logf("实验根目录（$TMPDIR 之外）：%s", base)

	ctx := context.Background()
	st := openStore(t)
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
		WorkspaceRoot: filepath.Join(base, "ws"),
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

	log := runGit(t, repoDir, "log", "--oneline", res.Workspace.Branch)
	t.Logf("分支 %s 提交历史：\n%s", res.Workspace.Branch, log)
	if !strings.Contains(log, "museloop: agent 提交") {
		t.Fatalf("分支 %s 上未看到 agent 提交（git 提交被沙箱拒绝？）", res.Workspace.Branch)
	}
	gi, err := st.GetIssue(ctx, "file:76")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	t.Logf("工单 file:76 状态=%s 认领人=%q", gi.Status, gi.ClaimedBy)
	if gi.Status != "waiting_human" {
		t.Fatalf("票状态应为 waiting_human，得到 %q", gi.Status)
	}
}
