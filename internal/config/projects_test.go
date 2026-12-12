package config

import (
	"errors"
	"path/filepath"
	"strings"
	"testing"
)

func findProject(t *testing.T, pcs []ProjectConfig, id string) ProjectConfig {
	t.Helper()
	for _, pc := range pcs {
		if pc.ID == id {
			return pc
		}
	}
	t.Fatalf("找不到项目 %s：%+v", id, pcs)
	return ProjectConfig{}
}

// 单仓库项目从仓库根的 museloop.yaml 取配置；多仓库项目从用户层项目文件取配置。
func TestLoadProjectsSingleAndMultiRepo(t *testing.T) {
	dir := t.TempDir()
	repoDir := filepath.Join(dir, "repo1")
	writeFile(t, filepath.Join(repoDir, "museloop.yaml"),
		"name: 单仓库项目\nrepos:\n  - path: "+repoDir+"\n")
	projFile := filepath.Join(dir, "projects", "multi.yaml")
	writeFile(t, projFile,
		"name: 多仓库项目\nrepos:\n  - path: /a\n  - path: /b\nbudget:\n  daily_usd: 8.5\nmax_concurrent: 2\n")
	user := filepath.Join(dir, "config.yaml")
	writeFile(t, user, "projects:\n  single: "+repoDir+"\n  multi: "+projFile+"\n")

	pcs, err := LoadProjects(user)
	if err != nil {
		t.Fatalf("加载项目配置失败：%v", err)
	}
	single := findProject(t, pcs, "single")
	if single.Name != "单仓库项目" || len(single.Repos) != 1 || single.Repos[0].Path != repoDir {
		t.Errorf("单仓库项目加载不对：%+v", single)
	}
	multi := findProject(t, pcs, "multi")
	if multi.Name != "多仓库项目" || len(multi.Repos) != 2 {
		t.Errorf("多仓库项目 repos 应为 2：%+v", multi)
	}
	if multi.Budget.DailyUSD != 8.5 || multi.MaxConcurrent != 2 {
		t.Errorf("多仓库项目预算/并发加载不对：%+v", multi)
	}
}

// 同名键项目层覆盖用户层。
func TestLoadProjectsProjectOverridesUser(t *testing.T) {
	dir := t.TempDir()
	projFile := filepath.Join(dir, "p.yaml")
	writeFile(t, projFile,
		"name: 项目名\nmax_concurrent_agents: 2\nworkspace:\n  root: /proj/ws\nbudget:\n  daily_usd: 3\n")
	user := filepath.Join(dir, "config.yaml")
	writeFile(t, user,
		"name: 用户默认名\nmax_concurrent_agents: 5\nworkspace:\n  root: /user/ws\nbudget:\n  daily_usd: 1\nprojects:\n  p: "+projFile+"\n")

	pcs, err := LoadProjects(user)
	if err != nil {
		t.Fatalf("加载失败：%v", err)
	}
	p := findProject(t, pcs, "p")
	if p.Name != "项目名" {
		t.Errorf("项目层 name 应覆盖用户层，得到 %q", p.Name)
	}
	if p.MaxConcurrentAgents != 2 {
		t.Errorf("项目层 max_concurrent_agents 应覆盖为 2，得到 %d", p.MaxConcurrentAgents)
	}
	if p.WorkspaceRoot != "/proj/ws" {
		t.Errorf("项目层 workspace.root 应覆盖为 /proj/ws，得到 %q", p.WorkspaceRoot)
	}
	if p.Budget.DailyUSD != 3 {
		t.Errorf("项目层 budget 应覆盖为 3，得到 %v", p.Budget.DailyUSD)
	}
}

// 写错键拒绝启动并指出错的键。
func TestLoadProjectsRejectsBadKey(t *testing.T) {
	dir := t.TempDir()
	projFile := filepath.Join(dir, "bad.yaml")
	writeFile(t, projFile, "bogus_key: 1\n")
	user := filepath.Join(dir, "config.yaml")
	writeFile(t, user, "projects:\n  bad: "+projFile+"\n")

	_, err := LoadProjects(user)
	var ce *ConfigError
	if !errors.As(err, &ce) {
		t.Fatalf("期望 ConfigError，得到：%v", err)
	}
	if ce.Key != "bogus_key" || !strings.Contains(ce.Error(), "bogus_key") {
		t.Errorf("应指出错的键 bogus_key，得到：%v", ce)
	}
}

// 项目预算里写错子键也要指出完整路径。
func TestLoadProjectsRejectsBadBudgetKey(t *testing.T) {
	dir := t.TempDir()
	projFile := filepath.Join(dir, "bad.yaml")
	writeFile(t, projFile, "budget:\n  daily_usd: 1\n  bogus: 2\n")
	user := filepath.Join(dir, "config.yaml")
	writeFile(t, user, "projects:\n  bad: "+projFile+"\n")

	_, err := LoadProjects(user)
	var ce *ConfigError
	if !errors.As(err, &ce) || ce.Key != "budget.bogus" {
		t.Fatalf("应指出 budget.bogus，得到：%v", err)
	}
}
