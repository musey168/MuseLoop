package main

import (
	"context"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/musey168/museloop/internal/config"
	"github.com/musey168/museloop/internal/harness/codex"
	"github.com/musey168/museloop/internal/repo"
	"github.com/musey168/museloop/internal/store"
)

func TestSelectHarnessSelectsCodex(t *testing.T) {
	cfg := &config.Config{Harness: "codex", Codex: config.CodexConfig{Path: "codex"}}
	drv, err := selectHarness(cfg)
	if err != nil {
		t.Fatalf("选择 codex 应成功，得到：%v", err)
	}
	if _, ok := drv.(*codex.Driver); !ok {
		t.Fatalf("harness: codex 应选出 *codex.Driver，得到 %T", drv)
	}
}

// TestParseGitHubRepo：从各种写法的 GitHub 仓库地址解析 owner/repo，非 GitHub 一律拒绝。
func TestParseGitHubRepo(t *testing.T) {
	cases := []struct {
		in          string
		owner, repo string
		ok          bool
	}{
		{"https://github.com/musey168/museloop", "musey168", "museloop", true},
		{"https://github.com/musey168/museloop.git", "musey168", "museloop", true},
		{"git@github.com:musey168/museloop.git", "musey168", "museloop", true},
		{"github.com/musey168/museloop", "musey168", "museloop", true},
		{"https://gitlab.com/o/r", "", "", false},
		{"", "", "", false},
	}
	for _, c := range cases {
		owner, repo, ok := parseGitHubRepo(c.in)
		if ok != c.ok || owner != c.owner || repo != c.repo {
			t.Errorf("parseGitHubRepo(%q) = (%q,%q,%v)，期望 (%q,%q,%v)", c.in, owner, repo, ok, c.owner, c.repo, c.ok)
		}
	}
}

// TestGitHubReposForLoopDerivesFromRemote：没有登记项目时，也能从本机 checkout 的 git remote
// 推导出要同步的 GitHub 源（owner/repo），满足 #84「owner/repo 由仓库远端推导」。
func TestGitHubReposForLoopDerivesFromRemote(t *testing.T) {
	dir := t.TempDir()
	run := func(args ...string) {
		t.Helper()
		cmd := exec.Command("git", args...)
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("git %v 失败：%v\n%s", args, err, out)
		}
	}
	run("init", "-q")
	run("remote", "add", "origin", "https://github.com/musey168/museloop")

	loc, err := repo.Load(context.Background(), []repo.Spec{{Path: dir}}, nil)
	if err != nil {
		t.Fatalf("加载仓库定位失败：%v", err)
	}
	st, err := store.Open(context.Background(), filepath.Join(t.TempDir(), "musey.db"))
	if err != nil {
		t.Fatalf("打开存储失败：%v", err)
	}
	defer st.Close()
	if err := st.Migrate(context.Background()); err != nil {
		t.Fatalf("迁移失败：%v", err)
	}

	got := githubReposForLoop(context.Background(), st, loc)
	if len(got) != 1 || got[0].Owner != "musey168" || got[0].Repo != "museloop" {
		t.Fatalf("应从 remote 推导出 1 个 GitHub 源 musey168/museloop，得到 %+v", got)
	}
}

func TestSelectHarnessRejectsUnknown(t *testing.T) {
	cfg := &config.Config{Harness: "openai"}
	drv, err := selectHarness(cfg)
	if err == nil {
		t.Fatalf("未知 harness 应拒绝启动")
	}
	if drv != nil {
		t.Fatalf("拒绝时不应返回 driver")
	}
	if !strings.Contains(err.Error(), "未知 harness") || !strings.Contains(err.Error(), "codex") {
		t.Errorf("错误应指出未知并列出可用值 codex，得到：%v", err)
	}
}
