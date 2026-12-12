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
	if cfg.GitLab.URL != "https://gitlab.com" || cfg.GitLab.TokenEnv != "GITLAB_TOKEN" {
		t.Errorf("GitLab 默认应为 gitlab.com / GITLAB_TOKEN，得到 %+v", cfg.GitLab)
	}
}

// GitLab 站点配置：url 可省略协议，project 必须是项目路径；坏值点名到键，不静默。
func TestLoadGitLabConfig(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, `gitlab:
  url: gitlab.example.com/
  token_env: COMPANY_GITLAB_TOKEN
  project: group/sub/project
`)

	cfg, err := Load(user, filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if cfg.GitLab.URL != "https://gitlab.example.com" {
		t.Errorf("url 应补 https 并去末尾斜杠，得到 %q", cfg.GitLab.URL)
	}
	if cfg.GitLab.TokenEnv != "COMPANY_GITLAB_TOKEN" {
		t.Errorf("token_env 应为 COMPANY_GITLAB_TOKEN，得到 %q", cfg.GitLab.TokenEnv)
	}
	if cfg.GitLab.Project != "group/sub/project" {
		t.Errorf("project 应为 group/sub/project，得到 %q", cfg.GitLab.Project)
	}

	cases := []struct {
		name string
		body string
		key  string
	}{
		{"bad-url", "gitlab:\n  url: ftp://gitlab.example.com\n", "gitlab.url"},
		{"bad-token-env", "gitlab:\n  token_env: 1BAD\n", "gitlab.token_env"},
		{"bad-project", "gitlab:\n  project: onlyone\n", "gitlab.project"},
		{"unknown-key", "gitlab:\n  bogus: 1\n", "gitlab.bogus"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			path := filepath.Join(dir, c.name+".yaml")
			writeFile(t, path, c.body)
			_, err := Load(path, filepath.Join(dir, "repo.yaml"))
			var ce *ConfigError
			if !errors.As(err, &ce) || ce.Key != c.key {
				t.Fatalf("期望 ConfigError 指向 %s，得到：%v", c.key, err)
			}
		})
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

// 并发四层相关键：默认全局 10、主机与状态桶缺省为 0/空；写入后按值解析，状态键归一为小写。
func TestLoadConcurrencyKnobs(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, "max_concurrent_agents_per_host: 2\nmax_concurrent_agents_by_state:\n  Todo: 3\n")

	cfg, err := Load(user, filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if cfg.MaxConcurrentAgents != 10 {
		t.Errorf("全局默认应为 10，得到 %d", cfg.MaxConcurrentAgents)
	}
	if cfg.MaxConcurrentAgentsPerHost != 2 {
		t.Errorf("每主机上限应为 2，得到 %d", cfg.MaxConcurrentAgentsPerHost)
	}
	if got := cfg.MaxConcurrentAgentsByState["todo"]; got != 3 {
		t.Errorf("状态桶 todo 应为 3（键归一为小写），得到 %d，全量 %v", got, cfg.MaxConcurrentAgentsByState)
	}
}

// 资源刹车阈值：默认 swap 3.5G / 可用内存 30%；写入后按值解析；越界与未知键报错点名到键。
func TestLoadResourceThresholds(t *testing.T) {
	dir := t.TempDir()
	cfg, err := Load(filepath.Join(dir, "user.yaml"), filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if cfg.Resources.SwapLimitGB != 3.5 || cfg.Resources.MinMemFreePct != 30 {
		t.Errorf("资源默认阈值应为 swap 3.5G / 内存 30%%，得到 %+v", cfg.Resources)
	}

	user := filepath.Join(dir, "u.yaml")
	writeFile(t, user, "resources:\n  swap_limit_gb: 2.5\n  min_mem_free_pct: 40\n")
	cfg, err = Load(user, filepath.Join(dir, "r.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if cfg.Resources.SwapLimitGB != 2.5 || cfg.Resources.MinMemFreePct != 40 {
		t.Errorf("资源阈值应解析为 swap 2.5G / 内存 40%%，得到 %+v", cfg.Resources)
	}

	badPct := filepath.Join(dir, "bad-pct.yaml")
	writeFile(t, badPct, "resources:\n  min_mem_free_pct: 0\n")
	var ce *ConfigError
	if _, err := Load(badPct, filepath.Join(dir, "r.yaml")); !errors.As(err, &ce) || ce.Key != "resources.min_mem_free_pct" {
		t.Errorf("min_mem_free_pct=0 应报 ConfigError 指向 resources.min_mem_free_pct，得到：%v", err)
	}

	badKey := filepath.Join(dir, "bad-key.yaml")
	writeFile(t, badKey, "resources:\n  bogus: 1\n")
	if _, err := Load(badKey, filepath.Join(dir, "r.yaml")); !errors.As(err, &ce) || ce.Key != "resources.bogus" {
		t.Errorf("未知键应报 ConfigError 指向 resources.bogus，得到：%v", err)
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

func TestLoadDefaultsHooks(t *testing.T) {
	dir := t.TempDir()
	cfg, err := Load(filepath.Join(dir, "user.yaml"), filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if cfg.Hooks.TimeoutMS != DefaultHookTimeoutMS {
		t.Errorf("钩子默认超时应为 %d，得到 %d", DefaultHookTimeoutMS, cfg.Hooks.TimeoutMS)
	}
	if cfg.Hooks.AfterCreate != "" || cfg.Hooks.BeforeRun != "" {
		t.Errorf("未配置时钩子脚本应为空，得到：%+v", cfg.Hooks)
	}
}

func TestLoadParsesHooks(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, `hooks:
  after_create: "git submodule update --init"
  before_run: "echo hi"
  after_run: "echo bye"
  before_remove: "git worktree remove --force ."
  timeout_ms: 120000
`)
	cfg, err := Load(user, filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	want := HooksConfig{
		AfterCreate:  "git submodule update --init",
		BeforeRun:    "echo hi",
		AfterRun:     "echo bye",
		BeforeRemove: "git worktree remove --force .",
		TimeoutMS:    120000,
	}
	if cfg.Hooks != want {
		t.Errorf("钩子配置解析不对：\n得到 %+v\n期望 %+v", cfg.Hooks, want)
	}
}

func TestLoadRejectsUnknownHooksKey(t *testing.T) {
	dir := t.TempDir()
	user := filepath.Join(dir, "user.yaml")
	writeFile(t, user, "hooks:\n  after_create: x\n  bogus: y\n")

	_, err := Load(user, filepath.Join(dir, "repo.yaml"))
	var ce *ConfigError
	if !errors.As(err, &ce) {
		t.Fatalf("期望 ConfigError，得到：%v", err)
	}
	if ce.Key != "hooks.bogus" {
		t.Errorf("应指出键 hooks.bogus，得到 %q", ce.Key)
	}
}

// 未配置 dispatch 时取默认：生效 todo，终态 done/failed/closed，无查询表达式。
func TestLoadDefaultsDispatch(t *testing.T) {
	dir := t.TempDir()
	cfg, err := Load(filepath.Join(dir, "user.yaml"), filepath.Join(dir, "repo.yaml"))
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if got := strings.Join(cfg.Dispatch.ActiveStates, ","); got != "todo" {
		t.Errorf("默认生效状态应为 [todo]，得到 %q", got)
	}
	if got := strings.Join(cfg.Dispatch.TerminalStates, ","); got != "done,failed,closed" {
		t.Errorf("默认终态应为 [done,failed,closed]，得到 %q", got)
	}
	if cfg.Dispatch.QueryFilter != "" {
		t.Errorf("默认查询表达式应为空，得到 %q", cfg.Dispatch.QueryFilter)
	}
}

// dispatch 段的三个键都能解析。
func TestLoadParsesDispatch(t *testing.T) {
	dir := t.TempDir()
	repo := filepath.Join(dir, "repo.yaml")
	writeFile(t, repo, "dispatch:\n  active_states: [todo, ready]\n  terminal_states: [done]\n  query_filter: \"label:agent-ready\"\n")
	cfg, err := Load(filepath.Join(dir, "user.yaml"), repo)
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if got := strings.Join(cfg.Dispatch.ActiveStates, ","); got != "todo,ready" {
		t.Errorf("生效状态 = %q，期望 todo,ready", got)
	}
	if got := strings.Join(cfg.Dispatch.TerminalStates, ","); got != "done" {
		t.Errorf("终态 = %q，期望 done", got)
	}
	if cfg.Dispatch.QueryFilter != "label:agent-ready" {
		t.Errorf("查询表达式 = %q", cfg.Dispatch.QueryFilter)
	}
}

// dispatch 下的未知键、空生效状态、类型错误都要点名报错。
func TestLoadRejectsBadDispatch(t *testing.T) {
	cases := []struct {
		name string
		body string
		key  string
	}{
		{"未知键", "dispatch:\n  bogus: 1\n", "dispatch.bogus"},
		{"生效状态为空", "dispatch:\n  active_states: []\n", "dispatch.active_states"},
		{"类型错误", "dispatch:\n  active_states: todo\n", "dispatch.active_states"},
	}
	for _, c := range cases {
		dir := t.TempDir()
		repo := filepath.Join(dir, "repo.yaml")
		writeFile(t, repo, c.body)
		_, err := Load(filepath.Join(dir, "user.yaml"), repo)
		var ce *ConfigError
		if !errors.As(err, &ce) {
			t.Fatalf("%s：期望 ConfigError，得到 %v", c.name, err)
		}
		if ce.Key != c.key {
			t.Errorf("%s：应指出键 %q，得到 %q", c.name, c.key, ce.Key)
		}
	}
}

// dispatch.rules 六个匹配键都能解析成结构化规则，name 去空白。
func TestLoadParsesDispatchRules(t *testing.T) {
	dir := t.TempDir()
	repo := filepath.Join(dir, "repo.yaml")
	writeFile(t, repo, `
dispatch:
  rules:
    - name: "  bug  "
      match:
        labels: ["bug", "p0-*"]
        issue_type: [research]
        priority: { lte: 2 }
        identifier: ["FE-*"]
        assignee: [alice]
        title: [urgent]
    - match:
        priority: { in: [0, 1] }
`)
	cfg, err := Load(filepath.Join(dir, "user.yaml"), repo)
	if err != nil {
		t.Fatalf("期望无错误，得到：%v", err)
	}
	if len(cfg.Dispatch.Rules) != 2 {
		t.Fatalf("规则数 = %d，期望 2", len(cfg.Dispatch.Rules))
	}
	r := cfg.Dispatch.Rules[0]
	if r.Name != "bug" {
		t.Errorf("规则名应去空白为 bug，得到 %q", r.Name)
	}
	if strings.Join(r.Match.Labels, ",") != "bug,p0-*" {
		t.Errorf("labels = %v", r.Match.Labels)
	}
	if strings.Join(r.Match.IssueType, ",") != "research" {
		t.Errorf("issue_type = %v", r.Match.IssueType)
	}
	if r.Match.Priority == nil || r.Match.Priority.Op != "lte" || len(r.Match.Priority.Values) != 1 || r.Match.Priority.Values[0] != 2 {
		t.Errorf("priority = %+v，期望 lte [2]", r.Match.Priority)
	}
	if strings.Join(r.Match.Identifier, ",") != "FE-*" {
		t.Errorf("identifier = %v", r.Match.Identifier)
	}
	if strings.Join(r.Match.Assignee, ",") != "alice" {
		t.Errorf("assignee = %v", r.Match.Assignee)
	}
	if strings.Join(r.Match.Title, ",") != "urgent" {
		t.Errorf("title = %v", r.Match.Title)
	}
	if p := cfg.Dispatch.Rules[1].Match.Priority; p == nil || p.Op != "in" || len(p.Values) != 2 {
		t.Errorf("第二条 in 谓词 = %+v", p)
	}
}

// dispatch.rules 的结构/类型/未知键/坏 glob/坏优先级谓词都要点名报错。
func TestLoadRejectsBadDispatchRules(t *testing.T) {
	cases := []struct {
		name string
		body string
		key  string
	}{
		{"规则不是映射", "dispatch:\n  rules: [oops]\n", "dispatch.rules[0]"},
		{"规则未知键", "dispatch:\n  rules:\n    - bogus: 1\n", "dispatch.rules[0].bogus"},
		{"name 非字符串", "dispatch:\n  rules:\n    - name: 3\n", "dispatch.rules[0].name"},
		{"match 未知键", "dispatch:\n  rules:\n    - match:\n        lables: [x]\n", "dispatch.rules[0].match.lables"},
		{"坏 glob", "dispatch:\n  rules:\n    - match:\n        labels: [\"[\"]\n", "dispatch.rules[0].match.labels[0]"},
		{"优先级两个键", "dispatch:\n  rules:\n    - match:\n        priority: { lte: 2, gt: 0 }\n", "dispatch.rules[0].match.priority"},
		{"优先级非整数", "dispatch:\n  rules:\n    - match:\n        priority: { lte: x }\n", "dispatch.rules[0].match.priority.lte"},
		{"in 非整数", "dispatch:\n  rules:\n    - match:\n        priority: { in: [a] }\n", "dispatch.rules[0].match.priority.in"},
	}
	for _, c := range cases {
		dir := t.TempDir()
		repo := filepath.Join(dir, "repo.yaml")
		writeFile(t, repo, c.body)
		_, err := Load(filepath.Join(dir, "user.yaml"), repo)
		var ce *ConfigError
		if !errors.As(err, &ce) {
			t.Fatalf("%s：期望 ConfigError，得到 %v", c.name, err)
		}
		if ce.Key != c.key {
			t.Errorf("%s：应指出键 %q，得到 %q（原错误：%v）", c.name, c.key, ce.Key, err)
		}
	}
}
