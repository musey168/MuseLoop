package config

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeFile(t *testing.T, path, body string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(body), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestLoadDefaultsWhenNoFiles(t *testing.T) {
	dir := t.TempDir()
	cfg, err := Load(filepath.Join(dir, "user.yaml"), filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if cfg.MaxConcurrentAgents != 10 {
		t.Errorf("默认并发应为 10，得到 %d", cfg.MaxConcurrentAgents)
	}
	if cfg.Harness != "codex" {
		t.Errorf("默认 harness 应为 codex，得到 %q", cfg.Harness)
	}
	if !strings.HasSuffix(cfg.Workspace.Root, filepath.Join("Desktop", "mwt")) {
		t.Errorf("默认工作区根应以 Desktop/mwt 结尾，得到 %q", cfg.Workspace.Root)
	}
}

func TestLoadRepoOverridesUser(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	repo := filepath.Join(dir, "repo.yaml")
	writeFile(t, user, "max_concurrent_agents: 5\n")
	writeFile(t, repo, "max_concurrent_agents: 7\nworkspace:\n  root: /repo/ws\n")

	cfg, err := Load(user, repo)
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if cfg.MaxConcurrentAgents != 7 {
		t.Errorf("仓库层应覆盖用户层为 7，得到 %d", cfg.MaxConcurrentAgents)
	}
	if cfg.Workspace.Root != "/repo/ws" {
		t.Errorf("仓库层工作区根应为 /repo/ws，得到 %q", cfg.Workspace.Root)
	}
}

func TestLoadRejectsUnknownTopKey(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, "addr: 0.0.0.0:7878\n")

	_, err := Load(user, filepath.Join(dir, "repo.yaml"))
	var ce *ConfigError
	if !errors.As(err, &ce) {
		t.Fatalf("期望 ConfigError，得到：%v", err)
	}
	if ce.Key != "addr" {
		t.Errorf("应指出键 addr，得到 %q", ce.Key)
	}
	if !strings.Contains(ce.Error(), "max_concurrent_agents") {
		t.Errorf("错误信息应列出支持的键，得到：%s", ce.Error())
	}
}

func TestLoadRejectsUnknownNestedKey(t *testing.T) {
	dir := t.TempDir()
	repo := filepath.Join(dir, "repo.yaml")
	writeFile(t, repo, "workspace:\n  root: /x\n  bogus: 1\n")

	_, err := Load(filepath.Join(dir, "user.yaml"), repo)
	var ce *ConfigError
	if !errors.As(err, &ce) {
		t.Fatalf("期望 ConfigError，得到：%v", err)
	}
	if ce.Key != "workspace.bogus" {
		t.Errorf("应指出键 workspace.bogus，得到 %q", ce.Key)
	}
}

func TestLoadRejectsBadHarness(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, "harness: openai\n")

	_, err := Load(user, filepath.Join(dir, "repo.yaml"))
	var ce *ConfigError
	if !errors.As(err, &ce) {
		t.Fatalf("期望 ConfigError，得到：%v", err)
	}
	if ce.Key != "harness" || !strings.Contains(ce.Error(), "codex") {
		t.Errorf("应指出 harness 期望 codex，得到：%v", ce)
	}
}

func TestLoadRejectsBadIntegerType(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, "max_concurrent_agents: abc\n")

	_, err := Load(user, filepath.Join(dir, "repo.yaml"))
	var ce *ConfigError
	if !errors.As(err, &ce) {
		t.Fatalf("期望 ConfigError，得到：%v", err)
	}
	if ce.Key != "max_concurrent_agents" {
		t.Errorf("应指出键 max_concurrent_agents，得到 %q", ce.Key)
	}
}

func TestLoadParsesRepos(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, `repos:
  - path: /Users/me/work/widgets
    name: widgets
    default_branch: dev
  - path: /Users/me/work/gadgets
`)

	cfg, err := Load(user, filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if len(cfg.Repos) != 2 {
		t.Fatalf("应解析出 2 条 repo，得到 %d：%+v", len(cfg.Repos), cfg.Repos)
	}
	if cfg.Repos[0].Path != "/Users/me/work/widgets" || cfg.Repos[0].Name != "widgets" || cfg.Repos[0].DefaultBranch != "dev" {
		t.Errorf("第一条 repo 解析不对：%+v", cfg.Repos[0])
	}
	if cfg.Repos[1].Path != "/Users/me/work/gadgets" {
		t.Errorf("第二条 repo 解析不对：%+v", cfg.Repos[1])
	}
}

func TestLoadRejectsRepoWithoutPath(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, "repos:\n  - name: widgets\n")

	_, err := Load(user, filepath.Join(dir, "repo.yaml"))
	var ce *ConfigError
	if !errors.As(err, &ce) {
		t.Fatalf("期望 ConfigError，得到：%v", err)
	}
	if ce.Key != "repos[0].path" {
		t.Errorf("应指出键 repos[0].path，得到 %q", ce.Key)
	}
}
