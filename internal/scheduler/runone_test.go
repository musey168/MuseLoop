// @requires-live 依赖本机 git：用真实仓库与真实存储跑「认领→工作区→回合→交接→待确认」闭环，不用 mock。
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

	"github.com/musey168/museloop/internal/harness"
	"github.com/musey168/museloop/internal/harness/harnesstest"
	"github.com/musey168/museloop/internal/repo"
	"github.com/musey168/museloop/internal/store"
	"github.com/musey168/museloop/internal/workspace"
)

func runGit(t *testing.T, dir string, args ...string) string {
	t.Helper()
	cmd := exec.Command("git", args...)
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("git %v 失败：%v\n%s", args, err, out)
	}
	return strings.TrimSpace(string(out))
}

func openStore(t *testing.T) *store.Store {
	t.Helper()
	st, err := store.Open(context.Background(), filepath.Join(t.TempDir(), "musey.db"))
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	t.Cleanup(func() { _ = st.Close() })
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("迁移失败：%v", err)
	}
	return st
}

// newRepoWithRemote 建一个带一次提交、并配了 origin 远端的真实 checkout。
func newRepoWithRemote(t *testing.T, remote string) string {
	t.Helper()
	dir := t.TempDir()
	runGit(t, dir, "init", "-q")
	runGit(t, dir, "config", "user.email", "t@example.com")
	runGit(t, dir, "config", "user.name", "t")
	if err := os.WriteFile(filepath.Join(dir, "README.md"), []byte("hi\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	runGit(t, dir, "add", ".")
	runGit(t, dir, "commit", "-q", "-m", "init")
	runGit(t, dir, "remote", "add", "origin", remote)
	return dir
}

func writeTask(t *testing.T, dir, id, title, repoURL string) {
	t.Helper()
	body := fmt.Sprintf("title: %s\nrepo: %s\nstate: todo\n", title, repoURL)
	if err := os.WriteFile(filepath.Join(dir, id+".yaml"), []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestSafeName(t *testing.T) {
	cases := []struct{ in, want string }{
		{"76", "76"},
		{"file:76", "file-76"},
		{"github:musey168/museloop#3", "github-musey168-museloop-3"},
		{"a b~c", "a-b-c"},
		{"..", "task"},
	}
	for _, c := range cases {
		if got := safeName(c.in); got != c.want {
			t.Errorf("safeName(%q)=%q，期望 %q", c.in, got, c.want)
		}
	}
}

// TestRunOneFakeDriverClosedLoop 用假 driver 驱动一张文件型票从认领走到待确认，
// 不用真 Codex；交接字段的严格校验归 #78，这里只验证「被产出并读到」这一段接通。
func TestRunOneFakeDriverClosedLoop(t *testing.T) {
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

	var sawWS string
	cfg := RunOneConfig{
		Store:         st,
		Locator:       loc,
		TasksDir:      tasksDir,
		WorkspaceRoot: filepath.Join(t.TempDir(), "ws"),
		Provider: workspace.CodexProvider{
			Name: "minimax", BaseURL: "https://api.minimaxi.com/v1",
			Model: "MiniMax-M2.7-highspeed", WireAPI: "responses", EnvKey: "MINIMAX_API_KEY",
		},
		Holder:   "test",
		LeaseTTL: time.Minute,
		NewDriver: func(codexHome string, attempt int) harness.Driver {
			f := harnesstest.New()
			f.OnTurn = func(wsPath string) error {
				sawWS = wsPath
				if err := os.WriteFile(filepath.Join(wsPath, "AGENT.md"), []byte("agent\n"), 0o644); err != nil {
					return err
				}
				runGit(t, wsPath, "add", "AGENT.md")
				runGit(t, wsPath, "-c", "user.email=a@b.c", "-c", "user.name=agent", "commit", "-q", "-m", "museloop: agent 提交")
				branch := runGit(t, wsPath, "rev-parse", "--abbrev-ref", "HEAD")
				if err := os.MkdirAll(filepath.Join(wsPath, ".museloop"), 0o755); err != nil {
					return err
				}
				handoff := `{"pr_number":76,"repo":"` + remote + `","branch":"` + branch + `"}`
				return os.WriteFile(filepath.Join(wsPath, ".museloop", "handoff.json"), []byte(handoff), 0o644)
			}
			return f
		},
	}

	res, err := RunOne(ctx, cfg)
	if err != nil {
		t.Fatalf("RunOne 失败：%v", err)
	}

	if res.IssueID != "file:76" {
		t.Errorf("工单主键应为 file:76，得到 %q", res.IssueID)
	}
	if strings.Contains(res.Workspace.Branch, ":") || strings.Contains(res.Workspace.Branch, "/") {
		t.Errorf("分支名含非法字符：%q", res.Workspace.Branch)
	}
	if res.Workspace.Path != sawWS {
		t.Errorf("工作区路径 %q 与回合里的一致 %q 不符", res.Workspace.Path, sawWS)
	}

	// agent 的真实提交出现在该票自己的分支上。
	log := runGit(t, repoDir, "log", "--oneline", res.Workspace.Branch)
	if !strings.Contains(log, "museloop: agent 提交") {
		t.Errorf("分支 %s 上应有 agent 提交，实际 log：\n%s", res.Workspace.Branch, log)
	}

	// 交接文件被读到：PR 号 / 仓库 / 分支。
	if fmt.Sprint(res.Handoff.PRNumber) != "76" {
		t.Errorf("交接 PR 号应为 76，得到 %v", res.Handoff.PRNumber)
	}
	if res.Handoff.Repo != remote {
		t.Errorf("交接仓库应为 %q，得到 %q", remote, res.Handoff.Repo)
	}
	if res.Handoff.Branch != res.Workspace.Branch {
		t.Errorf("交交接分支 %q 应为工作区分支 %q", res.Handoff.Branch, res.Workspace.Branch)
	}

	// 票进入待确认状态。
	gi, err := st.GetIssue(ctx, "file:76")
	if err != nil {
		t.Fatalf("查工单失败：%v", err)
	}
	if gi.Status != "waiting_human" {
		t.Errorf("票状态应为 waiting_human，得到 %q", gi.Status)
	}
}
